import Foundation

/// What a run reads from the catalog before its first photo, for either
/// destination (R2, R23). A failed read is kept, never taken for an empty
/// answer: a photo is reported as removed from the library only when the
/// catalog was read and doesn't have it (issue #400).
struct PublishCatalogReads: Sendable {
    /// The photos the run works on, in its order.
    var versionIDs: [Int64]
    /// Each photo as saved when the run starts.
    var exportItems: [Int64: ExportItem] = [:]
    /// Why the catalog couldn't be read, when it couldn't: no photo is
    /// uploaded then, since whether it still exists, or a later run already
    /// sent it, isn't known.
    var failure: String?

    init(run: PublishRun, retrying: Bool, exportJob: ExportJob) async {
        var later: Set<Int64> = []
        if retrying {
            // A photo not uploaded that a later run published is left out
            // (R23), by the rule Retry Failed's button follows (review D-12).
            do {
                later = try await exportJob.catalog.laterPublications(of: run)
            } catch {
                failure = error.localizedDescription
            }
        }
        versionIDs = retrying ? run.retryVersionIDs(laterPublished: later) : run.items.map(\.versionID)
        do {
            exportItems = Dictionary(try await exportJob.items(for: versionIDs).map { ($0.versionID, $0) },
                                     uniquingKeysWith: { first, _ in first })
        } catch {
            failure = error.localizedDescription
        }
    }

    /// One photo as its turn comes.
    enum Photo: Sendable {
        case ready(ExportItem)
        /// It can't be published: gone, offline, or the catalog can't say.
        case failed(PublishItemFailure)
        /// The run ended first. The catalog refuses a read from a cancelled
        /// task, so the photo is not reached, never "removed".
        case cancelled
    }

    static func photo(_ versionID: Int64, exportItem: ExportItem?, failure: String?, catalog: Catalog) async -> Photo {
        if Task.isCancelled { return .cancelled }
        if let failure { return .failed(.catalogUnreadable(failure)) }
        let isInLibrary: Bool
        do {
            isInLibrary = try await catalog.version(id: versionID) != nil
        } catch {
            return Task.isCancelled ? .cancelled : .failed(.catalogUnreadable(error.localizedDescription))
        }
        if Task.isCancelled { return .cancelled }
        guard let exportItem, isInLibrary else { return .failed(.removedFromLibrary) }
        guard exportItem.isOnline else { return .failed(.offline(volumeName: exportItem.details.volume.name)) }
        return .ready(exportItem)
    }
}
