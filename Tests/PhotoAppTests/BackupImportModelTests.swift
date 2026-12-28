import Foundation
@testable import PhotoApp
@testable import PhotoCore
import PhotoFixtures
@testable import PhotoUI
import Testing

/// The import window's model with a backup folder (issue #97), in the library
/// app and as the standalone importer.
///
/// Inside `CardImportModelTests` so that the two run one test at a time
/// together: both have a test that sets the process's `QuitGuard.allowsQuit`,
/// and while it is set no import shows its end.
extension CardImportModelTests {
@Suite("Card import model: backup folder", .serialized, .timeLimit(.minutes(2)))
@MainActor
struct BackupImportModelTests {
    @MainActor
    final class Setup {
        let library: ScratchLibrary
        let model: CardImportModel
        let defaults = MemoryDefaults()
        let card: URL, backup: URL, elsewhere: URL
        var photos: URL { model.destination }

        init(_ library: ScratchLibrary, copiesOnly: Bool, photos: [String]) async throws {
            self.library = library
            card = library.root.appending(path: "Card", directoryHint: .isDirectory)
            backup = library.root.appending(path: "Backup", directoryHint: .isDirectory)
            elsewhere = library.root.appending(path: "Elsewhere", directoryHint: .isDirectory)
            for folder in [card, backup] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            for (index, name) in photos.enumerated() {
                try SyntheticImages.writeJPEG(to: card.appending(path: name), width: 64, height: 48, seed: UInt64(index + 1),
                                              exif: .init(dateTimeOriginal: "2024:05:01 10:00:00"))
            }
            model = CardImportModel(metadataReader: ImageIOMetadataReader(), presets: library.catalog, defaults: defaults)
            if !copiesOnly { model.library = library.model }
            model.destination = library.root.appending(path: "Imported", directoryHint: .isDirectory)
            model.source = ImportSource.describe(card)
            await waitUntil { !self.model.isScanning }
        }

        func turnOn() async {
            model.backupFolder = backup
            model.makesBackup = true
            await model.backupTask?.value
        }

        /// Presses Import, and Import Anyway: everything here is on one disk.
        func run() async {
            model.startImport()
            await waitUntil { self.model.backupAlert != nil }
            model.backupAlert = nil
            await waitUntil { !self.model.isCheckingBackup }
            model.startBackupImport(acceptsSharedDisk: true)
            await waitUntil { self.model.showsImportSummary || self.model.pendingDeletion != nil }
        }

        /// Closes the summary and waits for the scan that follows an import.
        func close() async {
            model.showsImportSummary = false
            await waitUntil { !self.model.isScanning }
            await model.backupTask?.value
        }

        func names(_ folder: URL) -> [String] {
            (FileManager.default.enumerator(atPath: folder.path)?.allObjects ?? []).compactMap { $0 as? String }
                .filter { ($0 as NSString).pathExtension != "" }.sorted()
        }
    }

    private func with(copiesOnly: Bool = false, photos: [String] = ["a.JPG", "b.JPG", "c.JPG"],
                      _ body: (Setup) async throws -> Void) async throws {
        try await ScratchLibrary.with([]) { try await body(Setup($0, copiesOnly: copiesOnly, photos: photos)) }
    }

    static let day = "2024/2024-05-01/"

    // MARK: AC9: the options

    @Test func theChoiceAndTheFolderAreRememberedAndOffAtFirst() async throws {
        try await with { setup in
            #expect(!setup.model.makesBackup && setup.model.backupFolder == nil && setup.model.backupStatus == nil)
            await setup.turnOn()
            let on = CardImportModel(metadataReader: ImageIOMetadataReader(), presets: setup.library.catalog, defaults: setup.defaults)
            #expect(on.makesBackup && on.backupFolder?.path == setup.backup.path)
            // The folder stays while the box is off.
            setup.model.makesBackup = false
            let off = CardImportModel(metadataReader: ImageIOMetadataReader(), presets: setup.library.catalog, defaults: setup.defaults)
            #expect(!off.makesBackup && off.backupFolder?.path == setup.backup.path)
            #expect(setup.model.backupStatus == nil)
        }
    }

    // MARK: AC2, AC3: before an import

