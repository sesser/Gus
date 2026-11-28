import CoreImage
import Foundation
import ImageIO
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

private let hashA = String(repeating: "ab", count: 32)
private let hashB = String(repeating: "cd", count: 32)

@Suite("Preview cache keys")
struct PreviewCacheKeyTests {
    @Test func keysAreDeterministicAndLaidOutByMaster() throws {
        let key = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: EditStack.identity.renderHash, tier: .thumbnail))
        #expect(key.relativePath == "v\(PreviewCacheKey.currentPipelineVersion)/thumb/ab/\(hashA)-6c76a50e5dc3f0cd.jpg")
        #expect(key == PreviewCacheKey(contentHash: hashA, editStackHash: EditStack.identity.renderHash, tier: .thumbnail))
    }

    @Test func everyComponentChangesTheKey() throws {
        let identity = EditStack.identity.renderHash
        let edited = EditStack(operations: [EditOperation(kind: "exposure", parameters: ["ev": .number(1)])]).renderHash
        let base = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: identity, tier: .thumbnail))
        let variants = [
            PreviewCacheKey(contentHash: hashB, editStackHash: identity, tier: .thumbnail),
            PreviewCacheKey(contentHash: hashA, editStackHash: edited, tier: .thumbnail),
            PreviewCacheKey(contentHash: hashA, editStackHash: identity, tier: .preview),
            PreviewCacheKey(contentHash: hashA, editStackHash: identity, tier: .thumbnail, pipelineVersion: PreviewCacheKey.currentPipelineVersion + 1),
        ].compactMap { $0 }
        #expect(variants.count == 4)
        #expect(Set(variants.map(\.relativePath) + [base.relativePath]).count == 5)
    }

    @Test func disabledEditsShareTheIdentityKey() throws {
        let disabled = EditStack(operations: [EditOperation(kind: "exposure", isEnabled: false, parameters: ["ev": .number(1)])])
        #expect(PreviewCacheKey(contentHash: hashA, editStackHash: disabled.renderHash, tier: .preview)
            == PreviewCacheKey(contentHash: hashA, editStackHash: EditStack.identity.renderHash, tier: .preview))
    }

    @Test func rejectsHashesThatCouldEscapeTheCache() {
        #expect(PreviewCacheKey(contentHash: "../../etc/passwd/aaaaaaaaaaaaaaa", editStackHash: hashA, tier: .thumbnail) == nil)
        #expect(PreviewCacheKey(contentHash: hashA.uppercased(), editStackHash: hashA, tier: .thumbnail) == nil)
        #expect(PreviewCacheKey(contentHash: "abc", editStackHash: hashA, tier: .thumbnail) == nil)
        #expect(PreviewCacheKey(contentHash: hashA, editStackHash: hashA, tier: .thumbnail, pipelineVersion: 0) == nil)
    }

    @Test func keysComeFromCatalogItems() throws {
        let item = CatalogItem(versionID: 1, imageID: 1, volumeID: 1, rating: .unrated, flag: .none, colorLabel: .none,
                               contentHash: hashA, editStackHash: hashB, relativePath: "a.jpg",
                               pixelWidth: 10, pixelHeight: 10, orientation: 1)
        #expect(PreviewCacheKey(item: item, tier: .preview)
            == PreviewCacheKey(contentHash: hashA, editStackHash: hashB, tier: .preview))
    }
}

@Suite("Preview pipeline")
struct PreviewPipelineTests {
    private func writeJPEG(_ url: URL, width: Int, height: Int, seed: UInt64 = 1, orientation: Int = 1) throws {
        try SyntheticImages.writeJPEG(to: url, width: width, height: height, seed: seed,
                                      exif: .init(dateTimeOriginal: "2024:01:01 00:00:00", orientation: orientation))
    }

    private func size(of data: Data) -> (Int, Int, String?) {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        return (props[kCGImagePropertyPixelWidth] as! Int, props[kCGImagePropertyPixelHeight] as! Int,
                image.colorSpace?.name as String?)
    }

