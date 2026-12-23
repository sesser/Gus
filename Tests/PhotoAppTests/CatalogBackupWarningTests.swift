import Foundation
import GRDB
@testable import PhotoApp
@testable import PhotoCore
import Testing

/// The weekly check and copy as the app runs them, and what it says of a
/// damaged catalog and a copy that couldn't be made (issue #395). Making,
/// keeping and restoring copies is in PhotoCoreTests.
@MainActor
@Suite("Library backup in the app", .timeLimit(.minutes(5)))
struct CatalogBackupWarningTests {
    static func damage(copies: Int) -> DamagedCatalog {
        DamagedCatalog(problem: "Tree 5 page 5: btreeInitPage() returns error code 11", backupFolder: URL(filePath: "/L/Backups"),
                       copyCount: copies, newestCopy: copies == 0 ? nil : Date(timeIntervalSince1970: 1_797_854_400))
    }

    static let noSpace = CatalogBackupFailure(reason: .system(errno: ENOSPC), folder: URL(filePath: "/L/Backups"))
    static let date = Date(timeIntervalSince1970: 1_797_854_400).formatted(date: .abbreviated, time: .shortened)
    static let folder = URL.homeDirectory.appending(path: "Library/Application Support/X/Library")

    // MARK: AC4

    /// The copy is stopped before its first page until the test has rated a
    /// photo and read the rating back from the catalog.
    @Test("AC4: while the weekly copy is held up, the window works and a rating is saved")
    func ratingSavesDuringTheCopy() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            let (reached, reports) = AsyncStream.makeStream(of: Bool.self)
            let release = DispatchSemaphore(value: 0)
            defer { release.signal() }
            let model = library.model
            let copy = CatalogBackupStep.$onStep.withValue({ step in
                guard step == .copyPages else { return }
                reports.yield(Thread.isMainThread)
                release.wait()
            }) { Task { await model.makeWeeklyBackup(showsAlert: false) } }

            // It got that far, and not on the main thread.
            var steps = reached.makeAsyncIterator()
            #expect(await steps.next() == false)
            #expect(try CatalogBackups(library.locations).copies().isEmpty)
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { model.perform(.setRating(Rating(clamping: 4))) }
            await library.settle()
            #expect(try await library.version(id).rating == Rating(clamping: 4))
            #expect(try CatalogBackups(library.locations).copies().isEmpty)

