import Darwin
import Foundation
import GRDB
import os

/// Puts a copy in the catalog's place (issue #395, R14 to R18). The caller
/// holds the library lock, so nothing writes the catalog meanwhile.
///
/// A catalog is up to two files, and no file system replaces two at once. A
/// new `catalog.sqlite` beside the old `-wal` would be read as a mix of both,
/// and the old one without its `-wal` lacks its last changes. So:
///
/// 1. The copy is staged in a hidden folder beside the catalog, as one file,
///    and checked there: what was checked is what goes in.
/// 2. The catalog there is copied to `Backups/…-replaced`, with its `-wal`,
///    and flushed to the disk.
/// 3. SQLite folds the `-wal` into the old catalog and leaves write-ahead
///    logging (`PRAGMA journal_mode = DELETE`): the old catalog, complete, is
///    now one file with nothing beside it.
/// 4. `rename` puts the staged file in its place. This is the one step that
///    changes what the library holds, and it is atomic.
///
/// Stopped before step 4 the library has its previous catalog, after it the
/// copy. A catalog too damaged for step 3 can't be opened with its `-wal` or
/// without, so there is nothing to keep whole in place: its files are moved
/// aside, and back again if step 4 fails.
///
/// **A `photocli` read under way** holds SQLite's shared lock on the catalog,
/// so step 3 fails after a few seconds' wait and the restore is refused with
/// nothing changed. One that opens the old catalog in the instant between
/// steps 3 and 4 fails at its next query: macOS's SQLite sees that the file
/// was replaced (`SQLITE_IOERR_VNODE`) and reads no further. So a read gives
/// the old catalog, the new one or an error, never a mix.
///
/// **A linked catalog**: the file the link points to is replaced, with the
/// files SQLite keeps beside it there. The link stays, and `Backups` is the one in the library's folder.
public enum CatalogRestore {
    public enum Failure: Error, Equatable, Sendable {
        case notFound(folder: URL)
        /// The copy doesn't pass the check (the first problem).
        case damaged(problem: String)
        /// A newer build's: these migrations aren't known here.
        case newer(unknownMigrations: [String])
        /// Another process is reading the catalog.
        case inUse
        /// The system's failure; the library holds the catalog it had.
        case failed(CatalogBackupFailure.Reason)
    }

