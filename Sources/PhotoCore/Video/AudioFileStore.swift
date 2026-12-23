import AVFoundation
import CryptoKit
import Foundation
import os

/// Audio files added to videos (video-editing-export PRD R6; issue #370),
/// copied into the library and named by the SHA-256 of their contents, as
/// look-up tables are (`LookTableStore`): moving, renaming or ejecting the
/// file a video's sound came from changes nothing, and two videos given the
/// same file share one copy. Copies are never deleted: an undo, a History
/// entry or a duplicate may still name one.
///
/// The store is a folder of the library's catalog folder, never beside a
/// master. A file is checked before a video names it: it must be a regular
/// file no larger than `maximumBytes` (2 GB), one AVFoundation opens with at least
/// one enabled audio track, whose samples are all in the file itself (a
/// QuickTime reference movie that plays another file's sound is refused:
/// security review S1), and its sound must decode for as long as it can
/// be heard (the length of the video): a damaged or cut-off file is refused
/// here rather than failing an export later. The check reads the copy, not
/// the original, so what was checked is what is kept.
///
/// A copy is written under a hidden temporary name first; one left by a
/// crash or a force quit is removed by a later add (security review S2).
public final class AudioFileStore: Sendable {
    public static let folderName = "Audio"
    /// Larger files are refused: about an hour of 48 kHz 24-bit stereo WAV is
    /// 1 GB. Decimal, as Finder and the refusal's text count (design review F4).
    public static let standardMaximumBytes: Int64 = 2_000_000_000
    /// A temporary copy older than this was left by an add that never ended.
    static let staleIncomingAge: TimeInterval = 60 * 60
    static let incomingPrefix = ".incoming-"

    /// How the store's files are opened: precise timing, and no references
    /// to other files followed. macOS 27.2 still follows a local file's
    /// reference with these restrictions (observed), so `check` also refuses
    /// any file whose samples are kept elsewhere.
    public static let assetOptions: [String: any Sendable] = [
        AVURLAssetPreferPreciseDurationAndTimingKey: true,
        AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
    ]

