import Foundation
import Testing
@testable import PhotoCore

/// Issue #326: when the end of a publish run opens the Publish Results sheet
/// by itself. The rules are `PublishResultsRequest`; `LibraryModel` (PhotoApp,
/// no test target) supplies the window and what is up on it, which
/// `LibraryModalTests` reads from the sources and the debug script runs.
@Suite("Publish results by themselves")
struct PublishResultsRequestTests {
    static let saved = ServerAddress(normalized: "https://photos.example.com")!
    static let key = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdEfGhIjKlMnOpQrStUvWxYz012"

    static func run(_ attempts: [ShareLinkOutcome] = [], option: Bool = true) -> PublishRun {
        var run = PublishRun(service: RemoteServiceRecord(name: "Home", address: "https://photos.example.com"),
                             choices: PublishChoices(settings: ExportSettings()), description: nil, items: [],
                             shareLink: option ? ShareLinkOptions() : nil)
        run.linkAttempts = attempts.map { ShareLinkAttempt(outcome: $0) }
        run.ending = .completed
        return run
    }

    static var made: ShareLinkOutcome {
        .made(ShareLinkAddress.make(key: key, externalDomain: nil, saved: saved)!)
    }

    // MARK: Which endings ask (design §2, AC1 to AC5)

    @Test("A run whose ending made a link asks for the sheet (AC1)")
    func linkMade() {
        let started = Self.run()
        let ended = Self.run([Self.made])
        #expect(PublishResultsRequest.endAddedLink(replacing: started, with: ended))
        // A run the model does not hold yet counts the same.
        #expect(PublishResultsRequest.endAddedLink(replacing: nil, with: ended))
    }

    @Test("An ending with no made link never asks: no option, stopped, nothing finished, not filed, failed, lost (AC2 to AC5)")
    func noLink() {
        let started = Self.run()
        let none = Self.run(option: false)
        #expect(!PublishResultsRequest.endAddedLink(replacing: none, with: none))
        let notMade = ShareLinkOutcome.notMade(.server(status: 403, message: nil), missingPermission: nil)
        for outcome in [ShareLinkOutcome.stopped, .nothingFinished, .nothingFiled, notMade, .mayExist] {
            let ended = Self.run([outcome])
            #expect(!PublishResultsRequest.endAddedLink(replacing: started, with: ended), "\(outcome)")
        }
        // No attempt at all: a fault ended the run before the link step.
        var fault = Self.run()
        fault.ending = .stopped(.stopped)
        #expect(!PublishResultsRequest.endAddedLink(replacing: started, with: fault))
    }

    @Test("A Retry Failed that ends does not ask, though its run already has a link (design §2)")
    func retryDoesNotAsk() {
        // The run as stored after it made its link, replaced by the retry's ending with the link attached.
        let stored = Self.run([Self.made])
        var retried = stored
        retried.hasBeenRetried = true
        #expect(!PublishResultsRequest.endAddedLink(replacing: stored, with: retried))
        // Without a link it never did.
        let plain = Self.run([.stopped])
        var retriedPlain = plain
        retriedPlain.hasBeenRetried = true
        #expect(!PublishResultsRequest.endAddedLink(replacing: plain, with: retriedPlain))
        // PRD assumption 3: an ending that does add a made link is a link-making run.
        var more = stored
        more.linkAttempts.append(ShareLinkAttempt(outcome: Self.made))
        #expect(PublishResultsRequest.endAddedLink(replacing: stored, with: more))
    }

    // MARK: The waiting request (design §3, §4)

    @Test("Free window: the run opens now and nothing is held (AC1)")
    func opensNow() {
        var request = PublishResultsRequest()
        let id = UUID()
        #expect(request.requested(for: id, windowIsOpen: true, resultsAreUp: false, mustWait: false) == id)
        #expect(request.waiting == nil)
    }

    @Test("Busy window: the run waits and opens when the last thing closes, once (AC6, AC7)")
    func waits() {
        var request = PublishResultsRequest()
        let id = UUID()
        #expect(request.requested(for: id, windowIsOpen: true, resultsAreUp: false, mustWait: true) == nil)
        #expect(request.waiting == id)
        // Something closed but another thing is still up: it keeps waiting.
        #expect(request.released(windowIsOpen: true, mustWait: true) == nil)
        #expect(request.waiting == id)
        #expect(request.released(windowIsOpen: true, mustWait: false) == id)
        #expect(request.waiting == nil)
        // Nothing opens twice.
        #expect(request.released(windowIsOpen: true, mustWait: false) == nil)
    }

