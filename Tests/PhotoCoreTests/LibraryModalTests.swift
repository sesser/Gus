import Foundation
import Testing

/// The library window's sheets, dialogs and alerts are all listed in
/// `LibraryModal` (PhotoApp), which the preset pack import reads so its report
/// never opens over another (#203: F2, C7, C9). PhotoApp has no test target,
/// so this reads the sources: a presenter added to the window's views without
/// a case fails here.
@Suite("Library window modals")
struct LibraryModalTests {
    static let views = ["Sources/PhotoApp/Views/MainView.swift", "Sources/PhotoApp/Views/SidebarView.swift"]
    static let presenters = [".sheet(", ".confirmationDialog(", ".alert(", ".fullScreenCover("]

    static func cases() throws -> [String] {
        let source = try String(contentsOf: RepositoryFiles.url("Sources/PhotoApp/Model/LibraryModal.swift"), encoding: .utf8)
        let line = try #require(source.components(separatedBy: "\n").first {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") && $0.contains(",")
        })
        return line.trimmingCharacters(in: .whitespaces).dropFirst("case ".count)
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test func everyPresenterOfTheWindowIsListed() throws {
        var presenterLines: [String] = []
        for path in Self.views {
            let source = try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
            for line in source.components(separatedBy: "\n") where Self.presenters.contains(where: line.contains) {
                if !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { presenterLines.append(line) }
            }
        }
        let cases = try Self.cases()
        #expect(cases == ["export", "lookTables", "sidebarSheet", "sidebarDeletion", "removal", "importSummary", "merge",
                          "copyAdjustments", "publish", "publishServer", "publishResults", "catalogDamage"])
        // Every modal listed, plus the preset manager itself.
        #expect(presenterLines.count == cases.count + 1, """
            The library window presents \(presenterLines.count) sheets, dialogs and alerts but LibraryModal lists \
            \(cases.count) (plus the preset manager). Add the new one to LibraryModal and LibraryModel.isUp(_:).
            """)
        // Sheets other than the preset manager close through `modalDidClose()`.
        let sheets = presenterLines.filter { $0.contains(".sheet(") && !$0.contains("showsPresetSheet") }
        #expect(sheets.count == 8)
        #expect(sheets.allSatisfy { $0.contains("onDismiss: { model.modalDidClose() }") })
        let main = try String(contentsOf: RepositoryFiles.url(Self.views[0]), encoding: .utf8)
        #expect(main.contains(".onChange(of: model.dialogIsUp)"))
    }

    // MARK: The results of a share-link run wait for all of these (issue #326)

    static func source(_ path: String) throws -> String {
        try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
    }

    @Test("The preset manager counts as busy for the results and drains the wait when it closes (design §3 item 2)")
    func presetManagerDrainsTheQueue() throws {
        let main = try Self.source(Self.views[0])
        let line = try #require(main.components(separatedBy: "\n").first { $0.contains(".sheet(") && $0.contains("showsPresetSheet") })
        #expect(line.contains("onDismiss: { model.modalDidClose() }"))
        let modal = try Self.source("Sources/PhotoApp/Model/LibraryModal.swift")
        let busy = try #require(modal.components(separatedBy: "var publishResultsMustWait: Bool {").last?
            .components(separatedBy: "\n    }").first)
        // Every modal, the preset manager and its waiting report, the ⌘K popover and a sheet AppKit attached,
        // each handed to `PublishResultsRequest.mustWait` (whose answer `PublishResultsRequestTests` runs).
        for part in ["modalIsUp: otherModalIsUp", "presetManagerIsUp: showsPresetSheet", "presetReportWaits: presetSheetWaits",
                     "keywordEntryIsUp: keywordEntry != nil", "attachedSheet != nil"] {
            #expect(busy.contains(part), "\(part)")
        }
        // The window the sheet needs: a hidden app's counts (C1).
        let window = try #require(modal.components(separatedBy: "var hasLibraryWindow: Bool {").last?
            .components(separatedBy: "\n    }").first)
        #expect(window.contains("appIsHidden: NSApp.isHidden"))
        // The report opens before the results when both wait.
        let close = try #require(modal.components(separatedBy: "func modalDidClose() {").last?
            .components(separatedBy: "\n    }").first)
        let report = try #require(close.range(of: "showsPresetSheet = true"))
        let results = try #require(close.range(of: "openWaitingPublishResults()"))
        #expect(report.lowerBound < results.lowerBound)
    }

    @Test("Closing the ⌘K panel and a sheet ending on the window release a waiting results sheet (design §3 items 3 and 4)")
    func otherClosesReleaseTheQueue() throws {
        let keywords = try Self.source("Sources/PhotoApp/Model/KeywordActions.swift")
        let end = try #require(keywords.components(separatedBy: "func endKeywordEntry(adding names: [String]) {").last?
            .components(separatedBy: "\n    }").first)
        #expect(end.contains("openWaitingPublishResults()"))
        // Any sheet gone from the window (SwiftUI's, or a panel or alert `WindowModal` attached) releases the wait,
        // once the window's attachedSheet has cleared: the window's own notification, not an `onDismiss`.
        let observer = try Self.source("Sources/PhotoApp/Model/LibraryWindowObserver.swift")
        #expect(observer.contains("NSWindow.didEndSheetNotification"))
        #expect(try Self.source("Sources/PhotoApp/Model/LibraryModel.swift")
            .contains("observer.onDidEndSheet = { [weak self] in self?.openWaitingPublishResults() }"))
    }

    /// Every call that would bring the app, the window or the person's attention forward, or touch what the
    /// person copied: none may be on the way from a run's end to the sheet.
    static let forbidden = ["activate(", "makeKeyAndOrderFront", "orderFront", "deminiaturize", "makeKey",
                            "requestUserAttention", "UNUserNotification", "NSUserNotification", "NSPasteboard",
                            "unhide(", "orderBack", "orderWindow"]

    static func body(of signature: String, in source: String) throws -> String {
        try #require(source.components(separatedBy: signature).last?.components(separatedBy: "\n    }").first)
    }

    @Test("Opening the results never activates the app, orders the window, notifies or touches the pasteboard (R4, R7)")
    func openingTakesNothing() throws {
        let modal = try Self.source("Sources/PhotoApp/Model/LibraryModal.swift")
        let results = try #require(modal.components(separatedBy: "// MARK: Publish Results by itself").last)
        let publish = try Self.source("Sources/PhotoApp/Model/PublishModel.swift")
        let finish = try Self.body(of: "private func finish(_ run: PublishRun) {", in: publish)
        let showResults = try Self.body(of: "func showResults(_ id: UUID? = nil) {", in: publish)
        let keywords = try Self.source("Sources/PhotoApp/Model/KeywordActions.swift")
        let endEntry = try Self.body(of: "func endKeywordEntry(adding names: [String]) {", in: keywords)
        // The observer's file is read whole: it only observes the window.
        let observer = try Self.source("Sources/PhotoApp/Model/LibraryWindowObserver.swift")
        for (name, text) in ["LibraryModal's results section": results, "finish": finish, "showResults": showResults,
                             "endKeywordEntry": endEntry, "LibraryWindowObserver": observer] {
            for call in Self.forbidden {
                #expect(!text.contains(call), "\(call) in \(name)")
            }
        }
        #expect(finish.contains("PublishResultsRequest.endAddedLink(replacing: runs.first { $0.id == run.id }, with: run)"))
        #expect(finish.contains("if addedLink { library?.openPublishResultsWhenFree(run.id) }"))
    }
}
