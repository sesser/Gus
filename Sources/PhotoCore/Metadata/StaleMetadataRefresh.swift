import Foundation
import os

/// Reads metadata again for masters an older reader handled, a batch at a time.
///
/// A master stops being due only once a reader answered for it. A batch whose
/// read fails (ExifTool crashed on one of its files) is read again one file at
/// a time, so only the files that fail on their own stay due. Those wait for
/// the next run: a run goes through the masters once, in id order, so a file
/// that always fails is tried twice per run and never keeps it going. When
/// every file of a batch fails, the reader itself isn't working and the run
/// ends, with everything left still due.
public struct StaleMetadataRefresh: Sendable {
    public struct Report: Equatable, Sendable {
        /// Masters a reader answered for: no longer due.
        public var checked = 0
        /// Masters whose read failed, or whose volume went away: still due.
        public var leftDue = 0
        /// The run ended early because no file of a batch could be read.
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
            let batch = try await read(stale)
            // A master the reader had nothing for is done with, a file deleted
            // in the Finder too, unless its volume went away meanwhile. The
            // file is looked at first: a disk unplugged between the two
            // questions leaves its masters due.
            let checked = stale.filter { master in
                !batch.failed.contains(master.imageID)
                    && (batch.metadata[master.imageID] != nil || (try? master.url.checkResourceIsReachable()) == true
                        || isMounted(master.volumeURL))
            }
            try await catalog.refreshMetadata(batch.metadata, checked: checked.map(\.imageID))
            report.checked += checked.count
            report.leftDue += stale.count - checked.count
            if batch.failed.count == stale.count {
                Self.log.error("No file of a batch of \(stale.count) could be read; the rest waits for the next run")
                report.readerFailed = true
                return report
            }
        }
    }

    /// The metadata of `masters` by image, and the masters whose read failed.
    private func read(_ masters: [StaleMetadata]) async throws -> (metadata: [Int64: ImageMetadata], failed: Set<Int64>) {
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
