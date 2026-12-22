import Foundation
import GRDB
import Synchronization
import Testing
@testable import PhotoCore

/// Backup copies of the catalog (issue #395): before a migration, weekly, how
/// they are named, kept and checked, and the launches they refuse. Restoring
/// is in `CatalogRestoreTests`.
@Suite("Catalog backup copies")
struct CatalogBackupTests {
    typealias Fixtures = BackupFixtures

    static func open(_ locations: LibraryLocations, now: Date = Fixtures.now) throws -> LibraryOpening.Refusal? {
        switch try LibraryOpening.open(locations, lockTimeout: .zero, now: now) {
        case .opened(let lock, let catalog):
            try catalog.database.close()
            lock.release()
            return nil
        case .refused(let refusal):
            return refusal
        }
    }

    /// The launch's refusal gave the lock back.
    static func expectUnlocked(_ locations: LibraryLocations) {
        #expect(throws: Never.self) { try LibraryLock.acquire(locations).release() }
    }

    /// Finished copies of the catalog as it is, dated `ages` before now, with
    /// contents of their own (a project named after its age).
    static func makeCopies(_ locations: LibraryLocations, ages: [TimeInterval],
                           kind: (Int) -> CatalogBackup.Kind = { $0.isMultiple(of: 2) ? .weekly : .beforeUpdate }) throws {
        let folder = CatalogBackups(locations).folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, age) in ages.enumerated() {
            let date = Fixtures.now.addingTimeInterval(-age)
            let url = folder.appending(path: CatalogBackup.name(kind(index), date: date))
            let queue = try DatabaseQueue(path: url.path)
            try CatalogSchema.migrator.migrate(queue)
            try Fixtures.addProjects(["Copy \(index)"], to: queue)
            try queue.close()
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
    }

    // MARK: Before a migration (AC1, AC2)

