import Foundation
import PhotoCore

/// What the app says about a damaged catalog and a copy that couldn't be made
/// (issue #395, design §2 to §4): the launch alerts, the library window's
/// alert and Activity's warnings.
enum CatalogBackupText {
    // MARK: Launch alerts (A, B, C)

    static func damagedAtLaunch(_ damage: DamagedCatalog, libraryFolder: URL) -> String {
        let name = AppBranding.displayName
        guard let newest = damage.newestCopy else {
            let folder = abbreviated(libraryFolder)
            return String(
                localized: "The library's catalog is damaged, and there is no backup copy of it. It is the file that holds your edits, ratings and albums; your photo files aren't in it. Nothing was changed. If you have a Time Machine or other backup of this Mac, restore the folder \(folder) from it, then open \(name) again.",
                comment: "Alert when the library's catalog is damaged and there is no backup copy; the app quits after it. Arguments: the library's folder, the app's name.")
        }
        let date = text(for: newest)
        return String(
            localized: "The library's catalog is damaged. It is the file that holds your edits, ratings and albums; your photo files aren't in it. Nothing was changed. The newest backup copy is from \(date). The steps for restoring it are in \(name) Help, under Data locations.",
            comment: "Alert when the library's catalog is damaged; the app quits after it. Arguments: the newest backup copy's date and time, the app's name. Data locations is a topic's title in the app's help.")
    }

    static func noCopyBeforeUpdate(_ failure: CatalogBackupFailure) -> String {
        let name = AppBranding.displayName
        let reason = reason(failure.reason)
        let folder = abbreviated(failure.folder)
        return String(
            localized: "This version of \(name) needs to update the library, but it couldn't make a backup copy first (\(reason)). The library wasn't changed. Check that the disk has free space and that you can change files in \(folder), then open \(name) again.",
            comment: "Alert when the copy made before updating the library failed; the app quits after it. Arguments: the app's name, the system's short reason (such as No space left on device), the folder, the app's name.")
    }

    // MARK: The library window's alert (D)

    static var damagedTitle: String {
        String(localized: "The library's catalog is damaged.", comment: "Title of the library window's alert when the weekly check finds the catalog damaged")
    }

    static func damagedWhileOpen(_ damage: DamagedCatalog, libraryFolder: URL) -> String {
        let name = AppBranding.displayName
        guard let newest = damage.newestCopy else {
            let folder = abbreviated(libraryFolder)
            return String(
                localized: "It is the file that holds your edits, ratings and albums; your photo files aren't in it. You can keep working, but what you do now may be lost. There is no backup copy to restore. If you have a Time Machine or other backup of this Mac, quit \(name) and restore the folder \(folder) from it.",
                comment: "Alert under The library's catalog is damaged, with no backup copy; the library stays open. Arguments: the app's name, the library's folder.")
        }
        let date = text(for: newest)
        return String(
            localized: "It is the file that holds your edits, ratings and albums; your photo files aren't in it. You can keep working, but what you do now may be lost. The newest backup copy is from \(date); restoring it loses changes made since. The steps are in \(name) Help, under Data locations.",
            comment: "Alert under The library's catalog is damaged; the library stays open. Arguments: the newest backup copy's date and time, the app's name. Data locations is a topic's title in the app's help.")
    }

    // MARK: Activity (D, E)

    static func damagedActivity(_ damage: DamagedCatalog) -> String {
        let name = AppBranding.displayName
        return damage.newestCopy == nil
            ? String(localized: "The library's catalog is damaged, so no backup copy was made. There is no earlier one to restore.",
                     comment: "Activity warning: the weekly check found the catalog damaged, and there is no backup copy")
            : String(localized: "The library's catalog is damaged, so no backup copy was made. To restore an earlier one, see \(name) Help, under Data locations.",
                     comment: "Activity warning: the weekly check found the catalog damaged. The argument is the app's name; Data locations is a topic's title in the app's help.")
    }

    /// The warning's first line, which VoiceOver hears; `noWeeklyCopyReason` is the second.
    static var noWeeklyCopy: String {
        String(localized: "The weekly backup copy of the library couldn't be made. It will be tried again the next time you open \(AppBranding.displayName).",
               comment: "Activity warning; the reason follows on the next line. The argument is the app's name.")
    }

    static func noWeeklyCopyReason(_ failure: CatalogBackupFailure) -> String {
        let reason = reason(failure.reason)
        return reason.prefix(1).localizedUppercase + reason.dropFirst()
    }

    // MARK: Parts

    /// The system's short reason, as the can't-lock alert gives it.
    static func reason(_ reason: CatalogBackupFailure.Reason) -> String {
        switch reason {
        case .system(let code):
            NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedFailureReason ?? String(cString: strerror(code))
        case .failedCheck:
            String(localized: "the copy didn't pass its check",
                   comment: "Why a backup copy of the library couldn't be made, in parentheses within a sentence or alone as a line")
        case .other(let text):
            text
        }
    }

    private static func text(for date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private static func abbreviated(_ folder: URL) -> String {
        (folder.path as NSString).abbreviatingWithTildeInPath
    }
}
