import Foundation
import PhotoCore

/// What an import says about folders and files it couldn't read (issue #401):
/// the import window's alert, and the Activity rows of both kinds of import.
public enum UnreadableText {
    /// Paths named; the rest are counted.
    static let pathLimit = ExportActivityReport.failureListLimit

    /// Before a copying import: a short title, the paths in the message.
    static func alert(_ unreadable: [ImportFailure], of name: String, root: URL) -> ServerAlert {
        ServerAlert(title: String(localized: "Some of “\(name)” can't be read",
                                  comment: "Import window alert title: folders or files of the card or folder can't be read"),
                    message: String(localized: "Anything listed below is left out of the import. Don't erase the originals until you have checked it.",
                                    comment: "Import window alert message: an empty line and the paths of what can't be read follow")
                        + "\n\n" + paths(unreadable, in: root))
    }

    /// The Activity row's text.
    public static func activity(_ unreadable: [ImportFailure], of name: String, root: URL) -> String {
        String(localized: "Some of “\(name)” can't be read. Left out of the import:",
               comment: "Activity, an import: the paths of the folders or files that can't be read follow, one per line")
            + "\n" + paths(unreadable, in: root)
    }

    /// One path per line, as seen from `root`.
    private static func paths(_ unreadable: [ImportFailure], in root: URL) -> String {
        let prefix = root.resolvingSymlinksInPath().path + "/"
        var lines = unreadable.prefix(pathLimit).map {
            $0.path.hasPrefix(prefix) ? String($0.path.dropFirst(prefix.count)) : $0.path
        }
        if unreadable.count > pathLimit { lines.append(String(localized: "And \(unreadable.count - pathLimit) more.")) }
        return lines.joined(separator: "\n")
    }
}
