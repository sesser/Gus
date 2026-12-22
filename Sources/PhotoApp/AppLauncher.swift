import AppKit
import PhotoCore
import PhotoUI

/// The library app's entry point. Checks `LibraryLaunchGuard`, then takes the
/// library lock and opens the catalog (`LibraryOpening`), before the SwiftUI
/// app exists: a refused launch must never reach `PhotoApplication.main()`,
/// whose `LibraryLoader` builds the library model as soon as SwiftUI builds it.
@main
enum AppLauncher {
    /// The library this launch opened, or why it couldn't, for
    /// `LibraryLoader` (`takePreparedLibrary`).
    @MainActor private static var preparedLibrary: Result<PreparedLibrary, any Error>?

    @MainActor static func main() {
        let options = LaunchOptions.current
        // Before anything else: nothing is opened or shown (issue #402).
        DebugScriptAvailability.refuseLaunchIfNeeded(options: options)
        if case .refused(let reason, let showsAlert) = LibraryLaunchGuard.current(options: options) {
            refuse(reason, showsAlert: showsAlert)
        }
        preparedLibrary = prepareLibrary(options: options)
        PhotoApplication.main()
    }

    /// The library `main` opened; nil once taken.
    @MainActor static func takePreparedLibrary() -> Result<PreparedLibrary, any Error>? {
        defer { preparedLibrary = nil }
        return preparedLibrary
    }

    /// Resolves the library's folders, takes its lock and opens its catalog.
    /// A refusal (`LibraryOpening.Refusal`) quits here; any other failure is
    /// returned, for the library window to show as before.
    @MainActor private static func prepareLibrary(options: LaunchOptions) -> Result<PreparedLibrary, any Error> {
        do {
            let locations = try LibraryModel.locations(options: options)
            switch try LibraryOpening.open(locations) {
            case .opened(let lock, let catalog):
                return .success(PreparedLibrary(locations: locations, lock: lock, catalog: catalog))
            case .refused(let refusal):
                refuse(refusal, locations: locations,
                       showsAlert: options.debugScript == nil && !options.benchmarkScroll)
            }
        } catch {
            return .failure(error)
        }
    }

    /// Says on standard error, and in an alert unless the launch is
    /// scripted, that `--library-root` is required, then quits. Nothing
    /// under the standard library has been touched at this point.
    @MainActor private static func refuse(_ reason: LibraryLaunchGuard.Reason, showsAlert: Bool) -> Never {
        FileHandle.standardError.write(Data((LibraryLaunchGuard.diagnostic(for: reason) + "\n").utf8))
        guard showsAlert else { exit(EX_USAGE) }
        showAlert(String(
            localized: "Test copies of \(AppBranding.displayName) must be started with --library-root <folder>. Your library wasn't opened.",
            comment: "Alert when a test copy is started without --library-root; the app quits after it. Keep --library-root <folder> as is: it is a command-line option."))
        exit(EX_USAGE)
    }

    /// Says on standard error, and in an alert unless the launch is
    /// scripted, why the library can't be opened, then quits. The catalog
    /// was not opened (or, for a newer or damaged one, not changed) and the
    /// lock is not held (issues #392, #395).
    @MainActor private static func refuse(_ refusal: LibraryOpening.Refusal, locations: LibraryLocations,
                                          showsAlert: Bool) -> Never {
        let line = refusal.diagnostic(libraryPath: locations.catalogDirectory.path)
        FileHandle.standardError.write(Data((line + "\n").utf8))
        guard showsAlert else { exit(refusal.exitStatus) }
        // The steps for a damaged catalog are in the app's help, whose menu is
        // out of reach: the app doesn't open.
        let showsHelp = if case .damagedCatalog = refusal { HelpBookDeclaration.isDeclared() } else { false }
        showAlert(message(for: refusal, locations: locations), showsHelp: showsHelp)
        exit(refusal.exitStatus)
    }

    /// The refusal alert's text (below its title, Can't Open the Library).
    static func message(for refusal: LibraryOpening.Refusal, locations: LibraryLocations) -> String {
        let name = AppBranding.displayName
        switch refusal {
        case .locked(let processID?):
            let processID = Int(processID)
            return String(
                localized: "Another copy of \(name) or a command-line tool is using this library (process ID \(processID)). Quit it or wait for it to finish, then open \(name) again.",
                comment: "Alert when another process holds the library's lock; the app quits after it. Arguments: the app's name, the other process's ID, the app's name.")
        case .locked(nil):
            return String(
                localized: "Another copy of \(name) or a command-line tool is using this library. Quit it or wait for it to finish, then open \(name) again.",
                comment: "Alert when another process holds the library's lock and its ID is unknown; the app quits after it. The names are the app's.")
        case .lockUnavailable(let code):
            let folder = (locations.catalogDirectory.path as NSString).abbreviatingWithTildeInPath
            let reason = NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedFailureReason
                ?? String(cString: strerror(code))
            return String(
                localized: "\(name) can't open the library in \(folder) because it can't mark the library as in use (\(reason)). Check that you can change files in that folder, then open \(name) again.",
                comment: "Alert when the library's lock file can't be opened, for example in a read-only folder; the app quits after it. Arguments: the app's name, the library's folder, the system's short reason (such as Permission denied), the app's name.")
        case .incompatibleCatalog(.newer):
            return String(
                localized: "This library was updated by a newer version of \(name), so this version can't open it. Update \(name), then open it again. Your library wasn't changed.",
                comment: "Alert when the library's catalog was updated by a newer version of the app; the app quits after it. The names are the app's.")
        case .incompatibleCatalog(let mismatch):
            // `.older` never reaches a launch: `Catalog.open` migrates an
            // older catalog, and only a read-only open refuses one.
            assertionFailure("Launch refused an older catalog: \(mismatch)")
            return mismatch.description
        case .damagedCatalog(let damage):
            return CatalogBackupText.damagedAtLaunch(damage, libraryFolder: locations.catalogDirectory)
        case .backupFailed(let failure):
            return CatalogBackupText.noCopyBeforeUpdate(failure)
        }
    }

    /// A modal alert titled Can't Open the Library with a Quit button, shown
    /// before the SwiftUI app exists. `showsHelp` adds the Help button, which
    /// opens the steps for a damaged library; the alert stays.
    @MainActor private static func showAlert(_ text: String, showsHelp: Bool = false) {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.activate()
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Can't Open the Library",
            comment: "Title when the library isn't opened: the catalog failure view, and the alerts when a test copy is started without --library-root or the library is in use, can't be locked, is newer, is damaged, or can't be backed up before an update")
        alert.informativeText = text
        alert.addButton(withTitle: String(localized: "Quit",
                                          comment: "Button of the alerts that quit at launch: a test launch without --library-root, a library in use, one that can't be locked, is newer, is damaged, or can't be backed up before an update"))
        let help = AlertHelp()
        alert.showsHelp = showsHelp
        alert.delegate = help
        withExtendedLifetime(help) { _ = alert.runModal() }
    }

    /// Answers the alert's Help button.
    @MainActor private final class AlertHelp: NSObject, NSAlertDelegate {
        func alertShowHelp(_ alert: NSAlert) -> Bool {
            LibraryHelp.showDataLocations()
            return true
        }
    }
}

/// A library whose lock is held and whose catalog is open and migrated,
/// made before the SwiftUI app exists (`AppLauncher`).
struct PreparedLibrary {
    var locations: LibraryLocations
    var lock: LibraryLock
    var catalog: Catalog
}
