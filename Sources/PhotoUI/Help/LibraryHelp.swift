import AppKit
import Carbon.Help
import PhotoCore

/// Opens the app's help at a topic, for the alerts about a damaged library
/// (issue #395): one of them comes up before the app runs, out of reach of
/// its Help menu.
@MainActor
public enum LibraryHelp {
    /// Opens the Data locations topic, or the book's contents page when the
    /// request for the topic can't be sent. Help opens in a process of its
    /// own, so it stays when the app quits.
    ///
    /// By the page's file (`AHGotoPage`) rather than by an anchor
    /// (`NSHelpManager.openHelpAnchor`), which would need anchors in the pages
    /// and in the book's search index, and reports no failure.
    public static func showDataLocations() {
        if let book = HelpBookDeclaration.name(),
           AHGotoPage(book as CFString, HelpBookDeclaration.dataLocationsPage as CFString, nil) == noErr { return }
        NSApp.showHelp(nil)
    }
}
