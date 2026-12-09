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
}
