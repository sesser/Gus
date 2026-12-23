import Foundation

/// How the library app opens its library (issue #392): it takes the library
/// lock first and opens the catalog only while it holds it, so two processes
/// never write one library.
///
/// The launch is refused, and the app shows an alert and quits without
/// opening the catalog (owner's ruling, 2026-12-14; no read-only mode, no
/// Retry), when
/// - another process still holds the lock after `lockTimeout` (a second copy
///   of the app; a `photocli` write holds it for moments only),
/// - the lock file can't be opened or locked (a read-only library folder),
/// - the catalog was migrated by a newer build (`Catalog.IncompatibleSchema`),
/// - the catalog is damaged: SQLite can't read it, or it failed the check
///   before a migration (`DamagedCatalog`, issue #395), or
/// - the copy that has to be made before a migration couldn't be
///   (`CatalogBackupFailure`).
///
/// Other failures (a catalog that can't be opened, a migration that fails) are
/// thrown as before and shown in the library window. Scripted launches (`--debug-script`,
/// `--benchmark-scroll`) say why on standard error only, as `LibraryLaunchGuard`
/// does, since an alert would keep them from ending.
public enum LibraryOpening {
    public enum Refusal: Equatable, Sendable {
        /// Another process holds the library lock (its process id, when the
        /// lock file names one).
        case locked(processID: Int32?)
        /// The lock file could not be opened or locked (`errno`).
        case lockUnavailable(errno: Int32)
        /// The catalog's schema is newer than this build's.
        case incompatibleCatalog(Catalog.IncompatibleSchema)
        /// SQLite can't read the catalog, or finds it damaged.
        case damagedCatalog(DamagedCatalog)
        /// No copy could be made before updating the catalog.
        case backupFailed(CatalogBackupFailure)

        /// The process's exit status after the alert (`sysexits.h`).
        public var exitStatus: Int32 {
            switch self {
            case .locked: EX_TEMPFAIL
            case .lockUnavailable: EX_CANTCREAT
            case .incompatibleCatalog: EX_DATAERR
            case .damagedCatalog: EX_NOINPUT
            case .backupFailed: EX_IOERR
            }
        }

        /// A one-line explanation for standard error. Not localized: it is for
        /// whoever started the process from a shell or script.
        public func diagnostic(libraryPath: String) -> String {
            let cause = switch self {
            case .locked(let processID?):
                "it is open in another process (process \(processID))"
            case .locked(nil):
                "it is open in another process"
            case .lockUnavailable(let code):
                "its lock file could not be opened (\(String(cString: strerror(code))), errno \(code))"
            case .incompatibleCatalog(.newer(let unknown)):
                "a newer version of the app changed its catalog (migrations \(unknown.joined(separator: ", ")) "
                    + "are unknown to this one)"
            case .incompatibleCatalog(.older(let missing)):
                "its catalog is older than this version (migrations \(missing.joined(separator: ", ")) have not run)"
            case .damagedCatalog(let damage):
                "its catalog is damaged (\(damage.problem)); \(damage.copyCount) backup "
                    + "\(damage.copyCount == 1 ? "copy" : "copies") in \(damage.backupFolder.path)"
            case .backupFailed(let failure):
                "a backup copy could not be made before updating its catalog (\(failure.reasonText))"
            }
            // The last two are found by opening the catalog, for reading only.
            let ending = switch self {
            case .damagedCatalog, .backupFailed: "Nothing was changed"
            case .locked, .lockUnavailable, .incompatibleCatalog: "Nothing was opened"
            }
            return "Refusing to open the library at \(libraryPath): \(cause). \(ending); quitting."
        }
    }

    /// What `open` gives back: the lock (held until released or the process
    /// ends) and the catalog, migrated, or why the launch is refused.
    public enum Outcome: Sendable {
        case opened(lock: LibraryLock, catalog: Catalog)
        case refused(Refusal)
    }

    /// The app's wait for the lock: long enough for a `photocli` write to end.
    public static let lockTimeout: Duration = .seconds(2)

    /// Takes the lock for `locations`, then opens (creating or migrating) the
    /// catalog, which checks it and makes a copy before a migration
    /// (`Catalog.open`; `now` dates the copy). On a refusal nothing in the
    /// catalog was created or changed and the lock is not held. Throws only
    /// for failures that are not refusals (the catalog can't be opened or
    /// migrated).
    public static func open(_ locations: LibraryLocations, lockTimeout: Duration = lockTimeout,
                            now: Date = Date()) throws -> Outcome {
        let lock: LibraryLock
        do throws(LibraryLock.Failure) {
            lock = try LibraryLock.acquire(locations, timeout: lockTimeout)
        } catch .held(let processID) {
            return .refused(.locked(processID: processID))
        } catch .unavailable(let code) {
            return .refused(.lockUnavailable(errno: code))
        }
        do {
            return .opened(lock: lock, catalog: try Catalog.open(at: locations.catalogFileURL, now: now))
        } catch let mismatch as Catalog.IncompatibleSchema {
            lock.release()
            return .refused(.incompatibleCatalog(mismatch))
        } catch let damage as DamagedCatalog {
            lock.release()
            return .refused(.damagedCatalog(damage))
        } catch let failure as CatalogBackupFailure {
            lock.release()
            return .refused(.backupFailed(failure))
        } catch {
            lock.release()
            throw error
        }
    }
}