    @Test("No library window: nothing opens and nothing is held (AC10)")
    func noWindow() {
        var request = PublishResultsRequest()
        #expect(request.requested(for: UUID(), windowIsOpen: false, resultsAreUp: false, mustWait: false) == nil)
        #expect(request.requested(for: UUID(), windowIsOpen: false, resultsAreUp: false, mustWait: true) == nil)
        #expect(request.waiting == nil)
        // A window that closed while a run waited: the request is dropped, never shown later.
        let id = UUID()
        _ = request.requested(for: id, windowIsOpen: true, resultsAreUp: false, mustWait: true)
        #expect(request.released(windowIsOpen: false, mustWait: false) == nil)
        #expect(request.waiting == nil)
        #expect(request.released(windowIsOpen: true, mustWait: false) == nil)
    }

    @Test("A newer run replaces the one waiting (assumption 1)")
    func replaced() {
        var request = PublishResultsRequest()
        let older = UUID(), newer = UUID()
        _ = request.requested(for: older, windowIsOpen: true, resultsAreUp: false, mustWait: true)
        _ = request.requested(for: newer, windowIsOpen: true, resultsAreUp: false, mustWait: true)
        #expect(request.waiting == newer)
        #expect(request.released(windowIsOpen: true, mustWait: false) == newer)
    }

    @Test("The sheet coming up by another route meets the request (design §3, AC13)")
    func openedAnotherWay() {
        var request = PublishResultsRequest()
        _ = request.requested(for: UUID(), windowIsOpen: true, resultsAreUp: false, mustWait: true)
        request.resultsOpened()
        #expect(request.waiting == nil)
        #expect(request.released(windowIsOpen: true, mustWait: false) == nil)
    }

    @Test("The sheet already up when a run ends: nothing changes and nothing waits (design §3)")
    func alreadyUp() {
        var request = PublishResultsRequest()
        #expect(request.requested(for: UUID(), windowIsOpen: true, resultsAreUp: true, mustWait: true) == nil)
        #expect(request.waiting == nil)
    }

    @Test("A second link-making run in a session opens again: nothing is remembered (AC14)")
    func everyRun() {
        var request = PublishResultsRequest()
        for _ in 0..<3 {
            let id = UUID()
            #expect(request.requested(for: id, windowIsOpen: true, resultsAreUp: false, mustWait: false) == id)
            request.resultsOpened()
        }
    }

    // MARK: What counts as a window and as busy (review C1, F1, F2)

    @Test("A hidden app (⌘H orders every window out) still has its window; a window ordered out with the app showing does not (C1)")
    func hiddenAppHasItsWindow() {
        func has(exists: Bool = true, visible: Bool = false, miniaturized: Bool = false, hidden: Bool = false) -> Bool {
            PublishResultsRequest.hasWindow(exists: exists, isVisible: visible, isMiniaturized: miniaturized, appIsHidden: hidden)
        }
        #expect(has(visible: true))
        #expect(has(miniaturized: true))
        #expect(has(hidden: true))
        #expect(!has())
        #expect(!has(exists: false, visible: true, miniaturized: true, hidden: true))

        // A run that ends while the app is hidden: the request is held, then opens, with nothing dropped.
        var request = PublishResultsRequest()
        let id = UUID()
        let window = has(hidden: true)
        #expect(request.requested(for: id, windowIsOpen: window, resultsAreUp: false, mustWait: false) == id)
        // And one waiting behind a sheet when the app is hidden is kept, not dropped.
        let waiting = UUID()
        _ = request.requested(for: waiting, windowIsOpen: window, resultsAreUp: false, mustWait: true)
        #expect(request.released(windowIsOpen: window, mustWait: true) == nil)
        #expect(request.released(windowIsOpen: window, mustWait: false) == waiting)
    }

    @Test("Each thing up on the window keeps the results waiting, the preset report waiting for a window included (F2)")
    func eachBlockerWaits() {
        func wait(modal: Bool = false, manager: Bool = false, report: Bool = false, keywords: Bool = false,
                  attached: Bool = false) -> Bool {
            PublishResultsRequest.mustWait(modalIsUp: modal, presetManagerIsUp: manager, presetReportWaits: report,
                                           keywordEntryIsUp: keywords, sheetIsAttached: attached)
        }
        #expect(!wait())
        #expect(wait(modal: true))
        #expect(wait(manager: true))
        #expect(wait(report: true))
        #expect(wait(keywords: true))
        #expect(wait(attached: true))
        #expect(wait(modal: true, manager: true, report: true, keywords: true, attached: true))
    }
}