    @Test func diskCacheStoresLoadsAndCanBeWiped() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let cache = PreviewDiskCache(root: root.appending(path: "Previews"))
            let key = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: hashB, tier: .thumbnail))
            #expect(!cache.contains(key))
            #expect(cache.loadImage(for: key) == nil)

            let source = root.appending(path: "src.jpg")
            try writeJPEG(source, width: 512, height: 256)
            try cache.store(try Data(contentsOf: source), for: key)
            #expect(cache.contains(key))
            #expect(cache.loadImage(for: key)?.width == 512)
            #expect(cache.loadImage(for: key, maxPixelSize: 128)?.width == 128)
            #expect(cache.diskUsage() > 0)

            let old = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: hashB, tier: .thumbnail,
                                                   pipelineVersion: PreviewCacheKey.currentPipelineVersion - 1))
            try cache.store(Data([1, 2, 3]), for: old)
            cache.removeObsoletePipelineVersions()
            #expect(cache.contains(key))
            #expect(!cache.contains(old))

            try cache.removeAll()
            #expect(!cache.contains(key))
            #expect(cache.loadImage(for: key) == nil)
        }
    }

    @Test func renderEngineIsMetalBackedAndOutputsDisplayP3() {
        let engine = RenderEngine()
        #expect(engine.isMetalBacked)
        let image = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let cgImage = engine.makeCGImage(image)
        #expect(cgImage?.colorSpace?.name == CGColorSpace.displayP3)
        #expect(cgImage?.width == 8)
    }

    @Test func jpegMastersAreDownsampledOrientedAndNeverUpscaled() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let generator = PreviewGenerator()
            let large = root.appending(path: "large.jpg")
            try writeJPEG(large, width: 1600, height: 1000)
            let (w1, h1, space1) = size(of: try generator.jpegData(source: large, stack: .identity, tier: .thumbnail))
            #expect((w1, h1) == (512, 320))
            #expect(space1 == CGColorSpace.displayP3 as String)

            let small = root.appending(path: "small.jpg")
            try writeJPEG(small, width: 300, height: 200)
            let (w2, h2, _) = size(of: try generator.jpegData(source: small, stack: .identity, tier: .thumbnail))
            #expect((w2, h2) == (300, 200))

            let rotated = root.appending(path: "rotated.jpg")
            try writeJPEG(rotated, width: 300, height: 200, orientation: 6)
            let (w3, h3, _) = size(of: try generator.jpegData(source: rotated, stack: .identity, tier: .preview))
            #expect((w3, h3) == (200, 300))

            let full = try generator.cgImage(source: large, stack: .identity)
            #expect((full.width, full.height) == (1600, 1000))
        }
    }

    @Test func dngMastersDecodeThroughCIRAWFilter() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let dng = root.appending(path: "synthetic.dng")
            try SyntheticDNG.write(to: dng, options: .init(width: 1200, height: 800, seed: 5, dateTimeOriginal: "2024:02:03 04:05:06"))
            let raw = try #require(CIRAWFilter(imageURL: dng), "CIRAWFilter rejected the synthetic DNG")
            #expect(raw.nativeSize == CGSize(width: 1200, height: 800))

            let generator = PreviewGenerator()
            let (w, h, _) = size(of: try generator.jpegData(source: dng, stack: .identity, tier: .thumbnail))
            // RAW decodes at a reduced scale first, so the short edge may round either way.
            #expect(w == 512 && (341...342).contains(h))
            let full = try generator.cgImage(source: dng, stack: .identity)
            #expect((full.width, full.height) == (1200, 800))

            let metadata = try #require(ImageIOMetadataReader.read(dng))
            #expect(metadata.pixelWidth == 1200)
            #expect(metadata.captureDate == ExifDate.parse("2024:02:03 04:05:06")?.date)
        }
    }

    @Test func hdrRenditionsKeepHighlightsAboveWhite() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let generator = PreviewGenerator()
            let plain = root.appending(path: "plain.jpg")
            try writeJPEG(plain, width: 800, height: 600)
            #expect(try generator.hdrImage(source: plain, stack: .identity, longEdge: 512) == nil)

            // A JPEG with a gain map whose HDR rendition has a patch at four times SDR white.
            let engine = generator.engine
            let sdr = try #require(CIImage(contentsOf: plain))
            let patch = CIImage(color: CIColor(red: 4, green: 4, blue: 4, colorSpace: RenderEngine.hdrColorSpace)!)
                .cropped(to: CGRect(x: 100, y: 100, width: 200, height: 150))
            let hdr = patch.composited(over: sdr)
            let data = try #require(engine.withContext {
                $0.jpegRepresentation(of: sdr, colorSpace: RenderEngine.outputColorSpace, options: [.hdrImage: hdr])
            })
            let gainMapped = root.appending(path: "gain-map.jpg")
            try data.write(to: gainMapped)
            // A gain map alone is not HDR content (issue #277): its HDR
            // rendition is another picture, not the SDR one with highlights.
            #expect(try generator.hdrImage(source: gainMapped, stack: .identity, longEdge: 512) == nil)

            // A PQ-encoded HEIC is: its highlights stay above white.
            let pq = root.appending(path: "pq.heic")
            let pqData = try engine.withContext {
                try $0.heif10Representation(of: hdr, colorSpace: CGColorSpace(name: CGColorSpace.displayP3_PQ)!, options: [:])
            }
            try pqData.write(to: pq)
            let image = try #require(try generator.hdrImage(source: pq, stack: .identity, longEdge: 512))
            #expect((image.width, image.height) == (512, 384))
            #expect(image.bitsPerComponent == 16 && image.bitmapInfo.contains(.floatComponents))
            #expect(image.colorSpace?.name == CGColorSpace.extendedLinearDisplayP3)
            #expect(image.contentHeadroom > 2)

            let dng = root.appending(path: "synthetic.dng")
            try SyntheticDNG.write(to: dng, options: .init(width: 1200, height: 800, seed: 5))
            // A camera's integer raw stays SDR; only floating-point DNGs (HDR merges) count.
            #expect(try generator.hdrImage(source: dng, stack: .identity, longEdge: 512) == nil)
        }
    }

    @Test func dngLayoutDescribesRawImages() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            typealias Image = SyntheticDNG.SubImage
            func layout(_ name: String, _ subIFDs: [Image]) throws -> DNGLayout? {
                let url = root.appending(path: name)
                try SyntheticDNG.structureData(subIFDs: subIFDs).write(to: url)
                return DNGLayout(contentsOf: url)
            }
            // A Lightroom HDR merge: full float linear raw, transparency mask, preview, reduced linear raw.
            let merge = try #require(try layout("merge.dng", [Image(0, 34892, sampleFormat: 3), Image(4, 32844),
                                                              Image(1, 2), Image(1, 34892, sampleFormat: 3)]))
            #expect(merge.images.count == 5)
            #expect(merge.hasReducedLinearRaw && merge.hasFloatingPointRaw && merge.hasLinearRaw)
            let reducedOnly = try #require(try layout("single.dng", [Image(1, 34892)]))
            #expect(reducedOnly.hasReducedLinearRaw && !reducedOnly.hasFloatingPointRaw && !reducedOnly.hasLinearRaw)
            let linear = try #require(try layout("linear.dng", [Image(0, 34892), Image(1, 2)]))
            #expect(!linear.hasReducedLinearRaw && !linear.hasFloatingPointRaw && linear.hasLinearRaw)
            let floatBayer = try #require(try layout("float-bayer.dng", [Image(0, 32803, sampleFormat: 3), Image(1, 6)]))
            #expect(!floatBayer.hasReducedLinearRaw && floatBayer.hasFloatingPointRaw && !floatBayer.hasLinearRaw)
            // A floating-point preview does not make the raw an HDR one.
            let floatPreview = try #require(try layout("float-preview.dng", [Image(0, 32803), Image(1, 2, sampleFormat: 3)]))
            #expect(!floatPreview.hasFloatingPointRaw)
            #expect(try layout("merge.tif", [Image(0, 34892, sampleFormat: 3)]) == nil)

            let bayer = root.appending(path: "synthetic.dng")
            try SyntheticDNG.write(to: bayer, options: .init(width: 64, height: 64, seed: 1))
            let camera = try #require(DNGLayout(contentsOf: bayer))
            #expect(camera.images.count == 1 && !camera.hasReducedLinearRaw && !camera.hasFloatingPointRaw
                        && !camera.hasLinearRaw)
            let truncated = root.appending(path: "truncated.dng")
            try Data(SyntheticDNG.structureData(subIFDs: [Image(0, 34892), Image(1, 34892)]).prefix(20)).write(to: truncated)
            #expect(DNGLayout(contentsOf: truncated) == nil)
        }
    }

    @Test func serviceGeneratesOnceThenServesFromCache() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "a.jpg")
            try writeJPEG(source, width: 800, height: 600)
            let loads = Mutex(0)
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")),
                                         editStack: { _ in loads.withLock { $0 += 1 }; return .identity })
            let key = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: EditStack.identity.renderHash, tier: .thumbnail))
            let request = PreviewRequest(versionID: 1, key: key, sourceURL: source)

            #expect(service.memoryCachedImage(for: request) == nil)
            let dropsBefore = service.memoryDropCount
            let first = try await service.image(for: request)
            #expect(first.width == 512)
            #expect(service.cache.contains(key))
            // Kept in memory, unless the cache let it go again: NSCache evicts
            // under memory pressure, as on a loaded machine (#274).
            let kept = service.memoryCachedImage(for: request)
            if kept == nil { print("serviceGeneratesOnceThenServesFromCache: dropped, \(service.memoryDropCount - dropsBefore) drops") }
            #expect(kept != nil || service.memoryDropCount > dropsBefore)

            // Several concurrent requests for a fresh key generate once.
            let other = try #require(PreviewCacheKey(contentHash: hashB, editStackHash: EditStack.identity.renderHash, tier: .thumbnail))
            let otherRequest = PreviewRequest(versionID: 2, key: other, sourceURL: source)
            try await withThrowingTaskGroup(of: Int.self) { group in
                for _ in 0..<8 { group.addTask { try await service.image(for: otherRequest, maxPixelSize: 200).width } }
                for try await width in group { #expect(width == 256) }
            }
            #expect(loads.withLock { $0 } == 2)

            // After a memory flush the disk copy is used; no regeneration.
            service.clearMemory()
            _ = try await service.image(for: request)
            #expect(loads.withLock { $0 } == 2)

            // Deleting the cache directory is safe: the next request regenerates.
            try FileManager.default.removeItem(at: root.appending(path: "cache"))
            service.clearMemory()
            _ = try await service.image(for: request)
            #expect(loads.withLock { $0 } == 3)
        }
    }

    /// The count the two memory-cache checks above fall back on (#274) sees
    /// what NSCache evicts on its own, and nothing the cache removes or
    /// replaces itself (code review C2), so "dropped" can't be the service
    /// throwing its own entry away.
    @Test func memoryCacheCountsWhatItLetsGo() throws {
        let image = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let memory = MemoryCache(limit: 1 << 20)
        memory.insert(DecodedImage(cgImage: image), forKey: "a")
        memory.insert(DecodedImage(cgImage: image), forKey: "b")
        #expect(memory.droppedCount == 0)
        #expect(memory.image(forKey: "a") != nil)
        // Its own removals and replacements are not counted.
        memory.insert(DecodedImage(cgImage: image), forKey: "a")
        #expect(memory.droppedCount == 0)
        memory.insertFullResolution(DecodedImage(cgImage: image), forKey: "full1")
        memory.insertFullResolution(DecodedImage(cgImage: image), forKey: "full2")
        #expect(memory.image(forKey: "full1") == nil && memory.image(forKey: "full2") != nil)
        memory.insertFullResolution(DecodedImage(cgImage: image), forKey: "full2")
        memory.removeAll()
        #expect(memory.image(forKey: "a") == nil && memory.image(forKey: "full2") == nil)
        #expect(memory.droppedCount == 0)

        // What the cache evicts on its own (here past its cost limit, on the
        // inserting thread; under memory pressure on another) is counted, once
        // per entry. k0 to k18 are inserted once and never removed or replaced
        // through the cache, so each one missing is exactly one count. The
        // last insert replaces k19 with an entry twice its cost: what that call
        // evicts past the limit is counted, the entry it replaces is not. But
        // NSCache may have evicted k19's first entry under pressure before the
        // replace, which counts once and leaves no key missing, so k19 is
        // reckoned apart: its first entry adds 0 or 1, its second 1 if gone.
        // (That the replaced entry is not counted is checked above and by
        // `memoryCacheSkipsOnlyItsOwnRemovals`.) The count is read on both
        // sides of looking, so a pressure eviction while looking can't break
        // the bounds either.
        let wide = try #require(CGContext(data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 32,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let small = MemoryCache(limit: 200)
        for index in 0..<20 { small.insert(DecodedImage(cgImage: image), forKey: "k\(index)") }
        small.insert(DecodedImage(cgImage: wide), forKey: "k19")
        let countedBefore = small.droppedCount
        let missing = (0..<19).filter { small.image(forKey: "k\($0)") == nil }.count
        let secondGone = small.image(forKey: "k19") == nil ? 1 : 0
        let countedAfter = small.droppedCount
        #expect(missing > 0)
        #expect(missing + secondGone <= countedAfter && countedBefore <= missing + secondGone + 1,
                "\(countedBefore) counted, \(missing) of k0 to k18 missing, k19 \(secondGone == 1 ? "gone" : "kept"), \(countedAfter) counted")
    }

    /// The rule behind the count, without NSCache: a removal the cache marks
    /// as its own is skipped only on its own thread, and an insert's mark
    /// skips only the entry it replaces, so an eviction under pressure on
    /// another thread, or past the limit inside the insert, is still counted.
    @Test func memoryCacheSkipsOnlyItsOwnRemovals() {
        let counter = MemoryCache.DropCounter()
        let cache = NSCache<AnyObject, AnyObject>()
        let replaced = EvictedToken(), other = EvictedToken()
        counter.cache(cache, willEvictObject: other)
        #expect(counter.count.load(ordering: .relaxed) == 1)
        counter.notCounting(.everything) {
            counter.cache(cache, willEvictObject: replaced)
            counter.cache(cache, willEvictObject: other)
        }
        #expect(counter.count.load(ordering: .relaxed) == 1)
        counter.notCounting(.only(ObjectIdentifier(replaced))) {
            counter.cache(cache, willEvictObject: replaced)
            counter.cache(cache, willEvictObject: other)
        }
        #expect(counter.count.load(ordering: .relaxed) == 2)
        // Another thread's eviction while this thread's mark is held.
        counter.notCounting(.everything) {
            let done = DispatchSemaphore(value: 0)
            let thread = Thread {
                counter.cache(NSCache<AnyObject, AnyObject>(), willEvictObject: replaced)
                done.signal()
            }
            thread.start()
            done.wait()
        }
        #expect(counter.count.load(ordering: .relaxed) == 3)
        // The mark ends with its call.
        counter.cache(cache, willEvictObject: replaced)
        #expect(counter.count.load(ordering: .relaxed) == 4)
    }

    /// NSCache holds its delegate unowned and tells it of every entry left when
    /// it is freed: freeing a cache that holds entries must not reach a freed
    /// counter (code review C1).
    @Test func freeingACacheThatHoldsEntriesIsSafe() throws {
        let image = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        for _ in 0..<100 {
            let memory = MemoryCache(limit: 1 << 20)
            for index in 0..<8 { memory.insert(DecodedImage(cgImage: image), forKey: "k\(index)") }
            #expect(memory.image(forKey: "k0") != nil)
        }
    }

    /// An object handed to the counter as evicted, from any thread.
    private final class EvictedToken: NSObject, Sendable {}

    @Test func offlineMastersAreServedFromCacheOnly() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "a.jpg")
            try writeJPEG(source, width: 400, height: 300)
            let service = PreviewService(cache: PreviewDiskCache(root: root.appending(path: "cache")), editStack: { _ in .identity })
            // The key names the stack the loader returns: a rendition is cached only under its stack's hash.
            let cachedKey = try #require(PreviewCacheKey(contentHash: hashA, editStackHash: EditStack.identity.renderHash,
                                                         tier: .preview))
            let missingKey = try #require(PreviewCacheKey(contentHash: hashB, editStackHash: hashB, tier: .preview))
            try await service.prepare(PreviewRequest(versionID: 1, key: cachedKey, sourceURL: source))

            let offlineCached = PreviewRequest(versionID: 1, key: cachedKey, sourceURL: nil)
            #expect(try await service.image(for: offlineCached).width == 400)
            await #expect(throws: PreviewService.Failure.sourceUnavailable) {
                _ = try await service.image(for: PreviewRequest(versionID: 2, key: missingKey, sourceURL: nil))
            }
        }
    }
}

