import AppKit
import Foundation
import PhotoCore

/// Every sheet, confirmation dialog and alert that SwiftUI presents on the
/// library window, other than the preset manager: the one list the window's
/// "one sheet at a time" rule (UI_REDESIGN §8) reads when a preset pack
/// import ends and wants to open the manager on its report (#203: F2, C7, C9).
///
/// **A new sheet, dialog or alert on the library window goes here**, with its
/// flag in `LibraryModel.isUp(_:)`, and calls `modalDidClose()` when it has
/// closed: a sheet from its `onDismiss`, a dialog or alert by being of kind
/// `.dialog` (`MainView` watches `dialogIsUp`). Otherwise a report can open
/// over it. `LibraryModalTests` fails when `MainView` and `SidebarView`
/// present more than this lists. Panels and alerts run through `WindowModal`
/// (AppKit) are not in the list; the results sheet a share link brings up
/// (issue #326) also waits for them, by reading the window's attached sheet
/// (`publishResultsMustWait`).
enum LibraryModal: CaseIterable {
    case export, lookTables, sidebarSheet, sidebarDeletion, removal, importSummary, merge, copyAdjustments, publish, publishServer, publishResults, catalogDamage

    enum Kind {
        /// Calls `modalDidClose()` from its `onDismiss`, once it has gone.
        case sheet
        /// A confirmation dialog or an alert: no `onDismiss`, so `MainView` sees it close.
        case dialog
    }

    var kind: Kind {
        switch self {
        case .export, .lookTables, .sidebarSheet, .merge, .copyAdjustments, .publish, .publishServer, .publishResults: .sheet
        case .sidebarDeletion, .removal, .importSummary, .catalogDamage: .dialog
        }
    }
}

extension LibraryModel {
    func isUp(_ modal: LibraryModal) -> Bool {
        switch modal {
        case .export: showsExportSheet
        case .lookTables: showsLookTableSheet
        case .sidebarSheet: sidebarSheet != nil
        case .sidebarDeletion: sidebarDeletion != nil
        case .removal: pendingRemoval != nil
        case .importSummary: presetImportSummary != nil
        case .merge: showsMergeSheet
        case .copyAdjustments: showsCopySheet
        case .publish: showsPublishSheet
        case .publishServer: publish.serverSheet != nil
        case .publishResults: showsPublishResults
        case .catalogDamage: catalogDamage != nil
        }
    }

    /// A sheet, dialog or alert other than the preset manager is up on the window.
    var otherModalIsUp: Bool { LibraryModal.allCases.contains(where: isUp) }

    /// A dialog or alert is up (they close without `onDismiss`).
    var dialogIsUp: Bool { LibraryModal.allCases.contains { $0.kind == .dialog && isUp($0) } }

    /// One sheet at a time: the preset manager opens now, or, when another
    /// sheet, dialog or alert is up, once the last of them has closed.
    func openPresetSheetWhenFree() {
        if otherModalIsUp {
            presetSheetWaits = true
        } else {
            showsPresetSheet = true
        }
    }

    /// A sheet, dialog or alert of the window has closed: a waiting report opens, unless one is still up.
    /// Then the results of a run that made a share link, if they wait.
    func modalDidClose() {
        // Publish's Server sheet comes up in its place first (publishing design §4).
        if publish.sheetDidClose() { return }
        if presetSheetWaits, !otherModalIsUp {
            presetSheetWaits = false
            presetLibrary.managerPage = .report
            showsPresetSheet = true
        }
        // After the report, when both wait: it is up now, so the others wait for its close.
        openWaitingPublishResults()
    }

    // MARK: Publish Results by itself (issue #326)

    /// Anything is up on the library window that the results sheet must not
    /// come up over (`PublishResultsRequest.mustWait`): a `LibraryModal`, the
    /// preset manager (which `otherModalIsUp` leaves out) or its waiting
    /// report, the ⌘K keywords popover (a sheet would close it with the words
    /// typed in it), or a sheet AppKit attached (`WindowModal`'s panels and
    /// alerts: the window's `didEndSheet` releases the wait).
    var publishResultsMustWait: Bool {
        PublishResultsRequest.mustWait(
            modalIsUp: otherModalIsUp, presetManagerIsUp: showsPresetSheet, presetReportWaits: presetSheetWaits,
            keywordEntryIsUp: keywordEntry != nil, sheetIsAttached: windowObserver.window?.attachedSheet != nil)
    }

    /// A library window is open to hold the sheet (`PublishResultsRequest.hasWindow`):
    /// a minimized window or a hidden app's counts, a closed one does not.
    var hasLibraryWindow: Bool {
        let window = windowObserver.window
        return PublishResultsRequest.hasWindow(
            exists: window != nil, isVisible: window?.isVisible ?? false,
            isMiniaturized: window?.isMiniaturized ?? false, appIsHidden: NSApp.isHidden)
    }

    /// A run that made a share link has ended: its results open now, or wait
    /// until nothing is up. No call that activates the app, orders the window
    /// forward or restores it: the sheet is a state change on the window's
    /// own binding, so it is on the window when the person comes back (R4).
    func openPublishResultsWhenFree(_ runID: UUID) {
        if let id = publishResultsRequest.requested(for: runID, windowIsOpen: hasLibraryWindow,
                                                    resultsAreUp: showsPublishResults, mustWait: publishResultsMustWait) {
            publish.showResults(id)
        }
    }

    /// A sheet, popover or panel that blocked the results has closed. The alert
    /// about a damaged catalog waits for the same things and goes first (issue #395).
    func openWaitingPublishResults() {
        if openWaitingDamageAlert() { return }
        if let id = publishResultsRequest.released(windowIsOpen: hasLibraryWindow, mustWait: publishResultsMustWait) {
            publish.showResults(id)
        }
    }
}
