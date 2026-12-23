import Foundation
import Observation
import OSLog
import PhotoCore
import PhotoUI

/// What adding folders needs from the library window, and no more (issue
/// #404, L5), as `CardImportLibrary` is for the import window.
@MainActor
protocol FolderImportLibrary: AnyObject {
    var importer: Importer { get }
    var catalog: Catalog { get }
    var previews: PreviewService { get }
    /// The source the browser shows: a batch selects its first new project.
    var sidebarSelection: SidebarSelection { get set }
    func refreshVolumes() async
    func refreshProjects() async
    func refreshKeywords() async
    func reloadItems(keepFocus: Bool, focusVersionID: Int64?)
    func report(_ text: String, action: String, warning: Bool)
    func previewRequest(for item: CatalogItem, tier: PreviewTier) -> PreviewRequest?
    /// A background job started: Activity shows it once its delay has passed.
    func scheduleActivityTick()
    /// One folder's photos are in: their sidecars are written and their
    /// keywords suggested.
    func folderImported(insertedVersionIDs: [Int64])
}

/// File ▸ Add Folder Without Copying… and folders dropped from Finder (issue
/// #404, L5): each folder is imported in place as a project of its own, one
/// after another, with one Activity message for the batch; then the previews
/// of the new projects are rendered in the background. Masters are referenced
/// where they are: never moved, copied or changed (`Importer.importFolder`).
@MainActor
@Observable
final class FolderImportModel {
    @ObservationIgnored weak var library: (any FolderImportLibrary)?

    private(set) var progress: ImportProgress? {
        didSet { if (oldValue == nil) != (progress == nil) { started = progress == nil ? nil : Date() } }
    }
    /// When the running batch of folder adds started (File ▸ Stop).
    @ObservationIgnored private(set) var started: Date?
    /// The folder being imported, while a batch of several runs.
    private(set) var batch: ImportBatchPosition?
    /// Folders from Finder are being dragged over the browser.
    var isDropTargeted = false
    /// Rendering the previews of new projects in the background.
    private(set) var warming: (done: Int, total: Int)? {
        didSet { if (oldValue == nil) != (warming == nil) { warmingStarted = warming == nil ? nil : Date() } }
    }
    /// When rendering previews started: the Activity item shows it only
    /// after `ActivityLog.backgroundDelay`.
    @ObservationIgnored private(set) var warmingStarted: Date? {
        didSet { if warmingStarted != nil { library?.scheduleActivityTick() } }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var queue = FolderImportQueue()
    /// Items dropped during the current batch that were not folders.
    @ObservationIgnored private var ignoredDropCount = 0
    /// Counts folder imports, so late progress reports of an earlier one are dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var batchFolderName: String?
    @ObservationIgnored private var lastLiveRefresh = Date.distantPast
    @ObservationIgnored private var warmTask: Task<Void, Never>?

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "library")

    var isImporting: Bool { progress != nil }
    /// True until a batch of folder imports has finished, its status included.
    var isRunning: Bool { task != nil }

    /// Imports a folder in place as a new project named after it.
    func importFolder(_ folder: URL) {
        importFolders([folder])
    }