/// A mutex held by reference: Swift 6.3 rejects capturing a local `Mutex` in a closure sent to a task.
final class Locked<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>

    init(_ value: Value) { mutex = Mutex(value) }

    func withLock<Result: Sendable>(_ body: (inout Value) -> Result) -> Result {
        mutex.withLock { body(&$0) }
    }
}

/// Opens once; everyone waiting is released.
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

@Suite("Work lane")
struct WorkLaneTests {
    // Wall-clock free (#259): every step waits for the lane's state or for an
    // event, never for a time. On a starved cooperative pool (CI) a request can
    // take minutes to reach the lane; these tests then only take longer.

    /// Returns once `count` requests have reached `lane`.
    static func received<Output>(_ count: UInt64, by lane: WorkLane<Output>) async {
        while await lane.requestCount < count { await Task.yield() }
    }

    @Test func requestsForTheSameKeyShareOneJob() async throws {
        let lane = WorkLane<Int>(concurrency: 2)
        let runs = Locked(0)
        let gate = Gate()
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try await lane.run(key: "k", priority: 1) {
                        runs.withLock { $0 += 1 }
                        await gate.wait()
                        return 42
                    }
                }
            }
            // All five have reached the lane, and joined one job, before it can finish.
            await Self.received(5, by: lane)
            #expect(await lane.waiterCount(forKey: "k") == 5)
            await gate.open()
            for try await value in group { #expect(value == 42) }
        }
        #expect(runs.withLock { $0 } == 1)
    }

    @Test func higherPriorityAndNewerRequestsRunFirst() async throws {
        let lane = WorkLane<String>(concurrency: 1)
        let order = Locked<[String]>([])
        let gate = Gate()
        let blocker = Task { try await lane.run(key: "blocker", priority: 2) { await gate.wait(); return "blocker" } }
        await Self.received(1, by: lane)
        #expect(await lane.pendingCount == 0, "the blocker holds the one slot")

        // Each request reaches the lane before the next is made, so "newer" is
        // the order they are made in.
        var tasks: [Task<String, any Error>] = []
        for (index, (key, priority)) in [("old-low", 0), ("old-visible", 2), ("new-low", 0), ("new-visible", 2)].enumerated() {
            tasks.append(Task { try await lane.run(key: key, priority: priority) { order.withLock { $0.append(key) }; return key } })
            await Self.received(UInt64(index) + 2, by: lane)
        }
        #expect(await lane.pendingCount == 4)
        await gate.open()
        _ = try await blocker.value
        for task in tasks { _ = try await task.value }
        #expect(order.withLock { $0 } == ["new-visible", "old-visible", "new-low", "old-low"])
    }

    /// The running job waits until it is cancelled, not for a time, and each
    /// step waits for the lane's state, not a sleep.
    @Test func cancellingTheLastWaiterCancelsTheJob() async throws {
        let lane = WorkLane<Int>(concurrency: 1)
        let started = Gate()
        let jobCancelled = Gate()
        let sawCancellation = Mutex(false)
        let pendingRan = Mutex(false)

        let running = Task {
            try await lane.run(key: "running", priority: 1) {
                await started.open()
                do {
                    try await Self.untilCancelled()
                } catch {
                    sawCancellation.withLock { $0 = true }
                    await jobCancelled.open()
                    throw error
                }
                return 1
            }
        }
        await started.wait()
        let pending = Task { try await lane.run(key: "pending", priority: 1) { pendingRan.withLock { $0 = true }; return 2 } }
        // Queued behind the running job before it is cancelled.
        await Self.received(2, by: lane)
        try #require(await lane.pendingCount == 1)

        pending.cancel()
        await #expect(throws: CancellationError.self) { _ = try await pending.value }
        running.cancel()
        await #expect(throws: CancellationError.self) { _ = try await running.value }
        await jobCancelled.wait()
        #expect(sawCancellation.withLock { $0 })

        // The lane keeps working afterwards. With one slot and this job at a
        // lower priority, a pending job still queued (priority 1) would have run
        // before it, whichever reached the lane first: at equal priority the
        // lane starts the newer request, and this one could overtake it (code
        // review C23).
        #expect(try await lane.run(key: "after", priority: 0) { 3 } == 3)
        #expect(!pendingRan.withLock { $0 }, "a pending job with no waiters must not start")
    }

    /// Suspends until the task is cancelled, then throws `CancellationError`:
    /// a gate only cancellation opens (already cancelled: it opens at once).
    static func untilCancelled() async throws {
        let gate = Gate()
        await withTaskCancellationHandler {
            await gate.wait()
        } onCancel: {
            Task { await gate.open() }
        }
        try Task.checkCancellation()
    }

    @Test func aJobKeepsRunningWhileOtherWaitersRemain() async throws {
        let lane = WorkLane<Int>(concurrency: 1)
        let gate = Gate()
        // The job fails if its task was cancelled while it waited.
        let first = Task { try await lane.run(key: "shared", priority: 1) { await gate.wait(); try Task.checkCancellation(); return 7 } }
        await Self.received(1, by: lane)
        let second = Task { try await lane.run(key: "shared", priority: 1) { 0 } }
        await Self.received(2, by: lane)
        #expect(await lane.waiterCount(forKey: "shared") == 2, "the second request joins the running job")
        first.cancel()
        await #expect(throws: CancellationError.self) { _ = try await first.value }
        #expect(await lane.waiterCount(forKey: "shared") == 1)
        await gate.open()
        #expect(try await second.value == 7)
    }

    @Test func reservedSlotsStartOnlyUrgentJobs() async throws {
        let lane = WorkLane<String>(concurrency: 3, reserved: 1, reservedPriority: 2)
        let started = Locked<[String]>([])
        let gate = Gate()
        func job(_ key: String, _ priority: Int) -> Task<String, any Error> {
            Task { try await lane.run(key: key, priority: priority) { started.withLock { $0.append(key) }; await gate.wait(); return key } }
        }
        var tasks = (0..<4).map { job("background-\($0)", 0) }
        // The lane decides at once whether a request starts: once all four have
        // reached it, those it did not start are pending.
        await Self.received(4, by: lane)
        try #require(await lane.pendingCount == 2, "background work leaves the reserved slot free")
        while started.withLock({ $0.count }) < 2 { await Task.yield() }

        tasks.append(job("visible", 2))
        await Self.received(5, by: lane)
        try #require(await lane.pendingCount == 2, "an urgent job starts at once in the reserved slot")
        while !started.withLock({ $0.contains("visible") }) { await Task.yield() }
        #expect(started.withLock { $0.count } == 3)

        await gate.open()
        for task in tasks { _ = try await task.value }
        #expect(started.withLock { $0.count } == 5)
    }
}