    @Test("AC1: the launch copies an older catalog, the -wal's changes included, before it migrates it")
    func launchCopiesBeforeMigrating() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, folded: ["One"], inWAL: ["Two", "Three"])
            // The rows really are only in the -wal: the file alone lacks them.
            let walSize = CatalogFile.size(CatalogFile.side("-wal", of: locations.catalogFileURL)) ?? 0
            #expect(walSize > 0)
            let before = try Fixtures.contents(of: locations.catalogFileURL)

            #expect(try Self.open(locations) == nil)

            let names = Fixtures.backupNames(locations)
            #expect(names == [CatalogBackup.name(.beforeUpdate, date: Fixtures.now)])
            let copy = CatalogBackups(locations).folder.appending(path: try #require(names.first))
            #expect(try Fixtures.integrity(of: copy) == "ok")
            #expect(try Fixtures.contents(of: copy) == before)
            #expect(try Fixtures.projects(of: copy) == ["One", "Two", "Three"])
            #expect(try !Fixtures.migrations(of: copy).contains(Fixtures.latest))
            #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            #expect(try Fixtures.projects(of: locations.catalogFileURL) == ["One", "Two", "Three"])
        }
    }

    @Test("AC1: photocli rate copies an older catalog before it migrates it")
    func commandCopiesBeforeMigrating() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, folded: ["One"], inWAL: ["Two"])
            let before = try Fixtures.contents(of: locations.catalogFileURL)
            // The version isn't there: the command opens, and so migrates, the catalog before it says so.
            let (output, json) = await Self.run(["rate", "--version", "1", "--rating", "3"], locations)
            #expect(output.exitCode == 1 && json["code"] == "versionNotFound", "\(output.standardError)")

            let copies = try CatalogBackups(locations).copies()
            #expect(copies.map(\.kind) == [.beforeUpdate])
            #expect(try Fixtures.contents(of: try #require(copies.first).url) == before)
            #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
        }
    }

    static func run(_ arguments: [String], _ locations: LibraryLocations) async -> (output: CommandLineInterface.Output, json: JSONValue) {
        let root = locations.catalogDirectory.deletingLastPathComponent()
        let output = await CommandLineInterface(environment: .hermetic(currentDirectory: root))
            .run(arguments + ["--library-root", root.path])
        let text = output.exitCode == 0 ? output.standardOutput : output.standardError
        return (output, (try? JSONValue.parse(text)) ?? .null)
    }

    @Test("AC2: a new library gets no copy, nor does one whose creation was cut short")
    func newLibraryGetsNoCopy() async throws {
        try await Fixtures.withLibrary { locations throws in
            #expect(try Self.open(locations) == nil)
            #expect(!FileManager.default.fileExists(atPath: CatalogBackups(locations).folder.path))
        }
        for tables in [false, true] {
            try await Fixtures.withLibrary { locations in
                if tables {
                    // A database with a header and nothing in it.
                    let queue = try DatabaseQueue(path: locations.catalogFileURL.path)
                    try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA journal_mode = WAL") }
                    try queue.close()
                } else {
                    try Data().write(to: locations.catalogFileURL)
                }
                #expect(try Self.open(locations) == nil)
                #expect(!FileManager.default.fileExists(atPath: CatalogBackups(locations).folder.path))
            }
        }
    }

    @Test("AC2: read commands and --dry-run make no copy and no Backups folder")
    func readsMakeNoCopy() async throws {
        for migration in [Fixtures.previous, Fixtures.latest] {
            try await Fixtures.withLibrary { locations in
                try Fixtures.writeCatalog(at: locations, upTo: migration)
                for arguments in [["query", "projects"], ["query", "images"], ["mask", "list", "--version", "1"], ["backup", "list"],
                                  ["develop", "--version", "1", "--set", "exposure.ev=1", "--dry-run"]] {
                    _ = await Self.run(arguments, locations)
                }
                #expect(!FileManager.default.fileExists(atPath: CatalogBackups(locations).folder.path))
                #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(migration))
            }
        }
    }

    // MARK: Weekly (AC3)

    /// Ages of the newest copy (nil for none) and whether a copy is due.
    static let ages: [(age: TimeInterval?, isDue: Bool)] = [
        (nil, true), (7 * Fixtures.day + 1, true), (-Fixtures.hour, true), (-400 * Fixtures.day, true),
        (6 * Fixtures.day + 23 * Fixtures.hour, false), (7 * Fixtures.day, false), (0, false),
    ]

    @Test("AC3: a weekly copy is made when there is none, or the newest is over 7 days old or in the future", arguments: ages)
    func weeklyCopyWhenDue(age: TimeInterval?, isDue: Bool) async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, inWAL: ["Late"])
            if let age { try Self.makeCopies(locations, ages: [age]) }
            let before = Fixtures.backupNames(locations)
            let log = StepLog()
            let outcome = CatalogBackupStep.$onStep.withValue({ log.record($0) }) {
                CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now)
            }
            if isDue {
                guard case .made(let copy) = outcome else { Issue.record("\(outcome)"); return }
                #expect(copy.kind == .weekly && copy.date == Fixtures.now)
                #expect(try Fixtures.contents(of: copy.url) == Fixtures.contents(of: locations.catalogFileURL))
                #expect(log.steps.contains(.checkCatalog))
                #expect(Fixtures.backupNames(locations).count == before.count + 1)
            } else {
                #expect(outcome == .notDue)
                // No check, no copy: nothing at all was begun (R9).
                #expect(log.steps.isEmpty)
                #expect(Fixtures.backupNames(locations) == before)
            }
        }
    }

    @Test("AC3: opening an up-to-date catalog and photocli writes make no weekly copy and run no check", arguments: ages)
    func writesMakeNoWeeklyCopy(age: TimeInterval?, isDue: Bool) async throws {
        try await CommandTests.withLibrary { library in
            if let age { try Self.makeCopies(library.locations, ages: [age]) }
            let before = Fixtures.backupNames(library.locations)
            let log = StepLog()
            await CatalogBackupStep.$onStep.withValue({ log.record($0) }) {
                let rate = await library.run("rate", "--version", String(library.versionIDs[0]), "--rating", "3")
                #expect(rate.output.exitCode == 0, "\(rate.output.standardError)")
                #expect(throws: Never.self) { try Self.open(library.locations) }
            }
            #expect(log.steps.isEmpty)
            #expect(Fixtures.backupNames(library.locations) == before)
        }
    }

    // MARK: Unfinished copies, files (AC5, AC6)

    /// What a kill at `step` leaves: `Backups` as it is when the step begins.
    static func interruptedCopy(_ locations: LibraryLocations, at step: CatalogBackupStep, now: Date) throws {
        let folder = CatalogBackups(locations).folder
        let left = folder.deletingLastPathComponent().appending(path: "left-behind")
        _ = CatalogBackupStep.$onStep.withValue({ current in
            guard current == step else { return }
            try FileManager.default.copyItem(at: folder, to: left)
            throw InjectedFailure()
        }) { CatalogBackups(locations).makeWeeklyCopyIfDue(now: now) }
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: left, to: folder)
    }

    @Test("AC5: a copy cut short is not listed or restored, and is gone after the next launch's", arguments: [
        CatalogBackupStep.copyPages, .checkCopy, .finishCopy,
    ])
    func interruptedCopyIsNoCopy(step: CatalogBackupStep) async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            try Self.interruptedCopy(locations, at: step, now: Fixtures.now)
            let left = Fixtures.backupNames(locations)
            let partial = try #require(left.first)
            #expect(left.count == 1 && partial.hasPrefix(".") && partial.hasSuffix(".partial"), "\(left)")

            let list = await Self.run(["backup", "list"], locations)
            #expect(list.json["backups"]?.arrayValue?.isEmpty == true)
            let restore = await Self.run(["backup", "restore", partial], locations)
            #expect(restore.json["code"] == "backupNotFound")
            #expect(CatalogBackups(locations).isWeeklyCopyDue(now: Fixtures.now))

            guard case .made(let copy) = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now) else {
                Issue.record("No copy at the next launch")
                return
            }
            #expect(Fixtures.backupNames(locations) == [copy.name])
            #expect(try Fixtures.integrity(of: copy.url) == "ok")
        }
    }

    @Test("AC5: a copy that fails leaves nothing behind")
    func failedCopyLeavesNothing() async throws {
        for step in [CatalogBackupStep.copyPages, .checkCopy, .finishCopy] {
            try await Fixtures.withLibrary { locations in
                try Fixtures.writeCatalog(at: locations)
                let outcome = CatalogBackupStep.$onStep.withValue({ if $0 == step { throw SimulatedWriteFailures.error } }) {
                    CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now)
                }
                #expect(outcome == .failed(CatalogBackupFailure(reason: .system(errno: ENOSPC), folder: CatalogBackups(locations).folder)))
                #expect(Fixtures.backupNames(locations).isEmpty)
            }
        }
    }

    @Test("AC6: a copy opened alone elsewhere, in a folder that can't be written, passes the check; no name has a brand value")
    func copyIsSelfContained() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, inWAL: ["Late"])
            #expect(try Self.open(locations) == nil)
            _ = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now.addingTimeInterval(8 * Fixtures.day))
            _ = await Self.run(["backup", "restore", CatalogBackup.name(.beforeUpdate, date: Fixtures.now)], locations)
            #expect(try CatalogBackups(locations).all().map(\.kind).sorted { $0.rawValue < $1.rawValue }
                    == [.beforeUpdate, .replaced, .weekly])

            let elsewhere = locations.catalogDirectory.deletingLastPathComponent().appending(path: "Elsewhere")
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            for copy in try CatalogBackups(locations).copies() {
                let alone = elsewhere.appending(path: copy.name)
                try FileManager.default.copyItem(at: copy.url, to: alone)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: elsewhere.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: elsewhere.path) }
            for name in try FileManager.default.contentsOfDirectory(atPath: elsewhere.path) {
                #expect(try Fixtures.integrity(of: elsewhere.appending(path: name)) == "ok")
            }

            for path in try FileManager.default.subpathsOfDirectory(atPath: locations.catalogDirectory.path) {
                #expect(BrandScanner.current.hits(in: path, file: path).isEmpty, "\(path)")
            }
        }
    }

    // MARK: How many (AC7, AC8)

    @Test("AC7: a sixth copy removes only the oldest, and nothing the app didn't make")
    func keepsTheNewestFive() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            try Self.makeCopies(locations, ages: [8, 9, 10, 11, 12].map { $0 * Fixtures.day })
            let folder = CatalogBackups(locations).folder
            // Files of a person's own, some nearly named like ours, and a folder named like a copy.
            let foreign = ["notes.txt", "catalog.sqlite", "catalog-2020-01-01-000000-weekly copy.sqlite", "catalog-2020-01-01-weekly.sqlite",
                           "catalog-2020-01-01-000000-monthly.sqlite", ".catalog-mine.partial"]
            for name in foreign { try Data("mine".utf8).write(to: folder.appending(path: name)) }
            let folderNamedLikeACopy = "catalog-2020-01-01-000000-weekly.sqlite"
            try FileManager.default.createDirectory(at: folder.appending(path: folderNamedLikeACopy), withIntermediateDirectories: false)
            let before = Set(Fixtures.backupNames(locations))
            let oldest = try #require(try CatalogBackups(locations).copies().last)

            // The sixth fails, at each step: all 5 stay.
            for step in [CatalogBackupStep.checkCatalog, .createFile, .copyPages, .checkCopy, .finishCopy] {
                let outcome = CatalogBackupStep.$onStep.withValue({ if $0 == step { throw InjectedFailure() } }) {
                    CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now)
                }
                guard case .failed = outcome else { Issue.record("\(outcome)"); continue }
                #expect(Set(Fixtures.backupNames(locations)) == before)
            }

            guard case .made(let copy) = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now) else {
                Issue.record("No copy")
                return
            }
            #expect(Set(Fixtures.backupNames(locations)) == before.subtracting([oldest.name]).union([copy.name]))
            #expect(try CatalogBackups(locations).copies().count == CatalogBackups.keptCopies)
        }
    }

    struct AlwaysFails: Error {}

    @Test("AC8: a migration that fails at every launch uses up one copy, not all of them")
    func failingMigrationKeepsTheCopies() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, inWAL: ["Late"])
            try Self.makeCopies(locations, ages: [1, 2, 3, 4, 5].map { $0 * Fixtures.day })
            let earlier = try CatalogBackups(locations).copies()
            let contents = try Fixtures.contents(of: locations.catalogFileURL)
            let failing = [CatalogSchema.ExtraMigration(identifier: "v999") { _ in throw AlwaysFails() }]
            var after: [String] = []
            for attempt in 0..<10 {
                CatalogSchema.$extraMigrations.withValue(failing) {
                    #expect(throws: AlwaysFails.self) {
                        try Self.open(locations, now: Fixtures.now.addingTimeInterval(Double(attempt) * Fixtures.hour))
                    }
                }
                Self.expectUnlocked(locations)
                if attempt == 0 {
                    after = Fixtures.backupNames(locations)
                    let own = CatalogBackup.name(.beforeUpdate, date: Fixtures.now)
                    #expect(Set(after) == Set(earlier.prefix(4).map(\.name) + [own]))
                    #expect(try Fixtures.contents(of: CatalogBackups(locations).folder.appending(path: own)) == contents)
                }
                #expect(Fixtures.backupNames(locations) == after, "attempt \(attempt)")
            }
            // A change to the catalog, and the next attempt copies it again.
            try Fixtures.addProjects(["Since"], at: locations)
            CatalogSchema.$extraMigrations.withValue(failing) {
                #expect(throws: AlwaysFails.self) { try Self.open(locations, now: Fixtures.now.addingTimeInterval(20 * Fixtures.hour)) }
            }
            let newest = try #require(try CatalogBackups(locations).copies().first)
            #expect(try Fixtures.projects(of: newest.url) == ["Folded", "Late", "Since"])
        }
    }

    /// Code review C2: the copy a retry relies on isn't hidden by one made
    /// while the clock was ahead, weekly or of another catalog before an update.
    @Test("AC8: nor with a copy dated in the future", arguments: [CatalogBackup.Kind.weekly, .beforeUpdate])
    func failingMigrationWithAFutureCopy(kind: CatalogBackup.Kind) async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            try Self.makeCopies(locations, ages: [-30, 1, 2, 3, 4].map { $0 * Fixtures.day }) { $0 == 0 ? kind : .weekly }
            let earlier = try CatalogBackups(locations).copies()
            let failing = [CatalogSchema.ExtraMigration(identifier: "v999") { _ in throw AlwaysFails() }]
            for attempt in 0..<10 {
                CatalogSchema.$extraMigrations.withValue(failing) {
                    #expect(throws: AlwaysFails.self) {
                        try Self.open(locations, now: Fixtures.now.addingTimeInterval(Double(attempt) * Fixtures.hour))
                    }
                }
                #expect(Set(Fixtures.backupNames(locations))
                        == Set(earlier.prefix(4).map(\.name) + [CatalogBackup.name(.beforeUpdate, date: Fixtures.now)]), "attempt \(attempt)")
            }
        }
    }

    /// Code review C1.
    @Test("With the clock behind the 5 copies' dates, the copy just made stays: before an update, and weekly")
    func newCopyIsNeverPruned() async throws {
        for migration in [Fixtures.previous, Fixtures.latest] {
            try await Fixtures.withLibrary { locations in
                try Fixtures.writeCatalog(at: locations, upTo: migration, inWAL: ["Late"])
                try Self.makeCopies(locations, ages: [-1, -2, -3, -4, -5].map { $0 * Fixtures.day })
                let before = try Fixtures.contents(of: locations.catalogFileURL)
                let later = try CatalogBackups(locations).copies()
                let kind: CatalogBackup.Kind
                if migration == Fixtures.previous {
                    kind = .beforeUpdate
                    #expect(try Self.open(locations) == nil)
                    #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
                } else {
                    kind = .weekly
                    guard case .made(let copy) = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now) else {
                        Issue.record("No copy")
                        return
                    }
                    #expect(copy.size > 0)
                }
                let made = try #require(try CatalogBackups(locations).copies().last)
                #expect(made.name == CatalogBackup.name(kind, date: Fixtures.now))
                #expect(try Fixtures.contents(of: made.url) == before)
                #expect(try CatalogBackups(locations).copies() == Array(later.prefix(4)) + [made])
            }
        }
    }

    @Test("R6: a retry relies on the copy with a full disk, but not on one that has been damaged since, nor on a weekly one")
    func retryReliesOnASoundCopy() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            // A weekly copy of the very same catalog doesn't stand in for the copy before the update.
            _ = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now.addingTimeInterval(-Fixtures.hour))
            let failing = [CatalogSchema.ExtraMigration(identifier: "v999") { _ in throw AlwaysFails() }]
            func attempt(_ now: Date, step: (@Sendable (CatalogBackupStep) throws -> Void)? = nil) {
                CatalogSchema.$extraMigrations.withValue(failing) {
                    CatalogBackupStep.$onStep.withValue(step) {
                        #expect(throws: AlwaysFails.self) { try Self.open(locations, now: now) }
                    }
                }
            }
            attempt(Fixtures.now)
            #expect(try CatalogBackups(locations).copies().map(\.kind) == [.beforeUpdate, .weekly])
            attempt(Fixtures.now.addingTimeInterval(1)) { if $0 == .createFile { throw SimulatedWriteFailures.error } }
            #expect(try CatalogBackups(locations).copies().count == 2)

            let copy = try #require(try CatalogBackups(locations).copies().first)
            try Fixtures.damagePage(of: copy.url)
            try FileManager.default.setAttributes([.modificationDate: copy.date], ofItemAtPath: copy.url.path)
            attempt(Fixtures.now.addingTimeInterval(2))
            #expect(try CatalogBackups(locations).copies().map(\.kind) == [.beforeUpdate, .beforeUpdate, .weekly])

            // Damage the comparison doesn't meet, in an index: only the check finds it (code review C7).
            let second = try #require(try CatalogBackups(locations).copies().first)
            try Fixtures.damagePage(of: second.url, name: "image_on_sortDate")
            try FileManager.default.setAttributes([.modificationDate: second.date], ofItemAtPath: second.url.path)
            let catalog = try CatalogFile.openReadOnly(locations.catalogFileURL)
            #expect(try CatalogFile.holdsTheSame(catalog, as: second.url))
            try catalog.close()
            attempt(Fixtures.now.addingTimeInterval(3))
            #expect(try CatalogBackups(locations).copies().map(\.kind) == [.beforeUpdate, .beforeUpdate, .beforeUpdate, .weekly])
        }
    }

    /// Code review C6: copies on another disk, by a link in place of the folder.
    @Test("Backups may be a link to a folder: copies are listed, counted, pruned and restored through it")
    func linkedFolder() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, folded: ["Before"])
            let elsewhere = locations.catalogDirectory.deletingLastPathComponent().appending(path: "Elsewhere")
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            let backups = CatalogBackups(locations)
            try FileManager.default.createSymbolicLink(atPath: backups.folder.path, withDestinationPath: "../Elsewhere")
            try Self.makeCopies(locations, ages: [8, 9, 10, 11, 12].map { $0 * Fixtures.day })
            let earlier = try backups.copies()
            #expect(earlier.count == 5)

            #expect(try Self.open(locations) == nil)
            #expect(backups.makeWeeklyCopyIfDue(now: Fixtures.now) == .notDue)
            let own = CatalogBackup.name(.beforeUpdate, date: Fixtures.now)
            #expect(try backups.copies().map(\.name) == [own] + earlier.prefix(4).map(\.name))
            #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).count == 5)

            #expect(await Self.run(["backup", "list"], locations).json["backups"]?.arrayValue?.count == 5)
            let restore = await Self.run(["backup", "restore", own], locations)
            #expect(restore.output.exitCode == 0, "\(restore.output.standardError)")
            #expect(try Fixtures.projects(of: locations.catalogFileURL) == ["Before"])
            #expect(try backups.all().map(\.kind).filter { $0 == .replaced }.count == 1)
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: backups.folder.path) == "../Elsewhere")

            try Fixtures.damageHeader(of: locations.catalogFileURL)
            guard case .damagedCatalog(let damage)? = try Self.open(locations) else { Issue.record("Not refused"); return }
            #expect(damage.copyCount == 5)
        }
    }

    // MARK: Refusals (AC9, AC10, AC13)

    @Test("AC9, AC10: a damaged catalog is refused, unchanged, with nothing copied and the lock given back", arguments: [
        (false, true), (false, false), (true, true), (true, false),
    ])
    func damagedCatalogIsRefused(headerGone: Bool, hasCopies: Bool) async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous)
            try headerGone ? Fixtures.damageHeader(of: locations.catalogFileURL) : Fixtures.damagePage(of: locations.catalogFileURL)
            if hasCopies { try Self.makeCopies(locations, ages: [1, 2, 3].map { $0 * Fixtures.day }) }
            let bytes = try Data(contentsOf: locations.catalogFileURL)
            let names = Fixtures.backupNames(locations)

            guard case .damagedCatalog(let damage)? = try Self.open(locations) else {
                Issue.record("Not refused as damaged")
                return
            }
            #expect(damage.copyCount == (hasCopies ? 3 : 0))
            #expect(damage.newestCopy == (hasCopies ? Fixtures.now.addingTimeInterval(-Fixtures.day) : nil))
            #expect(!damage.problem.isEmpty && !damage.problem.contains("***"), "\(damage.problem)")
            let refusal = LibraryOpening.Refusal.damagedCatalog(damage)
            #expect(refusal.exitStatus == 66)
            let line = refusal.diagnostic(libraryPath: "/L")
            #expect(line == "Refusing to open the library at /L: its catalog is damaged (\(damage.problem)); "
                    + "\(damage.copyCount) backup copies in \(CatalogBackups(locations).folder.path). Nothing was changed; quitting.")
            Self.expectUnlocked(locations)

            let (output, json) = await Self.run(["rate", "--version", "1", "--rating", "3"], locations)
            #expect(output.exitCode == 1 && json["code"] == "damagedCatalog")
            #expect(json["error"]?.stringValue?.contains("Nothing was changed") == true)

            #expect(try Data(contentsOf: locations.catalogFileURL) == bytes)
            #expect(Fixtures.backupNames(locations) == names)
        }
    }

    @Test("AC9: a damaged catalog's uncheckpointed -wal is unchanged too")
    func refusalLeavesTheWAL() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, inWAL: ["Late"])
            // The check fails (as for a damaged page), with changes in the -wal.
            let before = try Fixtures.files(under: locations.catalogDirectory).filter { !$0.key.hasSuffix("-shm") }
            let refusal = try CatalogBackupStep.$onStep.withValue({ step in
                if step == .checkCatalog { throw DatabaseError(resultCode: .SQLITE_CORRUPT, message: "malformed") }
            }) { try Self.open(locations) }
            guard case .damagedCatalog? = refusal else { Issue.record("\(String(describing: refusal))"); return }
            let after = try Fixtures.files(under: locations.catalogDirectory).filter { !$0.key.hasSuffix("-shm") }
            #expect(after.filter { $0.key != LibraryLock.fileName } == before)
        }
    }

    @Test("R8: a damaged catalog that needs no migration is refused when SQLite can't read it, and opens otherwise")
    func currentDamagedCatalog() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            try Fixtures.damagePage(of: locations.catalogFileURL)
            // R9: no check at an ordinary launch, so nothing finds it.
            #expect(try Self.open(locations) == nil)
            // A new one: the header has to be gone from the file with no page 1 left in a -wal, which SQLite would read instead.
            try Fixtures.writeCatalog(at: locations)
            try Fixtures.damageHeader(of: locations.catalogFileURL)
            let refusal = try Self.open(locations)
            guard case .damagedCatalog? = refusal else { Issue.record("\(String(describing: refusal))"); return }
        }
    }

    @Test("An empty catalog file is refused as damaged when there are copies (design EQ3)")
    func emptyFileWithCopies() async throws {
        try await Fixtures.withLibrary { locations in
            try Data().write(to: locations.catalogFileURL)
            try Self.makeCopies(locations, ages: [Fixtures.day])
            guard case .damagedCatalog(let damage)? = try Self.open(locations) else { Issue.record("Not refused"); return }
            #expect(damage.problem == "the file is empty" && damage.copyCount == 1)
            #expect(CatalogFile.size(locations.catalogFileURL) == 0)
        }
    }

    @Test("A newer catalog is still refused first, without a check, damaged or not")
    func newerCatalogComesFirst() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous)
            try LibraryLockFailOpenTests.addUnknownMigration("v999", at: locations)
            try Fixtures.damagePage(of: locations.catalogFileURL)
            let log = StepLog()
            let refusal = try CatalogBackupStep.$onStep.withValue({ log.record($0) }) { try Self.open(locations) }
            #expect(refusal == .incompatibleCatalog(.newer(unknownMigrations: ["v999"])))
            #expect(log.steps.isEmpty)
        }
    }

    @Test("A catalog that can't be read for another reason is not called damaged", .enabled(if: getuid() != 0))
    func unreadableIsNotDamaged() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locations.catalogFileURL.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locations.catalogFileURL.path) }
            #expect(throws: DatabaseError.self) { try Self.open(locations) }
        }
    }

    /// Root ignores the folder's mode bits.
    @Test("AC13: with Backups not writable the update is refused with the reason, and goes on once it is", .enabled(if: getuid() != 0))
    func unwritableBackupsRefuseTheUpdate() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, inWAL: ["Late"])
            let folder = CatalogBackups(locations).folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }

            let refusal = try #require(try Self.open(locations))
            #expect(refusal == .backupFailed(CatalogBackupFailure(reason: .system(errno: EACCES), folder: folder)))
            #expect(refusal.exitStatus == 74)
            #expect(refusal.diagnostic(libraryPath: "/L") == "Refusing to open the library at /L: a backup copy could not be made "
                    + "before updating its catalog (Permission denied). Nothing was changed; quitting.")
            Self.expectUnlocked(locations)
            #expect(try !Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            let (output, json) = await Self.run(["rate", "--version", "1", "--rating", "3"], locations)
            #expect(output.exitCode == 1 && json["code"] == "backupFailed")
            #expect(json["error"]?.stringValue?.contains("(Permission denied)") == true
                    && json["error"]?.stringValue?.contains(folder.path) == true)

            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            #expect(try Self.open(locations) == nil)
            #expect(try Fixtures.migrations(of: locations.catalogFileURL).contains(Fixtures.latest))
            #expect(try CatalogBackups(locations).copies().count == 1)
        }
    }

    @Test("A failure names the folder there is: the library's when Backups can't be made", .enabled(if: getuid() != 0))
    func failureNamesTheFolderThereIs() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            let library = locations.catalogDirectory
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path) }
            guard case .failed(let failure) = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now) else {
                Issue.record("Not failed")
                return
            }
            #expect(failure.reasonText == "Permission denied")
            #expect(failure.folder.path == library.path)
        }
    }

    // MARK: Weekly check of a damaged catalog (AC12, PhotoCore's half)

    @Test("AC12: the weekly check finds the damage at each launch and leaves the copies alone")
    func weeklyCheckFindsDamage() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations)
            try Fixtures.damagePage(of: locations.catalogFileURL)
            try Self.makeCopies(locations, ages: [8, 9, 10, 11, 12].map { $0 * Fixtures.day })
            let before = try Fixtures.files(under: CatalogBackups(locations).folder)
            for _ in 0..<2 {
                #expect(try Self.open(locations) == nil)
                guard case .damaged(let damage) = CatalogBackups(locations).makeWeeklyCopyIfDue(now: Fixtures.now) else {
                    Issue.record("Not found")
                    return
                }
                #expect(damage.copyCount == 5)
                #expect(try Fixtures.files(under: CatalogBackups(locations).folder) == before)
            }
        }
    }

    // MARK: Names and dates

    @Test("Names give the kind and the date back, and nothing else is taken for one")
    func names() throws {
        for kind in CatalogBackup.Kind.allCases {
            for number in [1, 2, 13] {
                let name = CatalogBackup.name(kind, date: Fixtures.now, number: number)
                let parsed = try #require(CatalogBackup.parse(name))
                #expect(parsed == (kind, Fixtures.now, number), "\(name)")
                #expect(CatalogBackup.isPartial(CatalogBackup.partialName(name)))
                #expect(!CatalogBackup.isPartial(name) && CatalogBackup.parse(CatalogBackup.partialName(name)) == nil)
            }
        }
        #expect(CatalogBackup.name(.replaced, date: Fixtures.now).hasSuffix("-replaced"))
        #expect(CatalogBackup.parse("catalog-2026-12-21-143005-replaced.sqlite") == nil)
        #expect(CatalogBackup.parse("catalog-2026-12-21-143005-weekly") == nil)
        #expect(CatalogBackup.parse("catalog-2026-13-41-143005-weekly.sqlite") == nil)
    }

    @Test("A copy's date is its file's while that agrees with its name in some time zone, else its name's")
    func dates() {
        let named = Fixtures.now
        #expect(CatalogBackup.date(named: named, modified: named.addingTimeInterval(9 * Fixtures.hour)) == named.addingTimeInterval(9 * Fixtures.hour))
        #expect(CatalogBackup.date(named: named, modified: named.addingTimeInterval(40 * Fixtures.day)) == named)
        #expect(CatalogBackup.date(named: named, modified: nil) == named)
    }

    @Test("Two copies of the same second get names of their own, newest first")
    func sameSecond() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous)
            for index in 0..<3 {
                #expect(try Self.open(locations) == nil)
                try Fixtures.writeCatalog(at: locations, upTo: Fixtures.previous, folded: ["Again \(index)"])
            }
            let stem = String(CatalogBackup.name(.beforeUpdate, date: Fixtures.now).dropLast("-before-update.sqlite".count))
            #expect(try CatalogBackups(locations).copies().map(\.name)
                    == ["\(stem)-3-before-update.sqlite", "\(stem)-2-before-update.sqlite", "\(stem)-before-update.sqlite"])
        }
    }

    @Test("SQLite's and Foundation's errors become the system's reason")
    func reasons() {
        typealias Reason = CatalogBackupFailure.Reason
        #expect(Reason(DatabaseError(resultCode: .SQLITE_FULL)).text == "No space left on device")
        #expect(Reason(DatabaseError(resultCode: .SQLITE_READONLY)).text == "Read-only file system")
        #expect(Reason(CocoaError(.fileWriteNoPermission, userInfo: [NSUnderlyingErrorKey: POSIXError(.EACCES)])).text == "Permission denied")
        #expect(Reason(DatabaseError(resultCode: .SQLITE_IOERR, message: "disk I/O error.")).text == "disk I/O error")
        #expect(Reason.failedCheck.text == "the copy didn't pass its check")
    }

    /// A hot rollback journal (a crash while a pasted copy was still in that
    /// mode) can only be played back by a writer: it must not refuse the
    /// catalog, nor call it damaged.
    @Test("A catalog left with a rollback journal by a crash is recovered, then opened")
    func hotJournal() async throws {
        try await Fixtures.withLibrary { locations in
            try Fixtures.writeCatalog(at: locations, folded: ["Before"])
            try CatalogFile.foldInWAL(locations.catalogFileURL)
            let before = try Fixtures.contents(of: locations.catalogFileURL)
            let crashed = locations.catalogDirectory.deletingLastPathComponent().appending(path: "crashed.sqlite")
            let queue = try DatabaseQueue(path: locations.catalogFileURL.path)
            try queue.writeWithoutTransaction { db in
                // A cache of a few pages, so the transaction reaches the file before it commits.
                try db.execute(sql: "PRAGMA cache_size = 5")
                try db.beginTransaction()
                for index in 0..<2000 {
                    try db.execute(sql: "INSERT INTO project (uuid, name, createdAt) VALUES (?, ?, ?)",
                                   arguments: ["u\(index)", String(repeating: "x", count: 200), Fixtures.now])
                }
                for suffix in ["", "-journal"] {
                    try FileManager.default.copyItem(at: CatalogFile.side(suffix, of: locations.catalogFileURL),
                                                     to: CatalogFile.side(suffix, of: crashed))
                }
                try db.rollback()
            }
            try queue.close()
            for suffix in ["", "-journal"] {
                try? FileManager.default.removeItem(at: CatalogFile.side(suffix, of: locations.catalogFileURL))
                try FileManager.default.moveItem(at: CatalogFile.side(suffix, of: crashed),
                                                 to: CatalogFile.side(suffix, of: locations.catalogFileURL))
            }
            #expect(try Self.open(locations) == nil)
            #expect(try Fixtures.contents(of: locations.catalogFileURL) == before)
        }
    }
}
