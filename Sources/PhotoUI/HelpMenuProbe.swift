#if DEBUG_SCRIPT
import AppKit
import PhotoCore

/// Debug scripts' `helpmenu` (both apps): whether the menu bar has a Help
/// menu that AppKit treats as the help menu, which is where it puts the
/// search field that finds menu commands, the items in it (enabled, key,
/// action), and whether the bundle declares a Help Book and what it
/// declares is there (the folder, its identifier and its access page; this
/// does not open Help Viewer).
@MainActor
public enum HelpMenuProbe {
    public static func print() {
        let main = NSApp.mainMenu
        let help = NSApp.helpMenu
        let inMenuBar = main?.items.contains { $0.submenu != nil && $0.submenu === help } ?? false
        if let help {
            help.delegate?.menuNeedsUpdate?(help)
            help.update()
        }
        let items = help?.items.map { describe($0) } ?? []
        Swift.print("debug-script: help menu \(help.map { "'\($0.title)'" } ?? "nil") in menu bar \(inMenuBar)"
                    + " items [\(items.joined(separator: ", "))]"
                    + " | book \(bookState())"
                    + " | menu bar [\(main?.items.map(\.title).joined(separator: ", ") ?? "")]")
    }

    /// Whether the bundle declares a book, and whether what it declares is there: the folder
    /// in Resources, its own `Info.plist` naming the same identifier as `CFBundleHelpBookName`,
    /// and its access page in a localization. (`NSHelpManager.registerBooks(in:)` answers yes
    /// for a folder that is not there, so it says nothing; whether Help Viewer opens the book
    /// is for a person to see.)
    private static func bookState() -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        guard HelpBookDeclaration.isDeclared(),
              let folder = info[HelpBookDeclaration.folderKey] as? String,
              let name = info[HelpBookDeclaration.nameKey] as? String else { return "not declared" }
        let book = Bundle.main.resourceURL?.appending(path: folder, directoryHint: .isDirectory)
        let plist = book.flatMap { NSDictionary(contentsOf: $0.appending(path: "Contents/Info.plist")) as? [String: Any] }
        let access = plist?["HPDBookAccessPath"] as? String
        let page = book.flatMap { resources in
            ["en"].map { resources.appending(path: "Contents/Resources/\($0).lproj/\(access ?? "?")") }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        return "folder \(folder) name \(name) found \(plist != nil) "
            + "identifier matches \((plist?["CFBundleIdentifier"] as? String) == name) access page \(page != nil)"
    }

    /// One item as the script prints it: its title (a dash for a separator), then in braces
    /// what a keystroke-free check needs: whether it is enabled (after the menu's update), its
    /// key equivalent with modifiers, and its action.
    private static func describe(_ item: NSMenuItem) -> String {
        if item.isSeparatorItem { return "—" }
        var details = [item.isEnabled ? "enabled" : "disabled"]
        details.append(item.keyEquivalent.isEmpty ? "no key" : "key \(item.keyEquivalentModifierMask.rawValue):\(item.keyEquivalent)")
        if let action = item.action { details.append("action \(NSStringFromSelector(action))") }
        if item.isHidden { details.append("hidden") }
        return "\(item.title) {\(details.joined(separator: ", "))}"
    }
}
#endif