    /// Imports folders (chosen, dropped from Finder or scripted) one after
    /// another, each in place as its own project; see `DroppedFolders` for what
    /// counts. Folders added while a batch runs join it.
    func importFolders(_ urls: [URL]) {
        let dropped = DroppedFolders(urls)
        let added = queue.enqueue(dropped.folders)
        ignoredDropCount += dropped.ignored.count
        guard task == nil else {
            updateBatch()
            return
        }
        guard !added.isEmpty else {
            if !dropped.ignored.isEmpty {
                library?.report(String(localized: "Only folders can be imported. Drag in a folder of photos."),
                                action: ActivityTitle.addFolder(nil), warning: true)
            }
            ignoredDropCount = 0
            return
        }
        task = Task {
            // A drop that arrives while a finished batch reports starts another.
            repeat {
                await runBatch()
            } while queue.isRunning && !Task.isCancelled
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func runBatch() async {
        guard let library else { return }
        let importer = library.importer
        var folderErrors: [(name: String, error: any Error)] = []
        /// What each folder's scan couldn't read, in words.
        var unreadable: [String] = []
        while let folder = queue.next() {
            batchFolderName = Importer.defaultProjectName(for: folder)
            generation += 1
            let generation = generation
            progress = ImportProgress(phase: .scanning)
            updateBatch()
            do {
                try Task.checkCancellation()
                let summary = try await importer.importFolder(folder) { progress in
                    Task { @MainActor in self.didProgress(progress, generation: generation) }
                }
                queue.record(summary)
                if !summary.unreadable.isEmpty {
                    unreadable.append(UnreadableText.activity(summary.unreadable, of: Importer.defaultProjectName(for: folder),
                                                              root: folder))
                }
                await finishFolder(summary)
            } catch is CancellationError {
                progress = nil
                batch = nil
                let started = queue.started
                let totals = queue.finish()
                ignoredDropCount = 0
                library.report(String(localized: "Import cancelled."), action: ActivityTitle.addFolders(started, name: batchFolderName),
                               warning: false)
                await library.refreshProjects()
                warmPreviews(projectIDs: totals.projectIDs)
                library.reloadItems(keepFocus: true, focusVersionID: nil)
                return
            } catch {
                Self.log.error("Import of \(folder.path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                folderErrors.append((Importer.defaultProjectName(for: folder), error))
            }
        }
        progress = nil
        batch = nil
        let folderCount = queue.started
        let totals = queue.finish()
        let ignored = ignoredDropCount
        ignoredDropCount = 0
        await finishBatch(totals, folderCount: folderCount, ignored: ignored, folderErrors: folderErrors,
                          unreadable: unreadable)
    }

    private func updateBatch() {
        guard let folder = queue.current, queue.count > 1 else {
            batch = nil
            return
        }
        batch = ImportBatchPosition(name: Importer.defaultProjectName(for: folder),
                                    index: queue.started, count: queue.count)
    }

    private func didProgress(_ progress: ImportProgress, generation: Int) {
        // Late reports of the previous folder in a batch are dropped.
        guard task != nil, generation == self.generation,
              progress.filesProcessed >= (self.progress?.filesProcessed ?? 0) else { return }
        self.progress = progress
        // Let the library fill in while a long import runs.
        if Date().timeIntervalSince(lastLiveRefresh) > 1.5, progress.imported > 0, let library {
            lastLiveRefresh = Date()
            Task {
                await library.refreshProjects()
                if library.sidebarSelection == .allPhotos { library.reloadItems(keepFocus: true, focusVersionID: nil) }
            }
        }
    }

    /// One folder of a batch is in: its project shows in the sidebar.
    private func finishFolder(_ summary: ImportSummary) async {
        guard let library else { return }
        await library.refreshVolumes()
        await library.refreshProjects()
        library.folderImported(insertedVersionIDs: summary.insertedVersionIDs)
    }

    private func finishBatch(_ totals: FolderImportQueue.Totals, folderCount: Int, ignored: Int,
                             folderErrors: [(name: String, error: any Error)], unreadable: [String]) async {
        guard let library else { return }
        await library.refreshKeywords()
        var message: String
        if let failure = folderErrors.first, folderCount == 1 {
            message = String(localized: "Import failed: \(failure.error.localizedDescription)")
        } else if folderCount > 1 {
            message = totals.failed > 0
                ? String(localized: "\(folderCount) folders. Imported: \(totals.imported). Already in the library: \(totals.alreadyInLibrary). Could not import: \(totals.failed).")
                : String(localized: "\(folderCount) folders. Imported: \(totals.imported). Already in the library: \(totals.alreadyInLibrary).")
            if let failure = folderErrors.first {
                message += " " + String(localized: "Could not import “\(failure.name)”: \(failure.error.localizedDescription)")
            }
        } else {
            message = totals.failed > 0
                ? String(localized: "Imported: \(totals.imported). Already in the library: \(totals.alreadyInLibrary). Could not import: \(totals.failed).")
                : String(localized: "Imported: \(totals.imported). Already in the library: \(totals.alreadyInLibrary).")
        }
        if ignored > 0 {
            message += " " + String(localized: "Ignored \(ignored) items that are not folders.")
        }
        // "Could not import: 1" may be a folder of many photos: it is named.
        message = ([message] + unreadable).joined(separator: "\n")
        library.report(message, action: ActivityTitle.addFolders(folderCount, name: batchFolderName),
                       warning: totals.failed > 0 || !folderErrors.isEmpty)
        // The first new project opens; the rest are listed in the sidebar.
        if let projectID = totals.projectIDs.first {
            if library.sidebarSelection == .project(projectID) {
                library.reloadItems(keepFocus: true, focusVersionID: nil)
            } else {
                library.sidebarSelection = .project(projectID)
            }
            warmPreviews(projectIDs: totals.projectIDs)
        } else {
            library.reloadItems(keepFocus: true, focusVersionID: nil)
        }
    }

    /// Renders previews for freshly imported projects in the background
    /// (copying imports' too). Visible thumbnails still jump the queue.
    func warmPreviews(projectIDs: [Int64]) {
        guard !projectIDs.isEmpty, let library else { return }
        warmTask?.cancel()
        let catalog = library.catalog
        let previews = library.previews
        warmTask = Task {
            var items: [CatalogItem] = []
            for projectID in projectIDs {
                items += (try? await catalog.libraryItems(matching: LibraryFilter(scope: .project(projectID)))) ?? []
            }
            let requests = items.compactMap { library.previewRequest(for: $0, tier: .preview) }.filter { $0.sourceURL != nil }
            warming = (0, requests.count)
            var done = 0
            await withTaskGroup(of: Void.self) { group in
                var pending = requests.makeIterator()
                for _ in 0..<PreviewService.defaultGenerateConcurrency {
                    guard let request = pending.next() else { break }
                    group.addTask { try? await previews.prepare(request, priority: .background) }
                }
                for await _ in group {
                    done += 1
                    if done.isMultiple(of: 8) || done == requests.count { warming = (done, requests.count) }
                    if Task.isCancelled { group.cancelAll(); break }
                    if let request = pending.next() {
                        group.addTask { try? await previews.prepare(request, priority: .background) }
                    }
                }
            }
            warming = nil
        }
    }
}

/// Where a batch of folder imports stands, for the Activity item.
struct ImportBatchPosition: Equatable {
    /// The folder being imported, as its project will be named.
    var name: String
    /// 1-based.
    var index: Int
    var count: Int
}
