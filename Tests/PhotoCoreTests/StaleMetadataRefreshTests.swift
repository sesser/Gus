import Foundation
import GRDB
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #401, part 2: a metadata batch whose read fails stays due.
@Suite("Stale metadata refresh")
struct StaleMetadataRefreshTests {
    /// Fails any read that includes one of `crashing`, as ExifTool does when
    /// it dies on a file; gives every other file an artist.
    final class CrashingReader: MetadataReader {
        let crashing: Set<String>
        private let reads = Mutex<[[String]]>([])
        /// Runs before each read answers.
        let onRead: @Sendable () throws -> Void

        init(crashing: Set<String>, onRead: @escaping @Sendable () throws -> Void = {}) {
            self.crashing = crashing
            self.onRead = onRead
        }

        var readNames: [[String]] { reads.withLock { $0 } }

        func metadata(for urls: [URL]) async throws -> [URL: ImageMetadata] {
            let names = urls.map(\.lastPathComponent)
            reads.withLock { $0.append(names) }
            try onRead()
            if !crashing.isDisjoint(with: names) { throw ExifToolMetadataReader.Failure.processExited }
            var fresh = ImageMetadata()
            fresh.artist = "Read"
            return Dictionary(uniqueKeysWithValues: urls.filter { !$0.lastPathComponent.hasPrefix("unreadable") }.map { ($0, fresh) })
        }
    }

    struct Fixture {
        var catalog: Catalog
        var folder: URL
        var volumes: Set<Int64>

        func due() async throws -> [String] {
            try await catalog.staleMetadata(onVolumes: volumes, limit: 1000).map(\.url.lastPathComponent)
        }

        func artists() async throws -> [String: String] {
            Dictionary(uniqueKeysWithValues: try await catalog.allImages().compactMap { image in
                image.artist.map { (image.fileName, $0) }
            })
        }
    }

    /// Real files, cataloged as an older reader left them.
    static func fixture(_ root: URL, names: [String]) async throws -> Fixture {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, name) in names.enumerated() {
            try SyntheticImages.writeJPEG(to: folder.appending(path: name), width: 32, height: 24, seed: UInt64(index + 1))
        }
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        try await catalog.database.write { db in try db.execute(sql: "UPDATE image SET metadataRevision = 1") }
        return Fixture(catalog: catalog, folder: folder, volumes: Set(try await catalog.volumes().compactMap(\.id)))
    }

    @Test("A batch that fails is read file by file: only the file that fails alone stays due, for the next run")
    func onlyTheFailingFileStaysDue() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let names = (1...6).map { "\($0).jpg" }
            let fixture = try await Self.fixture(root, names: names)
            let reader = CrashingReader(crashing: ["2.jpg"])
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: reader, batchSize: 3)
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 5, leftDue: 1))
            #expect(try await fixture.due() == ["2.jpg"])
            #expect(Set(try await fixture.artists().keys) == Set(names).subtracting(["2.jpg"]))
            // Once in its batch, once alone, and no more in this run.
            #expect(reader.readNames.filter { $0.contains("2.jpg") }.count == 2)

            // The next run reads it.
            let next = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: CrashingReader(crashing: []), batchSize: 3)
                .run(onVolumes: fixture.volumes)
            #expect(next == .init(checked: 1, leftDue: 0))
            #expect(try await fixture.due().isEmpty)
        }
    }

    @Test("A reader that always fails ends the run after one batch, with every master still due")
    func aBrokenReaderEndsTheRun() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let names = (1...6).map { "\($0).jpg" }
            let fixture = try await Self.fixture(root, names: names)
            let reader = CrashingReader(crashing: Set(names))
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: reader, batchSize: 3)
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 0, leftDue: 3, readerFailed: true))
            #expect(reader.readNames.count == 4)
            #expect(try await fixture.due().count == 6)
        }
    }

    @Test("A file nothing can read, or that is gone from a mounted disk, is done with")
    func unreadableIsDoneWith() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "unreadable-here.jpg", "unreadable-gone.jpg"])
            // As when it was deleted in the Finder.
            try FileManager.default.removeItem(at: fixture.folder.appending(path: "unreadable-gone.jpg"))
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: CrashingReader(crashing: []))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 3, leftDue: 0))
            #expect(try await fixture.due().isEmpty)
        }
    }

    @Test("A file whose disk went away during the run stays due")
    func unpluggedStaysDue() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "unreadable-gone.jpg"])
            try FileManager.default.removeItem(at: fixture.folder.appending(path: "unreadable-gone.jpg"))
            let asked = Mutex<Set<URL>>([])
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: CrashingReader(crashing: []),
                                                        isMounted: { volume in asked.withLock { _ = $0.insert(volume) }; return false })
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 1, leftDue: 1))
            #expect(try await fixture.due() == ["unreadable-gone.jpg"])
            let mountPaths = try await fixture.catalog.volumes().map(\.mountPath)
            #expect(asked.withLock { $0.map(\.path) } == mountPaths)
        }
    }

    @Test("A cancelled read marks nothing")
    func cancellation() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "b.jpg"])
            let refresh = StaleMetadataRefresh(catalog: fixture.catalog,
                                               reader: CrashingReader(crashing: []) { throw CancellationError() })
            await #expect(throws: CancellationError.self) { _ = try await refresh.run(onVolumes: fixture.volumes) }
            #expect(try await fixture.due().count == 2)
        }
    }
}
