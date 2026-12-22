import Darwin
import Foundation
import os

/// Reads metadata again for masters an older reader handled, a batch at a time.
///
/// A master stops being due only once its file was read, or is known to be
/// deleted. A file that is there but doesn't open (no permission, an I/O
/// error, a share that dropped) stays due and keeps its stored values: ExifTool
/// answers for one with an entry holding only its name, which stored would
/// empty the location, the serial number and more. A batch whose
/// read fails (ExifTool crashed on one of its files) is read again one file at
/// a time, so only the files that fail on their own stay due. Those wait for
/// the next run: a run goes through the masters once, in id order, so a file
/// that always fails is tried twice per run and never keeps it going. When
/// every file of a batch that opens fails, the reader itself isn't working and the run
/// ends, with everything left still due.
public struct StaleMetadataRefresh: Sendable {
    public struct Report: Equatable, Sendable {
        /// Masters whose file was read, or is deleted: no longer due.
        public var checked = 0
        /// Masters whose read failed, whose file doesn't open or whose volume
        /// went away: still due.
        public var leftDue = 0
        /// The run ended early: the reader failed on every file of a batch that
        /// opens (two at least).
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
            var batch = try await read(readable)
            let wasRead = Set(readable.map(\.imageID)).subtracting(batch.failed)
            // Asked again after the read: an answer counts only if the file
            // opened before and after it. A deleted file is done with, unless
            // its volume went away; the file is looked at first, so a disk
            // unplugged between the two questions leaves its masters due.
            let checked = stale.filter { master in
                switch FileAccess(to: master.url) {
                case .opens:
                    return wasRead.contains(master.imageID)
                case .isGone:
                    batch.metadata[master.imageID] = nil
                    return isMounted(master.volumeURL)
                case .isRefused:
                    return false
                }
            }
            try await catalog.refreshMetadata(batch.metadata, checked: checked.map(\.imageID))
            report.checked += checked.count
            report.leftDue += stale.count - checked.count
            // Files that don't open say nothing about the reader. Nor does one
            // failure alone: behind a locked folder it would end every run here.
            if batch.failed.count > 1, batch.failed.count == readable.count {
                Self.log.error("The reader failed on all \(readable.count) files of a batch; the rest waits for the next run")
                report.readerFailed = true
                return report
            }
        }
    }

    /// The metadata of `masters` by image, and the masters whose read failed.
    private func read(_ masters: [StaleMetadata]) async throws -> (metadata: [Int64: ImageMetadata], failed: Set<Int64>) {
        guard !masters.isEmpty else { return ([:], []) }
        do {
            let read = try await reader.metadata(for: masters.map(\.url))
            var metadata: [Int64: ImageMetadata] = [:]
            for master in masters { metadata[master.imageID] = read[master.url] }
            return (metadata, [])
        } catch let error where !(error is CancellationError) {
            try Task.checkCancellation()
            guard masters.count > 1 else {
                Self.log.error("Reading \(masters[0].url.path, privacy: .private) failed: \(String(describing: error), privacy: .public)")
                return ([:], Set(masters.map(\.imageID)))
            }
        }
        var metadata: [Int64: ImageMetadata] = [:]
        var failed: Set<Int64> = []
        for master in masters {
            let single = try await read([master])
            metadata.merge(single.metadata) { first, _ in first }
            failed.formUnion(single.failed)
        }
        return (metadata, failed)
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
