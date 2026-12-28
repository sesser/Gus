import Foundation
import Synchronization
import Testing
@testable import PhotoCore

/// Imports with a backup folder (issue #97): every file ends up in both
/// folders, checked, or the report says which did not and why.
@Suite("Imports with a backup folder", .offCooperativePool)
struct BackupImportTests {
    /// A card, a destination and a backup folder, with a catalog or without.
    /// Files are plain bytes: what is copied doesn't matter here. The card
    /// holds a.JPG, the pair b.DNG + b.JPG, and c.JPG, in that order.
    final class Setup: Sendable {
        let root: URL
        let card: URL, photos: URL, backup: URL
        let catalog: Catalog?
        static let date = Date(timeIntervalSince1970: 1_714_557_600)

        init(_ root: URL, cataloged: Bool) throws {
            self.root = root
            card = root.appending(path: "Card", directoryHint: .isDirectory)
            photos = root.appending(path: "Photos", directoryHint: .isDirectory)
            backup = root.appending(path: "Backup", directoryHint: .isDirectory)
            catalog = cataloged ? try Catalog.makeInMemory() : nil
            try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
            for (index, name) in ["a.JPG", "b.DNG", "b.JPG", "c.JPG"].enumerated() { try write(name, index + 1) }
        }

        func write(_ name: String, _ seed: Int, folder: String = "DCIM/100TEST", size: Int = 5000) throws {
            let url = card.appending(path: folder).appending(path: name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: UInt8(seed), count: size + seed).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Self.date], ofItemAtPath: url.path)
        }

        func scan() async throws -> [SourceShot] {
            let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader())
            guard let catalog else { return shots }
            return try await SourceScanner.markDuplicates(in: shots, catalog: catalog)
        }

        func options(_ template: ImportTemplate = ImportTemplate(), metadata: SidecarValues? = nil) -> CopyImportOptions {
            CopyImportOptions(destination: photos, template: template, metadata: metadata, backup: backup)
        }

        /// Scans the card and imports all of it.
        @discardableResult
        func run(_ template: ImportTemplate = ImportTemplate(), steps: CopyImporter.Steps = .init(), metadata: SidecarValues? = nil,
                 progress: @escaping @Sendable (CopyImportProgress) -> Void = { _ in }) async throws -> CopyImportResult {
            let importer = CopyImporter(catalog: catalog, sidecars: catalog.map { SidecarSync(catalog: $0, metadataReader: ImageIOMetadataReader()) },
                                        steps: steps)
            return try await importer.run(shots: try await scan(), sourceRoot: card, options: options(template, metadata: metadata),
                                          progress: progress)
        }

        /// The same, stopped at `condition`, as Stop does.
        func stop(when condition: @escaping @Sendable (CopyImportProgress) -> Bool) async throws -> CopyImportInterrupted {
            let task = Task { try await self.run { if condition($0) { withUnsafeCurrentTask { $0?.cancel() } } } }
            return try await #require(throws: CopyImportInterrupted.self) { _ = try await task.value }
        }

        /// Paths below a folder, hidden ones included, with their content.
        static func files(in folder: URL) -> [String: Data] {
            var result: [String: Data] = [:]
            guard let enumerator = FileManager.default.enumerator(atPath: folder.path) else { return result }
            for case let path as String in enumerator {
                let url = folder.appending(path: path)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
                      // FAT keeps extended attributes in files of their own.
                      !url.lastPathComponent.hasPrefix("._"), !path.hasPrefix(".fseventsd") else { continue }
                result[path] = try? Data(contentsOf: url)
            }
            return result
        }

        var copies: [String: Data] { Self.files(in: photos) }
        var backups: [String: Data] { Self.files(in: backup) }
        var originals: [String] { Self.files(in: card).keys.sorted() }

        /// Both folders hold the card's files, each once, under the same paths.
        func expectBothComplete(_ location: SourceLocation = #_sourceLocation) {
            #expect(copies == backups, sourceLocation: location)
            #expect(copies.values.sorted { $0.count < $1.count } == Self.files(in: card).values.sorted { $0.count < $1.count },
                    sourceLocation: location)
        }
    }

    static let day = "2024/2024-05-01/"

    private func with(cataloged: Bool, _ body: (Setup) async throws -> Void) async throws {
        try await RepositoryFiles.withTemporaryDirectory { try await body(Setup($0, cataloged: cataloged)) }
    }

    private static func reasons(_ rows: [BackupReport.Row]) -> [String: BackupFailure] {
        Dictionary(uniqueKeysWithValues: rows.map { ($0.url.lastPathComponent, $0.reason) })
    }

    // MARK: AC1

    @Test(arguments: [true, false]) func everyFileIsInBothFoldersUnderOnePath(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let last = Mutex(CopyImportProgress())
            let result = try await setup.run { update in
                last.withLock {
                    #expect(update.bytesDone >= $0.bytesDone && update.work >= $0.work && update.filesDone >= $0.filesDone)
                    $0 = update
                }
            }
            #expect(setup.copies.keys.sorted() == ["a.JPG", "b.DNG", "b.JPG", "c.JPG"].map { Self.day + $0 })
            setup.expectBothComplete()
            let report = try #require(result.backup)
            #expect(report.covered == 4 && report.coveredNew == 4 && report.copied == 4 && report.alreadyThere == 0)
            #expect(report.isComplete && report.elsewhere == 0 && result.failures.isEmpty)
            #expect(result.verifiedSources.count == 4)
            // The card's own numbers, though every file is written twice.
            let progress = last.withLock { $0 }
            #expect(progress.filesDone == 4 && progress.filesTotal == 4 && progress.filesImported == 4)
            #expect(progress.bytesTotal == 20_010 && progress.bytesDone == 20_010)
            // Written twice and read back twice.
            #expect(progress.work == 4 * 20_010)
            // AC8: nothing in the library points into the backup folder.
            if let catalog = setup.catalog {
                let paths = try await catalog.allImages().map(\.relativePath)
                #expect(paths.count == 4 && paths.allSatisfy { !$0.contains("/Backup/") })
            }
            // The copies keep the originals' dates.
            let copy = setup.backup.appending(path: Self.day + "a.JPG")
            #expect(try copy.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == Setup.date)
        }
    }

    /// Another file under the name, in the backup folder alone: it stays, and
    /// both copies take the next name.
    @Test(arguments: [true, false]) func anotherFileInTheBackupFolderIsNeverReplaced(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let inTheWay = setup.backup.appending(path: Self.day + "b.JPG")
            try FileManager.default.createDirectory(at: inTheWay.deletingLastPathComponent(), withIntermediateDirectories: true)
            // As long as the photo, so only its content tells.
            try Data(repeating: 9, count: 5003).write(to: inTheWay)
            for run in 1...2 {
                let result = try await setup.run()
                #expect(result.backup?.isComplete == true, "run \(run)")
                #expect(setup.copies.keys.sorted() == ["a.JPG", "b-1.DNG", "b-1.JPG", "c.JPG"].map { Self.day + $0 })
                var backups = setup.backups
                #expect(backups.removeValue(forKey: Self.day + "b.JPG") == Data(repeating: 9, count: 5003))
                #expect(backups == setup.copies)
            }
        }
    }

    /// A file already at the destination keeps its name: a new one would make
    /// a second copy there.
    @Test func aCopyAlreadyAtTheDestinationIsNotMadeAgainForTheBackup() async throws {
        try await with(cataloged: false) { setup in
            _ = try await CopyImporter(catalog: nil).run(shots: try await setup.scan(), sourceRoot: setup.card,
                                                         options: CopyImportOptions(destination: setup.photos))
            let before = setup.copies
            let taken = setup.backup.appending(path: Self.day + "c.JPG")
            try FileManager.default.createDirectory(at: taken.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("other".utf8).write(to: taken)
            let result = try await setup.run()
            let report = try #require(result.backup)
            #expect(Self.reasons(report.notBackedUp) == ["c.JPG": .nameTaken])
            #expect(report.notCopied.isEmpty && report.copied == 3)
            #expect(setup.copies == before)
            #expect(setup.backups[Self.day + "c.JPG"] == Data("other".utf8))
            #expect(result.verifiedSources.map(\.url.lastPathComponent).sorted() == ["a.JPG", "b.DNG", "b.JPG"])
        }
    }

    // MARK: AC4

    /// The backup disk stores something else than it was given.
    @Test(arguments: [true, false]) func aBackupThatDiffersIsReportedAndItsOriginalKept(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let result = try await setup.run(steps: .init(wrote: { url in
                guard url.path.contains("/Backup/"), url.lastPathComponent.hasPrefix(".c.JPG") else { return }
                try Data(repeating: 0, count: 5004).write(to: url)
            }))
            let report = try #require(result.backup)
            #expect(Self.reasons(report.notBackedUp) == ["c.JPG": .mismatch])
            #expect(report.covered == 4 && report.backedUp == 3 && report.notCopied.isEmpty)
            // Its copy at the destination is as without a backup.
            #expect(setup.copies.count == 4 && result.failures.isEmpty && result.copied == 4)
            if let catalog = setup.catalog { #expect(try await catalog.allImages().count == 4) }
            #expect(setup.backups.keys.sorted() == ["a.JPG", "b.DNG", "b.JPG"].map { Self.day + $0 })
            // Only the originals with both copies may go.
            #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
            #expect(setup.originals == ["DCIM/100TEST/c.JPG"])
        }
    }

    /// A copy that fails at the destination is still backed up, from the
    /// original, and kept.
    @Test(arguments: [true, false]) func aFileThatFailsAtTheDestinationIsStillBackedUp(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let steps = CopyImporter.Steps(wrote: { url in
                guard url.path.contains("/Photos/"), url.lastPathComponent.hasPrefix(".a.JPG") else { return }
                throw POSIXError(.ENOSPC)
            })
            let result = try await setup.run(steps: steps)
            let report = try #require(result.backup)
            #expect(report.notBackedUp.isEmpty)
            #expect(Self.reasons(report.notCopied) == ["a.JPG": .noSpace])
            #expect(result.failures.count == 1)
            #expect(!result.verifiedSources.contains { $0.url.lastPathComponent == "a.JPG" })
            #expect(setup.backups.count == 4 && setup.copies.count == 3)

            // Run again: with names from the photo, its backup is found and
            // not made a second time (R10, R16; the designer's case).
            let again = try await setup.run()
            #expect(again.backup?.isComplete == true)
            setup.expectBothComplete()
        }
    }

    @Test func anUnreadableOriginalIsReportedForBothFolders() async throws {
        try await with(cataloged: false) { setup in
            let result = try await setup.run(steps: .init(openSource: { url in
                if url.lastPathComponent == "a.JPG" { throw POSIXError(.EACCES) }
                return try FileHandle(forReadingFrom: url)
            }))
            let report = try #require(result.backup)
            #expect(Self.reasons(report.notBackedUp) == ["a.JPG": .sourceUnreadable])
            #expect(Self.reasons(report.notCopied) == ["a.JPG": .sourceUnreadable])
            #expect(setup.copies.count == 3 && setup.copies == setup.backups)
        }
    }

    // MARK: AC6

    /// Stop during either file of the pair, for either folder, and during the
    /// first bytes of the shot: both files are in both folders.
    @Test(arguments: [true, false], ["b.DNG", "b.JPG"])
    func aStopInAPairFinishesBothCopiesOfBoth(cataloged: Bool, during name: String) async throws {
        try await with(cataloged: cataloged) { setup in
            let end = try await setup.stop { $0.currentName == name }
            #expect(end.isStop)
            #expect(setup.copies.keys.sorted() == ["a.JPG", "b.DNG", "b.JPG"].map { Self.day + $0 })
            #expect(setup.copies == setup.backups)
            let report = try #require(end.result.backup)
            #expect(Self.reasons(report.notBackedUp) == ["c.JPG": .notReached])
            #expect(Self.reasons(report.notCopied) == ["c.JPG": .notReached])
            #expect(report.backedUp == 3)
            // AC7: the next import completes both, with nothing twice.
            let again = try await setup.run()
            #expect(again.backup?.isComplete == true)
            #expect(again.backup?.alreadyThere == 3 && again.backup?.copied == 1)
            setup.expectBothComplete()
            if let catalog = setup.catalog { #expect(try await catalog.allImages().count == 4) }
        }
    }

    // MARK: AC7

    /// The backup folder goes away after the first shot. Whatever is left in
    /// its place, it is not made again.
    @Test(arguments: [true, false], [true, false])
    func aBackupFolderThatGoesAwayIsCompletedNextTime(cataloged: Bool, replaced: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let away = setup.root.appending(path: "Unplugged")
            let result = try await setup.run { progress in
                guard progress.filesDone == 1, !FileManager.default.fileExists(atPath: away.path) else { return }
                try? FileManager.default.moveItem(at: setup.backup, to: away)
                // As a mount folder that stays when its disk goes.
                if replaced { try? FileManager.default.createDirectory(at: setup.backup, withIntermediateDirectories: false) }
            }
            let report = try #require(result.backup)
            #expect(Self.reasons(report.notBackedUp)
                    == ["b.DNG": .folderUnavailable, "b.JPG": .folderUnavailable, "c.JPG": .folderUnavailable])
            #expect(report.notCopied.isEmpty && setup.copies.count == 4)
            #expect(FileManager.default.fileExists(atPath: setup.backup.path) == replaced)
            #expect(setup.backups.isEmpty)
            #expect(result.verifiedSources.map(\.url.lastPathComponent) == ["a.JPG"])

            if replaced { try FileManager.default.removeItem(at: setup.backup) }
            try FileManager.default.moveItem(at: away, to: setup.backup)
            let again = try await setup.run()
            #expect(again.backup?.isComplete == true && again.backup?.alreadyThere == 1 && again.backup?.copied == 3)
            setup.expectBothComplete()
            if let catalog = setup.catalog { #expect(try await catalog.allImages().count == 4) }
        }
    }

    /// A real disk, forced off between two shots, then full.
    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aBackupDiskForcedOff() async throws {
        try await with(cataloged: true) { setup in
            try await DiskImage.with(in: setup.root, name: "Drive") { drive in
                let folder = drive.url.appending(path: "Backup", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var options = setup.options()
                options.backup = folder
                let importer = CopyImporter(catalog: setup.catalog)
                let detached = Mutex(false)
                let result = try await importer.run(shots: try await setup.scan(), sourceRoot: setup.card, options: options) { progress in
                    let first = detached.withLock { done in
                        guard progress.filesDone == 1, !done else { return false }
                        done = true
                        return true
                    }
                    if first { try? drive.detach() }
                }
                #expect(Set((result.backup?.notBackedUp ?? []).map(\.reason)) == [.folderUnavailable])
                #expect(result.backup?.backedUp == 1 && setup.copies.count == 4)
                // Nothing on this Mac's disk under the empty mount folder.
                #expect(Setup.files(in: drive.url).isEmpty)

                try drive.attach()
                let again = try await importer.run(shots: try await setup.scan(), sourceRoot: setup.card, options: options)
                #expect(again.backup?.isComplete == true && again.backup?.alreadyThere == 1)
                #expect(Setup.files(in: folder) == setup.copies)
            }
        }
    }

    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aFullBackupDisk() async throws {
        try await with(cataloged: false) { setup in
            try setup.write("a.JPG", 1, size: 70 << 20)
            try await DiskImage.with(in: setup.root, name: "Drive") { drive in
                var options = setup.options()
                options.backup = drive.url
                let result = try await CopyImporter(catalog: nil).run(shots: try await setup.scan(), sourceRoot: setup.card,
                                                                      options: options)
                // The smaller ones still fit.
                #expect(Self.reasons(result.backup?.notBackedUp ?? []) == ["a.JPG": .noSpace])
                #expect(result.backup?.copied == 3 && result.copied == 4)
                #expect(Setup.files(in: drive.url).keys.allSatisfy { !$0.hasSuffix(".partial") })
            }
        }
    }

    // MARK: AC10

    @Test(arguments: [true, false]) func noSidecarsGoToTheBackupFolder(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            _ = try await setup.run(metadata: SidecarValues(creator: "Pat Doe"))
            #expect(setup.copies.keys.filter { $0.hasSuffix(".xmp") }.sorted() == ["a.xmp", "b.xmp", "c.xmp"].map { Self.day + $0 })
            #expect(setup.backups.keys.sorted() == ["a.JPG", "b.DNG", "b.JPG", "c.JPG"].map { Self.day + $0 })
        }
    }

    // MARK: AC11, AC12: photos already in the library

    /// Named by a template that would give other names now.
    @Test func libraryPhotosAreBackedUpWhereTheLibraryKeepsThem() async throws {
        try await with(cataloged: true) { setup in
            let catalog = try #require(setup.catalog)
            _ = try await CopyImporter(catalog: catalog).run(
                shots: try await setup.scan(), sourceRoot: setup.card,
                options: CopyImportOptions(destination: setup.photos, template: ImportTemplate(folder: "Trip/{model}", fileName: "{counter:4}")))
            let images = try await catalog.allImages(), projects = try await catalog.projectSummaries(groupingPairs: false).count
            let run = try await catalog.lastImportRun()?.id
            let first = try await setup.run()
            #expect(first.project == nil && first.insertedVersionIDs.isEmpty && first.imported == 0)
            #expect(first.backup?.covered == 4 && first.backup?.coveredNew == 0 && first.backup?.copied == 4)
            #expect(first.verifiedSources.isEmpty && first.nextCounter == 1)
            setup.expectBothComplete()
            let second = try await setup.run()
            #expect(second.backup?.alreadyThere == 4 && second.backup?.copied == 0)
            #expect(try await catalog.allImages() == images)
            #expect(try await catalog.projectSummaries(groupingPairs: false).count == projects)
            #expect(try await catalog.lastImportRun()?.id == run)
        }
    }

    @Test func aLibraryPhotoStoredElsewhereIsCountedAndNotCopied() async throws {
        try await with(cataloged: true) { setup in
            let elsewhere = setup.root.appending(path: "Elsewhere")
            let shots = try await setup.scan()
            _ = try await CopyImporter(catalog: setup.catalog).run(shots: [shots[0]], sourceRoot: setup.card,
                                                                   options: CopyImportOptions(destination: elsewhere))
            _ = try await CopyImporter(catalog: setup.catalog).run(shots: [shots[2]], sourceRoot: setup.card,
                                                                   options: CopyImportOptions(destination: setup.photos))
            let known = try await setup.scan().filter(\.isDuplicate)
            #expect(known.count == 2)
            let result = try await CopyImporter(catalog: setup.catalog).run(shots: known, sourceRoot: setup.card, options: setup.options())
            #expect(result.backup?.covered == 1 && result.backup?.elsewhere == 1 && result.backup?.isComplete == true)
            #expect(setup.backups.keys.sorted() == [Self.day + "c.JPG"])
        }
    }

    /// The library copy's file may be gone or changed: the backup is of the original.
    @Test func aMissingLibraryCopyIsBackedUpFromTheOriginal() async throws {
        try await with(cataloged: true) { setup in
            _ = try await setup.run()
            let backups = setup.backups
            try FileManager.default.removeItem(at: setup.photos.appending(path: "2024"))
            try FileManager.default.removeItem(at: setup.backup.appending(path: "2024"))
            #expect(try await setup.run().backup?.copied == 4)
            #expect(setup.backups == backups && setup.copies.isEmpty)
        }
    }

    /// Brought in by something else after the scan: a library file, not a
    /// duplicate left out (design §13.6).
    @Test(arguments: [true, false]) func aFileThatEnteredTheLibrarySinceTheScan(underDestination: Bool) async throws {
        try await with(cataloged: true) { setup in
            let shots = try await setup.scan()
            let there = underDestination ? setup.photos : setup.root.appending(path: "Elsewhere")
            _ = try await CopyImporter(catalog: setup.catalog).run(
                shots: [shots[0]], sourceRoot: setup.card,
                options: CopyImportOptions(destination: there, template: ImportTemplate(folder: "Now", fileName: "first")))
            let result = try await CopyImporter(catalog: setup.catalog).run(shots: shots, sourceRoot: setup.card, options: setup.options())
            let report = try #require(result.backup)
            #expect(report.isComplete && report.covered == (underDestination ? 4 : 3) && report.elsewhere == (underDestination ? 0 : 1))
            #expect((setup.backups["Now/first.JPG"] != nil) == underDestination)
            #expect(setup.backups[Self.day + "a.JPG"] == nil)
            #expect(result.verifiedSources.count == 3)
        }
    }

    /// Half a pair is in the library under a suffix; the other half, whose
    /// copy failed but whose backup arrived, goes beside it.
    @Test func theOtherHalfOfASuffixedPairFindsItsBackup() async throws {
        try await with(cataloged: true) { setup in
            let other = setup.photos.appending(path: Self.day + "b.DNG")
            try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("other".utf8).write(to: other)
            let failed = try await setup.run(steps: .init(wrote: { url in
                if url.path.contains("/Photos/"), url.lastPathComponent.hasPrefix(".b-1.JPG") { throw POSIXError(.EIO) }
            }))
            #expect(Self.reasons(failed.backup?.notCopied ?? []).keys.sorted() == ["b.JPG"])
            #expect(setup.backups.count == 4)
            let again = try await setup.run()
            #expect(again.backup?.isComplete == true && again.backup?.alreadyThere == 4)
            #expect(setup.backups.keys.sorted() == ["a.JPG", "b-1.DNG", "b-1.JPG", "c.JPG"].map { Self.day + $0 })
            #expect(setup.copies[Self.day + "b-1.JPG"] == setup.backups[Self.day + "b-1.JPG"])
        }
    }

    // MARK: One content, one file

    @Test(arguments: [true, false]) func twoIdenticalFilesAreCopiedOnceAndBothCount(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            try setup.write("z.JPG", 1)
            let result = try await setup.run()
            let report = try #require(result.backup)
            #expect(report.covered == 5 && report.backedUp == 5 && report.copied == 4 && report.isComplete)
            #expect(result.duplicates == 1 && setup.backups.count == 4)
            // As without a backup, the second is not deleted.
            #expect(result.verifiedSources.count == 4)
        }
    }

    /// Neither a link in the backup folder to the copies, nor a hard link to
    /// one, is a second copy.
    @Test(arguments: [true, false]) func oneFileIsNeverTwoCopies(hardLink: Bool) async throws {
        try await with(cataloged: false) { setup in
            if hardLink {
                _ = try await CopyImporter(catalog: nil).run(shots: try await setup.scan(), sourceRoot: setup.card,
                                                             options: CopyImportOptions(destination: setup.photos))
                let folder = setup.backup.appending(path: Self.day)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for path in setup.copies.keys {
                    try FileManager.default.linkItem(at: setup.photos.appending(path: path), to: setup.backup.appending(path: path))
                }
            } else {
                try FileManager.default.createDirectory(at: setup.photos.appending(path: "2024"), withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(at: setup.backup.appending(path: "2024"),
                                                           withDestinationURL: setup.photos.appending(path: "2024"))
            }
            let result = try await setup.run()
            let report = try #require(result.backup)
            #expect(report.backedUp == 0 && report.notBackedUp.count == 4 && report.notCopied.isEmpty)
            #expect(result.verifiedSources.isEmpty)
            #expect(setup.copies.count == 4)
        }
    }

    /// The same for photos that are in the library already: their copies are
    /// what the backup is compared with (code review C4).
    @Test func aHardLinkToTheLibrarysCopyIsNotABackup() async throws {
        try await with(cataloged: true) { setup in
            _ = try await CopyImporter(catalog: setup.catalog).run(shots: try await setup.scan(), sourceRoot: setup.card,
                                                                   options: CopyImportOptions(destination: setup.photos))
            try FileManager.default.createDirectory(at: setup.backup.appending(path: Self.day), withIntermediateDirectories: true)
            for path in setup.copies.keys {
                try FileManager.default.linkItem(at: setup.photos.appending(path: path), to: setup.backup.appending(path: path))
            }
            let report = try #require(try await setup.run().backup)
            #expect(report.covered == 4 && report.coveredNew == 0 && report.backedUp == 0 && report.alreadyThere == 0)
            #expect(report.notBackedUp.allSatisfy { if case .other = $0.reason { true } else { false } })
            #expect(setup.copies.count == 4)
        }
    }

    /// Links in the backup folder to files with the same content kept somewhere
    /// else: that folder holds none of it.
    @Test(arguments: [true, false]) func aLinkToTheSameContentIsNotABackup(cataloged: Bool) async throws {
        try await with(cataloged: cataloged) { setup in
            let elsewhere = setup.root.appending(path: "Elsewhere", directoryHint: .isDirectory)
            try FileManager.default.copyItem(at: setup.card.appending(path: "DCIM/100TEST"), to: elsewhere)
            let folder = setup.backup.appending(path: Self.day)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for name in try FileManager.default.contentsOfDirectory(atPath: elsewhere.path) {
                try FileManager.default.createSymbolicLink(at: folder.appending(path: name), withDestinationURL: elsewhere.appending(path: name))
            }
            let result = try await setup.run()
            let report = try #require(result.backup)
            #expect(report.backedUp == 0 && report.notBackedUp.count == 4 && report.notCopied.isEmpty)
            #expect(result.verifiedSources.isEmpty && setup.copies.count == 4)
        }
    }

    /// The library refuses the pair: its copies are taken away again, and the
    /// report says so of both files (code review C6).
    @Test func copiesTheLibraryRefusesAreNotCounted() async throws {
        try await with(cataloged: true) { setup in
            let catalog = try #require(setup.catalog)
            try await catalog.database.write { db in
                try db.execute(sql: """
                    CREATE TEMP TRIGGER refuseImage BEFORE INSERT ON image WHEN NEW.relativePath LIKE '%/b.%'
                    BEGIN SELECT RAISE(ABORT, 'the test refuses this insert'); END
                    """)
            }
            let end = try await #require(throws: CopyImportInterrupted.self) { _ = try await setup.run() }
            #expect(!end.isStop && setup.copies.keys.sorted() == [Self.day + "a.JPG"])
            let report = try #require(end.result.backup)
            #expect(report.notCopied.map(\.url.lastPathComponent) == ["b.DNG", "b.JPG", "c.JPG"])
            #expect(report.notCopied.map { $0.reason == .notReached } == [false, false, true])
            #expect(Self.reasons(report.notBackedUp) == ["b.DNG": .notReached, "b.JPG": .notReached, "c.JPG": .notReached])
        }
    }

    /// A file found in the backup folder counts only when what is stored there
    /// matches, whatever its size and date.
    @Test func aDamagedBackupIsNotTakenForOne() async throws {
        try await with(cataloged: true) { setup in
            _ = try await setup.run()
            let file = setup.backup.appending(path: Self.day + "c.JPG")
            try Data(repeating: 0, count: 5004).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Setup.date], ofItemAtPath: file.path)
            let report = try #require(try await setup.run().backup)
            #expect(Self.reasons(report.notBackedUp) == ["c.JPG": .nameTaken])
            #expect(try Data(contentsOf: file) == Data(repeating: 0, count: 5004))
        }
    }

    /// Without a backup folder nothing of this happens.
    @Test func withoutABackupFolderLibraryPhotosAreLeftAlone() async throws {
        try await with(cataloged: true) { setup in
            _ = try await CopyImporter(catalog: setup.catalog).run(shots: try await setup.scan(), sourceRoot: setup.card,
                                                                   options: CopyImportOptions(destination: setup.photos))
            let result = try await CopyImporter(catalog: setup.catalog).run(
                shots: try await setup.scan(), sourceRoot: setup.card, options: CopyImportOptions(destination: setup.photos))
            #expect(result.backup == nil && result.imported == 0 && setup.backups.isEmpty)
        }
    }

    // MARK: The scan

    @Test func hiddenVideosAreCountedApart() async throws {
        try await with(cataloged: false) { setup in
            try setup.write("m.MOV", 7)
            let hidden = try await SourceScanner.scanSource(setup.card, reader: ImageIOMetadataReader(), includingVideos: false)
            #expect(hidden.shots.flatMap(\.files).count == 4 && hidden.hiddenVideos.map(\.name) == ["m.MOV"])
            let shown = try await SourceScanner.scanSource(setup.card, reader: ImageIOMetadataReader(), includingVideos: true)
            #expect(shown.shots.flatMap(\.files).count == 5 && shown.hiddenVideos.isEmpty)
        }
    }
}
