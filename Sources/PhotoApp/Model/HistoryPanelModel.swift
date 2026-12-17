import AppKit
import Observation
import OSLog
import PhotoCore

/// The loupe's History panel (issue #404, L1): whether it is expanded, the
/// focused photo's entries as last read, and the keyboard hand-off of
/// View ▸ Show History. What it shows depends on the window (the focused
/// photo, the loupe, the editors), which it reads through `library`.
/// Reverting to an entry stays on `LibraryModel`: it is an edit, through
/// the editor or the video editor.
///
/// The model keeps the list current itself (`followTarget`), whether the
/// panel is on screen or not (issue #415): the panel's view used to, with
/// `.task(id:)`, and inside a hidden inspector SwiftUI dropped some of those
/// restarts, so edits made meanwhile never reached the list.
@MainActor
@Observable
final class HistoryPanelModel {
    @ObservationIgnored weak var library: LibraryModel? {
        didSet { followTarget() }
    }

    /// Expanded at the bottom of the inspector (collapsed by default,
    /// remembered; never part of the review layout).
    var isExpanded: Bool {
        didSet { UserDefaults.standard.set(isExpanded, forKey: Self.isExpandedKey) }
    }
    /// The open photo's history entries and the photo they belong to.
    var list = EditHistoryList()
    /// Bumped when a write recorded an entry, so the list reloads.
    var revision = 0
    /// View ▸ Show History asked for the keyboard; the list takes it once it
    /// is on screen and clears this.
    var wantsKeyboard = false

    /// What the list was last asked to hold, and the read under way for it.
    @ObservationIgnored private var requested: Target?
    @ObservationIgnored private(set) var reading: Task<Void, Never>?

    private static let isExpandedKey = "inspector.showsHistory"
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "history")

    init() {
        isExpanded = UserDefaults.standard.bool(forKey: Self.isExpandedKey)
    }

    /// What the panel shows for the focused photo (design §6).
    var state: EditHistoryPanelState {
        guard let library else { return .absent }
        let focusedItem = library.focusedItem
        let focus = focusedItem?.versionID
        let editor = library.editor
        let video = library.video
        // A video's state is the video editor's (issue #368): its trims have history too.
        let source: EditHistoryPanelState.Source = if let item = focusedItem, item.isVideo {
            if library.isOffline(item) {
                .offline
            } else if video.versionID == focus {
                switch video.state {
                case .ready: .ready
                case .offline: .offline
                case .unreadable: .unreadable
                case .idle, .loading: .notReady
                }
            } else {
                .notReady
            }
        } else if let focus, editor.item?.versionID == focus {
            switch editor.state {
            case .ready: .ready
            case .video: .notReady
            case .offline: .offline
            case .unreadable: .unreadable
            case .idle, .loading: .notReady
            }
        } else {
            .notReady
        }
        let loaded = focus != nil && list.versionID == focus ? list.entries.count : nil
        let failed = focus != nil && list.versionID == focus && list.failed
        // Hidden while comparing: it reverts edits, and comparison never edits.
        return .make(isLoupe: library.mode == .loupe && !library.isComparing, isReviewing: library.isReviewing,
                     source: source, entryCount: loaded, listFailed: failed)
    }

    /// View ▸ Show / Hide History applies: the loupe, not reviewing or comparing.
    var canShow: Bool {
        guard let library else { return false }
        return library.mode == .loupe && !library.isReviewing && !library.isComparing
    }

    /// The panel is shown and expanded (the menu item's title).
    var isOpen: Bool { isExpanded && library?.showsInspector == true }

    /// View ▸ Show / Hide History (⌥⌘3). Show brings the inspector back if it
    /// is hidden, expands the panel and hands it the keyboard; hide collapses
    /// it and gives the keyboard back to the loupe.
    func toggle() {
        guard canShow, let library else { return }
        if isOpen {
            isExpanded = false
            wantsKeyboard = false
            NotificationCenter.default.post(name: .browserShouldTakeFocus, object: library)
        } else {
            library.showsInspector = true
            isExpanded = true
            wantsKeyboard = state.canTakeKeyboard
        }
    }

    /// A write recorded (or may have recorded) entries: the list reloads.
    func changed() {
        revision += 1
    }

    /// The photo the list is for and the revision it is read at: a change of
    /// either reads it again.
    struct Target: Equatable {
        var version: Int64?
        var revision: Int
    }

    /// The photo whose entries the list should hold: the focused one in the
    /// loupe, outside review. Nil elsewhere, where the list is kept, not read.
    private var targetVersion: Int64? {
        guard let library, library.mode == .loupe, !library.isReviewing else { return nil }
        return library.focusedItem?.versionID
    }

    /// Reads the list again whenever its target changes (the focus, the
    /// loupe, review, a write's `revision`), and keeps watching.
    private func followTarget() {
        withObservationTracking {
            readIfTargetChanged()
        } onChange: { [weak self] in
            // Called as a value is about to change: look again once it has.
            Task { @MainActor in self?.followTarget() }
        }
    }

    /// Starts a read when the target differs from the last one asked for, and
    /// cancels the read for that one. A target with no photo reads nothing.
    private func readIfTargetChanged() {
        let target = Target(version: targetVersion, revision: revision)
        guard target != requested else { return }
        requested = target
        reading?.cancel()
        reading = target.version.map { version in
            Task { [weak self] in await self?.read(forVersion: version) }
        }
    }

    /// Reads `versionID`'s entries now, in place of a read the model started
    /// (the tests read a photo's list this way).
    func load(forVersion versionID: Int64) async {
        reading?.cancel()
        await read(forVersion: versionID)
    }

    /// Reads the focused photo's entries off the main thread and keeps them if
    /// the focus has not moved on. A failed read leaves the list not loaded.
    private func read(forVersion versionID: Int64) async {
        guard let catalog = library?.catalog else { return }
        let entries: [EditHistoryEntry]
        do {
            entries = try await catalog.editHistory(forVersion: versionID)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("Reading edit history failed: \(error.localizedDescription, privacy: .public)")
            list = EditHistoryList(versionID: versionID, entries: [], time: EditHistoryTime(), failed: true)
            return
        }
        guard !Task.isCancelled else { return }
        list = EditHistoryList(versionID: versionID, entries: entries, time: EditHistoryTime())
    }
}
