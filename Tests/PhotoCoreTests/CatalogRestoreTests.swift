import Foundation
import GRDB
import Synchronization
import Testing
@testable import PhotoCore

/// `photocli backup list` and `backup restore` (issue #395, R13 to R18).
@Suite("Catalog restore")
struct CatalogRestoreTests {
    typealias Fixtures = BackupFixtures

    /// What is in the catalog's place when a copy is restored.
    enum Current: String, CaseIterable, Sendable {
        /// Sound, with changes only in its `-wal`.
        case withWAL
        /// A page of it overwritten: it opens, and fails the check.
        case damagedPage
        /// Its header overwritten, and a `-wal` beside it: SQLite can't open it.
        case damagedHeader
        /// Gone.
        case missing
        /// Gone, with its `-wal` left behind.
        case missingWithWAL

        var hasCatalog: Bool { self != .missing && self != .missingWithWAL }
    }

    static func write(_ current: Current, at locations: LibraryLocations) throws {
        let catalog = locations.catalogFileURL
        try Fixtures.writeCatalog(at: locations, folded: ["Current"], inWAL: ["Only in the WAL"])
        switch current {
        case .withWAL: break
        case .damagedPage: try Fixtures.damagePage(of: catalog)
        case .damagedHeader:
            // The -wal of one page that isn't the first, so nothing gives the header back.
            try Fixtures.damageHeader(of: catalog)
            try Data(repeating: 0x5A, count: 4152).write(to: CatalogFile.side("-wal", of: catalog))
        case .missing:
            for suffix in ["", "-wal"] { try FileManager.default.removeItem(at: CatalogFile.side(suffix, of: catalog)) }
        case .missingWithWAL: try FileManager.default.removeItem(at: catalog)
        }
    }

