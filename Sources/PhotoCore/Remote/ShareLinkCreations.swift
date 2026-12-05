import Foundation

/// The results sheet's Create Share Link page and the creates it has sent
/// (issue #297, design §7, rulings R16-3 and R16-6). One value the publish
/// model holds, so the page's rules are tested without a view.
///
/// A create, once sent, cannot be called back. Closing the page (Close, Esc,
/// the sheet closing) therefore drops only the page: the run stays in
/// `making` until the create's task ends, and while it is there no second
/// create and no Retry Failed may start for it, since a retry's ending would
/// replace the run with a copy taken before the link landed (code review C2).
public struct ShareLinkCreations: Equatable, Sendable {
    /// The page for one run: its controls and where it is.
    public struct Page: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case editing
            /// The create (or the server check before it) is on its way.
            case making
            /// Nothing was made and the page stays, the password as typed (R16-3).
            case failed(Failure)
        }

        /// What the page says after a create that made nothing.
        public enum Failure: Equatable, Sendable {
            /// Nothing was sent: the server check failed, the key lacks the
            /// permission. The caller's words.
            case notSent(String)
            /// The create was answered, or refused before it was sent.
            case attempt(ShareLinkOutcome)
        }

        public let runID: UUID
        public var form: ShareLinkForm
        public var state = State.editing

        /// Close, not Cancel, while making: the dismissing button can't stop
        /// a request already sent (R16-6).
        public var dismissCloses: Bool { state == .making }
    }

    /// One Create Link press: the run, the choices and the password for the
    /// one request. Held only by the task that sends it (R18).
    public struct Ticket: Sendable {
        public let runID: UUID
        public let options: ShareLinkOptions
        /// Nil when none is typed.
        public let password: ShareLinkPassword?
    }

    /// How the press ended, as the task that sent it found.
    public enum Result: Sendable {
        /// Nothing was sent, in the caller's words.
        case notSent(String)
        /// The create's attempt, made or not.
        case attempt(ShareLinkAttempt)
    }

    /// The page shown; nil shows the results' main page.
    public private(set) var page: Page?
    /// The runs with a create on its way, whatever became of the page (R16-6).
    public private(set) var making: Set<UUID> = []

    public init() {}

    public func isMaking(_ runID: UUID) -> Bool { making.contains(runID) }

    /// Create Link… (R15, AC24): the run's choices, the expiry Never and no
    /// password. Refused for a run without the option, with nothing to offer,
    /// or with a create on its way.
    @discardableResult
    public mutating func open(for run: PublishRun) -> Bool {
        guard let options = run.shareLink, run.createLinkOffer != nil, !isMaking(run.id) else { return false }
        var form = ShareLinkForm()
        form.isOn = true
        form.showMetadata = options.showMetadata
        form.allowDownload = options.allowDownload
        page = Page(runID: run.id, form: form)
        return true
    }

    /// Cancel, Close, Esc or the sheet closing: the page and its password go;
    /// a create already sent goes on and lands in its run (R16-6).
    public mutating func close() {
        page = nil
    }

    /// Create Link pressed: the page shows Making and the run is marked;
    /// the password stays in the form until a link is made (R16-3). Nil
    /// while the page is making, the passwords don't match, or the run
    /// already has a create on its way.
    public mutating func begin() -> Ticket? {
        guard var page, page.state != .making, page.form.passwordIssue == nil, let options = page.form.options,
              !isMaking(page.runID) else { return nil }
        page.state = .making
        self.page = page
        making.insert(page.runID)
        return Ticket(runID: page.runID, options: options, password: page.form.password.isEmpty ? nil : page.form.password)
    }

    /// The press's task ended: the run is no longer making, an attempt is
    /// added to its run whether or not the page is still open (R16-6), and an
    /// open page for it closes on a made link or a lost answer and stays,
    /// with the password, on anything else (R16-3).
    public mutating func finish(_ ticket: Ticket, with result: Result, runs: inout [PublishRun]) {
        making.remove(ticket.runID)
        if case .attempt(let attempt) = result, let index = runs.firstIndex(where: { $0.id == ticket.runID }) {
            runs[index].linkAttempts.append(attempt)
        }
        guard var page, page.runID == ticket.runID, page.state == .making else { return }
        switch result {
        case .notSent(let words):
            page.state = .failed(.notSent(words))
        case .attempt(let attempt):
            switch attempt.outcome {
            case .made, .mayExist:
                // Made: the results show it. Lost: the results say a link may
                // exist and offer Create Another Link…, a fresh decision.
                return close()
            case .notMade, .stopped, .nothingFinished, .nothingFiled:
                page.state = .failed(.attempt(attempt.outcome))
            }
        }
        self.page = page
    }

    /// The page's controls, for the view's bindings: a page that has gone
    /// takes no edits.
    public var form: ShareLinkForm {
        get { page?.form ?? ShareLinkForm() }
        set { page?.form = newValue }
    }
}
