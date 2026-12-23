import Darwin
import Foundation
import GRDB
import os

/// The library's backup copies of its catalog (issue #395), in `Backups`
/// beside the catalog: making, listing and thinning them.
///
/// **A copy** is made with SQLite's online backup, page by page from one read
/// transaction on a read-only connection of its own: it holds every change
/// committed when it began, those still in the `-wal` included, while the app
/// goes on writing. (`VACUUM INTO` was the other way: it renumbers the rows of
/// tables without an integer key, takes longer, and GRDB runs it on the
/// writer.) It is written to a hidden `.partial` file, made one self-contained
/// file, checked with SQLite's full integrity check, and only then given its
/// name, so an unfinished one is never taken for a copy.
///
/// **When**: `prepareForOpening` before a migration, `makeWeeklyCopyIfDue` at
/// launch. Both run under the library lock, so one copy is made at a time.
public struct CatalogBackups: Sendable {
    public static let folderName = "Backups"
    /// Copies kept, weekly and pre-update alike.
    public static let keptCopies = 5
    /// The newest copy's age past which the app makes another.
    public static let weeklyAge: TimeInterval = 7 * 24 * 3600

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "backup")

    /// The catalog in the library's folder (it may be a link).
    public let catalogFileURL: URL
    public var folder: URL {
        catalogFileURL.deletingLastPathComponent().appending(path: Self.folderName, directoryHint: .isDirectory)
    }

    public init(catalogFileURL: URL) {
        self.catalogFileURL = catalogFileURL
    }

    public init(_ locations: LibraryLocations) {
        self.init(catalogFileURL: locations.catalogFileURL)
    }

    // MARK: Listing

    /// Everything here that is ours, newest first: copies, and the catalogs
    /// restores replaced. Reads the folder only; none without a folder. The
    /// folder may be a link, which this listing doesn't follow by itself.
    public func all() throws -> [CatalogBackup] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: keys)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        let found = contents.compactMap { url -> (backup: CatalogBackup, number: Int)? in
            let name = url.lastPathComponent
            guard let parsed = CatalogBackup.parse(name), let values = try? url.resourceValues(forKeys: Set(keys)),
                  parsed.kind == .replaced ? values.isDirectory == true : values.isRegularFile == true else { return nil }
            var backup = CatalogBackup(name: name, url: folder.appending(path: name), kind: parsed.kind,
                                       date: CatalogBackup.date(named: parsed.date, modified: values.contentModificationDate),
                                       size: 0)
            // For a replaced catalog this is the file in its folder; a link there isn't one a restore made.
            guard CatalogFile.type(backup.catalogFileURL) == S_IFREG,
                  let size = CatalogFile.size(backup.catalogFileURL) else { return nil }
            backup.size = size
            if parsed.kind == .replaced {
                backup.size += CatalogFile.contentSuffixes
                    .compactMap { CatalogFile.size(CatalogFile.side($0, of: backup.catalogFileURL)) }.reduce(0, +)
            }
            return (backup, parsed.number)
        }
        return found.sorted {
            ($0.backup.date, $0.number, $0.backup.name) > ($1.backup.date, $1.number, $1.backup.name)
        }.map(\.backup)
    }

    /// The backup copies, newest first: not the replaced catalogs.
    public func copies() throws -> [CatalogBackup] {
        try all().filter { $0.kind != .replaced }
    }

    /// What is said of a damaged catalog.
    func damaged(_ problem: String) -> DamagedCatalog {
        let copies = (try? copies()) ?? []
        return DamagedCatalog(problem: problem, backupFolder: folder, copyCount: copies.count, newestCopy: copies.first?.date)
    }

    // MARK: Before a migration

    /// What has to be so before `Catalog.open` opens the catalog for writing:
    ///
    /// - A catalog SQLite can't read is refused (R8), and so is an empty file
    ///   where there are copies: SQLite would take it for a new database.
    /// - One a newer build migrated is refused, before any check, as ever.
    /// - One with migrations to run has passed SQLite's full check and has a
    ///   copy (R1, R7, R11), or is refused.
    ///
    /// A catalog that isn't there, or holds nothing yet, is being created: no
    /// copy. One that needs no migration is only read for its list of them.
    func prepareForOpening(now: Date) throws {
        switch CatalogFile.size(catalogFileURL) {
        case nil: return
        case 0?:
            guard let copies = try? copies(), !copies.isEmpty else { return }
            throw damaged("the file is empty")
        default: break
        }
        do {
            let catalog = try CatalogFile.openReadOnly(catalogFileURL)
            defer { try? catalog.close() }
            if case .newer(let unknown)? = try catalog.read({ try Catalog.schemaMismatch($0, requiringAll: false) }) {
                throw Catalog.IncompatibleSchema.newer(unknownMigrations: unknown)
            }
            guard try catalog.read({ try Catalog.schemaMismatch($0, requiringAll: true) }) != nil,
                  try catalog.read({ try Int.fetchOne($0, sql: "SELECT count(*) FROM sqlite_master") }) != 0 else { return }
            try CatalogBackupStep.checkCatalog.begin()
            if let problem = try CatalogFile.firstProblem(in: catalog) { throw damaged(problem) }
            if try reliesOnEarlierCopy(of: catalog, now: now) { return }
            _ = try makeCopy(of: catalog, kind: .beforeUpdate, now: now)
        } catch where CatalogFile.isDamage(error) {
            throw damaged(CatalogFile.problem(error))
        }
    }

    /// Whether a copy made before an update holds this very catalog: an update
    /// that failed is being tried again, and the copy still serves (R6). It is
    /// checked again. If this can't be told, a new copy is made.
    ///
    /// Only the newest copy is asked, and the newest not dated in the future:
    /// one made while the Mac's clock was ahead would otherwise hide the right
    /// one, and every retry would push out an older copy. Never one with newer
    /// copies in front of it, though it may hold this catalog (it was just
    /// restored, say): the next weekly copy could delete it, and with it the
    /// last copy from before the update.
    private func reliesOnEarlierCopy(of catalog: DatabaseQueue, now: Date) throws -> Bool {
        let copies = (try? copies()) ?? []
        var earlier = copies.prefix(1)
        if let current = copies.first(where: { $0.date <= now }), current != earlier.first { earlier.append(current) }
        earlier.removeAll { $0.kind != .beforeUpdate }
        guard !earlier.isEmpty else { return false }
        try CatalogBackupStep.compareWithEarlier.begin()
        return earlier.contains { copy in
            do {
                guard try CatalogFile.holdsTheSame(catalog, as: copy.url) else { return false }
                let queue = try CatalogFile.openReadOnly(copy.url)
                defer { try? queue.close() }
                guard let problem = try CatalogFile.firstProblem(in: queue) else { return true }
                Self.log.error("\(copy.name, privacy: .public) no longer passes its check: \(problem, privacy: .public)")
            } catch {
                Self.log.error("\(copy.name, privacy: .public) can't be compared: \(error.localizedDescription, privacy: .public)")
            }
            return false
        }
    }

    // MARK: Weekly

    public enum WeeklyOutcome: Equatable, Sendable {
        /// The newest copy is no more than a week old: nothing was read or checked (R9).
        case notDue
        case made(CatalogBackup)
        /// The catalog is damaged; no copy was made or deleted (R10).
        case damaged(DamagedCatalog)
        case failed(CatalogBackupFailure)
    }

    /// R2. A newest copy dated in the future says nothing of its age.
    func isWeeklyCopyDue(now: Date) -> Bool {
        guard let newest = try? copies().first else { return true }
        return newest.date > now || now.timeIntervalSince(newest.date) > Self.weeklyAge
    }

    /// Checks the catalog and makes a copy when the newest is more than a week
    /// old or there is none. Blocks for as long as that takes, so never on the
    /// main thread; the open catalog is read through a connection of its own,
    /// so reads and writes go on.
    public func makeWeeklyCopyIfDue(now: Date = Date()) -> WeeklyOutcome {
        guard isWeeklyCopyDue(now: now) else { return .notDue }
        do {
            let catalog = try CatalogFile.openReadOnly(catalogFileURL)
            defer { try? catalog.close() }
            try CatalogBackupStep.checkCatalog.begin()
            if let problem = try CatalogFile.firstProblem(in: catalog) { return .damaged(damaged(problem)) }
            return .made(try makeCopy(of: catalog, kind: .weekly, now: now))
        } catch let failure as CatalogBackupFailure {
            return .failed(failure)
        } catch where CatalogFile.isDamage(error) {
            return .damaged(damaged(CatalogFile.problem(error)))
        } catch {
            return .failed(failure(error))
        }
    }

    // MARK: Making a copy

    private func failure(_ error: any Error) -> CatalogBackupFailure {
        if let failure = error as? CatalogBackupFailure { return failure }
        return CatalogBackupFailure(reason: .init(error), folder: folderToFix)
    }

    /// The folder to name when a copy fails: the one there is.
    private var folderToFix: URL {
        CatalogFile.size(folder) == nil ? catalogFileURL.deletingLastPathComponent() : folder
    }

    private func makeCopy(of catalog: DatabaseQueue, kind: CatalogBackup.Kind, now: Date) throws(CatalogBackupFailure) -> CatalogBackup {
        do {
            try CatalogBackupStep.createFile.begin()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A copy cut short by a crash takes room this one may need.
            removePartials()
            let name = freeName(kind, date: now)
            let partial = folder.appending(path: CatalogBackup.partialName(name), directoryHint: .notDirectory)
            do {
                try write(catalog, to: partial)
                try CatalogBackupStep.finishCopy.begin()
                try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: partial.path)
                try CatalogFile.flush(partial)
                let url = folder.appending(path: name, directoryHint: .notDirectory)
                try FileManager.default.moveItem(at: partial, to: url)
                try? CatalogFile.flush(folder)
                removeOldCopies(keeping: name)
                return CatalogBackup(name: name, url: url, kind: kind, date: now, size: CatalogFile.size(url) ?? 0)
            } catch {
                removePartials()
                throw error
            }
        } catch {
            let failure = failure(error)
            Self.log.error("No copy was made: \(failure.reasonText, privacy: .public)")
            throw failure
        }
    }

    /// A name no file has: a number is added within one second.
    func freeName(_ kind: CatalogBackup.Kind, date: Date) -> String {
        var number = 1
        while true {
            let name = CatalogBackup.name(kind, date: date, number: number)
            if CatalogFile.size(folder.appending(path: name)) == nil { return name }
            number += 1
        }
    }

    private func write(_ catalog: DatabaseQueue, to partial: URL) throws {
        // Made here first, because SQLite says only "unable to open": this
        // gives the system's reason. Readable by whom the catalog is, and
        // always writable by its owner: a copy pasted in the catalog's place
        // must be.
        var info = stat()
        let mode = stat(catalogFileURL.path, &info) == 0 ? mode_t(info.st_mode & 0o777) : 0o644
        let descriptor = open(partial.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode | 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        close(descriptor)

        try CatalogBackupStep.copyPages.begin()
        let copy = try DatabaseQueue(path: partial.path)
        try catalog.backup(to: copy)
        try copy.close()
        // The pages say write-ahead logging, as the catalog's do. Without it a
        // copy is one file, and reading it makes no other beside it.
        try CatalogFile.foldInWAL(partial)

        try CatalogBackupStep.checkCopy.begin()
        let written = try CatalogFile.openReadOnly(partial)
        defer { try? written.close() }
        guard try CatalogFile.firstProblem(in: written) == nil else {
            throw CatalogBackupFailure(reason: .failedCheck, folder: folder)
        }
    }

    /// Deletes what unfinished copies left. The lock is held, so none is being made.
    private func removePartials() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where CatalogBackup.isPartial(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// Deletes all but the newest copies, after `made` is complete. Never
    /// `made` itself, whatever the others' dates: with the Mac's clock behind
    /// them it would be the oldest, and the update that asked for it would run
    /// with no copy. Never a replaced catalog, nor a file whose name isn't one
    /// of ours. One that can't be deleted is left for the next time.
    private func removeOldCopies(keeping made: String) {
        let others = ((try? copies()) ?? []).filter { $0.name != made }
        for old in others.dropFirst(Self.keptCopies - 1) {
            do {
                try FileManager.default.removeItem(at: old.url)
            } catch {
                Self.log.error("\(old.name, privacy: .public) stays: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
