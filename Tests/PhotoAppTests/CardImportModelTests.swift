import Foundation
import PhotoCore
import PhotoFixtures
@testable import PhotoUI
import Testing

/// The import window's model on a scratch library: what it says when an
/// import ends, and the counter it goes on from (issue #398).
@Suite("Card import model", .timeLimit(.minutes(2)))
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
            #expect(model.pendingDeletion?.count == (duplicate ? 1 : 2))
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
            #expect(try FileManager.default.contentsOfDirectory(atPath: dated.path).sorted() == copied)
            #expect(try await library.catalog.allImages().count == 3)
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
