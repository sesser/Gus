import Foundation

/// Whether a bundle declares a Help Book: the two `Info.plist` keys the system's Help item
/// reads (`CFBundleHelpBookFolder`, the book's folder in Resources, and `CFBundleHelpBookName`,
/// the book's identifier). `Scripts/build-app.sh` writes both next to the book (issue #107); a
/// `swift run` launch has neither, and the Help menu's item is dimmed.
public enum HelpBookDeclaration {
    public static let folderKey = "CFBundleHelpBookFolder"
    public static let nameKey = "CFBundleHelpBookName"

    /// The page of the library app's book with the steps for a damaged
    /// library: the guide's Data locations topic (`InAppHelpTests` checks it is there).
    public static let dataLocationsPage = "data-locations.html"

    /// The identifier of the bundle's book; nil when it declares none.
    public static func name(in bundle: Bundle = .main) -> String? {
        isDeclared(in: bundle) ? bundle.object(forInfoDictionaryKey: nameKey) as? String : nil
    }

    public static func isDeclared(in bundle: Bundle = .main) -> Bool {
        isDeclared(info: bundle.infoDictionary ?? [:])
    }

    public static func isDeclared(info: [String: Any]) -> Bool {
        [folderKey, nameKey].allSatisfy { key in
            !((info[key] as? String) ?? "").isEmpty
        }
    }
}
