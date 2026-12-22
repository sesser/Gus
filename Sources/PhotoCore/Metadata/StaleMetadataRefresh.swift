import Darwin
import Foundation
import os

/// Reads metadata again for masters an older reader handled, a batch at a time.
///
/// A master stops being due only once its file was read, or is known to be
/// deleted. A file that is there but doesn't open (no permission, an I/O
/// error, a share that dropped), or that opens and holds nothing where the
/// catalog has values (a failed copy), stays due and keeps those values:
/// ExifTool answers for both with an entry holding only the name, which stored
/// would empty the location, the serial number and more.
///
/// A batch whose read fails (ExifTool died on one of its files) is read again
/// one file at a time, so only the files that fail on their own stay due. Those
/// wait for the next run: a run goes through the masters once, in id order, so a
/// file that always fails is tried twice per run and never keeps it going. A
/// reader that doesn't work at all ends the run, with everything left still due.
public struct StaleMetadataRefresh: Sendable {
    public struct Report: Equatable, Sendable {
        /// Masters whose file was read, or is deleted: no longer due.
        public var checked = 0
        /// Masters whose read failed, whose file doesn't open or holds nothing,
        /// or whose volume went away: still due.
        public var leftDue = 0
        /// The run ended early: the reader doesn't work, whatever the file.
        public var readerFailed = false

        public init(checked: Int = 0, leftDue: Int = 0, readerFailed: Bool = false) {
            self.checked = checked
            self.leftDue = leftDue
            self.readerFailed = readerFailed
        }
    }

    private let catalog: Catalog
    private let reader: any MetadataReader
    private let batchSize: Int
    /// Whether a volume is still mounted at this mount point (tests unplug it).
    private let isMounted: @Sendable (URL) -> Bool
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "metadata-refresh")

    public init(catalog: Catalog, reader: any MetadataReader, batchSize: Int = 64,
                isMounted: @escaping @Sendable (URL) -> Bool = {
                    (try? $0.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
                }) {
        self.catalog = catalog
        self.reader = reader
        self.batchSize = max(1, batchSize)
        self.isMounted = isMounted
    }

    /// Throws only when cancelled or when the catalog fails.
    public func run(onVolumes volumeIDs: Set<Int64>) async throws -> Report {
        var report = Report()
        var lastID: Int64 = 0
        while true {
            try Task.checkCancellation()
            let stale = try await catalog.staleMetadata(onVolumes: volumeIDs, after: lastID, limit: batchSize)
            guard let last = stale.last else { return report }
            lastID = last.imageID
            let readable = stale.filter { FileAccess(to: $0.url) == .opens }
            guard var batch = try await read(readable) else {
                Self.log.error("The metadata reader doesn't work; what is left waits for the next run")
                report.leftDue += stale.count
                report.readerFailed = true
                return report
            }
            let wasRead = Set(readable.map(\.imageID)).subtracting(batch.failed)
            // Asked again after the read: an answer counts only if the file
            // opened before and after it. A deleted file is done with, unless
            // its volume went away; the file is looked at first, so a disk
            // unplugged between the two questions leaves its masters due.
            let checked = stale.filter { master in
                switch FileAccess(to: master.url) {
                case .opens:
                    guard wasRead.contains(master.imageID) else { return false }
                    // ImageIO and AVFoundation don't answer where ExifTool
                    // gives an empty entry: the same to the catalog.
                    if batch.metadata[master.imageID] == nil { batch.metadata[master.imageID] = .empty }
                    return true
                case .isGone:
                    batch.metadata[master.imageID] = nil
                    return isMounted(master.volumeURL)
                case .isRefused:
                    return false
                }
            }
            let holdingNothing = try await catalog.refreshMetadata(batch.metadata, checked: checked.map(\.imageID))
            let done = checked.count - holdingNothing.count
            report.checked += done
            report.leftDue += stale.count - done
        }
    }

    private typealias Batch = (metadata: [Int64: ImageMetadata], failed: Set<Int64>)

    /// The metadata of `masters` by image, and the masters whose read failed;
    /// nil when the reader doesn't work at all.
    private func read(_ masters: [StaleMetadata]) async throws -> Batch? {
        guard !masters.isEmpty else { return ([:], []) }
        if let metadata = try await answers(for: masters) { return (metadata, []) }
        guard try await readerWorks() else { return nil }
        var batch: Batch = ([:], [])
        for master in masters {
            if let metadata = try await answers(for: [master]) {
                batch.metadata.merge(metadata) { first, _ in first }
            } else {
                batch.failed.insert(master.imageID)
            }
        }
        return batch
    }

    /// What the reader says about `masters`, or nil when it failed.
    private func answers(for masters: [StaleMetadata]) async throws -> [Int64: ImageMetadata]? {
        do {
            let read = try await reader.metadata(for: masters.map(\.url))
            var metadata: [Int64: ImageMetadata] = [:]
            for master in masters { metadata[master.imageID] = read[master.url] }
            return metadata
        } catch let error where !(error is CancellationError) {
            try Task.checkCancellation()
            Self.log.error("Reading \(masters.count) files from \(masters[0].url.path, privacy: .private) on failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Whether a failed batch is its files' fault. The reader is asked for a
    /// photo that doesn't exist: one that works has no answer, a broken one
    /// fails. Counting failures can't tell: a video in the batch, which ExifTool
    /// doesn't read, hides a broken one, and a batch of files that all kill it
    /// would keep the photos after them from ever being read.
    private func readerWorks() async throws -> Bool {
        do {
            _ = try await reader.metadata(for: [URL(fileURLWithPath: "/\(UUID().uuidString)/none.jpg")])
            return true
        } catch let error where !(error is CancellationError) {
            try Task.checkCancellation()
            return false
        }
    }
}

/// Whether a file can be read now, by reading its first byte.
private enum FileAccess {
    case opens
    /// There is no such file.
    case isGone
    /// Anything else: no permission, an I/O error, a share that dropped.
    case isRefused

    init(to url: URL) {
        let file = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 else {
            self = errno == ENOENT ? .isGone : .isRefused
            return
        }
        defer { close(file) }
        var byte: UInt8 = 0
        self = pread(file, &byte, 1, 0) >= 0 ? .opens : .isRefused
    }
}
