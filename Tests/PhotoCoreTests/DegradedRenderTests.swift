import CoreGraphics
import CoreImage
import Foundation
import OSLog
import PhotoFixtures
import Testing
@testable import PhotoCore

/// A render that left a step out or did it another way (issue #397,
/// `docs/features/degraded-render-cached/status.md`): it is shown, never
/// cached under its key, and an export fails for it unless only the demosaic
/// fell back (owner rulings, 2026-12-20). A cache file that can't be decoded
/// is removed and made again.
@Suite("Degraded renders", .offCooperativePool)
struct DegradedRenderTests {
    private static let contentHash = String(repeating: "cd", count: 32)

    /// A table that turns everything red, and its identifier, not installed anywhere.
    static let redTable = Data(("LUT_3D_SIZE 2\n" + String(repeating: "1 0 0\n", count: 8)).utf8)
    static var redIdentifier: String { Digest.sha256Hex(redTable) }

    static func withRedTable(intensity: Double = 100) -> Adjustments {
        var values = Adjustments()
        values.lookTable = LookTable(identifier: redIdentifier, name: "Red Wash", intensity: intensity)
        return values
    }

    /// Mean 8-bit red and green of `image` drawn small into sRGB.
    static func meanRedGreen(_ image: CGImage) throws -> (red: Double, green: Double) {
        let side = 16
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = try #require(context.data).bindMemory(to: UInt8.self, capacity: side * side * 4)
        var red = 0, green = 0
        for pixel in 0..<(side * side) {
            red += Int(bytes[pixel * 4])
            green += Int(bytes[pixel * 4 + 1])
        }
        return (Double(red) / Double(side * side), Double(green) / Double(side * side))
    }

    static func jpeg(in folder: URL, _ name: String = "a.jpg") throws -> URL {
        let url = folder.appending(path: name)
        try SyntheticImages.writeJPEG(to: url, width: 800, height: 600, seed: 5,
                                      exif: .init(dateTimeOriginal: "2024:01:01 00:00:00", orientation: 1))
        return url
    }

    // MARK: What counts

