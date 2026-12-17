import Foundation
import Observation
import PhotoCore

/// Keyword suggestions for the library window (issue #404, L4): the
/// on-device analysis of photos, and accepting or dismissing what it
/// suggested, each as one undo step on the window's undo manager.
///
/// Writes go through the library's write chain (`persist`), so an undo runs
/// after the change it reverses. Undo steps are registered with this model as
/// their target; it lives as long as the library, which holds it. A RAW+JPEG
/// pair is analyzed once and shares what is accepted (`Catalog`'s
/// suggestion functions and `ImagePairing`).
@MainActor
@Observable
final class KeywordSuggestionModel {
    @ObservationIgnored weak var library: LibraryModel?

    /// What suggests keywords for an image. The app's is Vision's on-device
    /// classifier; a test may pass its own.
    @ObservationIgnored let suggester: any KeywordSuggester

    /// Bumped when new suggestions are stored or their state changes.
    var revision = 0
    /// Background analysis in progress.
    var progress: (done: Int, total: Int)? {
        didSet { if (oldValue == nil) != (progress == nil) { started = progress == nil ? nil : Date() } }
    }
    /// When the analysis started: the Activity item shows it only after
    /// `ActivityLog.backgroundDelay`.
    @ObservationIgnored private(set) var started: Date? {
        didSet { if started != nil { library?.scheduleActivityTick() } }
    }
    /// Versions asked for while an analysis runs; the running one takes them next.
    @ObservationIgnored private var pending: [Int64] = []
    @ObservationIgnored private(set) var analysisTask: Task<Void, Never>?

    init(suggester: any KeywordSuggester = VisionKeywordSuggester()) {
        self.suggester = suggester
    }

    // MARK: Analysis

    /// Queues the masters behind `versionIDs` for on-device analysis. Masters
    /// analyzed before are skipped; ones whose thumbnail cannot be produced
    /// (offline and never cached) stay queued for a later request.
    func suggest(for versionIDs: [Int64]) {
        guard !versionIDs.isEmpty else { return }
        pending += versionIDs
        startAnalysisIfNeeded()
    }

    private func startAnalysisIfNeeded() {
        guard analysisTask == nil, !pending.isEmpty, let library else { return }
        let catalog = library.catalog
        let previews = library.previews
        let suggester = self.suggester
        analysisTask = Task {
            var done = 0
            var total = 0
            while !pending.isEmpty, !Task.isCancelled {
                let batch = pending
                pending = []
                let targets = (try? await catalog.analysisTargets(forVersions: batch,
                                                                  analysisVersion: suggester.analysisVersion)) ?? []
                total += targets.count
                for item in targets {
                    guard !Task.isCancelled else { break }
                    if let request = library.previewRequest(for: item, tier: .thumbnail),
                       let image = try? await previews.image(for: request, maxPixelSize: 512, priority: .background),
                       let suggestions = try? await suggester.suggestions(for: image) {
                        try? await catalog.storeSuggestions(suggestions, forImage: item.imageID,
                                                            analysisVersion: suggester.analysisVersion)
                    }
                    done += 1
                    if done.isMultiple(of: 16) || done == total {
                        progress = (done, total)
                        revision += 1
                    }
                }
            }
            progress = nil
            revision += 1
            analysisTask = nil
            // Requests that arrived while the last batch finished.
            startAnalysisIfNeeded()
        }
    }

    // MARK: Accepting and dismissing

    /// Adds a suggested keyword to the selected photos it was suggested for.
    func accept(_ name: String) {
        guard let library else { return }
        let ids = library.actionTargetVersionIDs
        guard !ids.isEmpty else { return }
        let acceptance = Pending<SuggestionAcceptance>()
        let catalog = library.catalog
        library.persist { acceptance.value = try await catalog.acceptSuggestion(name, forVersions: ids) }
        library.afterPendingWrites { await $0.keywordSuggestions.changed() }
        registerAcceptanceUndo(acceptance, name: name, isUndo: true)
    }

    private func registerAcceptanceUndo(_ acceptance: Pending<SuggestionAcceptance>, name: String, isUndo: Bool) {
        guard let library else { return }
        library.undoManager.registerUndo(withTarget: self) { model in
            guard let library = model.library else { return }
            let catalog = library.catalog
            library.persist {
                guard let value = acceptance.value else { return }
                if isUndo {
                    try await catalog.undoSuggestionAcceptance(value, name: name)
                } else {
                    try await catalog.redoSuggestionAcceptance(value, name: name)
                }
            }
            library.afterPendingWrites { await $0.keywordSuggestions.changed() }
            model.registerAcceptanceUndo(acceptance, name: name, isUndo: !isUndo)
        }
        library.undoManager.setActionName(String(localized: "Add Suggested Keyword", comment: "Undo action name"))
    }

    /// Stops suggesting `name` for the selected photos.
    func dismiss(_ name: String) {
        guard let library else { return }
        let ids = library.actionTargetVersionIDs
        guard !ids.isEmpty else { return }
        let images = Pending<[Int64]>()
        let catalog = library.catalog
        library.persist { images.value = try await catalog.dismissSuggestion(name, forVersions: ids) }
        library.afterPendingWrites { await $0.keywordSuggestions.changed() }
        registerDismissalUndo(images, name: name, ids: ids)
    }

    private func registerDismissalUndo(_ images: Pending<[Int64]>, name: String, ids: [Int64]) {
        guard let library else { return }
        let actionName = String(localized: "Hide Suggestion", comment: "Undo action name")
        library.undoManager.registerUndo(withTarget: self) { model in
            guard let library = model.library else { return }
            let catalog = library.catalog
            library.persist { try await catalog.reopenSuggestion(name, images: images.value ?? []) }
            library.afterPendingWrites { await $0.keywordSuggestions.changed() }
            library.undoManager.registerUndo(withTarget: model) { model in
                guard let library = model.library else { return }
                library.persist { _ = try await catalog.dismissSuggestion(name, forVersions: ids) }
                library.afterPendingWrites { await $0.keywordSuggestions.changed() }
                model.registerDismissalUndo(images, name: name, ids: ids)
            }
            library.undoManager.setActionName(actionName)
        }
        library.undoManager.setActionName(actionName)
    }

    /// The suggestions changed in the catalog: the inspector reads them again,
    /// and the sidebar's keywords, which an accepted one adds to.
    private func changed() async {
        revision += 1
        await library?.refreshKeywords()
    }

    /// The window was put back to the catalog after a failed save: the
    /// inspector reads the suggestions again.
    func readAgain() {
        revision += 1
    }
}