    @Test(arguments: [true, false]) func anUnusableFolderStopsTheImportWithItsReason(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            await setup.turnOn()
            let cases: [(URL?, BackupFolderProblem, String)] = [
                (nil, .noneChosen, "No backup folder is chosen."),
                (setup.library.root.appending(path: "Gone"), .missing,
                 "The folder can’t be found. Connect its disk, or choose another folder."),
                (setup.card, .isSource, "This is the folder you are importing from."),
            ]
            for (folder, problem, text) in cases {
                model.backupFolder = folder
                await model.backupTask?.value
                // The line in the options says the same.
                #expect(model.backupStatusText == text)
                model.startImport()
                await waitUntil { model.backupAlert != nil }
                #expect(model.backupAlert == .refused(problem, folder: folder, sourceName: "Card"))
                let alert = try #require(model.backupAlert)
                #expect(BackupAlerts.message(alert) == [text, folder?.path].compactMap { $0 }.joined(separator: "\n\n"))
                await waitUntil { !model.isCheckingBackup }
                #expect(!model.isImporting && model.importSummary == nil)
                model.backupAlert = nil
            }
            #expect(!FileManager.default.fileExists(atPath: setup.photos.path))
            let projects = try await setup.library.catalog.projectSummaries(groupingPairs: false)
            #expect(projects.isEmpty)
        }
    }

