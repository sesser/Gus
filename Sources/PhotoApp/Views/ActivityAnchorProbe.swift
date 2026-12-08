import AppKit

/// Whether the Activity item can be pointed at (design §8). A narrow window moves
/// it into the toolbar's overflow menu and View ▸ Hide Toolbar takes the toolbar
/// away; a popover cannot be presented from a view that is not on screen.
@MainActor
enum ActivityAnchorProbe {
    static func itemIsOnScreen(in window: NSWindow?) -> Bool {
        guard let toolbar = window?.toolbar, toolbar.isVisible else { return false }
        // `visibleItems` leaves out what the overflow menu holds. SwiftUI hands the
        // `ToolbarItem(id:)` over as its bare id (`toolbar` in the debug script lists
        // `activity` beside `import`, `export`, ...), so an exact match is right.
        return toolbar.visibleItems?.contains {
            $0.itemIdentifier.rawValue == ActivityToolbarItem.toolbarIdentifier
                && $0.view?.window != nil && $0.view?.isHiddenOrHasHiddenAncestor == false
        } ?? false
    }
}
