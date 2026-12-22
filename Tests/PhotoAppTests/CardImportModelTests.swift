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
            #expect(model.doneText == (copiesOnly ? "Imported 2 files. 1 duplicates were not copied."
                                       : "Imported 2 files. 1 were already in the library."))
            #expect(model.counter == 3)
            if !copiesOnly { #expect(try await library.catalog.allImages().count == 2) }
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