@Suite("Render engine")
struct RenderEngineTests {
    @Test func rendersRunOnTheLeastBusyContext() async throws {
        let engine = RenderEngine(contextCount: 3)
        #expect(engine.contextCount == 3)
        let identifiers = engine.withContext { first in
            engine.withContext { second in
                engine.withContext { third in [first, second, third].map(ObjectIdentifier.init) }
            }
        }
        #expect(Set(identifiers).count == 3, "renders in flight get different contexts")
        let again = engine.withContext(ObjectIdentifier.init)
        #expect(again == identifiers[0], "the first context is free again")
    }
}

@Suite("RAW decode guard")
struct RAWDecodeGuardTests {
    /// The RAW decoder returns an empty image for this DNG (256 × 192; 320 × 240
    /// decodes) without an error. A decode must never pass that on as a photo.
    @Test("An empty RAW decode is never returned as a decoded image")
    func emptyRAWOutputIsNotAPhoto() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let dng = folder.appending(path: "small.dng")
            try SyntheticDNG.write(to: dng, options: .init(width: 256, height: 192, seed: 7))
            let raw = try #require(CIRAWFilter(imageURL: dng))
            // The premise: if the decoder starts decoding this file, the test no longer covers anything.
            #expect(raw.outputImage?.extent.isEmpty ?? true, "the decoder now decodes this DNG")
            for longEdge in [nil, 128] as [Int?] {
                do {
                    let decoded = try PreviewGenerator.decode(dng, longEdge: longEdge, draft: false)
                    #expect(!decoded.image.extent.isEmpty)
                    #expect(!decoded.context.isRaw)
                } catch PreviewGenerator.Failure.undecodable {
                    // Also acceptable: nothing else could read it either.
                }
            }
        }
    }
}