            release.signal()
            await copy.value
            let made = try #require(try CatalogBackups(library.locations).copies().first)
            #expect(made.kind == .weekly)
            let queue = try CatalogFile.openReadOnly(made.url)
            #expect(try CatalogFile.firstProblem(in: queue) == nil)
            try queue.close()
            // A copy that is made says nothing.
            #expect(!model.activity.messages.contains { $0.title == ActivityTitle.libraryBackup })
        }
    }

    // MARK: AC12, AC14

    @Test("AC12: a damaged catalog raises the warning at each check; the library stays open and usable")
    func damageWarnsEachTime() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            await model.makeWeeklyBackup(now: Date(timeIntervalSinceNow: -8 * 24 * 3600), showsAlert: false)
            let copies = try CatalogBackups(library.locations).copies()
            try #require(copies.count == 1)
            var previous: Int?
            for _ in 1...2 {
                await CatalogBackupStep.$onStep.withValue({ step in
                    if step == .checkCatalog { throw DatabaseError(resultCode: .SQLITE_CORRUPT, message: "malformed") }
                }) { await model.makeWeeklyBackup(showsAlert: false) }
                let warnings = model.activity.messages.filter { $0.title == ActivityTitle.libraryBackup }
                // Activity keeps one row of the same words: a new one took the old one's place.
                let warning = try #require(warnings.last)
                #expect(warnings.count == 1 && warning.id != previous && warning.isWarning)
                #expect(warning.text == CatalogBackupText.damagedActivity(Self.damage(copies: 1)))
                previous = warning.id
            }
            #expect(try CatalogBackups(library.locations).copies() == copies)
            #expect(model.catalogDamage == nil)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 2))) }
            await library.settle()
            #expect(try await library.version(library.item("A.JPG").versionID).rating == Rating(clamping: 2))
        }
    }

    @Test("AC14: with Backups not writable the library is open and the warning gives the reason", .enabled(if: getuid() != 0))
    func unwritableBackupsWarn() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let folder = CatalogBackups(library.locations).folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            // Never the alert, whatever the launch: the library is fine.
            await library.model.makeWeeklyBackup(showsAlert: true)
            let warning = try #require(library.model.activity.messages.last)
            #expect(warning.isWarning && warning.title == ActivityTitle.libraryBackup)
            #expect(warning.text == "\(CatalogBackupText.noWeeklyCopy)\nPermission denied")
            #expect(library.model.catalogDamage == nil && library.model.waitingDamage == nil)
        }
    }

    // MARK: The alert waits

    @Test("The damage alert waits for what is up on the window, comes up once, and is dropped with the window")
    func alertWaits() async throws {
        try await ScratchLibrary.with([]) { library throws in
            let model = library.model
            #expect(!model.releaseDamageAlert(windowIsOpen: true, mustWait: false))
            model.waitingDamage = Self.damage(copies: 1)
            #expect(!model.releaseDamageAlert(windowIsOpen: true, mustWait: true))
            #expect(model.catalogDamage == nil && !model.isUp(.catalogDamage))
            #expect(model.releaseDamageAlert(windowIsOpen: true, mustWait: false))
            #expect(model.catalogDamage == Self.damage(copies: 1) && model.isUp(.catalogDamage) && model.dialogIsUp)
            model.catalogDamage = nil
            #expect(!model.releaseDamageAlert(windowIsOpen: true, mustWait: false))

            model.waitingDamage = Self.damage(copies: 1)
            #expect(!model.releaseDamageAlert(windowIsOpen: false, mustWait: false))
            #expect(model.waitingDamage == nil && model.catalogDamage == nil)
        }
    }

    // MARK: AC11

    /// The design's texts, filled in (§2 to §4).
    @Test("AC11: what the alerts and warnings say: damaged with copies and without, and a copy that couldn't be made")
    func texts() {
        let app = AppBranding.displayName
        let catalog = "It is the file that holds your edits, ratings and albums; your photo files aren't in it."
        let some = Self.damage(copies: 3), none = Self.damage(copies: 0)
        #expect(CatalogBackupText.damagedAtLaunch(some, libraryFolder: Self.folder)
                == "The library's catalog is damaged. \(catalog) Nothing was changed. The newest backup copy is from \(Self.date). The steps for restoring it are in \(app) Help, under Data locations.")
        #expect(CatalogBackupText.damagedAtLaunch(none, libraryFolder: Self.folder)
                == "The library's catalog is damaged, and there is no backup copy of it. \(catalog) Nothing was changed. If you have a Time Machine or other backup of this Mac, restore the folder ~/Library/Application Support/X/Library from it, then open \(app) again.")
        #expect(CatalogBackupText.noCopyBeforeUpdate(Self.noSpace)
                == "This version of \(app) needs to update the library, but it couldn't make a backup copy first (No space left on device). The library wasn't changed. Check that the disk has free space and that you can change files in /L/Backups, then open \(app) again.")

        #expect(CatalogBackupText.damagedTitle == "The library's catalog is damaged.")
        let working = "\(catalog) You can keep working, but what you do now may be lost."
        #expect(CatalogBackupText.damagedWhileOpen(some, libraryFolder: Self.folder)
                == "\(working) The newest backup copy is from \(Self.date); restoring it loses changes made since. The steps are in \(app) Help, under Data locations.")
        #expect(CatalogBackupText.damagedWhileOpen(none, libraryFolder: Self.folder)
                == "\(working) There is no backup copy to restore. If you have a Time Machine or other backup of this Mac, quit \(app) and restore the folder ~/Library/Application Support/X/Library from it.")
        #expect(CatalogBackupText.damagedActivity(some)
                == "The library's catalog is damaged, so no backup copy was made. To restore an earlier one, see \(app) Help, under Data locations.")
        #expect(CatalogBackupText.damagedActivity(none)
                == "The library's catalog is damaged, so no backup copy was made. There is no earlier one to restore.")

        #expect(CatalogBackupText.noWeeklyCopy
                == "The weekly backup copy of the library couldn't be made. It will be tried again the next time you open \(app).")
        #expect(CatalogBackupText.noWeeklyCopyReason(Self.noSpace) == "No space left on device")
        var failure = Self.noSpace
        failure.reason = .failedCheck
        #expect(CatalogBackupText.noWeeklyCopyReason(failure) == "The copy didn't pass its check")
        #expect(CatalogBackupText.noCopyBeforeUpdate(failure).contains("first (the copy didn't pass its check). The library"))
        failure.reason = .other("disk I/O error")
        #expect(CatalogBackupText.noCopyBeforeUpdate(failure).contains("(disk I/O error)"))
    }

    /// The alert itself needs a launch; its two rules are read from the source.
    @Test("The launch refusals are one alert: title, message, and a Help button for a damaged catalog only")
    func launchAlertSource() throws {
        let source = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/PhotoApp/AppLauncher.swift"), encoding: .utf8)
        #expect(source.contains("if case .damagedCatalog = refusal { HelpBookDeclaration.isDeclared() } else { false }"))
        #expect(source.contains("guard showsAlert else { exit(refusal.exitStatus) }"))
    }
}
