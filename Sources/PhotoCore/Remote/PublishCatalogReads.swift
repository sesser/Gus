import Foundation
import GRDB
import os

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
                failure = CatalogReason.text(error)
            }
        }
        versionIDs = retrying ? run.retryVersionIDs(laterPublished: later) : run.items.map(\.versionID)
        do {
            exportItems = Dictionary(try await exportJob.items(for: versionIDs).map { ($0.versionID, $0) },
                                     uniquingKeysWith: { first, _ in first })
        } catch {
            failure = CatalogReason.text(error)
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
            return Task.isCancelled ? .cancelled : .failed(.catalogUnreadable(CatalogReason.text(error)))
        }
        if Task.isCancelled { return .cancelled }
        guard let exportItem, isInLibrary else { return .failed(.removedFromLibrary) }
        guard exportItem.isOnline else { return .failed(.offline(volumeName: exportItem.details.volume.name)) }
        return .ready(exportItem)
    }
}

/// Why the catalog failed, as Publish Results shows it (issue #400, review
/// D1): SQLite's own words as a sentence. GRDB's description also has the
/// statement and its tables, which go to the log.
enum CatalogReason {
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "publish")

    static func text(_ error: any Error) -> String {
        let hidden = error is DatabaseError ? "" : String(describing: error)
        log.error("The catalog failed while publishing: \(openText(error), privacy: .public) \(hidden, privacy: .private)")
        var text = (error as? DatabaseError).map { $0.message ?? "SQLite error \($0.resultCode.rawValue)" }
            ?? error.localizedDescription
        if let first = text.first { text = first.uppercased() + text.dropFirst() }
        if let last = text.last, !".!?".contains(last) { text += "." }
        return text
    }

    /// What anyone may read in the log: a database error's description, which
    /// has the statement but none of its values, and only the type of any
    /// other. A row that can't be decoded describes itself with every column:
    /// the photo's path, caption and location (review C9).
    static func openText(_ error: any Error) -> String {
        (error as? DatabaseError)?.description ?? String(reflecting: type(of: error))
    }
}
