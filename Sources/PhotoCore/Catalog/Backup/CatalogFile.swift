import Darwin
import Foundation
import GRDB

/// The catalog's file as SQLite and the file system see it, for the checks,
/// copies and restores of issue #395. Nothing here migrates, and nothing but
/// `foldInWAL` writes to the file it is given.
enum CatalogFile {
    /// The files SQLite keeps beside a database, by what they add to its name.
    /// The first two can hold committed changes; the `-shm` is an index of the
    /// `-wal` that SQLite makes again.
    static let contentSuffixes = ["-wal", "-journal"]
    static let sideSuffixes = contentSuffixes + ["-shm"]

    static func side(_ suffix: String, of url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: url.lastPathComponent + suffix, directoryHint: .notDirectory)
    }

    /// The size of the file at `url` (of the target, for a link); nil when
    /// there is none. By `stat`, never by opening it: closing any descriptor
    /// of a database file drops the locks this process's SQLite holds on it.
    static func size(_ url: URL) -> Int64? {
        var info = stat()
        return stat(url.path, &info) == 0 ? Int64(info.st_size) : nil
    }

    /// The file a symlinked catalog points to, where SQLite keeps the `-wal`
    /// (#392), also when that file is missing, which
    /// `resolvingSymlinksInPath` leaves unresolved.
    static func resolvingLinks(_ url: URL) -> URL {
        var url = url
        for _ in 0..<16 {
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { break }
            url = URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).absoluteURL
        }
        return url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appending(path: url.lastPathComponent, directoryHint: .notDirectory)
    }

    // MARK: Damage

    /// SQLite says the file is corrupt or not a database. Any other error
    /// (permission, I/O, an unplugged disk) says nothing about the catalog's
    /// contents and is never called damage.
    static func isDamage(_ error: any Error) -> Bool {
        guard let error = error as? DatabaseError else { return false }
        return error.resultCode == .SQLITE_CORRUPT || error.resultCode == .SQLITE_NOTADB
    }

    static func problem(_ error: any Error) -> String {
        (error as? DatabaseError)?.message ?? String(describing: error)
    }

    /// The first problem SQLite's full integrity check finds; nil for a sound database.
    static func firstProblem(in reader: any DatabaseReader) throws -> String? {
        do {
            // At most one problem: the rest would only be counted, and take time.
            let answer = try reader.unsafeRead { db in try String.fetchOne(db, sql: "PRAGMA integrity_check(1)") }
            guard let answer, answer != "ok" else { return nil }
            // "*** in database main ***" on a line of its own, then the problem.
            return answer.split(separator: "\n").first { !$0.hasPrefix("***") }.map(String.init) ?? answer
        } catch where isDamage(error) {
            return problem(error)
        }
    }

    // MARK: Opening

    /// Opens `url` for reading only. Such a connection never writes the file,
    /// not even by checkpointing the `-wal` into it when it closes, so a
    /// catalog that is refused stays as it was, byte for byte.
    ///
    /// A rollback journal left by a crash can only be played back by a
    /// connection that may write; that is SQLite's own recovery of the last
    /// committed state, so it is done once and the file opened again.
    static func openReadOnly(_ url: URL) throws -> DatabaseQueue {
        do {
            return try Catalog.readOnlyQueue(at: url)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_READONLY {
            let writer = try DatabaseQueue(path: url.path)
            _ = try writer.read { db in try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master") }
            try writer.close()
            return try Catalog.readOnlyQueue(at: url)
        }
    }

    /// The migrations recorded in a database; empty when it isn't a catalog.
    static func appliedMigrations(_ reader: any DatabaseReader) throws -> Set<String> {
        try reader.read { db in try CatalogSchema.migrator.appliedIdentifiers(db) }
    }

    /// Makes the database at `url` one self-contained file: SQLite moves what
    /// its `-wal` holds into it and leaves write-ahead logging. A crash at any
    /// point leaves the same contents (SQLite's own procedure). Fails with
    /// `SQLITE_BUSY`, changing nothing, while any other connection has it open.
    static func foldInWAL(_ url: URL) throws {
        var configuration = Configuration()
        configuration.busyMode = .timeout(Catalog.busyTimeout)
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA synchronous = FULL") }
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        let mode = try queue.writeWithoutTransaction { db in
            try String.fetchOne(db, sql: "PRAGMA journal_mode = DELETE")
        }
        try queue.close()
        guard mode == "delete" else {
            throw DatabaseError(resultCode: .SQLITE_BUSY, message: "the write-ahead log is in use")
        }
        // Empty of anything the file lacks now. macOS's SQLite leaves the -shm.
        for suffix in ["-wal", "-shm"] { unlink(side(suffix, of: url).path) }
    }

    // MARK: Comparing

    /// Whether the database `other` (a copy: one file, no `-wal`) holds exactly
    /// what `queue` reads: the same schema and the same rows, by row id.
    ///
    /// Contents are compared, not files: opening a catalog, GRDB makes and
    /// drops a table, so files differ where nothing in them does.
    static func holdsTheSame(_ queue: DatabaseQueue, as other: URL) throws -> Bool {
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "ATTACH DATABASE ? AS other", arguments: [other.path])
            defer { try? db.execute(sql: "DETACH DATABASE other") }

            func differs(_ sql: String) throws -> Bool { try Bool.fetchOne(db, sql: "SELECT EXISTS (\(sql))") ?? true }
            let schema = "SELECT type, name, tbl_name, sql FROM"
            if try differs("\(schema) main.sqlite_master EXCEPT \(schema) other.sqlite_master")
                || differs("\(schema) other.sqlite_master EXCEPT \(schema) main.sqlite_master") { return false }

            for table in try Row.fetchAll(db, sql: "PRAGMA main.table_list") where (table["type"] as String) == "table" {
                let name = (table["name"] as String).quotedDatabaseIdentifier
                // Its rows are the schema, compared above; their order in the file is not content.
                if name.contains("sqlite_schema") || name.contains("sqlite_master") { continue }
                let count = "SELECT count(*) FROM"
                if try differs("SELECT 1 WHERE (\(count) main.\(name)) <> (\(count) other.\(name))") { return false }
                if (table["wr"] as Int) != 0 {
                    if try differs("SELECT * FROM main.\(name) EXCEPT SELECT * FROM other.\(name)") { return false }
                    continue
                }
                let columns = try Row.fetchAll(db, sql: "PRAGMA main.table_info(\(name))")
                    .map { ($0["name"] as String).quotedDatabaseIdentifier }
                let unequal = columns.map { "a.\($0) COLLATE BINARY IS NOT b.\($0)" }
                if try differs("""
                    SELECT 1 FROM main.\(name) AS a LEFT JOIN other.\(name) AS b ON b.rowid = a.rowid
                    WHERE b.rowid IS NULL OR \(unequal.joined(separator: " OR "))
                    """) { return false }
            }
            return true
        }
    }

    // MARK: Files

    /// Copies a file under another name, with its dates. On APFS it takes no
    /// room or time (a clone). The copy is never locked, though the source may
    /// be, and never a link: it is written to next, which would change the
    /// file a copied link points to. What a link points to is copied.
    static func copy(_ source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source.resolvingSymlinksInPath(), to: destination)
        guard type(destination) == S_IFREG else {
            try? FileManager.default.removeItem(at: destination)
            throw POSIXError(.EFTYPE)
        }
        try unlock(destination)
    }

    /// What is at `url` itself, a link not followed (`S_IFREG`, `S_IFDIR`, …); nil when nothing is.
    static func type(_ url: URL) -> mode_t? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info.st_mode & S_IFMT : nil
    }

    /// Clears the Finder's Locked box (and append-only), with which a file can
    /// be neither written, renamed nor deleted. `copyItem` carries it over.
    static func unlock(_ url: URL) throws {
        var info = stat()
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
        guard lstat(url.path, &info) == 0, info.st_flags & locks != 0 else { return }
        guard lchflags(url.path, info.st_flags & ~locks) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Puts a file, or a folder's list of names, on the disk itself, so a
    /// power cut after this can't lose it.
    static func flush(_ url: URL) throws {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        // Not every file system has F_FULLFSYNC (network volumes); fsync is what they have.
        guard fcntl(descriptor, F_FULLFSYNC) == -1, fsync(descriptor) != 0 else { return }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Puts `source` in the place of `destination` in one step (`rename`):
    /// whoever looks finds the one or the other, never neither.
    static func replace(_ destination: URL, with source: URL) throws {
        guard rename(source.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
