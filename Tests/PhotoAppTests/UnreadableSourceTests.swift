import Foundation
import PhotoCore
import PhotoFixtures
@testable import PhotoApp
@testable import PhotoUI
import Testing

/// The import window on a card with a folder it can't read (issue #401, part 6).
@MainActor
@Suite("Import window: a card it can't read all of", .timeLimit(.minutes(2)))
struct UnreadableSourceTests {
    @Test(arguments: [false, true])
    func theFolderIsNamedOnceBeforeTheImport(copiesOnly: Bool) async throws {
        try await ScratchLibrary.with([]) { library throws in
            let card = library.root.appending(path: "Card", directoryHint: .isDirectory)
            let locked = card.appending(path: "Trip/Day 2", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: card.appending(path: "a.JPG"), width: 32, height: 24, seed: 1)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

            let model = CardImportModel(metadataReader: ImageIOMetadataReader(), presets: library.catalog,
                                        defaults: MemoryDefaults())
            if !copiesOnly { model.library = library.model }
            let source = ImportSource.describe(card)
            model.source = source
            await waitUntil { !model.isScanning }
            #expect(model.shots.map(\.primary.name) == ["a.JPG"])
            #expect(model.readError == nil)
            let text = try #require(model.alertText)
            #expect(text.contains(source.name) && text.hasSuffix("\nTrip/Day 2"))
            let messages = library.model.activity.messages
            #expect(messages.last?.isWarning == (copiesOnly ? nil : true))
            #expect(messages.last?.text == (copiesOnly ? nil : text))

            // Scanned again: said already.
            model.alertText = nil
            model.rescan(keepingPicks: true)
            await waitUntil { !model.isScanning }
            #expect(model.alertText == nil)
        }
    }
}