    public let directory: URL
    /// Larger files are refused (`standardMaximumBytes`; tests use less).
    public let maximumBytes: Int64

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "video")

    public init(directory: URL, maximumBytes: Int64 = standardMaximumBytes) {
        self.directory = directory
        self.maximumBytes = maximumBytes
    }

    /// The store inside a library's catalog folder.
    public convenience init(locations: LibraryLocations) {
        self.init(directory: locations.catalogDirectory.appending(path: Self.folderName, directoryHint: .isDirectory))
    }

    /// Why a file can't be added (design §11: said with the file's name).
    public enum AddFailure: Error, Hashable, Sendable {
        /// Not a file: a folder, a package, or gone.
        case notAFile
        /// Larger than the store's `maximumBytes`.
        case tooLarge(limit: Int64)
        /// Not a file AVFoundation can read as sound.
        case unreadable
        /// The file could not be opened or read (no permission, its drive
        /// went away), with the system's reason (code review C2).
        case readFailed(String)
        /// Its sound is kept in other files: a reference movie (security review S1).
        case refersToOtherFiles
        /// A media file without an enabled audio track.
        case noSound
        /// Its sound stops decoding before its end, or fails to decode.
        case damaged
        /// The copy could not be written (the disk is full, say), with the reason.
        case copyFailed(String)
        /// The add was stopped.
        case cancelled
    }

    /// Copies `url` into the store, checks the copy and returns it as a
    /// video's added file at full level. The sound is decoded for
    /// `checkedSeconds` at most (the video's length: no more of the file is
    /// ever heard); nil decodes all of it. Nothing is kept when it fails.
    public func add(_ url: URL, checkedSeconds: Double? = nil) async throws(AddFailure) -> VideoAudio.AddedFile {
        let source = url.resolvingSymlinksInPath()
        let fileExtension = source.pathExtension.lowercased()
        guard Self.isValidExtension(fileExtension) else { throw .unreadable }
        let values = try? source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true else { throw .notAFile }
        if let size = values?.fileSize, Int64(size) > maximumBytes { throw .tooLarge(limit: maximumBytes) }

        let temporary = directory.appending(path: "\(Self.incomingPrefix)\(UUID().uuidString).\(fileExtension)",
                                            directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let directory = self.directory
        let limit = maximumBytes
        let hash: String
        do {
            hash = try await Self.offThePool { isCancelled in
                Self.removeStaleIncoming(in: directory)
                return try Self.copy(source, to: temporary, in: directory, limit: limit, isCancelled: isCancelled)
            }
        } catch let failure as AddFailure {
            throw failure
        } catch {
            throw .copyFailed(error.localizedDescription)
        }
        try await Self.check(temporary, checkedSeconds: checkedSeconds)
        let identifier = "\(hash).\(fileExtension)"
        let destination = fileURL(for: identifier)
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: destination.path) {
            do {
                try fileManager.moveItem(at: temporary, to: destination)
            } catch {
                // Another add of the same content got there first.
                guard fileManager.fileExists(atPath: destination.path) else {
                    throw .copyFailed(error.localizedDescription)
                }
            }
        }
        return VideoAudio.AddedFile(identifier: identifier, name: url.lastPathComponent)
    }

    /// The copy `identifier` names, or nil when it is not a store name or
    /// the copy is missing.
    public func url(for identifier: String) -> URL? {
        guard Self.isValid(identifier) else { return nil }
        let url = fileURL(for: identifier)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileURL(for identifier: String) -> URL {
        directory.appending(path: identifier, directoryHint: .notDirectory)
    }

    /// A store name: 64 lowercase hex digits, a dot and a short lowercase
    /// extension, which also keeps paths inside the store.
    static func isValid(_ identifier: String) -> Bool {
        let parts = identifier.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 64, PreviewCacheKey.isHex(String(parts[0])) else { return false }
        return isValidExtension(String(parts[1]))
    }

    static func isValidExtension(_ text: String) -> Bool {
        (1...10).contains(text.count) && text.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0)
        }
    }

    // MARK: Copying

    /// Removes temporary copies in `directory` last written more than
    /// `staleIncomingAge` before `now`: an add in progress writes its copy
    /// at least every few seconds, so only an abandoned one is that old.
    static func removeStaleIncoming(in directory: URL, now: Date = .now) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix(incomingPrefix) {
            let url = directory.appending(path: name, directoryHint: .notDirectory)
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true, let modified = values.contentModificationDate,
                  now.timeIntervalSince(modified) > staleIncomingAge else { continue }
            do {
                try fileManager.removeItem(at: url)
            } catch {
                log.error("A stale audio copy could not be removed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Copies `source` to `destination` in 1 MB pieces, never holding the
    /// whole file, and returns the SHA-256 of what was copied. A file that
    /// grows past `limit` bytes while it is read is refused.
    private static func copy(_ source: URL, to destination: URL, in directory: URL, limit: Int64,
                             isCancelled: () -> Bool) throws(AddFailure) -> String {
        let reading: FileHandle
        do {
            reading = try FileHandle(forReadingFrom: source)
        } catch {
            throw .readFailed(error.localizedDescription)
        }
        defer { try? reading.close() }
        let fileManager = FileManager.default
        let writing: FileHandle
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            guard fileManager.createFile(atPath: destination.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            writing = try FileHandle(forWritingTo: destination)
        } catch {
            throw .copyFailed(error.localizedDescription)
        }
        defer { try? writing.close() }
        var hasher = SHA256()
        var copied: Int64 = 0
        while true {
            if isCancelled() { throw .cancelled }
            let piece: Data
            do {
                guard let read = try reading.read(upToCount: 1 << 20), !read.isEmpty else { break }
                piece = read
            } catch {
                throw .readFailed(error.localizedDescription)
            }
            copied += Int64(piece.count)
            guard copied <= limit else { throw .tooLarge(limit: limit) }
            hasher.update(data: piece)
            do {
                try writing.write(contentsOf: piece)
            } catch {
                throw .copyFailed(error.localizedDescription)
            }
        }
        guard copied > 0 else { throw .unreadable }
        do {
            try writing.synchronize()
        } catch {
            throw .copyFailed(error.localizedDescription)
        }
        return hasher.finalize().hexString
    }

    /// Runs `work` (blocking file reads and writes) on a Dispatch thread,
    /// never a cooperative one; `work` polls whether the caller was cancelled.
    private static func offThePool<T: Sendable>(
        _ work: @escaping @Sendable (_ isCancelled: @Sendable () -> Bool) throws -> T) async throws -> T {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try work { cancelled.withLock { $0 } } })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    // MARK: Checking

    /// `url` opens as media with an enabled audio track whose samples are
    /// in `url` itself, and its sound decodes for its whole length, or
    /// `checkedSeconds` when shorter.
    static func check(_ url: URL, checkedSeconds: Double?) async throws(AddFailure) {
        let asset = AVURLAsset(url: url, options: assetOptions)
        let tracks: [AVAssetTrack]
        let duration: CMTime
        do {
            let (readable, length) = try await asset.load(.isReadable, .duration)
            guard readable else { throw AddFailure.unreadable }
            duration = length
            tracks = try await enabledAudioTracks(of: asset)
        } catch let failure as AddFailure {
            throw failure
        } catch {
            throw .unreadable
        }
        guard !tracks.isEmpty else { throw .noSound }
        guard duration.isNumeric, duration > .zero else { throw .damaged }
        let expected = min(duration.seconds, checkedSeconds ?? .infinity)
        do {
            guard try await keepsItsSamples(url, tracks: tracks) else { throw AddFailure.refersToOtherFiles }
        } catch let failure as AddFailure {
            throw failure
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .unreadable
        }
        let decoded: Double
        do {
            decoded = try await decodedSeconds(of: asset, tracks: tracks, upTo: expected)
        } catch is CancellationError {
            throw .cancelled
        } catch {
            log.error("An added audio file did not decode: \(error.localizedDescription, privacy: .public)")
            throw .damaged
        }
        // Codec priming and rounding cost a few milliseconds; a cut-off file far more.
        guard decoded >= expected - max(0.25, expected * 0.01) else {
            log.error("An added audio file decoded \(decoded) s of \(expected) s")
            throw .damaged
        }
    }

    /// The enabled audio tracks of `asset`: what of it is heard.
    static func enabledAudioTracks(of asset: AVAsset) async throws -> [AVAssetTrack] {
        var enabled: [AVAssetTrack] = []
        for track in try await asset.loadTracks(withMediaType: .audio) where try await track.load(.isEnabled) {
            enabled.append(track)
        }
        return enabled
    }

    /// Every chunk of samples in `tracks` is stored in `url` itself, as
    /// the sample cursors report it. Every chunk, not only those of the
    /// part that is heard: a track's edit list can play any of its media,
    /// so a walk bounded by time in decode order can miss what is played
    /// (code review C3). It is cheap: about 0.04 s for an hour of WAV, about
    /// 1 s for an hour of MP3 (one chunk per frame).
    ///
    /// A chunk that reports no storage after one that did refuses the file.
    /// A track whose first chunk reports none (an MP3 written by ffmpeg did,
    /// on macOS 27.2; most formats report their own file) passes only when
    /// the file is not a QuickTime or MPEG-4 movie, the formats that can
    /// point at other files (code review C4). Walked on a Dispatch thread.
    private static func keepsItsSamples(_ url: URL, tracks: [AVAssetTrack]) async throws -> Bool {
        let own = url.resolvingSymlinksInPath().standardizedFileURL.path
        var cursored: [AVAssetTrack] = []
        for track in tracks where try await track.load(.canProvideSampleCursors) {
            cursored.append(track)
        }
        let walk = ChunkWalk(tracks: cursored, own: own)
        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ChunkWalk.Result, any Error>) in
                DispatchQueue(label: "audio.check.chunks", qos: .userInitiated).async {
                    continuation.resume(with: Result { try walk.run() })
                }
            }
        } onCancel: {
            walk.cancel()
        }
        switch result {
        case .own: return true
        case .elsewhere: return false
        case .unreported: return try await !isMovie(url)
        }
    }

    /// `url` opens as a QuickTime or MPEG-4 movie with tracks.
    private static func isMovie(_ url: URL) async throws -> Bool {
        do {
            return try await !AVMovie(url: url, options: assetOptions).load(.tracks).isEmpty
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    /// Seconds of sound `tracks` decode to, reading at most `seconds`. The
    /// reading loop runs on a Dispatch thread, not the cooperative pool.
    private static func decodedSeconds(of asset: AVAsset, tracks: [AVAssetTrack], upTo seconds: Double) async throws -> Double {
        let rate = 48_000.0
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: seconds + 0.5, preferredTimescale: 48_000))
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AddFailure.unreadable }
        reader.add(output)
        let box = ReaderBox(reader: reader, output: output)
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double, any Error>) in
                    DispatchQueue(label: "audio.check", qos: .userInitiated).async {
                        continuation.resume(with: Result { try box.decode(rate: rate) })
                    }
                }
            } onCancel: {
                box.cancel()
            }
        } catch {
            await ReaderTeardown().run { [box.reader] }
            throw error
        }
    }
}

