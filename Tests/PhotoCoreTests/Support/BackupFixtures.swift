import Foundation
import GRDB
import Synchronization
@testable import PhotoCore

/// Catalogs for the backup tests (issue #395): at an earlier migration, with
/// changes only in the `-wal`, damaged, and what they hold.
enum BackupFixtures {
    /// Noon on a day away from any change of clocks.
    static let now = Date(timeIntervalSince1970: 1_797_854_400)
    static let hour: TimeInterval = 3600
    static let day: TimeInterval = 24 * 3600

    static var migrations: [String] { CatalogSchema.migrator.migrations }
    static var previous: String { migrations[migrations.count - 2] }
    static var latest: String { migrations[migrations.count - 1] }

    /// A library's folder in a temporary one, with no catalog.
    static func withLibrary<T>(_ body: (LibraryLocations) async throws -> T) async throws -> T {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let locations = LibraryLocations.rooted(at: root.appending(path: "Root", directoryHint: .isDirectory))
            try locations.createDirectories()
            return try await body(locations)
        }
    }

    /// Writes a catalog migrated up to `migration`, as a crash leaves it: the
    /// `folded` projects in `catalog.sqlite`, the `inWAL` ones committed but
    /// only in the `-wal` file. (SQLite folds the `-wal` in when the last
    /// connection closes, so the files are copied while it is open.)
    static func writeCatalog(at locations: LibraryLocations, upTo migration: String = latest,
                             folded: [String] = ["Folded"], inWAL: [String] = []) throws {
        let workshop = locations.catalogDirectory.deletingLastPathComponent()
            .appending(path: "workshop-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: workshop, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workshop) }
        let made = workshop.appending(path: LibraryLocations.catalogFileName)
        let pool = try DatabasePool(path: made.path)
        try CatalogSchema.migrator.migrate(pool, upTo: migration)
        try addProjects(folded, to: pool)
        try pool.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
            try db.execute(sql: "PRAGMA wal_autocheckpoint = 0")
        }
        try addProjects(inWAL, to: pool)
        for suffix in ["", "-wal"] {
            let to = CatalogFile.side(suffix, of: locations.catalogFileURL)
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.copyItem(at: CatalogFile.side(suffix, of: made), to: to)
        }
        try? FileManager.default.removeItem(at: CatalogFile.side("-shm", of: locations.catalogFileURL))
        try pool.close()
    }

    static func addProjects(_ names: [String], to writer: any DatabaseWriter) throws {
        for name in names {
            try writer.write { db in
                try db.execute(sql: "INSERT INTO project (uuid, name, createdAt) VALUES (?, ?, ?)",
                               arguments: [UUID().uuidString, name, now])
            }
        }
    }

    /// Adds projects to the catalog as another program would, and closes it.
    static func addProjects(_ names: [String], at locations: LibraryLocations) throws {
        let queue = try DatabaseQueue(path: locations.catalogFileURL.path)
        try addProjects(names, to: queue)
        try queue.close()
    }

    // MARK: Damage

    /// Overwrites the page a table or index starts on, in the catalog's file.
    static func damagePage(of url: URL, name: String = "project") throws {
        let queue = try DatabaseQueue(path: url.path)
        let (page, size) = try queue.write { db in
            (try Int.fetchOne(db, sql: "SELECT rootpage FROM sqlite_master WHERE name = ?", arguments: [name])!,
             try Int.fetchOne(db, sql: "PRAGMA page_size")!)
        }
        try queue.writeWithoutTransaction { db in _ = try Row.fetchAll(db, sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        try queue.close()
        try overwrite(url, at: UInt64((page - 1) * size), count: size)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(at: CatalogFile.side(suffix, of: url)) }
    }

    static func damageHeader(of url: URL) throws { try overwrite(url, at: 0, count: 100) }

    private static func overwrite(_ url: URL, at offset: UInt64, count: Int) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: Data(repeating: 0xA5, count: count))
        try handle.close()
    }

    // MARK: Reading

    /// Every table's rows, by table: what a catalog holds, whatever its file looks like.
    typealias Contents = [String: [String]]

    /// Reads a copy of the file (with its `-wal`) elsewhere, so that looking changes nothing.
    static func contents(of url: URL) throws -> Contents {
        let folder = FileManager.default.temporaryDirectory.appending(path: "contents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "c.sqlite")
        for suffix in ["", "-wal", "-journal"] where CatalogFile.size(CatalogFile.side(suffix, of: url)) != nil {
            try FileManager.default.copyItem(at: CatalogFile.side(suffix, of: url).resolvingSymlinksInPath(),
                                             to: CatalogFile.side(suffix, of: copy))
        }
        let queue = try DatabaseQueue(path: copy.path)
        defer { try? queue.close() }
        return try queue.read { db in
            var contents: Contents = [:]
            for table in try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'") {
                contents[table] = try Row.fetchAll(db, sql: "SELECT rowid, * FROM \"\(table)\" ORDER BY rowid")
                    .map(\.description)
            }
            return contents
        }
    }

    static func projects(of url: URL) throws -> [String] {
        try contents(of: url)["project", default: []].compactMap { row in
            row.firstMatch(of: /name:"([^"]*)"/).map { String($0.1) }
        }
    }

    static func migrations(of url: URL) throws -> Set<String> {
        Set(try contents(of: url)["grdb_migrations", default: []].compactMap { row in
            row.firstMatch(of: /identifier:"([^"]*)"/).map { String($0.1) }
        })
    }

    /// Opened alone, as a copy must be readable: the integrity check's answer.
    static func integrity(of url: URL) throws -> String? {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        defer { try? queue.close() }
        return try queue.read { db in try String.fetchOne(db, sql: "PRAGMA integrity_check") }
    }

    /// Every file under `folder` by its relative path, with its bytes.
    static func files(under folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            let url = folder.appending(path: path)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else {
                files[path] = Data()
                continue
            }
            files[path] = try Data(contentsOf: url)
        }
        return files
    }

    static func backupNames(_ locations: LibraryLocations) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: CatalogBackups(locations).folder.path)) ?? []).sorted()
    }
}

/// The steps taken, in order, by `CatalogBackupStep.onStep`.
final class StepLog: Sendable {
    private let state = Mutex<[CatalogBackupStep]>([])
    var steps: [CatalogBackupStep] { state.withLock { $0 } }
    func record(_ step: CatalogBackupStep) { state.withLock { $0.append(step) } }
}

struct InjectedFailure: Error, Equatable {}
