import Foundation

/// The toolbar's Activity item: jobs while they run, and the recent messages
/// that used to go to the status bar (section 1 of docs/UI_REDESIGN.md). The
/// item is always in the toolbar and the messages stay until they are cleared,
/// aged out by `limit`, or the app quits (issue #327): memory only, never
/// written anywhere.
public struct ActivityLog: Hashable, Sendable {
    public struct Message: Hashable, Sendable, Identifiable {
        public var id: Int
        /// The undo name of the action that posted it, when there is one.
        public var title: String?
        public var text: String
        /// Something failed, as opposed to information.
        public var isWarning: Bool
        public var date: Date
        /// What the row's button opens (a publish run's results, issue #28
        /// design §10.1); nil for none.
        public var actionID: String?
    }

    /// What the item's badge shows (design §3 of docs/features/activity-item-persistent).
    public enum Badge: Hashable, Sendable {
        case none
        /// Unread messages, none of them a warning: their count.
        case count(Int)
        /// At least one unread message is a warning: a triangle, no count on
        /// the badge (the tooltip and the accessibility value give it).
        case warning(unread: Int)
    }

    /// What the open popover is anchored to (design §8): the toolbar item, or
    /// a fixed spot at the top of the content when the item is not on screen.
    public enum Anchor: Hashable, Sendable {
        case item
        case window
    }

    /// Newest last, at most `limit`.
    public private(set) var messages: [Message] = []
    /// Messages posted since the popover was last opened. Always 0 while it
    /// is open: the list is in front of the person.
    public private(set) var unseenCount = 0
    /// One of the unseen messages is a warning.
    public private(set) var unseenHasWarning = false
    /// The popover is open, on `anchor`.
    public private(set) var isPopoverShown = false
    public private(set) var anchor = Anchor.item
    public let limit: Int
    private var nextID = 0

    public init(limit: Int = 20) {
        self.limit = limit
    }

    public mutating func post(_ text: String, title: String? = nil, isWarning: Bool = false, at date: Date = Date(),
                              actionID: String? = nil) {
        // The same message again (a repeated error) moves to the end. The unread
        // messages are always the last `unseenCount`; if the copy being removed was
        // one of them, the new one replaces it in the count instead of adding to it.
        if let old = messages.firstIndex(where: { $0.text == text && $0.title == title && $0.actionID == actionID }) {
            if old >= messages.count - unseenCount { unseenCount -= 1 }
            messages.remove(at: old)
        }
        messages.append(Message(id: nextID, title: title, text: text, isWarning: isWarning, date: date, actionID: actionID))
        nextID += 1
        if messages.count > limit { messages.removeFirst(messages.count - limit) }
        // Posted under an open popover, it is read as it arrives (nothing is unread then).
        guard !isPopoverShown else { return }
        unseenCount = min(unseenCount + 1, messages.count)
        // The warning flag follows the messages still unread, not every one ever posted.
        unseenHasWarning = messages.suffix(unseenCount).contains { $0.isWarning }
    }

    /// The popover opened (on `anchor`) or closed. Opening it marks every
    /// message read; so does anything posted while it is open (design §5).
    /// This is the one place messages are read. Opening one that is open on
    /// another anchor, or closing one that is closed, changes nothing.
    public mutating func setPopoverShown(_ shown: Bool, anchor: Anchor = .item) {
        guard shown != isPopoverShown else { return }
        isPopoverShown = shown
        if shown {
            self.anchor = anchor
            markRead()
        }
    }

    /// Window ▸ Activity and ⌘0: closes an open popover, opens a closed one.
    public mutating func togglePopover(opening anchor: Anchor) {
        setPopoverShown(!isPopoverShown, anchor: anchor)
    }

    /// Removes every message and the unread state. Jobs are not in the log,
    /// and `nextID` goes on, so a row's identity is never reused.
    public mutating func clear() {
        messages.removeAll()
        markRead()
    }

    private mutating func markRead() {
        unseenCount = 0
        unseenHasWarning = false
    }

    /// The item's badge. A running job shows in its place (design §2: no room
    /// for both), so none then.
    public func badge(jobsRunning: Bool) -> Badge {
        guard !jobsRunning, unseenCount > 0 else { return .none }
        return unseenHasWarning ? .warning(unread: unseenCount) : .count(unseenCount)
    }

    /// Rendering previews and suggesting keywords run in the background
    /// after imports; they show only once they have run this long.
    public static let backgroundDelay: TimeInterval = 5

    /// Whether a job started at `start` shows at `now`.
    public static func shows(background: Bool, startedAt start: Date, now: Date) -> Bool {
        !background || now.timeIntervalSince(start) >= backgroundDelay
    }
}
