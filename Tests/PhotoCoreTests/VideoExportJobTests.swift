import AVFoundation
import Foundation
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Videos in File ▸ Export… and Duplicate (issue #368: R1, R12, R16, R24;
/// AC1, AC8, AC13).
@Suite("Video export job", .videoWork)
struct VideoExportJobTests {
    struct Library {
        let folder: URL
        let output: URL
        let catalog: Catalog
        let job: ExportJob

        func items() async throws -> [CatalogItem] {
            try await catalog.libraryItems(matching: LibraryFilter())
        }

        func item(_ fileName: String) async throws -> CatalogItem {
            try #require(try await items().first { $0.fileName == fileName })
        }
    }

    /// Three one-second clips (a.mov, b.mov, c.mov) and a photo (d.jpg).
    func makeLibrary(_ root: URL) async throws -> Library {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, name) in ["a.mov", "b.mov", "c.mov"].enumerated() {
            try await SyntheticVideo.write(to: folder.appending(path: name),
                                           options: .init(width: 160, height: 120, seconds: 1, seed: UInt64(index + 1)))
        }
        try SyntheticImages.writeJPEG(to: folder.appending(path: "d.jpg"), width: 120, height: 80, seed: 4)
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: MediaMetadataReader(photos: ImageIOMetadataReader()))
            .importFolder(folder)
        let renderer = ExportRenderer(generator: PreviewGenerator())
        return Library(folder: folder, output: root.appending(path: "Out"), catalog: catalog,
                       job: ExportJob(catalog: catalog, renderer: renderer))
    }

    static func request(_ ids: [Int64], to destination: URL, policy: ExportConflictPolicy = .keepBoth,
                        format: VideoExportSettings.Format = .mp4) -> ExportRequest {
        var settings = ExportSettings()
        settings.sizing = .longEdge
        settings.edgeLength = 100
        return ExportRequest(versionIDs: ids, settings: settings, destination: destination, policy: policy,
                             includesVideos: true, video: VideoExportSettings(format: format, size: .original))
    }

    /// AC8: three videos, one offline: two are written and the third is
    /// named; the batch goes on, and the photo beside them is exported too.
    @Test func anOfflineVideoIsNamedAndTheRestAreWritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let targets = try await library.items()
            let resolved = ExportTargets.resolveIncludingVideos(targets)
            #expect(resolved.photos == 1 && resolved.videos == 3)
            var items = try await library.job.items(for: resolved.versionIDs)
            let offline = try #require(items.firstIndex { $0.details.image.fileName == "b.mov" })
            items[offline].isOnline = false
            let reported = Mutex<[Double]>([])
            let summary = await library.job.run(Self.request(resolved.versionIDs, to: library.output), items: items) {
                done, _ in reported.withLock { $0.append(done) }
            }
            #expect(Set(summary.written.map(\.lastPathComponent)) == ["a.mp4", "c.mp4", "d.jpg"])
            #expect(summary.failures.map(\.fileName) == ["b.mov"])
            #expect(summary.failures.map(\.reason) == [.offline(volumeName: items[offline].details.volume.name)])
            #expect(summary.skippedVideos == 0)
            // Activity's bar moves within a video, not only between items (design §9).
            let values = reported.withLock { $0 }
            #expect(values.contains { $0 != $0.rounded(.down) })
            // Every item counts once it ends, the failed one too.
            #expect(values.last == 4)
        }
    }

    /// Review F1: a watermark the library no longer holds stops photo
    /// exports before they start, but not a videos-only one, whose sheet has
    /// no Watermark section to say so: videos take no watermark, so they are
    /// written as they would be without it.
    @Test func aMissingWatermarkDoesNotHoldBackVideos() async throws {
        var settings = ExportSettings()
        let gone = Watermark(identifier: String(repeating: "0", count: 64), name: "gone.png")
        settings.watermarkEnabled = true
        settings.watermark = gone
        #expect(settings.requiredWatermark(exportsPhotos: true) == gone)
        #expect(settings.requiredWatermark(exportsPhotos: false) == nil)
        settings.watermarkEnabled = false
        #expect(settings.requiredWatermark(exportsPhotos: true) == nil)

        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let targets = try await library.items().filter { ["a.mov", "d.jpg"].contains($0.fileName) }
            let ids = ExportTargets.resolveIncludingVideos(targets).versionIDs
            var request = Self.request(ids, to: library.output)
            request.settings.watermarkEnabled = true
            request.settings.watermark = gone
            let items = try await library.job.items(for: ids)
            let summary = await library.job.run(request, items: items) { _, _ in }
            #expect(summary.written.map(\.lastPathComponent) == ["a.mp4"])
            #expect(summary.failures.map(\.fileName) == ["d.jpg"])
            #expect(summary.failures.map(\.reason) == [.missingWatermark])
        }
    }

    /// AC8: Replace aimed at the masters' own folder never replaces a master:
    /// the export is written under a numbered name. AC1: the master's bytes
    /// and modification date are unchanged, and nothing else is made beside it.
    @Test func replacingInTheMastersFolderWritesANumberedName() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let clip = try await library.item("a.mov")
            let master = library.folder.appending(path: "a.mov")
            let bytes = try Data(contentsOf: master)
            let modified = try FileManager.default.attributesOfItem(atPath: master.path)[.modificationDate] as? Date
            let before = try FileManager.default.contentsOfDirectory(atPath: library.folder.path).sorted()
            let trimmed = VideoEdits(trim: VideoTrim(timescale: 600, start: 120, end: 480)).editStack
            try await library.catalog.setEditStack(trimmed, forVersion: clip.versionID, historyLabel: "Trim")

            let request = Self.request([clip.versionID], to: library.folder, policy: .overwrite, format: .mov)
            let items = try await library.job.items(for: [clip.versionID])
            let clashes = try await library.job.clashes(for: items, settings: request.settings, in: library.folder,
                                                        video: request.video)
            #expect(clashes.existing == 1 && clashes.masters == 1)
            let summary = await library.job.run(request)
            #expect(summary.failures.isEmpty && summary.protectedMasters == 1)
            let written = try #require(summary.written.first)
            #expect(written.lastPathComponent != "a.mov" && written.pathExtension == "mov")

            #expect(try Data(contentsOf: master) == bytes)
            #expect(try FileManager.default.attributesOfItem(atPath: master.path)[.modificationDate] as? Date == modified)
            let after = try FileManager.default.contentsOfDirectory(atPath: library.folder.path).sorted()
            #expect(after == (before + [written.lastPathComponent]).sorted())
            let exported = AVURLAsset(url: written)
            #expect(abs(try await exported.load(.duration).seconds - 0.6) < 0.05)
        }
    }

    /// A video whose stored edits this build can't read is not exported
    /// without them (design §2): it fails with that reason.
    @Test func unreadableEditsFailTheVideoNotTheBatch() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let clip = try await library.item("c.mov")
            let later = EditStack(operations: [EditOperation(kind: "videoLater", parameters: ["volume": .number(0.5)])])
            try await library.catalog.setEditStack(later, forVersion: clip.versionID, historyLabel: "Audio")
            let ids = ExportTargets.resolveIncludingVideos(try await library.items()).versionIDs
            let summary = await library.job.run(Self.request(ids, to: library.output))
            #expect(summary.failures.map(\.reason) == [.unreadableEdits])
            #expect(summary.written.count == 3)
        }
    }

    /// Photo-only callers (`photocli export`, Publish) still leave videos out.
    @Test func requestsWithoutVideosSkipThem() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let ids = ExportTargets.resolveIncludingVideos(try await library.items()).versionIDs
            var request = Self.request(ids, to: library.output)
            request.includesVideos = false
            let summary = await library.job.run(request)
            #expect(summary.skippedVideos == 3 && summary.written.map(\.lastPathComponent) == ["d.jpg"])
        }
    }

    /// One export at a time (R24, owner ruling 2026-12-08): Export is off
    /// while one runs, on for videos alone, and Publish stays photo-only.
    @Test func exportIsOfferedForVideosButNotWhileOneRuns() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let clips = try await library.items().filter(\.isVideo)
            #expect(ExportTargets.canExport(clips, isExporting: false, includingVideos: true))
            #expect(!ExportTargets.canExport(clips, isExporting: true, includingVideos: true))
            #expect(!ExportTargets.canExport(clips, isExporting: false))
            #expect(ExportTargets.resolve(clips).versionIDs.isEmpty)
        }
    }

    /// AC13: a duplicated video takes the trim, then holds one of its own.
    @Test func aDuplicatedVideoCanHoldADifferentTrim() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root)
            let clip = try await library.item("a.mov")
            let first = VideoTrim(timescale: 600, start: 60)
            try await library.catalog.setEditStack(VideoEdits(trim: first).editStack, forVersion: clip.versionID,
                                                   historyLabel: "Set In Point")
            let copyID = try #require(try await library.catalog.duplicateVersions(ids: [clip.versionID]).first?.copyVersionID)
            #expect(try await library.catalog.libraryItems(versionIDs: [copyID]).first?.videoTrim == first)
            let second = VideoTrim(timescale: 600, end: 300)
            try await library.catalog.setEditStack(VideoEdits(trim: second).editStack, forVersion: copyID,
                                                   historyLabel: "Set Out Point")
            let items = try await library.catalog.libraryItems(versionIDs: [clip.versionID, copyID])
            #expect(Set(items.map(\.videoTrim)) == [first, second])
        }
    }

    /// R23: the sheet says which videos are HDR before they are exported in SDR.
    @Test func hdrClipsAreFoundFromTheirFiles() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let hdr = root.appending(path: "hdr.mov")
            let sdr = root.appending(path: "sdr.mov")
            try await SyntheticVideo.write(to: hdr, options: .init(width: 160, height: 120, seconds: 0.5, hdr: true))
            try await SyntheticVideo.write(to: sdr, options: .init(width: 160, height: 120, seconds: 0.5))
            #expect(await VideoFrames.isHDR(hdr))
            #expect(await !VideoFrames.isHDR(sdr))
            #expect(await !VideoFrames.isHDR(root.appending(path: "missing.mov")))
        }
    }
}
