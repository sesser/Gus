import Foundation

/// Whether a bundle declares a Help Book: the two `Info.plist` keys the system's Help item
/// reads (`CFBundleHelpBookFolder`, the book's folder in Resources, and `CFBundleHelpBookName`,
/// the book's identifier). `Scripts/build-app.sh` writes both next to the book (issue #107); a
/// `swift run` launch has neither, and the Help menu's item is dimmed.
public enum HelpBookDeclaration {
    public static let folderKey = "CFBundleHelpBookFolder"
    public static let nameKey = "CFBundleHelpBookName"

    public static func isDeclared(in bundle: Bundle = .main) -> Bool {
        isDeclared(info: bundle.infoDictionary ?? [:])
    }

    public static func isDeclared(info: [String: Any]) -> Bool {
        [folderKey, nameKey].allSatisfy { key in
            !((info[key] as? String) ?? "").isEmpty
        }
    }
}