    @Test func aSharedDiskIsAskedAboutEachTimeAndCanGoAhead() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            #expect(model.backupStatusText == "The backup folder is on the same disk as “Card”. Erasing that disk erases the backup too.")
            model.startImport()
            await waitUntil { model.backupAlert != nil }
            #expect(model.backupAlert == .sharesDisk(BackupDiskSharing(source: true, destination: true), sourceName: "Card", onlyBacksUp: false))
            await waitUntil { !model.isCheckingBackup }
            #expect(!model.isImporting && setup.names(setup.photos).isEmpty)
            // Cancel, then again.
            model.backupAlert = nil
            await setup.run()
            #expect(setup.names(setup.backup) == ["a.JPG", "b.JPG", "c.JPG"].map { Self.day + $0 })
            let summary = try #require(model.importSummary)
            #expect(summary.sharing == BackupDiskSharing(source: true, destination: true))
            #expect(summary.verdicts == [.sharesSourceDisk, .sharesDestinationDisk])
        }
    }

    // MARK: AC5: the summary

    /// One photo left out, one failure, a hidden video.
    @Test(arguments: [true, false]) func theSummaryCountsAndNames(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            try Data(repeating: 1, count: 100).write(to: setup.card.appending(path: "v.MOV"))
            model.includesVideos = false
            await waitUntil { !model.isScanning }
            await setup.turnOn()
            model.click(try #require(model.shots.first { $0.primary.name == "c.JPG" }), extend: false)
            let inTheWay = setup.backup.appending(path: Self.day + "b.JPG")
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    if url.path.contains("/Backup/"), url.lastPathComponent.hasPrefix(".b.JPG") { try Data([0]).write(to: url) }
                }))
            }
            await setup.run()
            let summary = try #require(model.importSummary)
            #expect(summary.report.covered == 2 && summary.report.backedUp == 1)
            #expect(summary.report.notBackedUp.map { summary.path(of: $0.url) } == ["b.JPG"])
            #expect(summary.report.notBackedUp.map(\.reason) == [.mismatch])
            #expect(summary.leftOut == 2 && summary.hiddenVideos == 1)
            #expect(BackupText.headline(summary) == "1 files are not backed up")
            #expect(summary.verdicts.map { BackupText.verdict($0, source: "Card") } == [
                "Don’t erase the originals in “Card” yet. To finish, import from it again.",
                "The backup folder is on the same disk as “Card”. Erasing that disk erases the backup too.",
                "2 files on “Card” were left out of this import and are not backed up. 1 of them are videos that Show Videos is hiding.",
                "The backup folder is on the same disk as the destination folder. If that disk fails, both copies are lost.",
            ])
            #expect(model.doneText == "Imported 2 files · 1 not backed up")
            #expect(model.alertText == nil && !FileManager.default.fileExists(atPath: inTheWay.path))
            if !copiesOnly {
                let message = try #require(setup.library.model.activity.messages.last)
                #expect(message.isWarning)
                #expect(message.text == """
                    Imported 2 files.
                    1 files are not backed up.
                    2 files on “Card” were left out of this import and are not backed up. 1 of them are videos that Show Videos is hiding.
                    b.JPG: The copy does not match the original.
                    """)
                #expect(BackupText.spoken(summary)
                        == "1 files are not backed up. Don’t erase the originals in “Card” yet. To finish, import from it again.")
            }
            // Again from File ▸ Show Import Summary, until the next import.
            await setup.close()
            #expect(model.canShowImportSummary)
        }
    }

    // MARK: AC4, R6: deleting originals

    @Test(arguments: [true, false]) func onlyOriginalsWithBothCopiesAreDeleted(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            await setup.turnOn()
            model.deletesOriginals = true
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    if url.path.contains("/Backup/"), url.lastPathComponent.hasPrefix(".b.JPG") { throw POSIXError(.ENOSPC) }
                }))
            }
            await setup.run()
            #expect(!model.showsImportSummary)
            #expect(model.pendingDeletion?.files.map(\.url.lastPathComponent) == ["a.JPG", "c.JPG"])
            #expect(model.deletionMessage == "Each one was copied to the destination and backup folders and checked."
                    + " 1 files don’t have both copies and are not deleted."
                    + (copiesOnly ? "" : " Photos that were already in the library are not deleted."))
            model.confirmDeletion(true)
            await waitUntil { model.showsImportSummary }
            #expect(setup.names(setup.card) == ["b.JPG"] && model.alertText == nil)
            #expect(model.importSummary?.cause == .diskFull)
            #expect(model.importSummary?.details == [.copied(2), .deleted(2), .kept(1)])
        }
    }

    @Test func keepThemAndAStopSayThatNothingWasDeleted() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            model.deletesOriginals = true
            await setup.run()
            model.confirmDeletion(false)
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.details == [.copied(3), .noneDeleted])
            #expect(setup.names(setup.card).count == 3)
        }
    }

    // MARK: AC6, AC7: Stop, and running again

    @Test(arguments: [true, false]) func aStoppedImportIsCompletedByTheNext(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            await setup.turnOn()
            // Stop, pressed while the first photo is written.
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    guard url.path.contains("/Imported/") else { return }
                    withUnsafeCurrentTask { $0?.cancel() }
                }))
            }
            await setup.run()
            #expect(model.importSummary?.cause == .stopped && model.importSummary?.report.backedUp == 1)
            #expect(setup.names(setup.photos) == [Self.day + "a.JPG"] && setup.names(setup.backup) == [Self.day + "a.JPG"])
            #expect(model.alertText == nil && model.doneText == "Imported 1 files · 2 not backed up")

            model.makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
            await setup.close()
            #expect(model.importAction == .importPhotos(copiesOnly ? 3 : 2))
            await setup.run()
            #expect(model.importSummary?.report.isComplete == true && model.importSummary?.report.covered == 3)
            #expect(model.importSummary?.report.alreadyThere == 1 && model.importSummary?.report.copied == 2)
            for folder in [setup.photos, setup.backup] {
                #expect(setup.names(folder) == ["a.JPG", "b.JPG", "c.JPG"].map { Self.day + $0 })
            }
            let cataloged = try await setup.library.catalog.allImages().count
            #expect(cataloged == (copiesOnly ? 0 : 3))
        }
    }

    /// Stop says so until both copies of the shot are done.
    @Test func aPressedStopIsShown() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            let gate = Gate(), reached = Signal()
            defer { gate.open() }
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    guard url.path.contains("/Imported/"), url.lastPathComponent.hasPrefix(".a.JPG") else { return }
                    let done = DispatchSemaphore(value: 0)
                    Task { @MainActor in
                        reached.isSet = true
                        await gate.wait()
                        done.signal()
                    }
                    done.wait()
                }))
            }
            model.startImport()
            await waitUntil { model.backupAlert != nil }
            await waitUntil { !model.isCheckingBackup }
            model.startBackupImport(acceptsSharedDisk: true)
            await pollUntil { reached.isSet }
            #expect(!model.isStopping && ImportMenuContext(model: model, state: ImportMenuState(model)).canStopImport)
            model.cancelImport()
            #expect(model.isStopping && model.progressDetail == "Stopping after this photo…")
            #expect(!ImportMenuContext(model: model, state: ImportMenuState(model)).canStopImport)
            gate.open()
            await waitUntil { model.showsImportSummary }
            #expect(!model.isStopping && setup.names(setup.backup) == [Self.day + "a.JPG"])
        }
    }

    // MARK: AC11, AC12: photos in the library

    @Test func aCardThatIsAllInTheLibraryCanBeBackedUp() async throws {
        try await with { setup in
            let model = setup.model
            model.startImport()
            await waitUntil { model.duplicateCount == 3 }
            #expect(model.duplicateCount == 3 && model.importAction == .importPhotos(0) && model.libraryPhotosDescription == nil)
            let projects = try await setup.library.catalog.projectSummaries(groupingPairs: false).count

            await setup.turnOn()
            #expect(model.importAction == .backUp(3) && model.importTitle == "Back Up 3 Photos")
            #expect(model.libraryPhotosDescription == "Back them up to copy any that are missing from the backup folder.")
            #expect(model.backupCaptions.dropFirst() == ["3 photos already in the library are backed up too."])
            model.deletesOriginals = true
            await setup.run()
            #expect(model.pendingDeletion == nil && model.importSummary?.report.copied == 3)
            #expect(model.doneText == "Backed up 3 files")
            #expect(model.importSummary?.details == [.copied(3), .noneDeleted])
            #expect(setup.names(setup.backup) == setup.names(setup.photos))
            #expect(setup.library.model.activity.messages.last?.text == "3 files are backed up.\nNo originals were deleted.")
            let projectsAfter = try await setup.library.catalog.projectSummaries(groupingPairs: false).count
            let cataloged = try await setup.library.catalog.allImages().count
            #expect(projectsAfter == projects && cataloged == 3)
        }
    }

    /// The counts follow a change of destination without a scan.
    @Test func photosStoredElsewhereAreSaidNotToBeCovered() async throws {
        try await with { setup in
            let model = setup.model
            let destination = setup.photos
            model.click(model.shots[0], extend: false)
            model.startImport()
            await waitUntil { model.duplicateCount == 2 }
            model.destination = setup.elsewhere
            model.selectAll()
            #expect(model.selectedShots.map(\.primary.name) == ["a.JPG"])
            model.startImport()
            await waitUntil { model.duplicateCount == 3 }

            await setup.turnOn()
            #expect(model.importAction == .backUp(1))
            model.destination = destination
            await model.backupTask?.value
            #expect(model.importAction == .backUp(2))
            #expect(model.backupCaptions.last
                    == "1 photos already in the library are stored outside the destination folder and aren’t backed up.")
            await setup.run()
            #expect(setup.names(setup.backup) == ["b.JPG", "c.JPG"].map { Self.day + $0 })
            #expect(model.importSummary?.report.elsewhere == 1 && model.importSummary?.isWarning == true)
            #expect(model.importSummary?.verdicts.contains(.everythingBackedUp) == false)
            #expect(model.doneText == "Backed up 2 files · 1 other not backed up")

            await setup.close()
            model.destination = setup.library.root.appending(path: "Third")
            await model.backupTask?.value
            #expect(model.importAction == .importPhotos(0))
            #expect(model.libraryPhotosDescription?.hasPrefix("They are stored outside") == true)
        }
    }

    /// Videos in the library are covered while Show Videos hides them.
    @Test func hiddenLibraryVideosAreBackedUp() async throws {
        try await with(photos: ["a.JPG"]) { setup in
            let model = setup.model
            try Data(repeating: 1, count: 100).write(to: setup.card.appending(path: "v.MOV"))
            model.rescan(keepingPicks: true)
            await waitUntil { !model.isScanning }
            model.startImport()
            await waitUntil { model.duplicateCount == 2 }
            model.includesVideos = false
            await waitUntil { !model.isScanning }
            #expect(model.shots.count == 1)
            await setup.turnOn()
            #expect(model.importAction == .backUp(2))
            await setup.run()
            #expect(model.importSummary?.report.covered == 2 && model.importSummary?.leftOut == 0)
            #expect(setup.names(setup.backup) == setup.names(setup.photos))
        }
    }

    // MARK: R16: the importer's counter

    @Test(arguments: [true, false]) func aRunThatLeavesFilesNotBackedUpKeepsTheImportersCounter(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            model.folderTemplate = ""
            model.fileTemplate = "{counter:3}"
            await setup.turnOn()
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    if url.path.contains("/Backup/"), url.lastPathComponent.hasPrefix(".002") { throw POSIXError(.ENOSPC) }
                }))
            }
            await setup.run()
            #expect(model.counter == (copiesOnly ? 1 : 4))
            #expect(model.importSummary?.verdicts.contains(.namesMayChange) == copiesOnly)
            model.makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
            await setup.close()
            await setup.run()
            #expect(model.importSummary?.report.isComplete == true && model.counter == 4)
            #expect(setup.names(setup.backup) == ["001.JPG", "002.JPG", "003.JPG"])
            #expect(setup.names(setup.photos) == ["001.JPG", "002.JPG", "003.JPG"])
        }
    }

    // MARK: Around it

    @Test func nothingComesUpWhileQuitting() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.backupAlert != nil }
            await waitUntil { !model.isCheckingBackup }
            QuitGuard.allowsQuit = true
            defer { QuitGuard.allowsQuit = false }
            model.startBackupImport(acceptsSharedDisk: true)
            await waitUntil { model.doneText != nil }
            #expect(!model.showsImportSummary && model.pendingDeletion == nil && model.alertText == nil)
        }
    }

    /// An import without a backup takes the last summary with it, and says
    /// what it always did.
    @Test func anImportWithoutABackupIsAsBefore() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            model.click(model.shots[0], extend: false)
            await setup.run()
            await setup.close()
            #expect(model.canShowImportSummary)
            model.makesBackup = false
            model.selectAll()
            #expect(model.importTitle == "Import 1 Photos" && model.backupCoverage == BackupCoverage())
            model.startImport()
            await waitUntil { model.doneText == "Imported 1 files" }
            #expect(!model.canShowImportSummary && !model.showsImportSummary)
            #expect(setup.names(setup.photos).count == 3 && setup.names(setup.backup).count == 2)
        }
    }
}
}
