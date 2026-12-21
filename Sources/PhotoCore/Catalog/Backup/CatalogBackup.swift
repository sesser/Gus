import Foundation
import GRDB

/// A copy of the catalog in the library's `Backups` folder (issue #395), told
/// apart from anything else there by its name alone:
///
///     catalog-2026-12-21-143005-weekly.sqlite
///     catalog-2026-12-21-143005-before-update.sqlite
///     catalog-2026-12-21-143005-replaced/          (catalog.sqlite, and its -wal if it had one)
///
/// The time is local, for whoever looks in the Finder; a second one of the
/// same second gets `-2` after it. Names never hold the product's name.
public struct CatalogBackup: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        /// Made at launch when the newest copy was more than a week old.
        case weekly
        /// Made before a migration changed the catalog.
        case beforeUpdate = "before-update"
        /// The catalog a restore replaced: kept apart, never deleted by the app.
        case replaced
    }

    public var name: String
    public var url: URL
    public var kind: Kind
    /// When it was made.
    public var date: Date
    /// Its size on disk; a replaced catalog's files together.
    public var size: Int64

    /// The catalog's file: the copy itself, or the one in a replaced catalog's folder.
    var catalogFileURL: URL {
        kind == .replaced
            ? url.appending(path: LibraryLocations.catalogFileName, directoryHint: .notDirectory)
            : url
    }

    // MARK: Names

    static let partialSuffix = ".partial"

    static func name(_ kind: Kind, date: Date, number: Int = 1) -> String {
        let stem = "catalog-" + formatter.string(from: date) + (number > 1 ? "-\(number)" : "")
        return "\(stem)-\(kind.rawValue)" + (kind == .replaced ? "" : ".sqlite")
    }

    /// What the name says, if it is one of ours.
    static func parse(_ name: String) -> (kind: Kind, date: Date, number: Int)? {
        guard let match = name.wholeMatch(of: /catalog-(\d{4}-\d{2}-\d{2}-\d{6})(?:-(\d+))?-(weekly|before-update|replaced)(\.sqlite)?/),
              let kind = Kind(rawValue: String(match.3)), (match.4 == nil) == (kind == .replaced),
              let date = formatter.date(from: String(match.1)) else { return nil }
        return (kind, date, match.2.flatMap { Int($0) } ?? 1)
    }

    /// Whether `name` is an unfinished copy of ours, or a file SQLite made
    /// beside one: hidden, and never listed.
    static func isPartial(_ name: String) -> Bool {
        guard let match = name.wholeMatch(of: /\.(catalog-.+)\.partial(?:-wal|-shm|-journal)?/) else { return false }
        return parse(String(match.1)) != nil
    }

    static func partialName(_ name: String) -> String { ".\(name)\(partialSuffix)" }

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }

    /// When a copy was made. The file's modification date is set to it and is
    /// exact; the name's is local time, so it is an hour or more off after a
    /// change of time zone or clocks. The file's date is believed while it is
    /// within a day and a bit of the name's (any two time zones are), and the
    /// name's otherwise (the file was copied or touched by something else).
    static func date(named: Date, modified: Date?) -> Date {
        guard let modified, abs(modified.timeIntervalSince(named)) <= 27 * 3600 else { return named }
        return modified
    }
}

/// The catalog failed SQLite's integrity check, or SQLite can't read it
/// (issue #395, R7, R8). Nothing was changed.
public struct DamagedCatalog: Error, Equatable, Sendable, CustomStringConvertible {
    /// The first problem SQLite reports.
    public var problem: String
    /// The folder the copies are in, whether or not it exists.
    public var backupFolder: URL
    /// How many finished copies there are, and when the newest was made. A
    /// catalog a restore replaced is not one: it is often the damaged one.
    public var copyCount: Int
    public var newestCopy: Date?

    public var description: String {
        "The library's catalog is damaged (\(problem)). Nothing was changed. "
            + "To go back to a backup copy, see backup list and backup restore."
    }
}

/// A copy of the catalog could not be made (R11, R12).
public struct CatalogBackupFailure: Error, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The system's reason (`errno`).
        case system(errno: Int32)
        /// The copy was made but didn't pass the integrity check.
        case failedCheck
        /// Anything else, in its own words without a final period.
        case other(String)
    }

    public var reason: Reason
    /// The folder to look at: `Backups` when it exists, else the library's.
    public var folder: URL

    /// The reason in a few words. Not localized: for standard error and `photocli`.
    public var reasonText: String { reason.text }
}

extension CatalogBackupFailure.Reason {
    var text: String {
        switch self {
        case .system(let code): String(cString: strerror(code))
        case .failedCheck: "the copy didn't pass its check"
        case .other(let text): text
        }
    }

    /// SQLite's "full" and "read-only", and the POSIX error in a Foundation
    /// one, are the system's own reasons.
    init(_ error: any Error) {
        if let error = error as? DatabaseError {
            switch error.resultCode {
            case .SQLITE_FULL: self = .system(errno: ENOSPC)
            case .SQLITE_READONLY: self = .system(errno: EROFS)
            default: self = .other(Self.trimmed(error.message ?? "SQLite error \(error.resultCode.rawValue)"))
            }
            return
        }
        if let error = error as? Catalog.UnwritableFolder { self = .other(error.reason); return }
        var next: NSError? = error as NSError
        while let error = next {
            if error.domain == NSPOSIXErrorDomain { self = .system(errno: Int32(error.code)); return }
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        self = .other(Self.trimmed(error.localizedDescription))
    }

    private static func trimmed(_ text: String) -> String {
        text.hasSuffix(".") ? String(text.dropLast()) : text
    }
}

/// The steps of making a copy and of a restore, for tests only.
enum CatalogBackupStep: String, Sendable, CaseIterable {
    // Checking and copying.
    case checkCatalog, compareWithEarlier, createFile, copyPages, checkCopy, finishCopy
    // Restoring, in order.
    case stageCopy, checkStaged, keepReplaced, foldInReplaced, clearSideFiles, swap, swapped

    /// For tests only: called in this task as each step begins. It may throw,
    /// and the step then fails as if the system had, or block, and the work is
    /// held up there. The app never sets it (`GPUDemosaic.injectedFault` is the
    /// same kind of seam).
    @TaskLocal static var onStep: (@Sendable (CatalogBackupStep) throws -> Void)?

    func begin() throws { try Self.onStep?(self) }
}