/// The tracks whose chunks `run` walks on one Dispatch queue; `cancel`
/// from any thread stops it. `@unchecked`: the tracks and cursors are used
/// only by `run`, and the flag is locked.
private final class ChunkWalk: @unchecked Sendable {
    enum Result: Sendable {
        /// Every chunk is in the file itself.
        case own
        /// A chunk is elsewhere, or stopped saying where it is.
        case elsewhere
        /// A track's first chunk says nothing about where it is.
        case unreported
    }

    let tracks: [AVAssetTrack]
    let own: String
    private let cancelled = OSAllocatedUnfairLock(initialState: false)

    init(tracks: [AVAssetTrack], own: String) {
        self.tracks = tracks
        self.own = own
    }

    func cancel() { cancelled.withLock { $0 = true } }

    func run() throws -> Result {
        var result = Result.own
        for track in tracks {
            guard let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { continue }
            var first = true
            while true {
                if cancelled.withLock({ $0 }) { throw CancellationError() }
                guard let storage = cursor.currentChunkStorageURL else {
                    if !first { return .elsewhere }
                    result = .unreported
                    break
                }
                first = false
                guard storage.resolvingSymlinksInPath().standardizedFileURL.path == own else { return .elsewhere }
                let step = max(1, cursor.currentChunkInfo.chunkSampleCount - cursor.currentSampleIndexInChunk)
                let before = cursor.copy() as! AVSampleCursor
                // The last chunk: fewer samples to step over than asked, or no move at all.
                guard cursor.stepInDecodeOrder(byCount: step) == step,
                      before.comparePositionInDecodeOrder(withPositionOf: cursor) == .orderedAscending else { break }
            }
        }
        return result
    }
}

/// A reader and its output, used on one Dispatch queue (`decode`), and after
/// that by `ReaderTeardown`. `cancel` only sets a locked flag, from any
/// thread: `decode` sees it before its next read and ends, and the reader is
/// cancelled once it has, since AVFoundation forbids `cancelReading` while
/// `copyNextSampleBuffer` runs on another thread (`AVAssetReader.h`; issue
/// #376).
private final class ReaderBox: @unchecked Sendable {
    let reader: AVAssetReader
    let output: AVAssetReaderOutput
    private let cancelled = OSAllocatedUnfairLock(initialState: false)

    init(reader: AVAssetReader, output: AVAssetReaderOutput) {
        self.reader = reader
        self.output = output
    }

    func cancel() {
        cancelled.withLock { $0 = true }
    }

    func decode(rate: Double) throws -> Double {
        let isCancelled = { self.cancelled.withLock { $0 } }
        if isCancelled() { throw CancellationError() }
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        var frames = 0
        while !isCancelled(), let buffer = output.copyNextSampleBuffer() {
            frames += CMSampleBufferGetNumSamples(buffer)
        }
        if isCancelled() { throw CancellationError() }
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        return Double(frames) / rate
    }
}
