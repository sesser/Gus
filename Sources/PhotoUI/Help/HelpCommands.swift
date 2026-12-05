import AppKit
import PhotoCore
import SwiftUI

/// The Help menu's items (issue #107; its design.md, §2): **‹name› Help**, which opens the
/// app's Help Book in Help Viewer, a separator, and **About ‹name›**. The search field above
/// them is the system's: macOS adds it to the menu AppKit treats as the help menu.
///
/// This is the one place that owns the Help group, shared by the library app and the
/// standalone importer. SwiftUI's own "Help" item is replaced rather than used: it has ⌘? on
/// it (the design gives neither item a key, ⌘? stays the system's), and it stays enabled in a
/// bundle with no book, where the design dims it.
///
/// It reads no focused value: like About it must work with no key window, with a sheet up,
/// and in the importer, which has no library.
public struct HelpCommands: Commands {
    private let appName: String
    @Environment(\.openWindow) private var openWindow

    /// - Parameter appName: The running app's own name, as in its app menu.
    public init(appName: String) {
        self.appName = appName
    }

    public var body: some Commands {
        CommandGroup(replacing: .help) {
            // `showHelp(_:)` opens the book `Info.plist` names (`CFBundleHelpBookName`).
            Button(HelpText.helpTitle(appName)) { NSApp.showHelp(nil) }
                .disabled(!HelpBookDeclaration.isDeclared())
            Divider()
            Button(AboutText.aboutTitle(appName)) { openWindow(id: AboutWindowID.about) }
        }
    }
}

enum HelpText {
    /// Help menu: the item that opens the app's help.
    static func helpTitle(_ appName: String) -> String {
        String(localized: "\(appName) Help", comment: "Help menu: opens the app's help in Help Viewer; the argument is the app's name")
    }
}