    public struct Result: Equatable, Sendable {
        /// The copy restored.
        public var restored: CatalogBackup
        /// Migrations the copy hasn't had; it is restored without them.
        public var missingMigrations: [String]
        /// The folder the replaced catalog is kept in; nil when there was none.
        public var replaced: URL?
    }

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "backup")

    public static func restore(_ name: String, in backups: CatalogBackups, now: Date = Date()) throws(Failure) -> Result {
        let copy: CatalogBackup
        do {
            guard let found = try backups.all().first(where: { $0.name == name }) else {
                throw Failure.notFound(folder: backups.folder)
            }
            copy = found
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .failed(.init(error))
        }

        let target = CatalogFile.resolvingLinks(backups.catalogFileURL)
        let staging = target.deletingLastPathComponent()
            .appending(path: ".\(target.lastPathComponent)-restore", directoryHint: .isDirectory)
        do {
            // One left by a restore cut short; the lock is held, so none is running.
            remove(staging: staging)
            defer { remove(staging: staging) }
            try CatalogBackupStep.stageCopy.begin()
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            let staged = staging.appending(path: LibraryLocations.catalogFileName, directoryHint: .notDirectory)
            let missing = try stage(copy, at: staged)
            let replaced = try replace(target, with: staged, staging: staging, backups: backups, now: now)
            return Result(restored: copy, missingMigrations: missing, replaced: replaced)
        } catch let failure as Failure {
            throw failure
        } catch {
            log.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            throw .failed(.init(error))
        }
    }

    /// The migrations `copy` lacks and those this build doesn't know. A
    /// replaced catalog with changes in its `-wal` is read from a temporary
    /// copy, since SQLite would make files beside it.
    static func migrations(of copy: CatalogBackup) throws -> (missing: [String], unknown: [String]) {
        let hasWAL = CatalogFile.contentSuffixes.contains {
            (CatalogFile.size(CatalogFile.side($0, of: copy.catalogFileURL)) ?? 0) > 0
        }
        guard hasWAL || Catalog.isWALDatabase(copy.catalogFileURL) else { return try migrations(at: copy.catalogFileURL) }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: LibraryLocations.catalogFileName, directoryHint: .notDirectory)
        try copyFiles(of: copy.catalogFileURL, to: file)
        return try migrations(at: file)
    }

    private static func migrations(at url: URL) throws -> (missing: [String], unknown: [String]) {
        let queue = try CatalogFile.openReadOnly(url)
        defer { try? queue.close() }
        let applied = try CatalogFile.appliedMigrations(queue)
        // An empty file is a sound database to SQLite, but no catalog.
        guard !applied.isEmpty else { throw DatabaseError(resultCode: .SQLITE_NOTADB, message: "it holds no catalog") }
        let known = CatalogSchema.migrator.migrations
        return (known.filter { !applied.contains($0) }, applied.subtracting(known).sorted())
    }

    // MARK: Steps

    /// Deletes the staging folder, with any file in it that is locked: left
    /// there, it would stop every later restore.
    private static func remove(staging: URL) {
        // Not through a link, to files that aren't ours.
        if CatalogFile.type(staging) == S_IFDIR {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: staging.path)) ?? [] {
                try? CatalogFile.unlock(staging.appending(path: name))
            }
        }
        try? FileManager.default.removeItem(at: staging)
    }

    /// Copies a database and what holds changes beside it, under the name `destination`.
    private static func copyFiles(of source: URL, to destination: URL) throws {
        for suffix in [""] + CatalogFile.contentSuffixes {
            let file = CatalogFile.side(suffix, of: source)
            guard let size = CatalogFile.size(file), suffix.isEmpty || size > 0 else { continue }
            try CatalogFile.copy(file, to: CatalogFile.side(suffix, of: destination))
        }
    }

    /// Step 1. Returns the migrations the copy lacks.
    private static func stage(_ copy: CatalogBackup, at staged: URL) throws -> [String] {
        do {
            try copyFiles(of: copy.catalogFileURL, to: staged)
            // The app writes to it from now on.
            chmod(staged.path, ((try? permissions(staged)) ?? 0o644) | 0o600)
            try CatalogBackupStep.checkStaged.begin()
            // A replaced catalog may have a -wal; a copy is one file already.
            try CatalogFile.foldInWAL(staged)
            let (missing, unknown) = try migrations(at: staged)
            guard unknown.isEmpty else { throw Failure.newer(unknownMigrations: unknown) }
            let queue = try CatalogFile.openReadOnly(staged)
            defer { try? queue.close() }
            if let problem = try CatalogFile.firstProblem(in: queue) { throw Failure.damaged(problem: problem) }
            try CatalogFile.flush(staged)
            return missing
        } catch where CatalogFile.isDamage(error) {
            throw Failure.damaged(problem: CatalogFile.problem(error))
        }
    }

    private static func permissions(_ url: URL) throws -> mode_t {
        var info = stat()
        guard stat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return mode_t(info.st_mode & 0o777)
    }

    /// Steps 2 to 4. Returns the folder of the replaced catalog, if there was one.
    private static func replace(_ target: URL, with staged: URL, staging: URL, backups: CatalogBackups, now: Date) throws -> URL? {
        let hadCatalog = CatalogFile.size(target) != nil
        let kept = try keep(target, in: backups, now: now)
        /// The side files of a catalog that can't be opened, moved out of the way.
        var aside: [(from: URL, to: URL)] = []
        do {
            try CatalogBackupStep.foldInReplaced.begin()
            do {
                if try opens(target) { try CatalogFile.foldInWAL(target) }
            } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
                throw Failure.inUse
            }
            try CatalogBackupStep.clearSideFiles.begin()
            // None after step 3, but for a catalog that couldn't be opened or was gone.
            for suffix in CatalogFile.sideSuffixes {
                let file = CatalogFile.side(suffix, of: target)
                guard CatalogFile.size(file) != nil else { continue }
                let place = staging.appending(path: "aside\(suffix)", directoryHint: .notDirectory)
                try CatalogFile.replace(place, with: file)
                aside.append((file, place))
            }
            try CatalogBackupStep.swap.begin()
            try CatalogFile.replace(target, with: staged)
        } catch {
            var isBack = true
            for (file, place) in aside.reversed() {
                do {
                    try CatalogFile.replace(file, with: place)
                } catch {
                    isBack = false
                    log.error("\(file.lastPathComponent, privacy: .public) can't be put back: \(error.localizedDescription, privacy: .public)")
                }
            }
            // Not replaced after all: the library still has it. Unless a file
            // couldn't be put back; then the kept folder has the only copy that stays.
            if isBack, let kept { try? FileManager.default.removeItem(at: kept) }
            throw error
        }
        // Done: from here nothing may report a failure.
        try? CatalogBackupStep.swapped.begin()
        try? CatalogFile.flush(target.deletingLastPathComponent())
        return hadCatalog ? kept : nil
    }

    /// Whether SQLite can open the catalog there is, damaged or not. Asked
    /// with a read-only connection: one that may write tidies away the `-wal`
    /// of a file it then finds is no database.
    private static func opens(_ target: URL) throws -> Bool {
        guard (CatalogFile.size(target) ?? 0) > 0 else { return false }
        do {
            try CatalogFile.openReadOnly(target).close()
            return true
        } catch where CatalogFile.isDamage(error) {
            log.notice("The catalog to replace can't be opened: \(CatalogFile.problem(error), privacy: .public)")
            return false
        }
    }

    /// Step 2: the catalog as it is, damaged or not, with what its `-wal`
    /// holds, in a folder of its own, under the names a library uses. Also a
    /// `-wal` left without its catalog, which is then the only trace of the
    /// changes in it.
    private static func keep(_ target: URL, in backups: CatalogBackups, now: Date) throws -> URL? {
        let present = CatalogFile.size(target) != nil
            || CatalogFile.contentSuffixes.contains { (CatalogFile.size(CatalogFile.side($0, of: target)) ?? 0) > 0 }
        guard present else { return nil }
        let name = backups.freeName(.replaced, date: now)
        let partial = backups.folder.appending(path: CatalogBackup.partialName(name), directoryHint: .isDirectory)
        let folder = backups.folder.appending(path: name, directoryHint: .isDirectory)
        do {
            try CatalogBackupStep.keepReplaced.begin()
            try? FileManager.default.removeItem(at: partial)
            try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false)
            let file = partial.appending(path: LibraryLocations.catalogFileName, directoryHint: .notDirectory)
            try copyFiles(of: target, to: file)
            for suffix in [""] + CatalogFile.contentSuffixes where CatalogFile.size(CatalogFile.side(suffix, of: file)) != nil {
                try CatalogFile.flush(CatalogFile.side(suffix, of: file))
            }
            try CatalogFile.flush(partial)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: partial.path)
            try FileManager.default.moveItem(at: partial, to: folder)
            try? CatalogFile.flush(backups.folder)
            return folder
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }
}