    @Test("A table the library has no copy of is a degradation only when it would apply")
    func missingTableCounts() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs", directoryHint: .isDirectory))
            let renderer = AdjustmentRenderer(lookTables: store)
            let missing = RenderDegradation.missingLookTable(identifier: Self.redIdentifier, name: "Red Wash")
            #expect(renderer.degradations(Self.withRedTable(), context: RenderContext()) == [missing])
            #expect(renderer.degradations(Self.withRedTable(intensity: 30), context: RenderContext()) == [missing])
            // Nothing would render: intensity 0, or the group turned off.
            #expect(renderer.degradations(Self.withRedTable(intensity: 0), context: RenderContext()).isEmpty)
            var off = Self.withRedTable()
            off.setEnabled(.lookTable, false)
            #expect(renderer.degradations(off, context: RenderContext()).isEmpty)
            // A renderer with no store at all has no table either.
            #expect(AdjustmentRenderer().degradations(Self.withRedTable(), context: RenderContext()) == [missing])
            // Once the table is in the library it renders: nothing is missing.
            try store.install(Self.redTable)
            #expect(renderer.degradations(Self.withRedTable(), context: RenderContext()).isEmpty)
            #expect([missing].missingLookTableName == "Red Wash" && [missing].blockingExport == missing)
        }
    }

    /// The seams fail the kernels for this task only; the render then leaves
    /// the step out (the same pixels as without it) and says so.
    @Test("A step whose kernels fail renders without it and is reported")
    func kernelFailuresAreReported() throws {
        let input = CIImage(color: CIColor(red: 0.3, green: 0.5, blue: 0.7)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
            .composited(over: CIImage(color: .black))
            .cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        let renderer = AdjustmentRenderer()
        var spotted = Adjustments()
        spotted.spots = Spots(spots: [Spot(mode: .clone, center: MaskPoint(x: 0.3, y: 0.3), size: 0.2,
                                           source: MaskPoint(x: 0.7, y: 0.7))])
        #expect(renderer.degradations(spotted, context: RenderContext()).isEmpty)
        SpotKernels.$injectedFailure.withValue(true) {
            #expect(renderer.degradations(spotted, context: RenderContext()) == [.kernelUnavailable(.spots)])
            #expect(AdjustmentRenderer.spotStep(spotted.effective, input) === input)
        }

        var aligned = Adjustments()
        aligned.colorAlignment.red = 0.002
        var fringed = Adjustments()
        fringed.colorFringes.slot1 = ColorFringes.Slot(color: SIMD3(0.6, 0.1, -0.1), tolerance: 40)
        #expect(renderer.degradations(aligned, context: RenderContext()).isEmpty)
        #expect(renderer.degradations(fringed, context: RenderContext()).isEmpty)
        LensKernels.$injectedFailure.withValue(true) {
            #expect(renderer.degradations(aligned, context: RenderContext()) == [.kernelUnavailable(.colorAlignment)])
            #expect(renderer.degradations(fringed, context: RenderContext()) == [.kernelUnavailable(.colorFringes)])
            #expect(AdjustmentRenderer.lens(aligned.effective, input, context: RenderContext()) === input)
        }

        var distorted = Adjustments()
        distorted.distortion = LensDistortion(isOn: true, source: .manual, amount: 40)
        #expect(renderer.degradations(distorted, context: RenderContext()).isEmpty)
        LensCorrectionDebug.$taskFault.withValue(.kernelFailure) {
            #expect(renderer.degradations(distorted, context: RenderContext()) == [.kernelUnavailable(.lensCorrections)])
        }
        // Turned off, a step renders nothing, so its kernels don't matter.
        spotted.setEnabled(.spots, false)
        SpotKernels.$injectedFailure.withValue(true) {
            #expect(renderer.degradations(spotted, context: RenderContext()).isEmpty)
        }
    }

    // MARK: The preview cache

    @Test("A photo whose look-up table is missing is shown but cached nowhere, then cached once the table is back")
    func missingTableIsNotCached() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            let store = LookTableStore(directory: root.appending(path: "LUTs", directoryHint: .isDirectory))
            let stack = Self.withRedTable().editStack
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")),
                                         generator: PreviewGenerator(renderer: AdjustmentRenderer(lookTables: store)),
                                         editStack: { _ in stack })
            let key = try #require(PreviewCacheKey(contentHash: Self.contentHash, editStackHash: stack.renderHash,
                                                   tier: .preview))
            let thumbnailKey = try #require(PreviewCacheKey(contentHash: Self.contentHash, editStackHash: stack.renderHash,
                                                            tier: .thumbnail))
            let request = PreviewRequest(versionID: 1, key: key, sourceURL: source)

            let without = try await service.image(for: request, priority: .visible)
            #expect(!service.cache.contains(key) && !service.cache.contains(thumbnailKey))
            #expect(service.memoryCachedImage(for: request) == nil)
            let fullWithout = try await service.fullResolutionImage(for: request)
            #expect(service.memoryCachedFullResolutionImage(for: request) == nil)
            try await service.prepare(request)
            #expect(!service.cache.contains(key))
            let plain = try Self.meanRedGreen(without)
            #expect(abs(try Self.meanRedGreen(fullWithout).green - plain.green) < 8)

            // The table is imported again: the same key now renders with it, and is kept.
            try store.install(Self.redTable)
            let with = try await service.image(for: request, priority: .visible)
            #expect(service.cache.contains(key) && service.cache.contains(thumbnailKey))
            #expect(service.memoryCachedImage(for: request) != nil)
            let red = try Self.meanRedGreen(with)
            #expect(red.red > 200 && red.green < 30, "\(red), plain \(plain)")
            _ = try await service.fullResolutionImage(for: request)
            #expect(service.memoryCachedFullResolutionImage(for: request) != nil)
        }
    }

    /// A renderer that reports what it is told to, one report per render.
    struct ScriptedRenderer: EditStackRenderer {
        let reports: Locked<[[RenderDegradation]]>
        let renders: Locked<Int>

        func apply(_ stack: EditStack, to image: CIImage, context: RenderContext) throws -> CIImage { image }

        func degradations(for stack: EditStack, context: RenderContext) -> [RenderDegradation] {
            renders.withLock { $0 += 1 }
            return reports.withLock { $0.isEmpty ? [] : $0.removeFirst() }
        }
    }

    /// Any degradation keeps a rendition out of the cache, the kernels' and
    /// the demosaic fallback's included (the GPU fault can't reach the
    /// service's lanes, which run detached: `GPUDemosaic.injectedFault` is the
    /// task's), and the next request renders again: a decode then tries the
    /// GPU again (`fallbackOnFailure` in GPUDemosaicDecodeTests).
    @Test("A degraded rendition is shown, not cached, and the next request renders again",
          arguments: [RenderDegradation.kernelUnavailable(.spots), .demosaicFallback(reason: "the GPU work failed")])
    func degradedRenditionsRenderAgain(degradation: RenderDegradation) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            let renderer = ScriptedRenderer(reports: Locked([[degradation], [degradation]]), renders: Locked(0))
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")),
                                         generator: PreviewGenerator(renderer: renderer), editStack: { _ in .identity })
            let key = try #require(PreviewCacheKey(contentHash: Self.contentHash, editStackHash: EditStack.identity.renderHash,
                                                   tier: .thumbnail))
            let request = PreviewRequest(versionID: 1, key: key, sourceURL: source)
            _ = try await service.image(for: request, priority: .visible)
            #expect(!service.cache.contains(key) && service.memoryCachedImage(for: request) == nil)
            _ = try await service.image(for: request, priority: .visible)
            #expect(!service.cache.contains(key))
            #expect(renderer.renders.withLock { $0 } == 2)
            // The third render leaves nothing out: it is kept, and the fourth request renders nothing.
            _ = try await service.image(for: request, priority: .visible)
            #expect(service.cache.contains(key) && service.memoryCachedImage(for: request) != nil)
            _ = try await service.image(for: request, priority: .visible)
            #expect(renderer.renders.withLock { $0 } == 3)
        }
    }

    /// A look-up table that arrives while the graph is built (code review
    /// C1): missing when asked before the render, there when asked after it.
    struct TableArrivingMidRender: EditStackRenderer {
        let arrived = Locked(false)
        static let late = RenderDegradation.missingLookTable(identifier: String(repeating: "ab", count: 32), name: "Late")

        func apply(_ stack: EditStack, to image: CIImage, context: RenderContext) throws -> CIImage {
            arrived.withLock { $0 = true }
            return image
        }

        func degradations(for stack: EditStack, context: RenderContext) -> [RenderDegradation] {
            arrived.withLock { $0 } ? [] : [Self.late]
        }

        func preservesExtendedRange(_ stack: EditStack) -> Bool { true }
    }

    /// The check is made before the render, so a table that arrives in
    /// between can only make a complete picture count as degraded (shown,
    /// not kept), never a picture without the table count as complete: in
    /// every render path that reports degradations and takes any renderer.
    /// (`SharpeningMapRefiner.renderWhole` takes only the adjustment
    /// renderer, whose store can't be made to change between two reads.)
    @Test("Degradations are read before the render, so a table arriving mid-render never passes as applied")
    func degradationsAreReadFirst() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            func generator() -> (PreviewGenerator, TableArrivingMidRender) {
                let renderer = TableArrivingMidRender()
                return (PreviewGenerator(renderer: renderer), renderer)
            }
            #expect(try generator().0.rendering(source: source, stack: .identity, longEdge: 256).degradations
                    == [TableArrivingMidRender.late])
            #expect(try generator().0.cgRendition(source: source, stack: .identity, longEdge: 256).degradations
                    == [TableArrivingMidRender.late])

            let (live, _) = generator()
            let session = LiveRenderSession(source: source, generator: live, longEdge: 128, colorSpace: nil)
            #expect(try await session.render(Adjustments()).degradations == [TableArrivingMidRender.late])

            // The cache, through the service: nothing is kept.
            let (cached, _) = generator()
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")),
                                         generator: cached, editStack: { _ in .identity })
            let key = try #require(PreviewCacheKey(contentHash: Self.contentHash, editStackHash: EditStack.identity.renderHash,
                                                   tier: .thumbnail))
            _ = try await service.image(for: PreviewRequest(versionID: 1, key: key, sourceURL: source), priority: .visible)
            #expect(!service.cache.contains(key))

            // HDR content (PQ) and a gain-map photo's HDR version.
            let pq = root.appending(path: "pq.heic")
            try HDRTestImages.writeHDREncoded(to: pq, width: 400, height: 300, seed: 3, gain: 4, transfer: .pq)
            let hdr = try #require(try generator().0.hdrRendition(source: pq, stack: .identity, longEdge: 256))
            #expect(hdr.degradations == [TableArrivingMidRender.late])
            let gainMapped = root.appending(path: "gain-map.heic")
            try HDRTestImages.writeGainMap(to: gainMapped, width: 400, height: 300, seed: 4, gain: 4)
            let lifted = try #require(try generator().0.gainMapHDRImage(source: gainMapped, stack: .identity, longEdge: 256,
                                                                         displayHeadroom: 4))
            #expect(lifted.degradations == [TableArrivingMidRender.late])
        }
    }

    @Test("A cached file that can't be decoded is deleted and made again")
    func damagedCacheFileIsRemade() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")),
                                         editStack: { _ in .identity })
            let key = try #require(PreviewCacheKey(contentHash: Self.contentHash, editStackHash: EditStack.identity.renderHash,
                                                   tier: .thumbnail))
            let request = PreviewRequest(versionID: 1, key: key, sourceURL: source)
            let first = try await service.image(for: request, priority: .visible)
            let file = service.cache.url(for: key)
            try Data("not a picture".utf8).write(to: file)
            #expect(service.cache.loadImage(for: key) == nil)
            service.clearMemory()

            let again = try await service.image(for: request, priority: .visible)
            #expect(again.width == first.width && again.height == first.height)
            #expect(service.cache.loadImage(for: key) != nil)
            #expect(service.memoryCachedImage(for: request) != nil)
        }
    }

    // MARK: A damaged copy

    /// Design review D1: a copy in the library that can't be read counts as
    /// missing, and importing the same file again replaces it. A copy that
    /// reads is never touched, and a built-in table's damaged copy is
    /// written again from the generated table.
    @Test("Importing a table again repairs a damaged copy and leaves a readable one alone")
    func importingAgainRepairsADamagedCopy() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "LUTs", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appending(path: "\(Self.redIdentifier).cube")
            try Data("LUT_3D_SIZE 2\n1 0".utf8).write(to: copy)
            let store = LookTableStore(directory: folder)
            #expect(store.cube(for: Self.redIdentifier) == nil)
            let renderer = AdjustmentRenderer(lookTables: store)
            #expect(renderer.degradations(Self.withRedTable(), context: RenderContext())
                    == [.missingLookTable(identifier: Self.redIdentifier, name: "Red Wash")])

            let file = root.appending(path: "Red Wash.cube")
            try Self.redTable.write(to: file)
            _ = try store.importFile(at: file)
            #expect(try Data(contentsOf: copy) == Self.redTable)
            #expect(LookTableStore(directory: folder).cube(for: Self.redIdentifier) != nil)
            #expect(renderer.degradations(Self.withRedTable(), context: RenderContext()).isEmpty)

            // A copy that reads, though not byte for byte the file, is kept as it is.
            let readable = Data(("LUT_3D_SIZE 2\n" + String(repeating: "1.0 0.0 0.0\n", count: 8)).utf8)
            try readable.write(to: copy)
            try store.install(Self.redTable)
            #expect(try Data(contentsOf: copy) == readable)

            // A built-in table's damaged copy is repaired when it is read.
            let builtIn = try #require(BuiltInLookTables.all.first)
            let builtInCopy = folder.appending(path: "\(builtIn.identifier).cube")
            try Data("damaged".utf8).write(to: builtInCopy)
            #expect(LookTableStore(directory: folder).cube(for: builtIn.identifier) != nil)
            #expect(try Data(contentsOf: builtInCopy) == builtIn.data)
        }
    }

    // MARK: Live frames

    @Test("A live frame of a photo whose table is missing says so, and one with it doesn't")
    func liveFramesCarryTheirDegradations() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            let store = LookTableStore(directory: root.appending(path: "LUTs", directoryHint: .isDirectory))
            let session = LiveRenderSession(source: source, generator: PreviewGenerator(renderer: AdjustmentRenderer(lookTables: store)),
                                            longEdge: 256, colorSpace: nil)
            let missing = try await session.render(Self.withRedTable())
            #expect(missing.degradations == [.missingLookTable(identifier: Self.redIdentifier, name: "Red Wash")])
            #expect(try await session.render(Adjustments()).degradations.isEmpty)
            try store.install(Self.redTable)
            #expect(try await session.render(Self.withRedTable()).degradations.isEmpty)
        }
    }

    // MARK: The demosaic fallback

    /// Whether this macOS's system decoder reads the small Bayer DNG the
    /// fallback test uses as "a raw only LibRaw decodes" (on macOS 27.2 it
    /// gives no image for it), decided before the tests run (as
    /// `GPUDemosaicDecodeTests.systemReadsSmallXTrans`).
    static let systemReadsSmallBayer: Bool = {
        let folder = FileManager.default.temporaryDirectory.appending(path: "degraded-render-probe-\(UUID().uuidString)",
                                                                     directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              let url = try? GPUDemosaicDecodeTests.dng(in: folder, "probe", pattern: .rggb, width: 252, height: 192)
        else { return true }
        return SystemRAWDecoder.reads(url)
    }()

    /// The export's log line for a raw written with LibRaw's demosaic,
    /// read again until the log daemon has it (as `fallbackLogged`).
    static func exportFallbackLogged(since date: Date, file: String, within bound: Duration = .seconds(60)) -> Bool {
        let clock = ContinuousClock()
        let giveUp = clock.now.advanced(by: bound)
        while true {
            if let store = try? OSLogStore(scope: .currentProcessIdentifier),
               let entries = try? store.getEntries(at: store.position(date: date),
                                                   matching: NSPredicate(format: "subsystem == %@ AND category == %@",
                                                                         AppBranding.bundleIdentifier, "export")),
               entries.contains(where: { $0.composedMessage.contains("exported with LibRaw's demosaic")
                                         && $0.composedMessage.contains(GPUDemosaic.Failure.injected.description) }) {
                return true
            }
            if clock.now >= giveUp { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    @Test("A raw whose GPU demosaic failed is reported as degraded, LibRaw's chosen demosaic is not, and its export is written and logged",
          .enabled(if: hasMetalDevice, "No Metal device: the demosaic kernels need one"),
          .enabled(if: !systemReadsSmallBayer,
                   "The system decoder reads the small Bayer DNG on this macOS: no LibRaw decode to fall back in"))
    func demosaicFallback() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            // Bayer: LibRaw's own X-Trans demosaic fails on frames this small (SCOPE, GPU demosaic).
            let url = try GPUDemosaicDecodeTests.dng(in: folder, "fallback", pattern: .rggb, width: 252, height: 192)
            let generator = PreviewGenerator()
            let fallback = RenderDegradation.demosaicFallback(reason: GPUDemosaic.Failure.injected.description)
            let failed = try GPUDemosaic.$injectedFault.withValue(.execution) {
                try generator.rendering(source: url, stack: .identity, longEdge: 100)
            }
            #expect(failed.demosaic == .libRaw(reason: GPUDemosaic.Failure.injected.description))
            #expect(failed.degradations == [fallback])
            #expect(try generator.rendering(source: url, stack: .identity, longEdge: 100).degradations.isEmpty)
            // LibRaw's demosaic by choice is a stable picture: it may be cached.
            let chosen = try LibRawDecoder.$demosaicOverride.withValue(.libRaw) {
                try generator.rendering(source: url, stack: .identity, longEdge: 100)
            }
            #expect(chosen.demosaic == .libRaw(reason: "chosen") && chosen.degradations.isEmpty)
            // A live frame of the fallback decode says so, so the editor never hands it over as the preview.
            let session = LiveRenderSession(source: url, generator: generator, longEdge: 100, colorSpace: nil,
                                            systemDecodesRaw: false)
            let frame = try await GPUDemosaic.$injectedFault.withValue(.execution) {
                try await session.render(Adjustments())
            }
            #expect(frame.degradations == [fallback])

            // The export goes ahead, and the log says how it was made.
            let started = Date()
            let out = folder.appending(path: "fallback.jpg")
            try GPUDemosaic.$injectedFault.withValue(.execution) {
                try ExportRenderer().export(source: url, stack: .identity, values: SidecarValues(),
                                            settings: ExportSettings(), to: out, replacing: false)
            }
            #expect(FileManager.default.fileExists(atPath: out.path))
            #expect(Self.exportFallbackLogged(since: started.addingTimeInterval(-1), file: out.lastPathComponent))
        }
    }

    // MARK: Export

    @Test("An export of a photo whose table is missing fails with its name, writes nothing, and the others are written")
    func exportFailsForAMissingTable() async throws {
        try await CommandTests.withLibrary { library in
            let catalog = try Catalog.open(at: library.locations.catalogFileURL)
            try await catalog.setEditStack(Self.withRedTable().editStack, forVersion: library.versionIDs[0],
                                           historyLabel: "Look-Up Table")
            let destination = library.root.deletingLastPathComponent().appending(path: "Out", directoryHint: .isDirectory)
            let result = await library.run("export", "--version", String(library.versionIDs[0]),
                                           "--version", String(library.versionIDs[1]), "--to", destination.path)
            #expect(result.output.exitCode == 0, "\(result.output.standardError)")
            #expect(result.json["written"]?.arrayValue?.count == 1)
            let failures = try #require(result.json["failures"]?.arrayValue)
            #expect(failures.count == 1)
            #expect(failures.first?["reason"]?.stringValue == #"missingLookTable(name: "Red Wash")"#)
            let files = try FileManager.default.contentsOfDirectory(atPath: destination.path)
            #expect(files.count == 1, "\(files)")

            // `render` of the same version refuses and writes nothing.
            let out = destination.appending(path: "render.png")
            let render = await library.run("render", "--version", String(library.versionIDs[0]), "--out", out.path)
            #expect(render.output.exitCode != 0)
            #expect(render.json["code"]?.stringValue == "notRenderedAsEdited")
            #expect(render.json["error"]?.stringValue?.contains("its LUT \u{201C}Red Wash\u{201D}") == true)
            #expect(!FileManager.default.fileExists(atPath: out.path))
            // A file rendered with no library has no table to read.
            let stackFile = destination.appending(path: "stack.json")
            try JSONEncoder().encode(Self.withRedTable().editStack).write(to: stackFile)
            let plain = await library.cli.run(["render", library.photos.appending(path: "IMG_0002.jpg").path,
                                               "--stack", stackFile.path, "--out", out.path])
            #expect(plain.exitCode != 0 && plain.standardError.contains("notRenderedAsEdited"))
            #expect(plain.standardError.contains("its LUT "), "\(plain.standardError)")
            #expect(!FileManager.default.fileExists(atPath: out.path))
        }
    }

    /// Owner ruling (2026-12-20): publishing fails the same photos as
    /// export. To the fake Photos library, as every publishing test.
    @Test("A publish of a photo whose table is missing adds nothing for it, names the table, and publishes the rest")
    func publishFailsForAMissingTable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await PhotoLibraryRunTests.fixture(root, files: ["a.jpg", "b.jpg"])
            let ids = [try await f.version("a.jpg"), try await f.version("b.jpg")]
            try await f.catalog.setEditStack(Self.withRedTable().editStack, forVersion: ids[0], historyLabel: "Look-Up Table")
            let ended = await f.job().run(try await f.makeRun(ids))
            #expect(ended.ending == .completed)
            #expect(ended.counts.published == 1 && ended.counts.failed == 1)
            #expect(ended.items[0].failures == [.missingLookTable(name: "Red Wash")])
            #expect(f.library.adds.map(\.request.fileName) == ["b.jpg"])
            #expect(f.temporaryIsEmpty)
        }
    }

    @Test("An export with a step whose kernels fail writes nothing and names the step; the reason reads plainly")
    func exportFailsForAKernelFailure() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try Self.jpeg(in: root)
            var spotted = Adjustments()
            spotted.spots = Spots(spots: [Spot(mode: .clone, center: MaskPoint(x: 0.3, y: 0.3), size: 0.2,
                                               source: MaskPoint(x: 0.7, y: 0.7))])
            let out = root.appending(path: "out.jpg")
            let renderer = ExportRenderer()
            #expect(throws: ExportRenderer.Failure.notRenderedAsEdited(.kernelUnavailable(.spots))) {
                try SpotKernels.$injectedFailure.withValue(true) {
                    try renderer.export(source: source, stack: spotted.editStack, values: SidecarValues(),
                                        settings: ExportSettings(), to: out, replacing: false)
                }
            }
            #expect(!FileManager.default.fileExists(atPath: out.path))
            let partials = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".partial") }
            #expect(partials.isEmpty)
            #expect(String(describing: ExportSummary.Failure.Reason(.kernelUnavailable(.spots))) == "kernelUnavailable(step: spots)")
            // Without the fault the same export is written.
            try renderer.export(source: source, stack: spotted.editStack, values: SidecarValues(),
                                settings: ExportSettings(), to: out, replacing: false)
            #expect(FileManager.default.fileExists(atPath: out.path))
        }
    }
}
