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
            // A short title, the detail in the message (design review D1).
            let alert = try #require(model.serverAlert)
            #expect(alert.title == "Some of “\(source.name)” can't be read")
            #expect(alert.message == "Anything listed below is left out of the import. Don't erase the originals until you have checked it.\n\nTrip/Day 2")
            #expect(model.alertText == nil)
            let messages = library.model.activity.messages
            #expect(messages.last?.isWarning == (copiesOnly ? nil : true))
            #expect(messages.last?.text == (copiesOnly ? nil : "Some of “\(source.name)” can't be read. Left out of the import:\nTrip/Day 2"))

            // Scanned again: said already.
            model.serverAlert = nil
            model.rescan(keepingPicks: true)
            await waitUntil { !model.isScanning }
            #expect(model.serverAlert == nil)
        }
    }

    /// A folder added without copying names it too (code review C2), after
    /// the counts, by its path in the folder.
    @Test func aFolderImportNamesItInActivity() async throws {
        try await ScratchLibrary.with([]) { library throws in
            let folder = library.root.appending(path: "Shoot", directoryHint: .isDirectory)
            let locked = (1...12).map { folder.appending(path: String(format: "Day %02d", $0), directoryHint: .isDirectory) }
            for url in locked { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            try SyntheticImages.writeJPEG(to: folder.appending(path: "a.JPG"), width: 32, height: 24, seed: 1)
            func setPermissions(_ mode: Int, _ urls: some Sequence<URL>) throws {
                for url in urls { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
            }
            defer { try? setPermissions(0o755, locked) }

            @MainActor func add() async -> String? {
                let posts = library.activityPosts
                library.model.folderImport.importFolder(folder)
                await waitUntil { library.activityPosts > posts }
                #expect(library.model.activity.messages.last?.isWarning == true)
                return library.model.activity.messages.last?.text
            }
            try setPermissions(0o000, locked.prefix(1))
            #expect(await add() == "Imported: 1. Already in the library: 0. Could not import: 1."
                + "\nSome of “Shoot” can't be read. Left out of the import:\nDay 01")
            // Up to ten are named.
            try setPermissions(0o000, locked)
            let text = try #require(await add())
            #expect(text.hasSuffix("\nDay 10\nAnd 2 more."))
        }
    }
}
