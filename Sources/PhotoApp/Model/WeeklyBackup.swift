import Foundation
import PhotoCore

/// The weekly check and copy of the catalog (issue #395, R2, R10, R12), run
/// once per launch in the background after the library has loaded.
extension LibraryModel {
    /// Checks the catalog and copies it when the newest copy is more than a
    /// week old, off the main thread, and says what went wrong, if anything.
    /// A copy that is made says nothing: nobody asked for it.
    ///
    /// `showsAlert` is false for a scripted launch, whose only answer is
    /// Activity and standard error.
    func makeWeeklyBackup(now: Date = Date(), showsAlert: Bool) async {
        switch await Self.weeklyCopy(CatalogBackups(locations), now: now) {
        case .notDue, .made:
            break
        case .damaged(let damage):
            Self.writeError("Library check: the catalog at \(locations.catalogFileURL.path) is damaged (\(damage.problem)).")
            let text = CatalogBackupText.damagedActivity(damage)
            if showsAlert, hasLibraryWindow {
                // The alert is announced by itself.
                postActivity(text, action: ActivityTitle.libraryBackup, warning: true)
                openDamageAlertWhenFree(damage)
            } else {
                report(text, action: ActivityTitle.libraryBackup, warning: true)
            }
        case .failed(let failure):
            Self.writeError("Library backup: no copy could be made (\(failure.reasonText)).")
            let line = CatalogBackupText.noWeeklyCopy
            report("\(line)\n\(CatalogBackupText.noWeeklyCopyReason(failure))", action: ActivityTitle.libraryBackup,
                   warning: true, announcing: line)
        }
    }

    /// Off the main actor (nonisolated): it blocks a background thread while
    /// SQLite reads the whole catalog.
    private nonisolated static func weeklyCopy(_ backups: CatalogBackups, now: Date) async -> CatalogBackups.WeeklyOutcome {
        backups.makeWeeklyCopyIfDue(now: now)
    }

    private static func writeError(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    // MARK: The alert

    /// Shows the alert now, or once nothing else is up on the window, by the
    /// rule the publish results follow. Never activates the app or orders the
    /// window forward.
    func openDamageAlertWhenFree(_ damage: DamagedCatalog) {
        waitingDamage = damage
        openWaitingDamageAlert()
    }

    /// Something on the window has closed: the alert comes up if it waits.
    /// Returns whether it did, so that nothing else opens with it.
    @discardableResult
    func openWaitingDamageAlert() -> Bool {
        guard waitingDamage != nil else { return false }
        return releaseDamageAlert(windowIsOpen: hasLibraryWindow, mustWait: publishResultsMustWait)
    }

    /// The rule, without a window. A window that is gone drops the alert:
    /// Activity has said it.
    func releaseDamageAlert(windowIsOpen: Bool, mustWait: Bool) -> Bool {
        guard let damage = waitingDamage else { return false }
        guard windowIsOpen else {
            waitingDamage = nil
            return false
        }
        guard !mustWait else { return false }
        waitingDamage = nil
        catalogDamage = damage
        return true
    }
}
