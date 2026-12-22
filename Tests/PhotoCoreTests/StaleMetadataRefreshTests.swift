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
        /// Fails every read, as a broken ExifTool does.
        let isBroken: Bool
        private let reads = Mutex<[[String]]>([])
        /// Runs before each read answers.
        let onRead: @Sendable () throws -> Void

        init(crashing: Set<String> = [], isBroken: Bool = false, onRead: @escaping @Sendable () throws -> Void = {}) {
            self.crashing = crashing
            self.isBroken = isBroken
            self.onRead = onRead
        }

        var readNames: [[String]] { reads.withLock { $0 } }

        func metadata(for urls: [URL]) async throws -> [URL: ImageMetadata] {
            // As the ExifTool reader does when a batch holds only videos.
            guard !urls.isEmpty else { return [:] }
            let names = urls.map(\.lastPathComponent)
            reads.withLock { $0.append(names) }
            try onRead()
            if isBroken || !crashing.isDisjoint(with: names) { throw ExifToolMetadataReader.Failure.processExited }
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

    @Test("A broken reader ends the run after one batch, with every master still due, a video and a locked file among them")
    func aBrokenReaderEndsTheRun() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: (1...8).map { "\($0).jpg" })
            let first = try #require(try await fixture.catalog.staleMetadata(onVolumes: fixture.volumes, limit: 1).first)
            try Self.setPermissions(0o000, first.url)
            let photos = CrashingReader(isBroken: true)
            // The second is taken for a video: another reader answers for it.
            let second = try await fixture.catalog.staleMetadata(onVolumes: fixture.volumes, limit: 2)[1]
            let clip = second.url.deletingPathExtension().appendingPathExtension("mov")
            try FileManager.default.moveItem(at: second.url, to: clip)
            let path = clip.lastPathComponent
            try await fixture.catalog.database.write { db in
                try db.execute(sql: "UPDATE image SET relativePath = replace(relativePath, ?, ?) WHERE id = ?",
                               arguments: [second.url.lastPathComponent, path, second.imageID])
            }
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog,
                                                        reader: MediaMetadataReader(photos: photos, videos: CrashingReader()),
                                                        batchSize: 4)
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 0, leftDue: 4, readerFailed: true))
            // The batch, and the question whether the reader works at all.
            #expect(photos.readNames.count == 2)
            #expect(try await fixture.due().count == 8)
        }
    }

    @Test("Files that all fail don't keep the run from the photos after them")
    func failingFilesDoNotEndTheRun() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: (1...8).map { "\($0).jpg" })
            let order = try await fixture.due()
            let reader = CrashingReader(crashing: Set(order.prefix(4)))
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: reader, batchSize: 4)
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 4, leftDue: 4))
            #expect(try await fixture.due() == Array(order.prefix(4)))
        }
    }

    /// Stands in for ExifTool: answers its commands with a serial number, and
    /// dies when asked for a file named crash.jpg, before it answers.
    static func dyingExifTool(in folder: URL) throws -> any MetadataReader {
        let tool = folder.appending(path: "exiftool")
        try Data(#"""
        #!/bin/sh
        files=
        while IFS= read -r line; do
          case "$line" in
            */crash.jpg) kill -9 $$ ;;
            /*) files="$files,{\"SourceFile\":\"$line\",\"SerialNumber\":\"S2\"}" ;;
            -execute*) printf '[%s]\n{ready%s}\n' "${files#,}" "${line#-execute}"; files= ;;
          esac
        done
        """#.utf8).write(to: tool)
        try setPermissions(0o755, tool)
        return MediaMetadataReader(photos: FallbackMetadataReader(primary: ExifToolMetadataReader(executableURL: tool, processCount: 1),
                                                                  fallback: ImageIOMetadataReader()))
    }

    /// Without `F_SETNOSIGPIPE` this ends the whole test process (signal 13):
    /// the reader drops the dead process's session, which writes to its pipe.
    @Test("ExifTool dying on a file doesn't take the app along: the others are read, that file stays due")
    func exifToolDies() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "crash.jpg", "b.jpg"])
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.dyingExifTool(in: root))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 2, leftDue: 1))
            #expect(try await fixture.due() == ["crash.jpg"])
            let read = try await fixture.catalog.allImages().filter { $0.cameraSerial == "S2" }.map(\.fileName).sorted()
            #expect(read == ["a.jpg", "b.jpg"])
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

    /// The app's readers, by name: ExifTool answers for a file it can't open
    /// with an entry holding only its name, ImageIO doesn't answer.
    static let readers: [String] = ["ImageIO"] + (ExifToolMetadataReader.locateExecutable() == nil ? [] : ["ExifTool"])

    static func reader(_ name: String) throws -> any MetadataReader {
        guard name == "ExifTool" else { return MediaMetadataReader(photos: ImageIOMetadataReader()) }
        let exifTool = ExifToolMetadataReader(executableURL: try #require(ExifToolMetadataReader.locateExecutable()), processCount: 1)
        return MediaMetadataReader(photos: FallbackMetadataReader(primary: exifTool, fallback: ImageIOMetadataReader()))
    }

    /// Values an earlier read stored, which the test files don't hold.
    static func store(_ fixture: Fixture) async throws {
        try await fixture.catalog.database.write { db in
            try db.execute(sql: "UPDATE image SET latitude = 47.5, longitude = -122.25, cameraSerial = 'S1', focalLength35mm = 50")
        }
    }

    /// The files whose stored values are all still there.
    static func keeping(_ fixture: Fixture) async throws -> [String] {
        try await fixture.catalog.allImages().filter {
            $0.latitude == 47.5 && $0.longitude == -122.25 && $0.cameraSerial == "S1" && $0.focalLength35mm == 50
        }.map(\.fileName).sorted()
    }

    static func setPermissions(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    @Test("A file that can't be opened keeps its stored values and stays due", arguments: readers)
    func unopenedFileKeepsItsValues(reader: String) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "locked.jpg"])
            try await Self.store(fixture)
            let locked = fixture.folder.appending(path: "locked.jpg")
            try Self.setPermissions(0o000, locked)
            let refresh = StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader(reader))
            #expect(try await refresh.run(onVolumes: fixture.volumes) == .init(checked: 1, leftDue: 1))
            #expect(try await fixture.due() == ["locked.jpg"])
            // The one that opened was read: these values are not in it.
            #expect(try await Self.keeping(fixture) == ["locked.jpg"])

            // Once it opens, the next run reads it.
            try Self.setPermissions(0o644, locked)
            #expect(try await refresh.run(onVolumes: fixture.volumes) == .init(checked: 1, leftDue: 0))
            #expect(try await Self.keeping(fixture).isEmpty)
        }
    }

    @Test("Photos in a folder without permission are not taken for deleted", arguments: readers)
    func lockedFolderStaysDue(reader: String) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "b.jpg"])
            try await Self.store(fixture)
            try Self.setPermissions(0o000, fixture.folder)
            defer { try? Self.setPermissions(0o755, fixture.folder) }
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader(reader))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 0, leftDue: 2))
            #expect(try await fixture.due() == ["a.jpg", "b.jpg"])
            #expect(try await Self.keeping(fixture) == ["a.jpg", "b.jpg"])
        }
    }

    @Test("A file that opens but holds nothing keeps its stored values and stays due until it can be read", arguments: readers)
    func damagedFilesKeepTheirValues(reader: String) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let damaged = ["cut.jpg", "empty.jpg", "zeros.jpg"]
            let fixture = try await Self.fixture(root, names: damaged + ["whole.jpg"])
            try await Self.store(fixture)
            func url(_ name: String) -> URL { fixture.folder.appending(path: name) }
            let whole = try Dictionary(uniqueKeysWithValues: damaged.map { ($0, try Data(contentsOf: url($0))) })
            try whole["cut.jpg"]?.prefix(60).write(to: url("cut.jpg"))
            try Data().write(to: url("empty.jpg"))
            try Data(count: 5000).write(to: url("zeros.jpg"))
            let refresh = StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader(reader))
            #expect(try await refresh.run(onVolumes: fixture.volumes) == .init(checked: 1, leftDue: 3))
            #expect(try await fixture.due().sorted() == damaged)
            #expect(try await Self.keeping(fixture) == damaged)

            // The good files are back: read, though they hold none of the values.
            for (name, data) in whole { try data.write(to: url(name)) }
            #expect(try await refresh.run(onVolumes: fixture.volumes) == .init(checked: 3, leftDue: 0))
            #expect(try await Self.keeping(fixture).isEmpty)
        }
    }

    @Test("A photo without metadata is read once: with nothing stored there is nothing to lose", arguments: readers)
    func noMetadataIsDone(reader: String) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["screenshot.jpg", "empty.jpg"])
            // Nor does one whose answer is wholly empty come back every launch.
            try Data().write(to: fixture.folder.appending(path: "empty.jpg"))
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader(reader))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 2, leftDue: 0))
            #expect(try await fixture.due().isEmpty)
        }
    }

    @Test("A deleted photo is done with, its values kept")
    func deletedKeepsItsValues() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["gone.jpg"])
            try await Self.store(fixture)
            try FileManager.default.removeItem(at: fixture.folder.appending(path: "gone.jpg"))
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader("ImageIO"))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 1, leftDue: 0))
            #expect(try await Self.keeping(fixture) == ["gone.jpg"])
        }
    }

    @Test("An answer about a file that stopped opening during the read is not stored")
    func accessLostDuringTheRead() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let fixture = try await Self.fixture(root, names: ["a.jpg", "b.jpg"])
            try await Self.store(fixture)
            let lost = fixture.folder.appending(path: "b.jpg")
            let reader = CrashingReader(crashing: []) { try Self.setPermissions(0o000, lost) }
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: reader).run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 1, leftDue: 1))
            #expect(try await fixture.due() == ["b.jpg"])
            #expect(try await Self.keeping(fixture) == ["b.jpg"])
        }
    }

    @Test("A video that can't be opened stays due with its values too", .videoWork)
    func unopenedVideoStaysDue() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = root.appending(path: "Shoot/clip.mov")
            try FileManager.default.createDirectory(at: clip.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await SyntheticVideo.write(to: clip, options: .init(width: 64, height: 48, seconds: 0.2))
            let fixture = try await Self.fixture(root, names: [])
            try await Self.store(fixture)
            #expect(await VideoMetadataReader.read(clip) != nil)
            try Self.setPermissions(0o000, clip)
            // AVFoundation gives no answer at all.
            #expect(await VideoMetadataReader.read(clip) == nil)
            let report = try await StaleMetadataRefresh(catalog: fixture.catalog, reader: try Self.reader("ImageIO"))
                .run(onVolumes: fixture.volumes)
            #expect(report == .init(checked: 0, leftDue: 1))
            #expect(try await Self.keeping(fixture) == ["clip.mov"])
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
