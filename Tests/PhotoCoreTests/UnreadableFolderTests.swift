import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #401, part 6: folders an import can't read are reported, not left
/// out in silence.
@Suite("Unreadable folders in an import")
struct UnreadableFolderTests {
    /// `Card/a.jpg`, `Card/Locked/b.jpg` (the folder unlistable) and
    /// `Card/.Hidden/c.jpg` (unlistable too, but never looked into).
    static func withCard(_ body: (URL) async throws -> Void) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = root.resolvingSymlinksInPath().appending(path: "Card")
            let locked = ["Locked", ".Hidden"].map { card.appending(path: $0) }
            for folder in locked { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            for (index, file) in ["a.jpg", "Locked/b.jpg", ".Hidden/c.jpg"].enumerated() {
                try SyntheticImages.writeJPEG(to: card.appending(path: file), width: 32, height: 24, seed: UInt64(index + 1))
            }
            func setPermissions(_ mode: Int) throws {
                for folder in locked { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path) }
            }
            try setPermissions(0o000)
            defer { try? setPermissions(0o755) }
            try await body(card)
        }
    }

    @Test("A folder import counts an unreadable folder as a failure, with its reason, and imports the rest")
    func folderImport() async throws {
        try await Self.withCard { card in
            let catalog = try Catalog.makeInMemory()
            let summary = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(card)
            #expect(summary.progress.imported == 1)
            #expect(summary.progress.failed == 1)
            #expect(summary.failures.map(\.path) == [card.appending(path: "Locked").path])
            #expect(summary.failures.first?.reason.isEmpty == false)
            // What the batch's Activity message counts as "Could not import".
            var queue = FolderImportQueue()
            queue.enqueue([card])
            _ = queue.next()
            queue.record(summary)
            #expect(queue.totals.failed == 1)
        }
    }

    @Test("A card's scan names it beside the shots")
    func cardScan() async throws {
        try await Self.withCard { card in
            let scan = try await SourceScanner.scanSource(card, reader: ImageIOMetadataReader())
            #expect(scan.shots.map(\.primary.name) == ["a.jpg"])
            #expect(scan.unreadable.map(\.path) == [card.appending(path: "Locked").path])
        }
    }

    @Test("A folder that can be listed but not entered is named too")
    func folderThatCannotBeEntered() async throws {
        try await Self.withCard { card in
            let folder = card.appending(path: "Locked")
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: folder.path)
            let scan = try FileScanner.scan(card)
            #expect(scan.files.map(\.url.lastPathComponent) == ["a.jpg"])
            #expect(scan.unreadable.map(\.path) == [folder.path])
        }
    }

    @Test("A source that can't be read at all is an error, not an empty source")
    func unreadableRoot() async throws {
        try await Self.withCard { card in
            #expect(throws: (any Error).self) { try FileScanner.scan(card.appending(path: "Locked")) }
            #expect(throws: (any Error).self) { try FileScanner.scan(card.appending(path: "Nowhere")) }
        }
    }
}
