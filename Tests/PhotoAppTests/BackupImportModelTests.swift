import Foundation
@testable import PhotoApp
@testable import PhotoCore
import PhotoFixtures
@testable import PhotoUI
import Synchronization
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

        /// Presses Import and waits for the same-disk question: everything
        /// here is on one disk.
        func ask() async {
            model.startImport()
            await waitUntil { self.model.backupAlert != nil && !self.model.isCheckingBackup }
        }

        /// Presses Import, then Import Anyway.
        func run() async {
            await ask()
            model.answerDiskQuestion(model.diskQuestion, importsAnyway: true)
            await waitUntil { self.model.showsImportSummary || self.model.pendingDeletion != nil }
        }

        /// The backup folder on a disk of its own from now on.
        @discardableResult
        func separateDisk() -> StubCheck {
            let check = StubCheck()
            model.checkBackupFolder = { _, _, _, _ in try await check.run() }
            return check
        }

        /// Another card, mounted or about to be.
        func secondCard() throws -> URL {
            let second = library.root.appending(path: "Second", directoryHint: .isDirectory)
            let folder = second.appending(path: "DCIM/100TEST", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "z.JPG"), width: 64, height: 48, seed: 99,
                                          exif: .init(dateTimeOriginal: "2024:05:01 10:00:00"))
            return second
        }

        /// Another card of the same name at the first one's place, with x.JPG
        /// instead of a.JPG. No scan sees it yet.
        func swapCard() throws {
            try FileManager.default.removeItem(at: card.appending(path: "a.JPG"))
            try SyntheticImages.writeJPEG(to: card.appending(path: "x.JPG"), width: 64, height: 48, seed: 50,
                                          exif: .init(dateTimeOriginal: "2024:05:01 10:00:00"))
            model.volumeOf = { _ in SourceVolume(identity: "another card") }
        }

        /// The check of the last Import is over, and any scan.
        func settle() async {
            await model.backupStartTask?.value
            await waitUntil { !self.model.isScanning }
            await model.backupTask?.value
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

    /// Stands in for the backup folder's check: a folder on a disk of its own,
    /// and an answer that can be held back, as by a sleeping disk.
    final class StubCheck: Sendable {
        private let state = Mutex<(gate: Gate?, isHeld: Bool)>((nil, false))

        /// The next check waits until the gate opens.
        func holdNext() -> Gate {
            let gate = Gate()
            state.withLock { $0 = (gate, false) }
            return gate
        }

        /// A check is waiting.
        var isHeld: Bool { state.withLock { $0.isHeld } }

        func run() async throws -> BackupFolderStatus {
            let gate = state.withLock { state -> Gate? in
                defer { state = (nil, state.gate != nil) }
                return state.gate
            }
            await gate?.wait()
            return .usable(BackupDiskSharing())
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
            #expect(model.holdsSource)
            model.answerDiskQuestion(model.diskQuestion, importsAnyway: false)
            #expect(model.backupAlert == nil && !model.holdsSource && !model.isImporting)
            await setup.run()
            #expect(setup.names(setup.backup) == ["a.JPG", "b.JPG", "c.JPG"].map { Self.day + $0 })
            let summary = try #require(model.importSummary)
            #expect(summary.sharing == BackupDiskSharing(source: true, destination: true))
            #expect(summary.verdicts == [.sharesSourceDisk, .sharesDestinationDisk])
        }
    }

    /// A press while the last question was never answered (its window was
    /// closed) asks again (design review F4).
    @Test func aQuestionLeftUnansweredIsAskedAgain() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            await setup.ask()
            let first = try #require(model.diskQuestion)
            model.startImport()
            #expect(model.backupAlert == nil)
            await waitUntil { model.diskQuestion != nil }
            // Import Anyway is for the press it was asked about.
            #expect(model.diskQuestion != first)
            model.answerDiskQuestion(first, importsAnyway: true)
            #expect(model.diskQuestion != nil && !model.isCheckingBackup && !model.isImporting)
        }
    }

    // MARK: What Import was pressed for (design §16.10, code review C2, C3)

    /// A rescan while the folder is checked: nothing is copied, and nothing is
    /// said to be backed up.
    @Test func aRescanDuringTheCheckDropsTheImport() async throws {
        try await with { setup in
            let model = setup.model
            model.startImport()
            await waitUntil { model.duplicateCount == 3 }
            let check = setup.separateDisk()
            await setup.turnOn()
            #expect(model.importAction == .backUp(3))
            let gate = check.holdNext()
            defer { gate.open() }
            model.startImport()
            await pollUntil { check.isHeld }
            model.rescan(keepingPicks: true)
            gate.open()
            await setup.settle()
            #expect(!model.isImporting && model.importSummary == nil && setup.names(setup.backup).isEmpty)
            // The button works again.
            #expect(!model.isCheckingBackup && model.importAction == .backUp(3))
            model.startImport()
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.report.copied == 3 && setup.names(setup.backup).count == 3)
        }
    }

    /// A card that mounts while the question is up is listed, and Import
    /// Anyway imports the one that was asked about.
    @Test func aCardMountedDuringTheQuestionDoesNotTakeOver() async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, second = try setup.secondCard()
            model.mountedCards = { [] }
            await setup.turnOn()
            await setup.ask()
            let question = model.diskQuestion
            model.refreshSources(preferring: second)
            #expect(model.source?.name == "Card" && model.sources.map(\.name).contains("Second"))
            // Nor does anything else change what the question is about.
            let menu = ImportMenuState(model)
            #expect(menu.holdsSource && !menu.isImporting && !menu.canDeselectAll && !model.canSelectAll)
            // Return is this item's, and the alert leaves it unused (design review F8).
            #expect(menu.action.isEnabled && !menu.canImport)
            model.click(model.shots[0], extend: false)
            #expect(model.selectedShots.count == 3)
            model.answerDiskQuestion(question, importsAnyway: true)
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.sourceName == "Card")
            #expect(setup.names(setup.photos) == ["a.JPG", "b.JPG", "c.JPG"].map { Self.day + $0 })
            // It is over, so a card takes over again.
            await setup.close()
            #expect(ImportMenuState(model).canImport)
            model.refreshSources(preferring: second)
            #expect(model.source?.name == "Second")
        }
    }

    /// The card is pulled while the question is up: the answer does nothing.
    @Test func anAnswerForAnotherSourceDoesNothing() async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, second = try setup.secondCard()
            await setup.turnOn()
            await setup.ask()
            let question = model.diskQuestion
            model.source = ImportSource.describe(second)
            await waitUntil { !model.isScanning }
            model.answerDiskQuestion(question, importsAnyway: true)
            await setup.settle()
            #expect(!model.isImporting && model.importSummary == nil && model.backupAlert == nil)
            #expect(setup.names(setup.photos).isEmpty && setup.names(setup.backup).isEmpty)
        }
    }

    /// Another card with the same name took its place, so the source reads the
    /// same: the answer copies nothing, and the window shows that card.
    @Test func anAnswerAfterTheCardWasSwappedDoesNothing() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            await setup.ask()
            let question = model.diskQuestion
            try setup.swapCard()
            model.answerDiskQuestion(question, importsAnyway: true)
            await setup.settle()
            #expect(!model.isImporting && model.importSummary == nil && model.backupAlert == nil && !model.holdsSource)
            #expect(model.shots.map(\.primary.name).sorted() == ["b.JPG", "c.JPG", "x.JPG"])
            #expect(setup.names(setup.photos).isEmpty && setup.names(setup.backup).isEmpty)
        }
    }

    /// The card was swapped while the question was up: Cancel shows the new one.
    @Test func cancelAfterTheCardWasSwappedShowsIt() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            await setup.ask()
            try setup.swapCard()
            // The library app hears of the new card, and the Import holds the old one.
            model.refreshSources(preferring: setup.card)
            #expect(model.shots.count == 3 && !model.isScanning)
            model.answerDiskQuestion(model.diskQuestion, importsAnyway: false)
            await setup.settle()
            #expect(model.shots.map(\.primary.name).sorted() == ["b.JPG", "c.JPG", "x.JPG"] && !model.holdsSource)
        }
    }

    enum Change: CaseIterable { case off, backupFolder, destination }

    /// Changing where the copies go while the folder is checked, on a disk that
    /// doesn't answer, drops the Import at once (design §16.14, code review C7).
    @Test(arguments: Change.allCases) func changingWhereTheCopiesGoDropsTheImport(change: Change) async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, check = setup.separateDisk(), second = try setup.secondCard()
            model.mountedCards = { [] }
            await setup.turnOn()
            let gate = check.holdNext()
            defer { gate.open() }
            model.startImport()
            await pollUntil { check.isHeld }
            let dropped = model.backupStartTask
            // The same folders again, however they are written, change nothing.
            model.backupFolder = URL(fileURLWithPath: setup.backup.path, isDirectory: false)
            model.destination = URL(fileURLWithPath: setup.photos.path + "/", isDirectory: true)
            model.makesBackup = true
            #expect(model.isCheckingBackup && model.holdsSource)
            switch change {
            case .off: model.makesBackup = false
            case .backupFolder: model.backupFolder = setup.elsewhere
            case .destination: model.destination = setup.elsewhere
            }
            // The check has not answered yet.
            #expect(!model.isCheckingBackup && !model.holdsSource && ImportMenuState(model).canImport)
            // Nor does anything happen when it does.
            gate.open()
            await dropped?.value
            await setup.settle()
            #expect(!model.isImporting && model.importSummary == nil && model.backupAlert == nil && model.alertText == nil)
            #expect([setup.photos, setup.backup, setup.elsewhere].allSatisfy { setup.names($0).isEmpty })
            model.refreshSources(preferring: second)
            #expect(model.source?.name == "Second")
        }
    }

    enum HoldEnd: CaseIterable { case off, backupFolder, destination, checkFails }

    /// A card swapped while the folder was checked is shown when the hold ends,
    /// however it ends (code review C9): Import never goes by the first card's list.
    @Test(arguments: HoldEnd.allCases) func theEndOfTheHoldShowsASwappedCard(end: HoldEnd) async throws {
        try await with { setup in
            let model = setup.model, check = setup.separateDisk()
            await setup.turnOn()
            let gate = check.holdNext()
            defer { gate.open() }
            if end == .checkFails {
                model.checkBackupFolder = { _, _, _, _ in
                    _ = try await check.run()
                    throw POSIXError(.EIO)
                }
            }
            model.startImport()
            await pollUntil { check.isHeld }
            let start = model.backupStartTask
            try setup.swapCard()
            // The library app hears of it, and the Import holds the first card.
            model.refreshSources(preferring: setup.card)
            #expect(model.holdsSource && model.shots.count == 3 && !model.isScanning)
            switch end {
            case .off: model.makesBackup = false
            case .backupFolder: model.backupFolder = setup.elsewhere
            case .destination: model.destination = setup.elsewhere
            case .checkFails: break
            }
            gate.open()
            await start?.value
            await setup.settle()
            #expect(!model.holdsSource && (model.alertText != nil) == (end == .checkFails))
            #expect(model.shots.map(\.primary.name).sorted() == ["b.JPG", "c.JPG", "x.JPG"])
            #expect(setup.names(setup.photos).isEmpty)
        }
    }

    // MARK: AC5: the summary

    /// A card (with `DCIM`) or a folder holding one photo to import and the
    /// files at `others`, as the source.
    private func fillCard(_ setup: Setup, isCard: Bool = true, others: [String]) async throws {
        let model = setup.model
        for path in [isCard ? "DCIM/100MSDCF/a.JPG" : "Shoot/a.JPG"] + others {
            let url = setup.card.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if url.lastPathComponent == "a.JPG" {
                try SyntheticImages.writeJPEG(to: url, width: 64, height: 48, seed: 1, exif: .init(dateTimeOriginal: "2024:05:01 10:00:00"))
            } else {
                try Data(repeating: 1, count: 100).write(to: url)
            }
        }
        setup.separateDisk()
        model.source = nil
        model.source = ImportSource.describe(setup.card)
        await waitUntil { !model.isScanning }
        await setup.turnOn()
    }

    private static let notReadLine = "Files outside the DCIM folder, where some cameras record video, and files in formats the import can’t read are not copied."

    /// What the import doesn't read is never said to be backed up (code review
    /// C1, design §16.8); camera files and hidden ones bring no warning (AC15).
    @Test(arguments: [true, false], [true, false])
    func theSummarySpeaksOnlyOfWhatTheImportReads(isCard: Bool, copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly, photos: []) { setup in
            let model = setup.model
            try await fillCard(setup, isCard: isCard, others: ["PRIVATE/M4ROOT/MEDIAPRO.XML", "PRIVATE/M4ROOT/THMBNL/C0001T01.THM",
                                                               "MISC/SETTINGS.DAT", "PRIVATE/._C0001.MP4", ".hidden/b.MTS"])
            model.startImport()
            await waitUntil { model.showsImportSummary }
            let summary = try #require(model.importSummary)
            #expect(setup.names(setup.backup) == [Self.day + "a.JPG"] && summary.symbol == .complete)
            #expect(BackupText.verdictLines(summary) == (isCard ? [
                "Every photo and video the import can read in the DCIM folder of “Card” is backed up.",
                Self.notReadLine,
            ] : ["Every photo and video the import can read in “Card” is backed up."]))
            #expect(model.doneText == "Imported 1 files · Backup complete")
        }
    }

    /// AC14: photos and videos the import doesn't list are said not to be
    /// backed up, nothing says the backup is complete, and they stay as they were.
    @Test(arguments: ["PRIVATE/M4ROOT/CLIP/C0001.MP4", "PRIVATE/AVCHD/BDMV/STREAM/00000.MTS"], [true, false])
    func photosTheImportDoesNotListAreWarnedAbout(path: String, copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly, photos: []) { setup in
            let model = setup.model
            // With its index, macOS shows an AVCHD folder as one file.
            try await fillCard(setup, others: [path] + (path.contains("AVCHD") ? ["PRIVATE/AVCHD/BDMV/INDEX.BDM"] : []))
            #expect(model.shots.map(\.primary.name) == ["a.JPG"])
            model.startImport()
            await waitUntil { model.showsImportSummary }
            let summary = try #require(model.importSummary)
            let line = "“Card” also holds photos or videos that the import doesn’t list. They are not backed up."
            #expect(BackupText.verdictLines(summary) == [line, Self.notReadLine])
            #expect(summary.symbol == .warning && summary.report.isComplete)
            #expect(model.doneText == "Imported 1 files")
            if !copiesOnly {
                let message = try #require(setup.library.model.activity.messages.last)
                #expect(message.isWarning && message.text == "Imported 1 files.\n1 files are backed up.\n" + line)
            }
            #expect(setup.names(setup.backup) == [Self.day + "a.JPG"] && setup.names(setup.photos) == [Self.day + "a.JPG"])
            #expect(try Data(contentsOf: setup.card.appending(path: path)) == Data(repeating: 1, count: 100))
        }
    }

    /// The look holds up neither copy, only what comes after them: the
    /// originals' and the card's going, and the summary. Meanwhile the status
    /// says why, over a full bar (design §16.17).
    @Test func theLookThroughTheCardDoesNotHoldUpTheCopy() async throws {
        try await with { setup in
            let model = setup.model
            let gate = Gate()
            defer { gate.open() }
            model.lookForUnlisted = { _, _ in
                await gate.wait()
                return UnlistedFiles(holdsPhotosOrVideos: true)
            }
            setup.separateDisk()
            await setup.turnOn()
            model.deletesOriginals = true
            model.startImport()
            await pollUntil { model.progress?.filesDone == 3 }
            #expect(setup.names(setup.photos).count == 3 && setup.names(setup.backup).count == 3)
            await waitUntil { model.isWaitingForLook && model.progress?.bytesDone == model.progress?.bytesTotal }
            #expect(model.progressDetail == "Looking for other photos and videos…")
            #expect(model.isImporting && model.pendingDeletion == nil && !model.showsImportSummary)
            gate.open()
            await waitUntil { model.pendingDeletion != nil }
            #expect(!model.isWaitingForLook && model.progressDetail == nil)
            model.confirmDeletion(false)
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.verdicts == [.unlisted] && model.importSummary?.report.copied == 3)
        }
    }

    /// One look per scan with a backup folder, before Import is pressed; none
    /// without one. An import keeps the look of its own source when another
    /// becomes the source meanwhile.
    @Test func theLookBelongsToTheScannedSource() async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, second = try setup.secondCard()
            let looks = Mutex<[String]>([])
            let gate = Gate()
            defer { gate.open() }
            model.lookForUnlisted = { url, isCard in
                looks.withLock { $0.append("\(url.lastPathComponent) \(isCard)") }
                if url.lastPathComponent == "Card" { await gate.wait() }
                return UnlistedFiles(holdsPhotosOrVideos: url.lastPathComponent == "Card", couldNotReadAll: Task.isCancelled)
            }
            model.rescan(keepingPicks: true)
            await waitUntil { !model.isScanning }
            #expect(model.unlistedLook == nil)
            setup.separateDisk()
            await setup.turnOn()
            let look = try #require(model.unlistedLook)
            model.startImport()
            await pollUntil { model.isImporting }
            #expect(model.backupPlan?.look === look)
            model.source = ImportSource.describe(second)
            await waitUntil { !model.isScanning }
            // Not the held one, which this would wait for.
            let next = try #require(model.unlistedLook)
            try #require(next !== look)
            await pollUntil { next.found != nil }
            #expect(next.found == UnlistedFiles())
            gate.open()
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.sourceName == "Card" && model.importSummary?.verdicts == [.unlisted])
            #expect(looks.withLock { Set($0) } == ["Card false", "Second true"])
            model.makesBackup = false
            #expect(model.unlistedLook == nil)
        }
    }

    /// The card couldn't be looked through to the end: no line says that all is
    /// backed up. After Stop the look's answer counts too.
    @Test func aLookThatFailedOrAStopIsSaid() async throws {
        try await with { setup in
            let model = setup.model
            model.lookForUnlisted = { _, _ in UnlistedFiles(couldNotReadAll: true) }
            setup.separateDisk()
            await setup.turnOn()
            model.startImport()
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.verdicts == [.unreadable] && model.doneText == "Imported 3 files")
        }
        try await with { setup in
            let model = setup.model
            model.lookForUnlisted = { _, _ in UnlistedFiles(holdsPhotosOrVideos: true) }
            setup.separateDisk()
            await setup.turnOn()
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { _ in withUnsafeCurrentTask { $0?.cancel() } }))
            }
            await pollUntil { model.unlistedLook?.found != nil }
            model.startImport()
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.cause == .stopped && model.importSummary?.verdicts == [.dontErase, .unlisted])
        }
    }

    /// A look that doesn't end, and doesn't heed being cancelled, as in a folder
    /// of a server that stopped answering. Stop ends the wait for it at once:
    /// nothing is asked, deleted or ejected, and the library has the photos
    /// (code review C11, design §8.2).
    @Test(arguments: [true, false]) func aStopEndsTheWaitForTheLook(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            let gate = Gate()
            defer { gate.open() }
            model.lookForUnlisted = { _, _ in
                await gate.wait()
                return UnlistedFiles()
            }
            model.lookWaitLimit = .seconds(3600)
            model.source = ImportSource(url: setup.card, name: "Card", isCard: false, isEjectable: true)
            await waitUntil { !model.isScanning }
            setup.separateDisk()
            await setup.turnOn()
            model.deletesOriginals = true
            model.ejectsWhenDone = true
            let ejected = Mutex(false)
            model.eject = { _ in
                ejected.withLock { $0 = true }
                return true
            }
            model.startImport()
            await pollUntil { model.progress?.filesDone == 3 && setup.names(setup.backup).count == 3 }
            #expect(model.isImporting)
            let task = try #require(model.importTask)
            await waitUntil { model.isWaitingForLook }
            model.cancelImport()
            #expect(model.progressDetail == "Stopping after this photo…")
            await pollUntil { !model.isImporting }
            // Its end would never come here: fail instead of waiting for it.
            try #require(!model.isImporting)
            await task.value
            #expect(model.pendingDeletion == nil && model.showsImportSummary && !ejected.withLock { $0 })
            #expect(setup.names(setup.card).count == 3)
            let summary = try #require(model.importSummary)
            #expect(summary.cause == .stopped && summary.verdicts == [.unreadable] && summary.details == [.copied(3), .noneDeleted])
            #expect(model.doneText == "Imported 3 files")
            if !copiesOnly {
                #expect(setup.library.model.projects.count == 1 && setup.library.model.libraryCount == 3)
                #expect(setup.library.model.activity.messages.last?.isWarning == true)
            }
        }
    }

    /// Without a Stop the wait has a limit, and then goes on as with a folder
    /// that can't be read. The look has no part in the deletion question, which
    /// is about files with both copies checked (design §16.8).
    @Test func theWaitForTheLookHasALimit() async throws {
        #expect(UnlistedLook.waitLimit == .seconds(60))
        try await with { setup in
            let model = setup.model
            #expect(model.lookWaitLimit == UnlistedLook.waitLimit)
            let gate = Gate()
            defer { gate.open() }
            model.lookForUnlisted = { _, _ in
                await gate.wait()
                return UnlistedFiles()
            }
            model.lookWaitLimit = .zero
            setup.separateDisk()
            await setup.turnOn()
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.pendingDeletion != nil }
            #expect(model.pendingDeletion?.files.count == 3)
            model.confirmDeletion(false)
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.cause == nil && model.importSummary?.verdicts == [.unreadable])
            #expect(model.doneText == "Imported 3 files" && setup.library.model.activity.messages.last?.isWarning == true)
        }
    }

    /// A stopped or failed import is taken in like a finished one: its photos
    /// are listed, with their disk online (code review C12).
    @Test(arguments: [true, false], [true, false])
    func theLibraryShowsWhatAnUnfinishedImportCopied(hasBackup: Bool, isStop: Bool) async throws {
        try await with { setup in
            let model = setup.model, library = setup.library.model
            let project = try await setup.library.catalog.createProject(name: "On screen")
            await library.refreshProjects()
            let id = try #require(project.id)
            library.sidebarSelection = .project(id)
            await pollUntil { library.itemsAreLoaded }
            #expect(library.items.isEmpty)
            model.existingProjectID = id
            setup.separateDisk()
            if hasBackup { await setup.turnOn() }
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars) { url in
                    if isStop, url.lastPathComponent == "b.JPG" { withUnsafeCurrentTask { $0?.cancel() } }
                    return try FileHandle(forReadingFrom: url)
                }
            }
            if !isStop {
                try await setup.library.catalog.database.write { db in
                    try db.execute(sql: """
                        CREATE TRIGGER refuseSecond BEFORE INSERT ON image WHEN NEW.fileName = 'b.JPG'
                        BEGIN SELECT RAISE(ABORT, 'refused'); END
                        """)
                }
            }
            model.startImport()
            await pollUntil { model.isImporting }
            let task = try #require(model.importTask)
            await task.value
            await pollUntil { library.itemsAreLoaded }
            #expect(!library.items.isEmpty && library.items.count < 3)
            #expect(library.items.allSatisfy { !library.isOffline($0) })
        }
    }

    /// One stopped in its first photo has made a project and put nothing in it:
    /// the window stays where it is.
    @Test func aStopInTheFirstPhotoSelectsNoProject() async throws {
        try await with { setup in
            let model = setup.model, library = setup.library.model
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars) { url in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return try FileHandle(forReadingFrom: url)
                }
            }
            model.startImport()
            let task = try #require(model.importTask)
            await task.value
            #expect(model.alertText?.hasPrefix("Import cancelled") == true)
            #expect(library.projects.count == 1 && library.libraryCount == 0)
            #expect(library.sidebarSelection == .allPhotos)
        }
    }

    /// AC13: the copy for the library fails and the backup's arrives. With
    /// `{seq}` the next import names the photo otherwise, and the backup folder
    /// gets the second copy that the summary warned of.
    @Test(arguments: [true, false]) func aSecondCopyInTheBackupFolderIsWarnedAbout(usesSequence: Bool) async throws {
        try await with { setup in
            let model = setup.model
            if usesSequence {
                model.folderTemplate = ""
                model.fileTemplate = "{seq:3}"
            }
            setup.separateDisk()
            await setup.turnOn()
            let failing = usesSequence ? ".002" : ".b"
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    if url.path.contains("/Imported/"), url.lastPathComponent.hasPrefix(failing) { throw POSIXError(.ENOSPC) }
                }))
            }
            model.startImport()
            await waitUntil { model.showsImportSummary }
            let summary = try #require(model.importSummary)
            #expect(summary.report.notCopied.map(\.url.lastPathComponent) == ["b.JPG"] && summary.report.notBackedUp.isEmpty)
            #expect(BackupText.verdictLines(summary) == ["Don’t erase the originals in “Card” yet. To finish, import from it again."]
                    + (usesSequence ? ["Your templates can name files differently next time, so the backup folder may get a second copy of some files."] : []))
            model.makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
            await setup.close()
            model.startImport()
            await waitUntil { model.showsImportSummary }
            #expect(model.importSummary?.verdicts == [.everythingBackedUp])
            #expect(setup.names(setup.backup).count == (usesSequence ? 4 : 3))
        }
    }

    /// Every covered file turned out to be in the library elsewhere: nothing
    /// is said to be backed up (design §16.9, §16.12).
    @Test func aRunThatCoversNothingSaysSo() {
        var report = BackupReport()
        report.elsewhere = 2
        let summary = BackupSummary(sourceName: "Card", sourceRoot: URL(fileURLWithPath: "/Volumes/Card"), isCard: false, report: report, imported: 0)
        #expect(BackupText.headline(summary) == "No files were backed up")
        #expect(BackupText.activity(summary).hasPrefix("No files were backed up.\n2 files on “Card” are in the library"))
        #expect(BackupText.verdictLines(summary).count == 1 && BackupText.subtitle(summary) == "No files were backed up")
    }

    /// What can finish such a file is said, since importing again can't
    /// (design §16.2).
    @Test func aTakenNameSaysWhatToDo() {
        #expect(BackupText.reason(.nameTaken) == "A different file with this name is already in the backup folder."
                + " Move or rename it, or choose another backup folder.")
    }

    // MARK: The subtitle (design §10, design review F1)

    /// "Backup complete" is about the card that was imported, never the next.
    @Test(arguments: [true, false]) func theSubtitleGoesWhenAnotherCardIsShown(ejects: Bool) async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, second = try setup.secondCard()
            model.mountedCards = { [] }
            setup.separateDisk()
            await setup.turnOn()
            if ejects {
                // The import ejects its card, and the other one is next.
                model.source = ImportSource(url: setup.card, name: "Card", isCard: false, isEjectable: true)
                await waitUntil { !model.isScanning }
                model.ejectsWhenDone = true
                model.eject = { _ in true }
                model.mountedCards = { [ImportSource.describe(second)] }
            }
            model.startImport()
            await waitUntil { model.showsImportSummary }
            if !ejects {
                #expect(model.doneText == "Imported 3 files · Backup complete")
                model.refreshSources(preferring: second)
            }
            #expect(model.source?.name == "Second" && model.doneText == nil)
            #expect(model.importSummary?.sourceName == "Card" && model.importSummary?.ejected == (ejects ? true : nil))
        }
    }

    /// How the window comes to look at the card again.
    /// `volumeMounted`: the open window alone sees it, with the library app's
    /// setting to open it for a card off (design review F10).
    enum Look: CaseIterable { case mounted, volumeMounted, windowOpened, rescanned }

    /// The library app isn't told that a card was pulled, so another one with
    /// its name reads as the same source: it is a new one (design review F1).
    @Test(arguments: Look.allCases, [true, false])
    func aCardWithTheSameNameIsANewSource(look: Look, hasBackup: Bool) async throws {
        try await with { setup in
            let model = setup.model
            setup.separateDisk()
            if hasBackup { await setup.turnOn() }
            // Left out of the first card, which says nothing about the second.
            model.click(try #require(model.shots.first { $0.primary.name == "b.JPG" }), extend: false)
            model.startImport()
            await waitUntil { model.doneText != nil && !model.isScanning && model.shots.count == 3 }
            if hasBackup { await setup.close() }
            #expect(model.doneText == (hasBackup ? "Imported 2 files · 1 other not backed up" : "Imported 2 files"))
            // Looking at the same card again leaves the line.
            let source = model.source, card = setup.card
            model.mountedCards = { [ImportSource.describe(card)] }
            model.refreshSources(preferring: setup.card)
            model.volumeDidMount()
            #expect(model.doneText != nil && !model.isScanning)

            try setup.swapCard()
            switch look {
            case .mounted: model.refreshSources(preferring: setup.card)
            case .volumeMounted: model.volumeDidMount()
            case .windowOpened: model.refreshSources()
            case .rescanned: model.rescanSource()
            }
            #expect(model.source == source && model.doneText == nil && model.isScanning)
            await waitUntil { !model.isScanning }
            #expect(model.shots.map(\.primary.name).sorted() == ["b.JPG", "c.JPG", "x.JPG"])
            #expect(model.selectedShots.map(\.primary.name).sorted() == ["b.JPG", "x.JPG"])
        }
    }

    /// The same while the deletion question is up: the line at the end is about
    /// the first card, so it is not put over the second.
    @Test(arguments: [true, false]) func aCardSwappedDuringTheDeletionQuestionGetsNoLine(hasBackup: Bool) async throws {
        try await with { setup in
            let model = setup.model
            setup.separateDisk()
            if hasBackup { await setup.turnOn() }
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.pendingDeletion != nil }
            try setup.swapCard()
            model.refreshSources(preferring: setup.card)
            await waitUntil { !model.isScanning }
            model.confirmDeletion(false)
            // The scan at the end of the import.
            await waitUntil { model.isScanning }
            await waitUntil { !model.isScanning }
            #expect(model.doneText == nil && model.importSummary?.sourceName == (hasBackup ? "Card" : nil))
            #expect(setup.names(setup.card) == ["b.JPG", "c.JPG", "x.JPG"])
        }
    }

    /// Without a backup folder the line is all the importer says: when ejecting
    /// brings up another card, it names the one that went (design §16.13, code
    /// review C8).
    @Test(arguments: [true, false], [true, false])
    func theLineNamesTheEjectedCard(copiesOnly: Bool, duplicate: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model, second = try setup.secondCard()
            if duplicate {
                try FileManager.default.copyItem(at: setup.card.appending(path: "a.JPG"), to: setup.card.appending(path: "d.JPG"))
            }
            model.source = ImportSource(url: setup.card, name: "Card", isCard: false, isEjectable: true)
            await waitUntil { !model.isScanning }
            model.ejectsWhenDone = true
            // The unmount moves the source before the import goes on.
            let moved = Signal()
            model.eject = { [weak model] _ in
                let done = DispatchSemaphore(value: 0)
                Task { @MainActor in
                    model?.source = nil
                    model?.refreshSources()
                    moved.isSet = true
                    done.signal()
                }
                done.wait()
                return true
            }
            model.mountedCards = { [ImportSource.describe(second)] }
            model.startImport()
            await model.importTask?.value
            #expect(moved.isSet && model.source?.name == "Second")
            #expect( model.doneText == "Imported 3 files."
                    + (duplicate ? " 1 duplicates were not copied." : "") + " “Card” was ejected.")
            #expect(model.alertText == nil && model.importSummary == nil)
            // It goes with the selection, as before.
            await waitUntil { !model.isScanning }
            model.click(try #require(model.shots.first), extend: false)
            #expect(model.doneText == nil)
        }
    }

    /// With no other source it stays as it was, and after a failure there is none.
    @Test(arguments: [true, false]) func theLineWithoutAnotherCardOrAfterAFailure(fails: Bool) async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model, second = try setup.secondCard()
            model.source = ImportSource(url: setup.card, name: "Card", isCard: false, isEjectable: true)
            await waitUntil { !model.isScanning }
            model.ejectsWhenDone = true
            model.eject = { _ in true }
            model.mountedCards = { fails ? [ImportSource.describe(second)] : [] }
            if fails {
                model.makeImporter = { catalog, sidecars in
                    CopyImporter(catalog: catalog, sidecars: sidecars) { url in
                        guard url.lastPathComponent != "b.JPG" else { throw POSIXError(.EIO) }
                        return try FileHandle(forReadingFrom: url)
                    }
                }
            }
            model.startImport()
            await model.importTask?.value
            #expect(model.source?.name == (fails ? "Second" : nil))
            #expect(model.doneText == (fails ? nil : "Imported 3 files"))
            #expect((model.alertText != nil) == fails)
        }
    }

    /// With no other card in, it stays after the card was ejected.
    @Test func theSubtitleStaysAfterAnEject() async throws {
        try await with(copiesOnly: true) { setup in
            let model = setup.model
            model.mountedCards = { [] }
            setup.separateDisk()
            await setup.turnOn()
            model.source = ImportSource(url: setup.card, name: "Card", isCard: false, isEjectable: true)
            await waitUntil { !model.isScanning }
            model.ejectsWhenDone = true
            model.eject = { _ in true }
            model.startImport()
            await waitUntil { model.showsImportSummary }
            #expect(model.source == nil && model.doneText == "Imported 3 files · Backup complete")
        }
    }

    /// An import from a server takes the last card's verdict with it (design
    /// review F2).
    @Test func aServerImportDiscardsTheSummary() async throws {
        try await with(photos: ["a.JPG"]) { setup in
            let model = setup.model
            await setup.turnOn()
            await setup.run()
            await setup.close()
            #expect(model.canShowImportSummary)
            let server = try await browseServer(setup)
            defer { withExtendedLifetime(server) {} }
            model.selectAll()
            model.startImport()
            #expect(model.isImporting && model.importSummary == nil)
            await waitUntil { model.progress == nil && model.doneText != nil }
            #expect(!model.canShowImportSummary)
        }
    }

    /// A fake server with one photo, as the source.
    private func browseServer(_ setup: Setup) async throws -> FakeImmichServer {
        let server = try await FakeImmichServer(), model = setup.model
        server.setAssets(try FakeImmichServer.jpegAssets(count: 1))
        var record = RemoteServiceRecord(name: "Home", address: try ServerAddress.parse(server.address).get().normalized)
        record.allowsUnencrypted = true
        let result = await setup.library.catalog.saveRemoteService(record, key: FakeImmichServer.validKey,
                                                                   keys: setup.library.model.remoteKeyStore)
        guard case .saved(let saved) = result else { throw POSIXError(.EIO) }
        model.chooseServer(saved)
        await waitUntil { model.shots.count == 1 && model.browse?.loadedFirstPage == true }
        return server
    }

    /// A stopped import from a server has the library app look at the catalog
    /// too, though its task is cancelled (as QA Q1 for a card).
    @Test func aStoppedServerImportUpdatesTheLibrary() async throws {
        try await with(photos: []) { setup in
            let model = setup.model
            let server = try await browseServer(setup)
            defer { withExtendedLifetime(server) {} }
            _ = try await setup.library.catalog.createProject(name: "Added since")
            #expect(!setup.library.model.projects.contains { $0.project.name == "Added since" })
            model.selectAll()
            model.startImport()
            let task = model.importTask
            model.cancelImport()
            await task?.value
            #expect(setup.library.model.projects.contains { $0.project.name == "Added since" })
        }
    }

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
            #expect(BackupText.verdictLines(summary) == [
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
            // The library window shows what was copied so far (QA Q1).
            if !copiesOnly { #expect(setup.library.model.projects.count == 1 && setup.library.model.libraryCount == 1) }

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

    /// Stop during the last photo ends the import as usual, in a cancelled task:
    /// the library window shows it all the same (QA Q1). It is a stopped import
    /// too, so the original isn't asked about (design §8.2).
    @Test func aStopDuringTheLastPhotoShowsTheImport() async throws {
        try await with(photos: ["a.JPG"]) { setup in
            let model = setup.model
            await setup.turnOn()
            await pollUntil { model.unlistedLook?.found != nil }
            model.deletesOriginals = true
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { _ in withUnsafeCurrentTask { $0?.cancel() } }))
            }
            await setup.run()
            #expect(model.pendingDeletion == nil && setup.names(setup.card) == ["a.JPG"])
            #expect(model.importSummary?.cause == .stopped && model.importSummary?.report.isComplete == true)
            #expect(model.importSummary?.hasUnreadableParts == false && model.importSummary?.details == [.copied(1), .noneDeleted])
            #expect(setup.library.model.projects.count == 1 && setup.library.model.libraryCount == 1)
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
            await setup.ask()
            model.answerDiskQuestion(model.diskQuestion, importsAnyway: true)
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

    /// The same when the copy at the destination is the one that failed: the
    /// sheet says to import again, and that finds the backup under its name
    /// (code review C5, design §16.11).
    @Test(arguments: [true, false]) func aRunThatLeavesFilesNotCopiedKeepsTheImportersCounter(copiesOnly: Bool) async throws {
        try await with(copiesOnly: copiesOnly) { setup in
            let model = setup.model
            model.folderTemplate = ""
            model.fileTemplate = "{counter:3}"
            await setup.turnOn()
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars, steps: .init(wrote: { url in
                    if url.path.contains("/Imported/"), url.lastPathComponent.hasPrefix(".002") { throw POSIXError(.ENOSPC) }
                }))
            }
            await setup.run()
            #expect(model.importSummary?.headline == .notCopied(1) && setup.names(setup.backup).count == 3)
            #expect(model.counter == (copiesOnly ? 1 : 4))
            guard copiesOnly else { return }
            model.makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
            await setup.close()
            await setup.run()
            #expect(model.importSummary?.report.isComplete == true && model.counter == 4)
            #expect(setup.names(setup.photos) == ["001.JPG", "002.JPG", "003.JPG"])
            #expect(setup.names(setup.backup) == ["001.JPG", "002.JPG", "003.JPG"])
        }
    }

    // MARK: Around it

    @Test func nothingComesUpWhileQuitting() async throws {
        try await with { setup in
            let model = setup.model
            await setup.turnOn()
            model.deletesOriginals = true
            await setup.ask()
            QuitGuard.allowsQuit = true
            defer { QuitGuard.allowsQuit = false }
            model.answerDiskQuestion(model.diskQuestion, importsAnyway: true)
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
