import Foundation
@testable import PhotoCore
import PhotoFixtures
@testable import PhotoUI
import Testing

/// The import window's model on a scratch library: what it says when an
/// import ends, and the counter it goes on from (issue #398).
///
/// One at a time: a test sets `QuitGuard.allowsQuit`, which the models read.
@Suite("Card import model", .serialized, .timeLimit(.minutes(2)))
@MainActor
struct CardImportModelTests {
    /// A folder "Card" with one JPEG per name; the same seed gives the same content.
    private func makeCard(in root: URL, _ photos: [(name: String, seed: UInt64)]) throws -> URL {
        let card = root.appending(path: "Card", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        for photo in photos {
            try SyntheticImages.writeJPEG(to: card.appending(path: photo.name), width: 64, height: 48, seed: photo.seed)
        }
        return card
    }

    /// A model of its own (preferences in memory) with the card scanned.
    private func makeModel(_ library: ScratchLibrary, card: URL, copiesOnly: Bool = false) async -> CardImportModel {
        let model = CardImportModel(metadataReader: ImageIOMetadataReader(), presets: library.catalog,
                                    defaults: MemoryDefaults())
        if !copiesOnly { model.library = library.model }
        model.destination = library.root.appending(path: "Imported", directoryHint: .isDirectory)
        model.folderTemplate = ""
        model.fileTemplate = "{counter:3}"
        model.source = ImportSource.describe(card)
        await waitUntil { !model.isScanning }
        return model
    }

    @Test(arguments: [false, true]) func duplicatesAreCountedApartFromTheImportedFiles(copiesOnly: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 1), ("c.JPG", 2)])
            let model = await makeModel(library, card: card, copiesOnly: copiesOnly)
            #expect(model.selectedShots.count == 3)
            model.startImport()
            await waitUntil { model.doneText != nil }
            #expect(model.alertText == nil)
            // The catalog's keys: a test process has no compiled plurals ("1 duplicate was not copied." in the app).
            #expect(model.doneText == "Imported 2 files. 1 duplicates were not copied.")
            #expect(model.counter == 3)
            if !copiesOnly { #expect(try await library.catalog.allImages().count == 2) }
        }
    }

    /// The deletion question accounts for the files it leaves out.
    @Test(arguments: [false, true], [false, true])
    func theDeletionQuestionNamesTheDuplicates(copiesOnly: Bool, duplicate: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", duplicate ? 1 : 2)])
            let model = await makeModel(library, card: card, copiesOnly: copiesOnly)
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.pendingDeletion != nil }
            #expect(model.pendingDeletion?.files.count == (duplicate ? 1 : 2))
            #expect(model.deletionMessage == "Every one of them was copied and checked."
                    + (copiesOnly ? "" : " Photos that were already in the library are not deleted.")
                    + (duplicate ? " 1 duplicates were not copied and are not deleted." : ""))
            model.confirmDeletion(false)
            await waitUntil { model.doneText != nil }
            #expect(try FileManager.default.contentsOfDirectory(atPath: card.path).count == 2)
        }
    }

    /// Code review C1's example: the importer fills a dated folder, then the
    /// library app imports that folder with the same destination and
    /// templates. The files are their own destination, so nothing is offered.
    @Test func importingTheImportersFolderInPlaceOffersNothingForDeletion() async throws {
        try await ScratchLibrary.with([]) { library in
            let card = library.root.appending(path: "Card", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
            for (index, name) in ["a.JPG", "b.JPG", "c.JPG"].enumerated() {
                try SyntheticImages.writeJPEG(to: card.appending(path: name), width: 64, height: 48, seed: UInt64(index + 1),
                                              exif: .init(dateTimeOriginal: "2024:05:01 10:00:00"))
            }
            let importer = await makeModel(library, card: card, copiesOnly: true)
            importer.folderTemplate = "{capture:yyyy}/{capture:yyyy-MM-dd}"
            importer.fileTemplate = "{name}"
            importer.startImport()
            await waitUntil { importer.doneText != nil }
            let dated = importer.destination.appending(path: "2024/2024-05-01", directoryHint: .isDirectory)
            let copied = try FileManager.default.contentsOfDirectory(atPath: dated.path).sorted()
            #expect(copied == ["a.JPG", "b.JPG", "c.JPG"])

            let model = await makeModel(library, card: dated)
            model.folderTemplate = importer.folderTemplate
            model.fileTemplate = importer.fileTemplate
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.doneText != nil || model.pendingDeletion != nil }
            #expect(model.pendingDeletion == nil)
            #expect(model.doneText == "Imported 3 files")
            #expect(model.alertText == "Imported 3 files. 3 files were already in the destination folder and are not deleted.")
            #expect(try FileManager.default.contentsOfDirectory(atPath: dated.path).sorted() == copied)
            #expect(try await library.catalog.allImages().count == 3)
        }
    }

    /// One photo lies where it would be put and one is copied: the question
    /// says why the first stays, and the summary doesn't say it again. With
    /// "delete" off nothing is said of it.
    @Test(arguments: [true, false]) func aFileKeptInPlaceIsNamedOnce(deletes: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let folder = try makeCard(in: library.root, [("a.JPG", 1)])
            let deeper = folder.appending(path: "More", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: deeper, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: deeper.appending(path: "b.JPG"), width: 64, height: 48, seed: 2)
            let model = await makeModel(library, card: folder, copiesOnly: true)
            model.destination = folder
            model.fileTemplate = "{name}"
            model.deletesOriginals = deletes
            model.startImport()
            if deletes {
                await waitUntil { model.pendingDeletion != nil }
                #expect(model.pendingDeletion?.files.map(\.url.lastPathComponent) == ["b.JPG"])
                #expect(model.deletionMessage == "Every one of them was copied and checked."
                        + " 1 files were already in the destination folder and are not deleted.")
                model.confirmDeletion(true)
            }
            await waitUntil { model.doneText != nil }
            #expect(model.doneText == "Imported 2 files" && model.alertText == nil)
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "a.JPG").path))
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "b.JPG").path))
        }
    }

    /// What is where the source was when Delete is pressed.
    enum AtDelete: CaseIterable {
        case nothing, renamedFolder
        case anotherCard, anotherCardWithTheSameNames
        case sameCard
        /// The folder is there, on its volume, with other files of the same names.
        case replacedFiles
    }

    /// The source goes away while the deletion question waits (also when no
    /// window shows it yet). Another card is a folder said to be on another
    /// volume; `aCardPutInPlaceOfTheImportedOneIsNotTouched` has real ones.
    @Test(arguments: [false, true], AtDelete.allCases)
    func deleteAfterTheSourceWentAway(copiesOnly: Bool, then: AtDelete) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 2)])
            let model = await makeModel(library, card: card, copiesOnly: copiesOnly)
            model.deletesOriginals = true
            model.startImport()
            await waitUntil { model.pendingDeletion != nil }

            let pulled = library.root.appending(path: "Pulled", directoryHint: .isDirectory)
            try FileManager.default.moveItem(at: card, to: pulled)
            // As when the volume goes: nothing is chosen any more.
            model.source = nil
            var there: [String] = []
            switch then {
            case .nothing:
                try FileManager.default.removeItem(at: pulled)
            case .renamedFolder:
                break
            case .anotherCard, .anotherCardWithTheSameNames, .replacedFiles:
                there = then == .anotherCard ? ["c.JPG", "d.JPG"] : ["a.JPG", "b.JPG"]
                let other = try makeCard(in: library.root, [(there[0], 3), (there[1], 4)])
                if then != .replacedFiles { model.volumeOf = { _ in SourceVolume(identity: "another card") } }
                model.refreshSources(preferring: other)
            case .sameCard:
                try FileManager.default.moveItem(at: pulled, to: card)
                model.refreshSources(preferring: card)
            }
            #expect(model.pendingDeletion?.source.name == "Card" && model.pendingDeletion?.files.count == 2)
            model.confirmDeletion(true)
            #expect(model.pendingDeletion == nil)
            await waitUntil { model.doneText != nil || model.alertText != nil }
            switch then {
            case .nothing, .renamedFolder, .anotherCard, .anotherCardWithTheSameNames:
                #expect(model.alertText == "No files were deleted. “Card” was removed or replaced after the import.")
            case .replacedFiles:
                #expect(model.alertText == "2 files no longer match what was copied and were not deleted.")
            case .sameCard:
                #expect(model.alertText == nil && model.doneText == "Imported 2 files")
            }
            #expect(((try? FileManager.default.contentsOfDirectory(atPath: card.path)) ?? []).sorted() == there)
            if then == .renamedFolder {
                #expect(try FileManager.default.contentsOfDirectory(atPath: pulled.path).count == 2)
            }
        }
    }

    /// Stop and Quit confirmed while the last photo is copied: the import ends
    /// as usual, and no question or alert comes up in the app that is quitting.
    @Test(arguments: [false, true]) func nothingIsAskedOrSaidWhileQuitting(inPlace: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1)])
            let model = await makeModel(library, card: card)
            if inPlace { model.destination = card }
            model.fileTemplate = "{name}"
            model.deletesOriginals = true
            QuitGuard.allowsQuit = true
            defer { QuitGuard.allowsQuit = false }
            model.startImport()
            await waitUntil { model.doneText != nil || model.pendingDeletion != nil }
            #expect(model.pendingDeletion == nil && model.alertText == nil)
            #expect(FileManager.default.fileExists(atPath: card.appending(path: "a.JPG").path))
        }
    }

    /// A pulled card (C6): the importer's counter stays for when it is back;
    /// with a library it goes on, as after any import.
    @Test(arguments: [true, false]) func aPulledCardKeepsTheImportersCounter(copiesOnly: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 2)])
            let model = await makeModel(library, card: card, copiesOnly: copiesOnly)
            try FileManager.default.removeItem(at: card)
            model.startImport()
            await waitUntil { model.alertText != nil }
            #expect(model.alertText == "Imported 0 files. 2 could not be copied.")
            #expect(model.counter == (copiesOnly ? 1 : 3))
        }
    }

    /// The card stops answering after the first photo while its folder is
    /// still there (QA Q1). Put back and imported again, every photo is in the
    /// destination once: the importer gives the same names again, and the
    /// library app goes on with the photos it doesn't have.
    @Test(arguments: [true, false]) func aCardPulledPartWayIsImportedOnceInAll(copiesOnly: Bool) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 2), ("c.JPG", 3), ("d.JPG", 4)])
            let model = await makeModel(library, card: card, copiesOnly: copiesOnly)
            model.makeImporter = { catalog, sidecars in
                CopyImporter(catalog: catalog, sidecars: sidecars) { url in
                    guard url.lastPathComponent == "a.JPG" else { throw POSIXError(.ENXIO) }
                    return try FileHandle(forReadingFrom: url)
                }
            }
            model.startImport()
            await waitUntil { model.alertText != nil }
            #expect(model.alertText == "Imported 1 files. 3 could not be copied.")
            #expect(FileManager.default.fileExists(atPath: card.path))
            #expect(model.counter == (copiesOnly ? 1 : 5))

            model.makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
            model.rescan(keepingPicks: true)
            await waitUntil { model.selectedShots.count == (copiesOnly ? 4 : 3) }
            model.startImport()
            await waitUntil { model.doneText != nil }
            let there = try FileManager.default.contentsOfDirectory(at: model.destination, includingPropertiesForKeys: nil)
            #expect(there.map(\.lastPathComponent).sorted()
                    == (copiesOnly ? ["001.JPG", "002.JPG", "003.JPG", "004.JPG"] : ["001.JPG", "005.JPG", "006.JPG", "007.JPG"]))
            #expect(Set(try there.map { try Data(contentsOf: $0) }).count == 4)
            #expect(model.counter == (copiesOnly ? 5 : 8))
        }
    }

    /// Without a catalog, the next import recognizes what this one copied by
    /// getting the same names again (code review C2). The import ends at
    /// b.JPG: something of its size has its name, and it can't be read to compare.
    @Test(arguments: ["{counter:3}", "{seq:3}"])
    func theImporterFindsWhatAnEndedImportCopied(template: String) async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 2), ("c.JPG", 3)])
            let model = await makeModel(library, card: card, copiesOnly: true)
            model.fileTemplate = template
            let second = card.appending(path: "b.JPG")
            let inTheWay = model.destination.appending(path: "002.JPG")
            try FileManager.default.createDirectory(at: model.destination, withIntermediateDirectories: true)
            try Data(count: Data(contentsOf: second).count).write(to: inTheWay)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: second.path)
            model.startImport()
            await waitUntil { model.alertText != nil }
            #expect(model.alertText?.hasPrefix("Import failed") == true)
            #expect(model.counter == 1)

            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: second.path)
            try FileManager.default.removeItem(at: inTheWay)
            model.rescan(keepingPicks: true)
            await waitUntil { model.shots.count == 3 }
            model.startImport()
            await waitUntil { model.doneText != nil }
            #expect(model.doneText == "Imported 3 files")
            #expect(try FileManager.default.contentsOfDirectory(atPath: model.destination.path).sorted()
                    == ["001.JPG", "002.JPG", "003.JPG"])
        }
    }

    /// b.JPG can't be cataloged, so the import ends there: the next one's
    /// names go on after a.JPG's.
    @Test func anImportThatEndsEarlyKeepsItsCounter() async throws {
        try await ScratchLibrary.with([]) { library in
            let card = try makeCard(in: library.root, [("a.JPG", 1), ("b.JPG", 2), ("c.JPG", 3)])
            try await library.catalog.database.write { db in
                try db.execute(sql: """
                    CREATE TRIGGER refuseSecond BEFORE INSERT ON image WHEN NEW.fileName = '002.JPG'
                    BEGIN SELECT RAISE(ABORT, 'refused'); END
                    """)
            }
            let model = await makeModel(library, card: card)
            model.startImport()
            await waitUntil { model.alertText != nil }
            #expect(model.alertText?.hasPrefix("Import failed") == true)
            #expect(model.counter == 2)
            #expect(try await library.catalog.allImages().map(\.fileName) == ["001.JPG"])
            #expect(try FileManager.default.contentsOfDirectory(atPath: model.destination.path) == ["001.JPG"])
        }
    }
}
