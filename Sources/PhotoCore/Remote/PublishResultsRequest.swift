import Foundation

/// When the end of a publish run opens the Publish Results sheet by itself
/// (issue #326, `docs/features/publish-results-on-link/design.md`).
///
/// A run that made a share link brings the results up so Copy Link is in
/// front of the person. This holds the rules without a window: which endings
/// ask for the sheet, and the one request that waits while something else is
/// up on the library window. `LibraryModel` supplies what it sees (a window,
/// a sheet up, a text entry in progress) and opens the sheet the answer names.
///
/// Holds a run's ID and nothing of the link: the address stays in the run,
/// in memory (issue #297's rules).
public struct PublishResultsRequest: Sendable, Equatable {
    /// The run whose results wait for the window to be free; at most one
    /// (PRD assumption 1: a newer run replaces it).
    public private(set) var waiting: UUID?

    public init() {}

    /// This ending added a made link the run did not have before.
    ///
    /// Not "the run has a link": a Retry Failed ends through the same path
    /// and replaces the run with its earlier link still attached, so it must
    /// not ask for the sheet again (design §2). `previous` is the run as it
    /// was stored before this ending replaces it; nil for a run not stored.
    public static func endAddedLink(replacing previous: PublishRun?, with ended: PublishRun) -> Bool {
        func made(_ run: PublishRun?) -> Int { run?.linkAttempts.filter(\.outcome.isMade).count ?? 0 }
        return made(ended) > made(previous)
    }

    /// Something is up on the library window that the results sheet must not
    /// come up over (design §3): any sheet, dialog or alert, the preset
    /// manager, its report waiting for a free window (so the report opens
    /// first and the results after its close, whatever order the window's
    /// events arrive in), the ⌘K keywords popover, or a sheet AppKit attached.
    public static func mustWait(modalIsUp: Bool, presetManagerIsUp: Bool, presetReportWaits: Bool,
                                keywordEntryIsUp: Bool, sheetIsAttached: Bool) -> Bool {
        modalIsUp || presetManagerIsUp || presetReportWaits || keywordEntryIsUp || sheetIsAttached
    }

    /// A library window is there to hold the sheet. A minimized window counts
    /// (not visible, keeps its sheet) and so does one of a hidden app (⌘H
    /// orders every window out, so `isVisible` is false, but the person has
    /// not closed anything and gets the window back on unhide). Only a window
    /// that is gone, or ordered out while the app is not hidden, does not.
    public static func hasWindow(exists: Bool, isVisible: Bool, isMiniaturized: Bool, appIsHidden: Bool) -> Bool {
        exists && (isVisible || isMiniaturized || appIsHidden)
    }

    /// A run that made a link has ended. Returns the run to open now, or nil
    /// when nothing opens now: no library window (nothing is held, design §4),
    /// the results already up (the person's choice of run stands, design §3),
    /// or the window busy, in which case the request waits.
    public mutating func requested(for run: UUID, windowIsOpen: Bool, resultsAreUp: Bool, mustWait: Bool) -> UUID? {
        guard windowIsOpen, !resultsAreUp else { return nil }
        guard !mustWait else {
            waiting = run
            return nil
        }
        waiting = nil
        return run
    }

    /// Something on the window closed. Returns the waiting run to open, or nil
    /// when none waits or the window is still busy.
    public mutating func released(windowIsOpen: Bool, mustWait: Bool) -> UUID? {
        guard let run = waiting else { return nil }
        guard windowIsOpen else {
            waiting = nil
            return nil
        }
        guard !mustWait else { return nil }
        waiting = nil
        return run
    }

    /// The results sheet came up by any route: the request is met, and the
    /// sheet never reopens after the person has seen it and pressed Done.
    public mutating func resultsOpened() {
        waiting = nil
    }
}
