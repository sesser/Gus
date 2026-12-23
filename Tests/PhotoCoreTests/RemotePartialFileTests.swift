import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #401, part 3: downloads a crashed server import left behind are
/// swept, and nothing else in the person's folder is.
@Suite("Left-over server downloads")
struct RemotePartialFileTests {
    static let day: TimeInterval = 24 * 60 * 60

    /// Every entry of `folder`, hidden ones too.
    static func names(in folder: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    @Test("Only names an import makes are taken for its downloads")
    func names() {
        let uuid = "0F1E2D3C-4B5A-4978-8685-94A3B2C1D0EF"
        #expect(RemotePartialFiles.isName(RemotePartialFiles.make(in: URL(fileURLWithPath: "/x"), for: "IMG_1.CR3").lastPathComponent))
        #expect(RemotePartialFiles.isName(".download-\(uuid).jpg"))
        for other in ["download-\(uuid).jpg", ".download-\(uuid)", ".download-\(uuid).", ".download-\(uuid.lowercased()).jpg",
                      ".download-\(uuid).txt", ".download-\(uuid).jpg.xmp", ".download-\(uuid)-1.jpg", ".download-notes.jpg",
                      ".download-", ".DS_Store", "IMG_1.jpg", ".import-\(uuid).jpg"] {
            #expect(!RemotePartialFiles.isName(other), "\(other)")
        }
    }

    @Test("A sweep removes stale downloads and nothing else")
    func sweep() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Photos")
            let subfolder = folder.appending(path: "2026")
            try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
            func name() -> String { RemotePartialFiles.make(in: folder, for: "a.jpg").lastPathComponent }
            let stale = name(), below = name(), directory = name(), link = name(), linked = name(), twin = name()
            let kept = ["IMG_1.jpg", ".download-notes.jpg", ".hidden.jpg", ".download-\(UUID().uuidString).txt"]
            for file in [stale, linked] + kept { try Data("x".utf8).write(to: folder.appending(path: file)) }
            try Data("x".utf8).write(to: subfolder.appending(path: below))
            try FileManager.default.createDirectory(at: folder.appending(path: directory), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: folder.appending(path: link), withDestinationURL: folder.appending(path: "IMG_1.jpg"))
            // A second name for one of the person's files.
            try FileManager.default.linkItem(at: folder.appending(path: linked), to: folder.appending(path: twin))
            let before = try Self.names(in: folder)

            // Just written: a run may still be going.
            #expect(RemotePartialFiles.sweep(folder) == 0)
            #expect(RemotePartialFiles.sweep(folder, now: Date().addingTimeInterval(Self.day - 60)) == 0)
            #expect(try Self.names(in: folder) == before)

            #expect(RemotePartialFiles.sweep(folder, now: Date().addingTimeInterval(Self.day + 60)) == 1)
            #expect(try Self.names(in: folder) == before.subtracting([stale]))
            #expect(try Self.names(in: subfolder) == [below])
            #expect(RemotePartialFiles.sweep(root.appending(path: "nowhere")) == 0)
        }
    }

    @Test("A verified download given the photo's own old date is not stale")
    func oldModificationDate() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let file = RemotePartialFiles.make(in: root, for: "a.jpg")
            try Data("x".utf8).write(to: file)
            // What an import does just before it moves the file into place.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: file.path)
            #expect(RemotePartialFiles.sweep(root) == 0)
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
    }

    @Test("An import into a folder a crashed one left a download in removes it")
    func anImportSweepsItsDestination() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 1))
            let options = RemoteImportTests.options(root, setup)
            try FileManager.default.createDirectory(at: options.destination, withIntermediateDirectories: true)
            let left = RemotePartialFiles.make(in: options.destination, for: "a.jpg")
            let fresh = RemotePartialFiles.make(in: options.destination, for: "b.jpg")
            for file in [left, fresh] { try Data("half a photo".utf8).write(to: file) }
            let clock = Date().addingTimeInterval(Self.day + 60)
            let importer = RemoteImporter(catalog: setup.catalog, sidecars: nil, source: setup.client,
                                          metadataReader: ImageIOMetadataReader(), retry: .none, now: { clock })
            // Touched as the later run sees it: still being written.
            try FileManager.default.setAttributes([.modificationDate: clock], ofItemAtPath: fresh.path)
            let result = await importer.run(try await RemoteImportTests.listed(setup), options: options)
            #expect(result.imported == 1 && result.stop == nil)
            #expect(RemoteImportTests.files(in: options.destination).filter { $0.hasPrefix(".") } == [fresh.lastPathComponent])
        }
    }
}