    /// A finished copy of a catalog at `migration` holding `projects`.
    @discardableResult
    static func makeCopy(_ locations: LibraryLocations, projects: [String] = ["From the copy"], upTo migration: String = Fixtures.latest,
                         age: TimeInterval = Fixtures.day) throws -> CatalogBackup {
        let backups = CatalogBackups(locations)
        try FileManager.default.createDirectory(at: backups.folder, withIntermediateDirectories: true)
        let date = Fixtures.now.addingTimeInterval(-age)
        let name = CatalogBackup.name(.beforeUpdate, date: date)
        let queue = try DatabaseQueue(path: backups.folder.appending(path: name).path)
        try CatalogSchema.migrator.migrate(queue, upTo: migration)
        try Fixtures.addProjects(projects, to: queue)
        try queue.close()
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: backups.folder.appending(path: name).path)
        return try #require(try backups.all().first { $0.name == name })
    }

    static func restore(_ name: String, _ locations: LibraryLocations) async -> (output: CommandLineInterface.Output, json: JSONValue) {
        await CatalogBackupTests.run(["backup", "restore", name], locations)
    }

    /// The library's folder, but for what reading and locking leave beside a catalog.
    static func files(_ locations: LibraryLocations) throws -> [String: Data] {
        try Fixtures.files(under: locations.catalogDirectory).filter { $0.key != LibraryLock.fileName }
    }

    // MARK: AC15

    @Test("AC15: the list gives each copy's fields, under the lock, with the catalog damaged or missing, and changes nothing",
          arguments: Current.allCases)
    func list(current: Current) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(current, at: locations)
            let older = try Self.makeCopy(locations, upTo: Fixtures.previous, age: 3 * Fixtures.day)
            let sound = try Self.makeCopy(locations, age: 2 * Fixtures.day)
            let newer = try Self.makeCopy(locations, age: Fixtures.day)
            let queue = try DatabaseQueue(path: newer.url.path)
            try await queue.write { db in try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')") }
            try queue.close()
            try FileManager.default.setAttributes([.modificationDate: newer.date], ofItemAtPath: newer.url.path)
            let garbage = CatalogBackups(locations).folder.appending(path: CatalogBackup.name(.weekly, date: Fixtures.now.addingTimeInterval(-4 * Fixtures.day)))
            try Data("not a database, only text of some length".utf8).write(to: garbage)
            // A replaced catalog with a -wal: reading it must not add a -shm beside it.
            let replaced = CatalogBackups(locations).folder.appending(path: CatalogBackup.name(.replaced, date: Fixtures.now))
            try FileManager.default.createDirectory(at: replaced, withIntermediateDirectories: true)
            let other = LibraryLocations(catalogDirectory: replaced, previewCacheDirectory: replaced)
            try Fixtures.writeCatalog(at: other, inWAL: ["Kept"])
            try FileManager.default.setAttributes([.modificationDate: Fixtures.now], ofItemAtPath: replaced.path)

            let lock = try LibraryLock.acquire(locations)
            defer { lock.release() }
            let before = try Fixtures.files(under: locations.catalogDirectory)
            let (output, json) = await CatalogBackupTests.run(["backup", "list"], locations)
            #expect(output.exitCode == 0, "\(output.standardError)")
            #expect(try Fixtures.files(under: locations.catalogDirectory) == before)

            #expect(json["folder"] == .string(CatalogBackups(locations).folder.path))
            let list = try #require(json["backups"]?.arrayValue)
            #expect(list.map { $0["name"]?.stringValue } == [replaced.lastPathComponent, newer.name, sound.name, older.name, garbage.lastPathComponent])
            #expect(list.map { $0["kind"]?.stringValue } == ["replaced", "before-update", "before-update", "before-update", "weekly"])
            #expect(list.map { $0["schema"]?.stringValue } == ["current", "newer", "current", "older", "unreadable"])
            #expect(list.map { $0["usable"]?.boolValue } == [true, false, true, true, false])
            #expect(list[2]["date"]?.stringValue == ISO8601DateFormatter().string(from: sound.date))
            #expect(list[2]["size"]?.numberValue == Double(try Data(contentsOf: sound.url).count))
            let kept = try ["", "-wal"].map { try Data(contentsOf: CatalogFile.side($0, of: other.catalogFileURL)).count }
            #expect(list[0]["size"]?.numberValue == Double(kept.reduce(0, +)))
        }
    }

    @Test("Listing or restoring where there is no library, or no copies, says so")
    func noLibrary() async throws {
        try await Fixtures.withLibrary { locations in
            #expect(await CatalogBackupTests.run(["backup", "list"], locations).json["backups"]?.arrayValue?.isEmpty == true)
            #expect(await Self.restore("x", locations).json["code"] == "backupNotFound")
            try FileManager.default.removeItem(at: locations.catalogDirectory)
            #expect(await CatalogBackupTests.run(["backup", "list"], locations).json["code"] == "libraryNotFound")
            #expect(await Self.restore("x", locations).json["code"] == "libraryNotFound")
            #expect(!FileManager.default.fileExists(atPath: locations.catalogDirectory.path))
        }
    }

    // MARK: AC16, AC19

    @Test("AC16, AC19: a restore gives exactly the copy, over a catalog with a -wal, a damaged and a missing one, and keeps the old one",
          arguments: Current.allCases)
    func restoreReplaces(current: Current) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(current, at: locations)
            let copy = try Self.makeCopy(locations)
            let copyBytes = try Data(contentsOf: copy.url)
            let catalog = locations.catalogFileURL
            let old = ["", "-wal"].map { try? Data(contentsOf: CatalogFile.side($0, of: catalog)) }

            // While the lock is held: refused, and nothing changes.
            let lock = try LibraryLock.acquire(locations)
            let before = try Fixtures.files(under: locations.catalogDirectory)
            let refused = await Self.restore(copy.name, locations)
            #expect(refused.output.exitCode == 1 && refused.json["code"] == "libraryLocked")
            #expect(try Fixtures.files(under: locations.catalogDirectory) == before)
            lock.release()

            let (output, json) = await Self.restore(copy.name, locations)
            #expect(output.exitCode == 0, "\(output.standardError)")
            #expect(json["restored"] == .string(copy.name) && json["schema"] == "current")
            #expect(try Fixtures.contents(of: catalog) == Fixtures.contents(of: copy.url))
            #expect(try Fixtures.projects(of: catalog) == ["From the copy"])
            #expect(try Data(contentsOf: copy.url) == copyBytes)
            // Nothing of the old one is beside it, and nothing of the restore's own is left.
            #expect(Set(try FileManager.default.contentsOfDirectory(atPath: locations.catalogDirectory.path))
                    == ["catalog.sqlite", "Backups", "library.lock"])

            let entries = try CatalogBackups(locations).all().filter { $0.kind == .replaced }
            guard current.hasCatalog else {
                #expect(entries.isEmpty && json["replaced"] == .null)
                #expect(json["message"] == .string("The library now holds the copy \(copy.name)."))
                return
            }
            // The replaced catalog: its files as they were, listed, and not one of the copies.
            let kept = try #require(entries.first)
            #expect(json["message"] == .string("The library now holds the copy \(copy.name). The catalog it replaced is kept at \(kept.url.path)."))
            #expect(json["replaced"] == .string(kept.url.path))
            #expect(try Data(contentsOf: kept.catalogFileURL) == old[0])
            if let wal = old[1], !wal.isEmpty { #expect(try Data(contentsOf: CatalogFile.side("-wal", of: kept.catalogFileURL)) == wal) }
            #expect(try CatalogBackups(locations).copies() == [copy])

            // The library opens and works.
            #expect(try CatalogBackupTests.open(locations) == nil)
        }
    }

    @Test("AC19: the replaced catalog, its -wal's changes included, can itself be restored, and five later copies don't remove it")
    func replacedCatalogCanBeRestored() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let original = try Fixtures.contents(of: locations.catalogFileURL)
            let copy = try Self.makeCopy(locations)
            #expect(await Self.restore(copy.name, locations).output.exitCode == 0)
            let kept = try #require(try CatalogBackups(locations).all().first { $0.kind == .replaced })
            let keptFiles = try Fixtures.files(under: kept.url)

            // It doesn't count as the newest copy, and stays through five more.
            for index in 1...5 {
                let now = Fixtures.now.addingTimeInterval(Double(index) * 400 * Fixtures.day)
                guard case .made = CatalogBackups(locations).makeWeeklyCopyIfDue(now: now) else { Issue.record("Copy \(index) not made"); return }
            }
            #expect(try CatalogBackups(locations).copies().count == 5)
            #expect(try Fixtures.files(under: kept.url) == keptFiles)

            let again = await Self.restore(kept.name, locations)
            #expect(again.output.exitCode == 0, "\(again.output.standardError)")
            #expect(try Fixtures.contents(of: locations.catalogFileURL) == original)
            #expect(try Fixtures.projects(of: locations.catalogFileURL) == ["Current", "Only in the WAL"])
            #expect(try Fixtures.files(under: kept.url) == keptFiles)
        }
    }

    // MARK: AC17

    @Test("AC17: a damaged, a newer and an unknown copy are refused, and the catalog and its -wal are as they were")
    func refusedCopies() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let damaged = try Self.makeCopy(locations, age: Fixtures.day)
            try Fixtures.damagePage(of: damaged.url)
            let headless = try Self.makeCopy(locations, age: 2 * Fixtures.day)
            try Fixtures.damageHeader(of: headless.url)
            let empty = try Self.makeCopy(locations, age: 3 * Fixtures.day)
            try Data().write(to: empty.url)
            let newer = try Self.makeCopy(locations, age: 4 * Fixtures.day)
            let queue = try DatabaseQueue(path: newer.url.path)
            try await queue.write { db in try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')") }
            try queue.close()

            let before = try Self.files(locations)
            for (name, code) in [(damaged.name, "damagedBackup"), (headless.name, "damagedBackup"), (empty.name, "damagedBackup"),
                                 (newer.name, "incompatibleBackup"), ("catalog-2001-01-01-000000-weekly.sqlite", "backupNotFound"),
                                 ("../catalog.sqlite", "backupNotFound")] {
                let (output, json) = await Self.restore(name, locations)
                #expect(output.exitCode == 1 && json["code"] == .string(code), "\(name): \(output.standardError)")
                #expect(json["error"]?.stringValue?.contains("Nothing was changed.") == true)
                #expect(try Self.files(locations) == before, "\(name)")
            }
            #expect(await Self.restore(newer.name, locations).json["error"]?.stringValue?.contains("v999") == true)
        }
    }

    @Test("AC17: a copy from an older build is restored at its own migration, and copied before it is migrated")
    func olderCopyIsNotMigrated() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let copy = try Self.makeCopy(locations, upTo: Fixtures.previous)
            let (output, json) = await Self.restore(copy.name, locations)
            #expect(output.exitCode == 0 && json["schema"] == "older")
            #expect(json["message"]?.stringValue?.hasSuffix(" The copy is from an older version of the app. A newer version updates it when it opens it; "
                                                            + "to go on with the older version, open it with that one.") == true)
            #expect(try !Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            #expect(try Fixtures.contents(of: locations.catalogFileURL) == Fixtures.contents(of: copy.url))

            // Opened by this build. The copy restored is the newest one and still holds just this, so it serves (R6).
            #expect(try CatalogBackupTests.open(locations) == nil)
            #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            #expect(try CatalogBackups(locations).copies() == [copy])
        }
    }

    /// Code review C5: the update could rely on the old copy, which the same
    /// launch's weekly copy would then delete as the oldest.
    @Test("An old copy restored and opened by a newer version is copied again, so one from before the update stays",
          arguments: [2, 8])
    func restoredOldCopyIsCopiedAgain(newestAge: Int) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            try CatalogBackupTests.makeCopies(locations, ages: [0, 7, 14, 21].map { Double(newestAge + $0) * Fixtures.day }) { _ in .weekly }
            let old = try Self.makeCopy(locations, upTo: Fixtures.previous, age: 36 * Fixtures.day)
            let wanted = try Fixtures.contents(of: old.url)
            let restore = await Self.restore(old.name, locations)
            #expect(restore.output.exitCode == 0, "\(restore.output.standardError)")

            // A launch: the update, then the weekly check; and the weekly copies of the four weeks after it.
            #expect(try CatalogBackupTests.open(locations) == nil)
            #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            let backups = CatalogBackups(locations)
            for week in 0...4 {
                _ = backups.makeWeeklyCopyIfDue(now: Fixtures.now.addingTimeInterval(Double(week) * 7 * Fixtures.day + Double(week)))
                let before = try #require(try backups.copies().first { $0.kind == .beforeUpdate }, "week \(week)")
                #expect(before.name == CatalogBackup.name(.beforeUpdate, date: Fixtures.now))
                #expect(try Fixtures.contents(of: before.url) == wanted)
                #expect(try !Fixtures.migrations(of: before.url).contains(Fixtures.latest))
            }
        }
    }

    // MARK: AC18

    static let restoreSteps: [CatalogBackupStep] = [.stageCopy, .checkStaged, .keepReplaced, .foldInReplaced, .clearSideFiles, .swap, .swapped]

    /// Whether the library is as it was: its catalog's contents, or for one
    /// SQLite can't open, or that isn't there, its files.
    static func isPrevious(_ current: Current, at directory: URL, before: [String: Data], contents: BackupFixtures.Contents?) throws -> Bool {
        let catalog = directory.appending(path: "catalog.sqlite")
        if current == .withWAL { return try Fixtures.contents(of: catalog) == contents }
        let now = ["catalog.sqlite", "catalog.sqlite-wal"].map { try? Data(contentsOf: directory.appending(path: $0)) }
        if current == .damagedPage {
            // Leaving write-ahead logging changes two bytes of its header and nothing else.
            guard let was = before["catalog.sqlite"], let file = now[0], file.count == was.count else { return false }
            return zip(was, file).enumerated().allSatisfy { $0.element.0 == $0.element.1 || $0.offset < 100 }
        }
        return now == [before["catalog.sqlite"], before["catalog.sqlite-wal"]]
    }

    @Test("AC18: a restore that fails at any step leaves the previous catalog or the copy, complete",
          arguments: Current.allCases, restoreSteps)
    func failedRestore(current: Current, step: CatalogBackupStep) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(current, at: locations)
            let copy = try Self.makeCopy(locations)
            let before = try Self.files(locations)
            let contents = current == .withWAL ? try Fixtures.contents(of: locations.catalogFileURL) : nil
            let log = StepLog()
            let (output, json) = await CatalogBackupStep.$onStep.withValue({
                log.record($0)
                if $0 == step { throw SimulatedWriteFailures.error }
            }) { await Self.restore(copy.name, locations) }

            if step == .keepReplaced, current == .missing {
                // Nothing to keep: the step isn't taken.
                #expect(!log.steps.contains(step) && output.exitCode == 0)
            } else if step == .swapped {
                #expect(output.exitCode == 0)
                #expect(try Fixtures.contents(of: locations.catalogFileURL) == Fixtures.contents(of: copy.url))
            } else {
                #expect(log.steps.last == step)
                #expect(output.exitCode == 1 && json["code"] == "writeFailed", "\(output.standardError)")
                // True with and without a catalog before it.
                #expect(json["error"] == .string("The copy \(copy.name) could not be restored (No space left on device). The library is as it was."))
                #expect(try Self.isPrevious(current, at: locations.catalogDirectory, before: before, contents: contents))
                // The copy is there, and nothing half made or needlessly kept.
                #expect(Fixtures.backupNames(locations) == [copy.name])
                let names = try FileManager.default.contentsOfDirectory(atPath: locations.catalogDirectory.path)
                #expect(!names.contains { $0.contains("restore") }, "\(names)")
                // Tried again, it works.
                #expect(await Self.restore(copy.name, locations).output.exitCode == 0)
            }
            #expect(try step == .swapped || Fixtures.projects(of: locations.catalogFileURL) == ["From the copy"])
        }
    }

    /// A kill runs no code of ours, so what it leaves is the library's folder
    /// as it is at that moment: copied as each step begins.
    @Test("AC18: a restore killed at any step leaves the previous catalog or the copy, complete", arguments: Current.allCases)
    func interruptedRestore(current: Current) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(current, at: locations)
            let copy = try Self.makeCopy(locations)
            let before = try Self.files(locations)
            let contents = current == .withWAL ? try Fixtures.contents(of: locations.catalogFileURL) : nil
            let wanted = try Fixtures.contents(of: copy.url)
            let snapshots = locations.catalogDirectory.deletingLastPathComponent().appending(path: "snapshots")
            try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
            let (output, _) = await CatalogBackupStep.$onStep.withValue({ step in
                try FileManager.default.copyItem(at: locations.catalogDirectory, to: snapshots.appending(path: step.rawValue))
            }) { await Self.restore(copy.name, locations) }
            #expect(output.exitCode == 0, "\(output.standardError)")

            for step in Self.restoreSteps where !(step == .keepReplaced && current == .missing) {
                let killed = LibraryLocations(catalogDirectory: snapshots.appending(path: step.rawValue), previewCacheDirectory: snapshots)
                if step == .swapped {
                    #expect(try Fixtures.contents(of: killed.catalogFileURL) == wanted)
                } else if step == .swap, current == .damagedHeader || current == .missingWithWAL {
                    // The one gap: a catalog nothing can open, its -wal set aside a moment before
                    // the rename. Both files are in Backups, complete, and the catalog is as unopenable as it was.
                    #expect((try? Data(contentsOf: killed.catalogFileURL)) == before["catalog.sqlite"])
                    let kept = try #require(Fixtures.backupNames(killed).first { $0.hasSuffix("-replaced") })
                    #expect(try Data(contentsOf: CatalogBackups(killed).folder.appending(path: "\(kept)/catalog.sqlite-wal")) == before["catalog.sqlite-wal"])
                } else {
                    #expect(try Self.isPrevious(current, at: killed.catalogDirectory, before: before, contents: contents), "\(step)")
                }
                // From there the restore can be run again, over what was left.
                let result = Swift.Result { try CatalogRestore.restore(copy.name, in: CatalogBackups(killed), now: Fixtures.now) }
                #expect(throws: Never.self) { try result.get() }
                #expect(try Fixtures.contents(of: killed.catalogFileURL) == wanted, "\(step)")
                #expect(try !FileManager.default.contentsOfDirectory(atPath: killed.catalogDirectory.path).contains { $0.contains("restore") })
            }
        }
    }

    /// Security review S1: such a folder is only made by hand. The restore
    /// wrote to the file the link points to, and left the library's catalog a link to it.
    @Test("A replaced catalog that is a link to a file elsewhere isn't listed or restored, and that file isn't touched",
          arguments: [Fixtures.latest, "newer"])
    func linkedReplacedCatalog(migration: String) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let root = locations.catalogDirectory.deletingLastPathComponent()
            let elsewhere = LibraryLocations(catalogDirectory: root.appending(path: "Elsewhere"), previewCacheDirectory: root)
            try FileManager.default.createDirectory(at: elsewhere.catalogDirectory, withIntermediateDirectories: true)
            try Fixtures.writeCatalog(at: elsewhere, folded: ["Elsewhere"])
            try FileManager.default.removeItem(at: CatalogFile.side("-wal", of: elsewhere.catalogFileURL))
            if migration == "newer" { try LibraryLockFailOpenTests.addUnknownMigration("v999", at: elsewhere) }
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: elsewhere.catalogFileURL.path)
            let name = CatalogBackup.name(.replaced, date: Fixtures.now)
            let folder = CatalogBackups(locations).folder.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: folder.appending(path: "catalog.sqlite"),
                                                       withDestinationURL: elsewhere.catalogFileURL)
            let external = try Fixtures.files(under: elsewhere.catalogDirectory)
            let library = try Self.files(locations)

            let list = await CatalogBackupTests.run(["backup", "list"], locations)
            #expect(list.json["backups"]?.arrayValue?.isEmpty == true)
            let (output, json) = await Self.restore(name, locations)
            #expect(output.exitCode == 1 && json["code"] == "backupNotFound", "\(output.standardError)")

            #expect(try Fixtures.files(under: elsewhere.catalogDirectory) == external)
            let mode = try FileManager.default.attributesOfItem(atPath: elsewhere.catalogFileURL.path)[.posixPermissions] as? Int
            #expect(mode == 0o444)
            #expect(try Self.files(locations) == library)
            #expect(try FileManager.default.attributesOfItem(atPath: locations.catalogFileURL.path)[.type] as? FileAttributeType == .typeRegular)
        }
    }

    @Test("A replaced catalog whose -wal is a link is restored from what the link holds, and that file isn't touched")
    func linkedReplacedWAL() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.missing, at: locations)
            let root = locations.catalogDirectory.deletingLastPathComponent()
            let folder = CatalogBackups(locations).folder.appending(path: CatalogBackup.name(.replaced, date: Fixtures.now))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let kept = LibraryLocations(catalogDirectory: folder, previewCacheDirectory: root)
            try Fixtures.writeCatalog(at: kept, folded: ["Kept"], inWAL: ["In the WAL"])
            let wal = CatalogFile.side("-wal", of: kept.catalogFileURL), external = root.appending(path: "external-wal")
            try FileManager.default.moveItem(at: wal, to: external)
            try FileManager.default.createSymbolicLink(at: wal, withDestinationURL: external)
            let bytes = try Data(contentsOf: external)

            let (output, _) = await Self.restore(folder.lastPathComponent, locations)
            #expect(output.exitCode == 0, "\(output.standardError)")
            #expect(try Fixtures.projects(of: locations.catalogFileURL) == ["Kept", "In the WAL"])
            #expect(try Data(contentsOf: external) == bytes)
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: wal.path) == external.path)
        }
    }

    @Test("A link in the staging folder's place is removed, not followed")
    func linkedStagingFolder() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let copy = try Self.makeCopy(locations)
            let elsewhere = locations.catalogDirectory.deletingLastPathComponent().appending(path: "Elsewhere")
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            let locked = elsewhere.appending(path: "mine")
            try Data("mine".utf8).write(to: locked)
            #expect(chflags(locked.path, UInt32(UF_IMMUTABLE)) == 0)
            defer { _ = chflags(locked.path, 0) }
            try FileManager.default.createSymbolicLink(at: locations.catalogDirectory.appending(path: ".catalog.sqlite-restore"),
                                                       withDestinationURL: elsewhere)
            #expect(await Self.restore(copy.name, locations).output.exitCode == 0)
            var info = stat()
            #expect(stat(locked.path, &info) == 0 && info.st_flags & UInt32(UF_IMMUTABLE) != 0)
        }
    }

    /// Code review C3. `UF_IMMUTABLE` is the Finder's Locked box.
    @Test("A copy locked in the Finder can be restored, stays locked, and a locked file left by a restore cut short stops nothing",
          arguments: [Current.withWAL, .missing])
    func lockedCopy(current: Current) async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(current, at: locations)
            let copy = try Self.makeCopy(locations)
            #expect(chflags(copy.url.path, UInt32(UF_IMMUTABLE)) == 0)
            defer { _ = chflags(copy.url.path, 0) }
            let staging = locations.catalogDirectory.appending(path: ".catalog.sqlite-restore")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            let left = staging.appending(path: "catalog.sqlite")
            try Data("left".utf8).write(to: left)
            #expect(chflags(left.path, UInt32(UF_IMMUTABLE)) == 0)
            defer { _ = chflags(left.path, 0) }

            for _ in 0..<2 {
                let (output, _) = await Self.restore(copy.name, locations)
                #expect(output.exitCode == 0, "\(output.standardError)")
                #expect(!FileManager.default.fileExists(atPath: staging.path))
                #expect(try Fixtures.projects(of: locations.catalogFileURL) == ["From the copy"])
            }
            var info = stat()
            #expect(stat(copy.url.path, &info) == 0 && info.st_flags & UInt32(UF_IMMUTABLE) != 0)
            #expect(stat(locations.catalogFileURL.path, &info) == 0 && info.st_flags & UInt32(UF_IMMUTABLE) == 0)
            #expect(try CatalogBackupTests.open(locations) == nil)
        }
    }

    /// Code review C4: the folder takes no more renames from the swap on.
    @Test("A -wal that can't be put back after a failed swap stays in the kept folder", .enabled(if: getuid() != 0))
    func sideFileThatCannotGoBack() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.damagedHeader, at: locations)
            let library = locations.catalogDirectory
            let wal = try Data(contentsOf: CatalogFile.side("-wal", of: locations.catalogFileURL))
            let copy = try Self.makeCopy(locations)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path) }
            let (output, json) = await CatalogBackupStep.$onStep.withValue({ step in
                if step == .swap { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.path) }
            }) { await Self.restore(copy.name, locations) }
            #expect(output.exitCode == 1 && json["code"] == "writeFailed", "\(output.standardError)")
            let kept = try #require(try CatalogBackups(locations).all().first { $0.kind == .replaced })
            #expect(try Data(contentsOf: CatalogFile.side("-wal", of: kept.catalogFileURL)) == wal)
            #expect(try Data(contentsOf: kept.catalogFileURL) == Data(contentsOf: locations.catalogFileURL))
        }
    }

    // MARK: Links and readers

    @Test("A linked catalog: the file it points to is replaced with its -wal, the link stays, and the copies are in the library")
    func symlinkedCatalog() async throws {
        try await Fixtures.withLibrary { locations in
            let root = locations.catalogDirectory.deletingLastPathComponent()
            let elsewhere = LibraryLocations(catalogDirectory: root.appending(path: "Elsewhere"), previewCacheDirectory: root)
            try FileManager.default.createDirectory(at: elsewhere.catalogDirectory, withIntermediateDirectories: true)
            try Self.write(.withWAL, at: elsewhere)
            // A relative link, as `ln -s ../Elsewhere/catalog.sqlite` makes.
            try FileManager.default.createSymbolicLink(atPath: locations.catalogFileURL.path, withDestinationPath: "../Elsewhere/catalog.sqlite")
            let copy = try Self.makeCopy(locations)

            for isMissing in [false, true] {
                if isMissing { try FileManager.default.removeItem(at: elsewhere.catalogFileURL) }
                let (output, json) = await Self.restore(copy.name, locations)
                #expect(output.exitCode == 0, "\(output.standardError)")
                #expect(try FileManager.default.destinationOfSymbolicLink(atPath: locations.catalogFileURL.path) == "../Elsewhere/catalog.sqlite")
                #expect(try Fixtures.contents(of: elsewhere.catalogFileURL) == Fixtures.contents(of: copy.url))
                #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.catalogDirectory.path) == ["catalog.sqlite"])
                if !isMissing {
                    let kept = URL(fileURLWithPath: try #require(json["replaced"]?.stringValue))
                    #expect(kept.deletingLastPathComponent().path == CatalogBackups(locations).folder.path)
                    #expect(try Fixtures.projects(of: kept.appending(path: "catalog.sqlite")) == ["Current", "Only in the WAL"])
                }
            }
        }
    }

    /// A read command holds the catalog open in another process; here a
    /// connection of its own does, which SQLite treats the same.
    @Test("A restore is refused while a read is under way, which sees one catalog to its end")
    func readerBlocksRestore() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let copy = try Self.makeCopy(locations)
            let before = try Fixtures.contents(of: locations.catalogFileURL)
            let reader = try Catalog.openForReading(at: locations.catalogFileURL)
            let names = { try await reader.projectSummaries().map(\.project.name).sorted() }
            #expect(try await names() == ["Current", "Only in the WAL"])

            let (output, json) = await Self.restore(copy.name, locations)
            #expect(output.exitCode == 1 && json["code"] == "libraryLocked", "\(output.standardError)")
            #expect(json["error"]?.stringValue?.contains("Another command is reading the library") == true)
            #expect(try Fixtures.contents(of: locations.catalogFileURL) == before)
            #expect(Fixtures.backupNames(locations) == [copy.name])
            #expect(try await names() == ["Current", "Only in the WAL"])

            try reader.database.close()
            #expect(await Self.restore(copy.name, locations).output.exitCode == 0)
        }
    }

    @Test("A read that begins just before the swap sees the old catalog or an error, never the new one or a mix")
    func readerAcrossTheSwap() async throws {
        try await Fixtures.withLibrary { locations in
            try Self.write(.withWAL, at: locations)
            let copy = try Self.makeCopy(locations)
            let opened = Mutex<Catalog?>(nil)
            let (output, _) = await CatalogBackupStep.$onStep.withValue({ step in
                guard step == .swap else { return }
                let reader = try Catalog.openForReading(at: locations.catalogFileURL)
                opened.withLock { $0 = reader }
            }) { await Self.restore(copy.name, locations) }
            #expect(output.exitCode == 0, "\(output.standardError)")
            let reader = try #require(opened.withLock { $0 })
            // The app opens the new one and writes to it meanwhile.
            let catalog = try Catalog.open(at: locations.catalogFileURL)
            _ = try await catalog.createProject(name: "Since")
            // macOS's SQLite notices that the file was replaced and reads no further.
            do {
                let names = try await reader.projectSummaries().map(\.project.name).sorted()
                #expect(names == ["Current", "Only in the WAL"])
            } catch let error as DatabaseError {
                #expect(error.resultCode == .SQLITE_IOERR)
            }
            #expect(try await catalog.projectSummaries().map(\.project.name).sorted() == ["From the copy", "Since"])
            let after = try Catalog.openForReading(at: locations.catalogFileURL)
            #expect(try await after.projectSummaries().map(\.project.name).sorted() == ["From the copy", "Since"])
        }
    }
}
