/// The table the look-up table browser has chosen, and what its Apply
/// button applies: always the last one chosen, by a click or a
/// double-click. A double-click chooses the table as well as applying it,
/// so Apply (or Return) afterwards applies the same table, never one
/// highlighted before (issue #369: the owner double-clicked a table, then
/// Apply applied the table single-clicked earlier).
public struct LookTableBrowserChoice: Hashable, Sendable {
    /// The highlighted table, waiting for Apply.
    public private(set) var selection: LookTableEntry?

    public init(selection: LookTableEntry? = nil) {
        self.selection = selection
    }

    /// A click on a table: it is chosen, nothing is applied yet.
    public mutating func click(_ entry: LookTableEntry) {
        selection = entry
    }

    /// A double-click on a table: it is chosen and is the table to apply now.
    public mutating func doubleClick(_ entry: LookTableEntry) -> LookTableEntry {
        selection = entry
        return entry
    }

    /// What Apply applies; nil (Apply dimmed) before any choice.
    public var applying: LookTableEntry? { selection }

    /// A table removed from the library is no longer chosen.
    public mutating func removed(rowID: Int64) {
        if selection?.rowID == rowID { selection = nil }
    }

    /// The sheet closed, by any route (video-editing-export design §17.13):
    /// the next opening starts with nothing chosen, so Apply (the default
    /// button) never applies a table chosen for another item.
    public mutating func reset() {
        selection = nil
    }

    /// The library was read again (a rename, a color space changed in
    /// Manage, a collection deleted): the chosen table as it is listed now,
    /// found by its row (a built-in one by its identifier), or nothing when
    /// it is no longer listed (code review C5). Apply then never works from
    /// a copy older than what the browser shows.
    public mutating func refresh(from listed: some Sequence<LookTableEntry>) {
        guard let chosen = selection else { return }
        selection = listed.first { entry in
            if let row = chosen.rowID { return entry.rowID == row }
            return entry.rowID == nil && entry.identifier == chosen.identifier
        }
    }
}
