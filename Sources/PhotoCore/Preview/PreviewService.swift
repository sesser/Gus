import CoreGraphics
import Foundation
import Synchronization
import os

/// `CGImage` is immutable and thread-safe; this box makes that explicit for
/// crossing concurrency domains.
public struct DecodedImage: @unchecked Sendable {
    public let cgImage: CGImage

    public init(cgImage: CGImage) {
        self.cgImage = cgImage
    }

    public var byteCount: Int { cgImage.bytesPerRow * cgImage.height }
}

/// What the preview pipeline needs to know about one version.
public struct PreviewRequest: Hashable, Sendable {
    public var versionID: Int64
    public var key: PreviewCacheKey
    /// Location of the master, or nil when its volume is offline. Cached
    /// renditions are still served without it.
    public var sourceURL: URL?

    public init(versionID: Int64, key: PreviewCacheKey, sourceURL: URL?) {
        self.versionID = versionID
        self.key = key
        self.sourceURL = sourceURL
    }
}

/// Serves rendered previews: memory cache, then disk cache, then generation from
/// the master.
///
/// Loading cached files and generating new ones run in separate lanes with their
/// own concurrency limits, so scrolling over already-cached thumbnails never waits
/// behind slow RAW decodes. All decoding happens off the main thread; returned
/// images are fully decoded.
public final class PreviewService: Sendable {
    public enum Priority: Int, Sendable, Comparable {
        /// Warming the cache after an import.
        case background = 0
        /// Just outside the visible area, or loupe neighbors.
        case prefetch = 1
        /// On screen now.
        case visible = 2

        public static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }

        var taskPriority: TaskPriority {
            switch self {
            // Background QoS is throttled hard on macOS; utility still yields to the UI.
            case .background: .utility
            case .prefetch: .utility
            case .visible: .userInitiated
            }
        }
    }

    public enum Failure: Error, Equatable {
        /// Not cached, and the master's volume is offline.
        case sourceUnavailable
        case decodeFailed
        /// The version's saved stack is not the one the request's key names:
        /// its hash was shown before the write that saves it landed, or a
        /// newer stack has been saved since. Nothing is rendered or cached;
        /// a request with the saved stack's hash renders it.
        case staleEditStack
    }

    public let cache: PreviewDiskCache
    /// Renders the disk cache's tiers, in the background or for cells on screen.
    public let generator: PreviewGenerator
    /// The same renderer on its own contexts, for renders a person waits on: the
    /// loupe's 1:1 and HDR renditions, live edits, previews of looks and presets.
    public let interactiveGenerator: PreviewGenerator
    private let editStack: @Sendable (Int64) async throws -> EditStack
    private let memory: MemoryCache
    private let display = DisplayColorSpace()
    private let loadLane: WorkLane<DecodedImage>
    /// Each job gives the rendition of its key's tier when it may not be
    /// kept (`RenderDegradation`), nil when it was stored.
    private let generateLane: WorkLane<Data?>
    private let fullLane: WorkLane<Rendition>
    private let hdrLane: WorkLane<Rendition?>
    /// Gain-map photos' HDR versions (issue #282), beside the HDR lane's.
    private let gainMapLane: WorkLane<GainMapRendition?>
    /// The HDR headroom of gain-map masters rendered here, by content hash.
    private let gainMapHeadrooms = Mutex<[String: (file: Float, ceiling: Float)]>([:])
    /// HDR requests whose master turned out to have no HDR content.
    private let standardRange = Mutex<Set<String>>([])
    /// The full-resolution rendition's size per request (`outputSize(for:)`),
    /// a few bytes each; emptied when it reaches `outputSizeLimit`.
    private let outputSizes = Mutex<[String: CGSize]>([:])
    static let outputSizeLimit = 4096
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "previews")

    /// - Parameters:
    ///   - editStack: Loads a version's saved edit stack when a rendition has to be
    ///     generated. A rendition is kept only under the key of the stack it was
    ///     rendered from: when the loaded stack's `renderHash` is not the request
    ///     key's hash, the request fails with `Failure.staleEditStack`.
    ///   - memoryLimit: Bytes of decoded images kept in memory.
    public init(cache: PreviewDiskCache, generator: PreviewGenerator = PreviewGenerator(),
                editStack: @escaping @Sendable (Int64) async throws -> EditStack,
                memoryLimit: Int = 512 << 20, loadConcurrency: Int = 6,
                generateConcurrency: Int = PreviewService.defaultGenerateConcurrency) {
        self.cache = cache
        self.generator = generator
        self.interactiveGenerator = generator.withEngine(.interactive())
        self.editStack = editStack
        self.memory = MemoryCache(limit: memoryLimit)
        self.loadLane = WorkLane(concurrency: loadConcurrency)
        // Background work leaves a slot free, so a cell on screen or the loupe
        // never waits for a background render to finish.
        self.generateLane = WorkLane(concurrency: generateConcurrency,
                                     reserved: generateConcurrency > 1 ? 1 : 0, reservedPriority: Priority.visible.rawValue)
        self.fullLane = WorkLane(concurrency: 1)
        self.hdrLane = WorkLane(concurrency: 2)
        self.gainMapLane = WorkLane(concurrency: 2)
    }

    /// Rendering scales with cores up to about eight jobs (RAW decodes measured on
    /// Apple silicon); beyond that jobs mostly wait on each other.
    public static var defaultGenerateConcurrency: Int {
        min(8, max(4, ProcessInfo.processInfo.activeProcessorCount / 2))
    }

    /// Convenience for a catalog-backed service.
    public convenience init(cacheDirectory: URL, catalog: Catalog, generator: PreviewGenerator = PreviewGenerator(),
                            memoryLimit: Int = 512 << 20) {
        self.init(cache: PreviewDiskCache(root: cacheDirectory), generator: generator, editStack: { versionID in
            try await catalog.version(id: versionID)?.decodedEditStack() ?? .identity
        }, memoryLimit: memoryLimit)
    }

    /// Color space of the screen showing the images. Decoded images are converted
    /// to it off the main thread; changing it empties the memory cache.
    public var displayColorSpace: CGColorSpace? {
        get { display.value }
        set {
            if display.exchange(newValue) { memory.removeAll() }
        }
    }

    /// Thumbnail decode sizes. Decoding at the cell's size keeps memory small.
    static func bucket(for maxPixelSize: Int?, tier: PreviewTier) -> Int {
        guard let maxPixelSize else { return tier.longEdge }
        for size in [128, 256, 384, 512, 1024, 2048] where maxPixelSize <= size {
            return min(size, tier.longEdge)
        }
        return tier.longEdge
    }

    /// An already-decoded image, if one is in memory. Never does I/O; meant for
    /// configuring a cell synchronously.
    public func memoryCachedImage(for request: PreviewRequest, maxPixelSize: Int? = nil) -> CGImage? {
        memory.image(forKey: Self.memoryKey(request.key, bucket: Self.bucket(for: maxPixelSize, tier: request.key.tier)))
    }

    /// The rendition for `request`, generating it if needed.
    ///
    /// A render that left something out of the stack (`RenderDegradation`)
    /// is returned but kept nowhere, so the next request renders again. A
    /// cached file that can't be decoded is deleted and made again, once
    /// (issue #397).
    public func image(for request: PreviewRequest, maxPixelSize: Int? = nil,
                      priority: Priority = .visible) async throws -> CGImage {
        let bucket = Self.bucket(for: maxPixelSize, tier: request.key.tier)
        let memoryKey = Self.memoryKey(request.key, bucket: bucket)
        if let image = memory.image(forKey: memoryKey) { return image }
        if let uncached = try await generate(request, priority: priority) {
            return try await decode(uncached, for: request, bucket: bucket, priority: priority)
        }
        do {
            return try await loadCached(request, bucket: bucket, priority: priority)
        } catch Failure.decodeFailed {
            Self.log.notice("\(request.key.relativePath, privacy: .public) could not be decoded; removed and made again")
            cache.remove(request.key)
            if let uncached = try await generate(request, priority: priority) {
                return try await decode(uncached, for: request, bucket: bucket, priority: priority)
            }
            return try await loadCached(request, bucket: bucket, priority: priority)
        }
    }

    /// The cached rendition for `request`, decoded at `bucket` and kept in memory.
    private func loadCached(_ request: PreviewRequest, bucket: Int, priority: Priority) async throws -> CGImage {
        let cache = self.cache
        let key = request.key
        let colorSpace = display.value
        let memoryKey = Self.memoryKey(key, bucket: bucket)
        let decoded = try await loadLane.run(key: memoryKey, priority: priority.rawValue,
                                             taskPriority: priority.taskPriority) {
            guard let image = cache.loadImage(for: key, maxPixelSize: bucket, displayColorSpace: colorSpace) else {
                throw Failure.decodeFailed
            }
            return DecodedImage(cgImage: image)
        }
        memory.insert(decoded, forKey: memoryKey)
        return decoded.cgImage
    }

    /// A rendition that may not be kept, decoded as a cached one, and kept nowhere.
    private func decode(_ data: Data, for request: PreviewRequest, bucket: Int, priority: Priority) async throws -> CGImage {
        let tier = request.key.tier
        let colorSpace = display.value
        let decoded = try await loadLane.run(key: Self.memoryKey(request.key, bucket: bucket) + "#uncached",
                                             priority: priority.rawValue, taskPriority: priority.taskPriority) {
            guard let image = PreviewDiskCache.decode(data, tier: tier, maxPixelSize: bucket,
                                                      displayColorSpace: colorSpace) else {
                throw Failure.decodeFailed
            }
            return DecodedImage(cgImage: image)
        }
        return decoded.cgImage
    }

    /// Makes sure the rendition exists on disk, without decoding it for display.
    /// Generating the loupe tier also writes the grid thumbnail from the same decode.
    /// A render that left something out of the stack is not written
    /// (`RenderDegradation`, issue #397): the next request renders again.
    public func prepare(_ request: PreviewRequest, priority: Priority = .background) async throws {
        _ = try await generate(request, priority: priority)
    }

    /// `prepare`, giving the rendition of the request's tier when it was not
    /// written because the render left something out; nil when the cache has it.
    private func generate(_ request: PreviewRequest, priority: Priority) async throws -> Data? {
        if cache.contains(request.key) { return nil }
        guard let source = request.sourceURL else { throw Failure.sourceUnavailable }
        let cache = self.cache
        let generator = self.generator
        let loadStack = self.editStack
        let key = request.key
        let versionID = request.versionID
        return try await generateLane.run(key: key.relativePath, priority: priority.rawValue,
                                          taskPriority: priority.taskPriority) { () -> Data? in
            if cache.contains(key) { return nil }
            let stack = try await Self.stack(loadStack, versionID: versionID, for: key)
            try Task.checkCancellation()
            var keys = [key.tier: key]
            if key.tier == .preview,
               let thumbnail = PreviewCacheKey(contentHash: key.contentHash, editStackHash: key.editStackHash,
                                               tier: .thumbnail, pipelineVersion: key.pipelineVersion),
               !cache.contains(thumbnail) {
                keys[.thumbnail] = thumbnail
            }
            let tiers = Set(keys.keys)
            let encoded: [PreviewTier: Data]
            var machineLearning = MachineLearningNoiseReduction.Outcome.notRequested
            var degradations: [RenderDegradation] = []
            if FileKind(pathExtension: source.pathExtension) == .video {
                // A frame from inside the trimmed range (video-editing-export design §6), with the look.
                let poster = try await Self.videoPoster(source, stack: stack, longEdge: tiers.map(\.longEdge).max(),
                                                        generator: generator)
                encoded = try generator.jpegData(decoded: poster, stack: .identity, tiers: tiers)
            } else {
                (encoded, machineLearning, degradations) = try generator.encodedRendering(source: source, stack: stack,
                                                                                          tiers: tiers)
            }
            if !degradations.isEmpty {
                // Shown, never kept under a key that names the whole stack (issue #397).
                Self.log.notice("\(key.relativePath, privacy: .public) rendered with \(Self.summary(degradations), privacy: .public); not cached")
                return encoded[key.tier]
            }
            for (tier, data) in encoded {
                guard let tierKey = keys[tier] else { continue }
                if let reason = machineLearning.reason {
                    // Rendered without the machine learning the stack asks
                    // for: the same key may render with it next time.
                    cache.storeForSession(data, for: tierKey, reason: reason)
                } else {
                    try cache.store(data, for: tierKey)
                }
            }
            return nil
        }
    }

    /// What a render left out, for the log: the kinds only, never a table's name.
    static func summary(_ degradations: [RenderDegradation]) -> String {
        degradations.map { degradation in
            switch degradation {
            case .missingLookTable: "a missing look-up table"
            case .kernelUnavailable(let step): "no kernels for \(step)"
            case .demosaicFallback(let reason): "LibRaw's demosaic (\(reason))"
            }
        }.joined(separator: ", ")
    }

    /// A rendition made off the cache, and whether it may be kept in memory
    /// under its key (it left nothing out of the stack, issue #397).
    private struct Rendition: Sendable {
        var image: DecodedImage
        var keeps = true
    }

    /// A video's poster frame for `stack`: inside its trim and, with a look,
    /// in SDR with the look as the loupe plays it (issue #369, R14). The
    /// look's table comes from the generator's renderer, the photos' store.
    static func videoPoster(_ source: URL, stack: EditStack, longEdge: Int?,
                            generator: PreviewGenerator) async throws -> CGImage {
        let edits = VideoEdits.read(stack)
        guard let look = edits?.look else {
            return try await VideoFrames.poster(of: source, longEdge: longEdge, trim: edits?.trim)
        }
        let looks = VideoLookRenderer(lookTables: (generator.renderer as? AdjustmentRenderer)?.lookTables)
        return try await VideoFrames.poster(of: source, longEdge: longEdge, trim: edits?.trim, through: looks,
                                            look: look.adjustments)
    }

    /// Renders the master at full resolution for 1:1 viewing. Not cached on disk;
    /// only the most recent result is kept in memory, and not one that left
    /// something out of the stack (issue #397).
    public func fullResolutionImage(for request: PreviewRequest) async throws -> CGImage {
        let memoryKey = Self.memoryKey(request.key, bucket: 0) + "#full"
        if let image = memory.image(forKey: memoryKey) { return image }
        guard let source = request.sourceURL else { throw Failure.sourceUnavailable }
        let generator = interactiveGenerator
        let loadStack = self.editStack
        let versionID = request.versionID
        let colorSpace = display.value
        let decoded = try await fullLane.run(key: memoryKey, priority: Priority.visible.rawValue,
                                             taskPriority: .userInitiated) {
            let stack = try await Self.stack(loadStack, versionID: versionID, for: request.key)
            try Task.checkCancellation()
            if FileKind(pathExtension: source.pathExtension) == .video {
                return Rendition(image: DecodedImage(cgImage: try await Self.videoPoster(source, stack: stack, longEdge: nil,
                                                                                         generator: generator)))
            }
            let made = try generator.cgRendition(source: source, stack: stack, colorSpace: colorSpace)
            return Rendition(image: DecodedImage(cgImage: made.image), keeps: made.degradations.isEmpty)
        }
        if decoded.keeps {
            memory.insertFullResolution(decoded.image, forKey: memoryKey)
        }
        if FileKind(pathExtension: source.pathExtension) != .video {
            remember(CGSize(width: decoded.image.cgImage.width, height: decoded.image.cgImage.height), for: request)
        }
        return decoded.image.cgImage
    }

    /// The full-resolution rendition in memory for `request`, if any (tests).
    func memoryCachedFullResolutionImage(for request: PreviewRequest) -> CGImage? {
        memory.image(forKey: Self.memoryKey(request.key, bucket: 0) + "#full")
    }

    /// The size of `fullResolutionImage(for:)`'s rendition, if it is known
    /// without waiting: asked before (`outputSize(for:)`) or rendered.
    public func memoryCachedOutputSize(for request: PreviewRequest) -> CGSize? {
        outputSizes.withLock { $0[Self.outputSizeKey(request)] }
    }

    /// The size in pixels the full-resolution rendition will have, learned
    /// without rendering it (`PreviewGenerator.outputSize`) and kept, so the
    /// loupe can size the photo before the rendition is there and the photo
    /// doesn't move when it lands. Nil when it can't be known that way (a
    /// video, a raw only LibRaw decodes, an offline master, a stack not saved
    /// yet): the loupe then corrects the size when the rendition lands.
    ///
    /// A cancelled caller gets nil and starts no read, and cancelling it while
    /// the stack loads stops the read before it starts (a held arrow key
    /// cancels each neighbor's prefetch in turn).
    public func outputSize(for request: PreviewRequest) async -> CGSize? {
        if let size = memoryCachedOutputSize(for: request) { return size }
        guard !Task.isCancelled, let source = request.sourceURL else { return nil }
        let generator = interactiveGenerator
        let loadStack = self.editStack
        let versionID = request.versionID
        let key = request.key
        // A header read and a graph, off the caller's executor (the loupe's is the main actor).
        let work = Task.detached(priority: .userInitiated) { () -> CGSize? in
            guard let stack = try? await Self.stack(loadStack, versionID: versionID, for: key),
                  !Task.isCancelled else { return nil }
            return try? generator.outputSize(source: source, stack: stack)
        }
        let size = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if let size { remember(size, for: request) }
        return size
    }

    private func remember(_ size: CGSize, for request: PreviewRequest) {
        outputSizes.withLock { sizes in
            if sizes.count >= Self.outputSizeLimit { sizes.removeAll(keepingCapacity: true) }
            sizes[Self.outputSizeKey(request)] = size
        }
    }

    /// The tier doesn't change the full rendition: keyed by content and stack.
    private static func outputSizeKey(_ request: PreviewRequest) -> String {
        "\(request.key.contentHash)|\(request.key.editStackHash)|\(request.key.pipelineVersion)"
    }

    /// The HDR rendition at the request's tier size, if one is in memory.
    public func memoryCachedHDRImage(for request: PreviewRequest) -> CGImage? {
        memory.image(forKey: Self.memoryKey(request.key, bucket: request.key.tier.longEdge) + "#hdr")
    }

    /// An HDR rendition of the master at the request's tier size (full resolution
    /// with `fullResolution`), for displays with extended dynamic range. Nil when
    /// the master has nothing above SDR white, is a video, or is offline.
    /// Rendered from the master each time it is not in memory; never cached on disk.
    public func hdrImage(for request: PreviewRequest, fullResolution: Bool = false,
                         priority: Priority = .visible) async throws -> CGImage? {
        let memoryKey = Self.memoryKey(request.key, bucket: fullResolution ? 0 : request.key.tier.longEdge) + "#hdr"
        if let image = memory.image(forKey: memoryKey) { return image }
        if standardRange.withLock({ $0.contains(memoryKey) }) { return nil }
        guard let source = request.sourceURL else { return nil }
        let generator = interactiveGenerator
        let loadStack = self.editStack
        let versionID = request.versionID
        let longEdge = fullResolution ? nil : request.key.tier.longEdge
        let decoded = try await hdrLane.run(key: memoryKey, priority: priority.rawValue,
                                            taskPriority: priority.taskPriority) {
            let stack = try await Self.stack(loadStack, versionID: versionID, for: request.key)
            try Task.checkCancellation()
            return try generator.hdrRendition(source: source, stack: stack, longEdge: longEdge)
                .map { Rendition(image: DecodedImage(cgImage: $0.image), keeps: $0.degradations.isEmpty) }
        }
        guard let decoded else {
            standardRange.withLock { _ = $0.insert(memoryKey) }
            return nil
        }
        // One that left something out of the stack is shown, never kept (issue #397).
        if decoded.keeps, fullResolution {
            memory.insertFullResolution(decoded.image, forKey: memoryKey)
        } else if decoded.keeps {
            memory.insert(decoded.image, forKey: memoryKey)
        }
        return decoded.image.cgImage
    }

    // MARK: Gain-map photos in HDR (issue #282)

    /// The file's HDR headroom and ceiling (`GainMap`) for the request's
    /// master, once a gain-map rendition of it was made here (nil: not known
    /// yet, or no gain map).
    public func gainMapHeadroom(for request: PreviewRequest) -> (file: Float, ceiling: Float)? {
        gainMapHeadrooms.withLock { $0[request.key.contentHash] }
    }

    /// A gain-map photo's HDR version for a display that can show
    /// `displayHeadroom` now, if one is in memory for it (rendered for the
    /// same display headroom, `GainMapHeadroom.needsRender`).
    public func memoryCachedGainMapHDRImage(for request: PreviewRequest, displayHeadroom: Float,
                                            fullResolution: Bool = false) -> CGImage? {
        let memoryKey = Self.gainMapMemoryKey(request, fullResolution: fullResolution)
        guard let known = gainMapHeadroom(for: request), let image = memory.image(forKey: memoryKey),
              !GainMapHeadroom.needsRender(rendered: image.contentHeadroom, display: displayHeadroom,
                                           ceiling: known.ceiling)
        else { return nil }
        return image
    }

    /// A gain-map photo's HDR version at the request's tier size (full
    /// resolution with `fullResolution`), fitted to `displayHeadroom`
    /// (`PreviewGenerator.gainMapHDRImage`). Nil when the master is not a
    /// gain-map photo, is offline, or is a video; only a master that was read
    /// is remembered as not a gain-map photo, so one that can't be read now
    /// (`GainMap.ReadFailure`) is asked again next time (code review C8).
    /// Rendered from the master when the one in memory was made for another
    /// display headroom; never cached on disk.
    public func gainMapHDRImage(for request: PreviewRequest, displayHeadroom: Float, fullResolution: Bool = false,
                                priority: Priority = .visible) async throws -> CGImage? {
        if let image = memoryCachedGainMapHDRImage(for: request, displayHeadroom: displayHeadroom,
                                                   fullResolution: fullResolution) {
            return image
        }
        let memoryKey = Self.gainMapMemoryKey(request, fullResolution: fullResolution)
        if standardRange.withLock({ $0.contains(memoryKey) }) { return nil }
        guard let source = request.sourceURL else { return nil }
        let generator = interactiveGenerator
        let loadStack = self.editStack
        let versionID = request.versionID
        let longEdge = fullResolution ? nil : request.key.tier.longEdge
        // Keyed by the headroom too, so a request for another one does not join this render.
        let laneKey = memoryKey + String(format: "@%.3f", displayHeadroom)
        let made = try await gainMapLane.run(key: laneKey, priority: priority.rawValue,
                                             taskPriority: priority.taskPriority) { () -> GainMapRendition? in
            let stack = try await Self.stack(loadStack, versionID: versionID, for: request.key)
            try Task.checkCancellation()
            return try generator.gainMapHDRImage(source: source, stack: stack, longEdge: longEdge,
                                                 displayHeadroom: displayHeadroom)
                .map { GainMapRendition(image: DecodedImage(cgImage: $0.image), file: $0.fileHeadroom, ceiling: $0.ceiling,
                                        keeps: $0.degradations.isEmpty) }
        }
        guard let made else {
            standardRange.withLock { _ = $0.insert(memoryKey) }
            return nil
        }
        rememberGainMapHeadroom((made.file, made.ceiling), for: request)
        // One that left something out of the stack is shown, never kept (issue #397).
        if made.keeps, fullResolution {
            memory.insertFullResolution(made.image, forKey: memoryKey)
        } else if made.keeps {
            memory.insert(made.image, forKey: memoryKey)
        }
        return made.image.cgImage
    }

    /// What became of a request for a gain-map photo's HDR version
    /// (`gainMapHDROutcome`).
    public enum GainMapHDROutcome: Sendable {
        case image(CGImage)
        /// It can't be made (a render error, the file has no gain map after
        /// all, or it can't be read now): the loupe shows SDR for the rest of
        /// that opening (design §5, reason 4). Only "no gain map" is
        /// remembered; the others are tried again by the next opening.
        case failed
        /// Nothing to show, and nothing failed: the request was cancelled, a
        /// newer stack was saved meanwhile, or the original went offline.
        /// Whatever replaced it asks again (code review C1, C3).
        case superseded
    }

    /// `gainMapHDRImage`, with its errors sorted into a failure of the HDR
    /// version and a request something newer replaced.
    public func gainMapHDROutcome(for request: PreviewRequest, displayHeadroom: Float, fullResolution: Bool = false,
                                  priority: Priority = .visible) async -> GainMapHDROutcome {
        do {
            if let image = try await gainMapHDRImage(for: request, displayHeadroom: displayHeadroom,
                                                     fullResolution: fullResolution, priority: priority) {
                return .image(image)
            }
            // No original to read is an offline master, not a failure.
            return request.sourceURL == nil ? .superseded : .failed
        } catch {
            return Self.supersedes(error) ? .superseded : .failed
        }
    }

    /// Whether `error` ended an HDR request because something replaced it
    /// rather than because the HDR version can't be made.
    static func supersedes(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        switch error as? Failure {
        case .staleEditStack?, .sourceUnavailable?: return true
        default: return false
        }
    }

    /// The histogram of the request's photo's whole HDR version
    /// (`PreviewGenerator.gainMapHDRHistogram`), nil for a file without a gain map or offline.
    public func gainMapHDRHistogram(for request: PreviewRequest) async throws -> HDRHistogram? {
        guard let source = request.sourceURL else { return nil }
        let generator = interactiveGenerator
        let stack = try await Self.stack(self.editStack, versionID: request.versionID, for: request.key)
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try generator.gainMapHDRHistogram(source: source, stack: stack)
        }.value
    }

    /// Puts a gain-map photo's HDR frame rendered elsewhere (the loupe's
    /// live edit, at the request's tier size) in memory as its HDR version
    /// for the request, so the loupe shows it again with no render.
    public func insertGainMapHDRIntoMemory(_ image: CGImage, fileHeadroom: Float, ceiling: Float,
                                           for request: PreviewRequest) {
        rememberGainMapHeadroom((fileHeadroom, ceiling), for: request)
        memory.insert(DecodedImage(cgImage: image), forKey: Self.gainMapMemoryKey(request, fullResolution: false))
    }

    private func rememberGainMapHeadroom(_ headroom: (file: Float, ceiling: Float), for request: PreviewRequest) {
        gainMapHeadrooms.withLock { headrooms in
            if headrooms.count >= Self.outputSizeLimit { headrooms.removeAll(keepingCapacity: true) }
            headrooms[request.key.contentHash] = headroom
        }
    }

    private struct GainMapRendition: Sendable {
        var image: DecodedImage
        var file: Float
        var ceiling: Float
        /// It left nothing out of the stack: it may be kept in memory (issue #397).
        var keeps: Bool
    }

    private static func gainMapMemoryKey(_ request: PreviewRequest, fullResolution: Bool) -> String {
        memoryKey(request.key, bucket: fullResolution ? 0 : request.key.tier.longEdge) + "#gainmap"
    }

    /// Puts an image rendered elsewhere (the loupe's live edit) in the memory
    /// cache as the rendition for `request`, so showing it again needs no work.
    /// The image must be fully decoded and in the display color space.
    public func insertIntoMemory(_ image: CGImage, for request: PreviewRequest) {
        memory.insert(DecodedImage(cgImage: image), forKey: Self.memoryKey(request.key, bucket: request.key.tier.longEdge))
    }

    public func clearMemory() {
        memory.removeAll()
    }

    /// Memory cache entries evicted by the cache on its own so far
    /// (`MemoryCache.droppedCount`), for tests.
    var memoryDropCount: Int { memory.droppedCount }

    /// The version's saved stack, if it is the one `key` names. Cached
    /// renditions are never regenerated, so one rendered from another stack
    /// would stay wrong under `key` for good.
    private static func stack(_ load: @Sendable (Int64) async throws -> EditStack, versionID: Int64,
                              for key: PreviewCacheKey) async throws -> EditStack {
        let stack = try await load(versionID)
        guard stack.renderHash == key.editStackHash else {
            log.notice("Version \(versionID) has another stack than \(key.relativePath, privacy: .public) names; not rendered")
            throw Failure.staleEditStack
        }
        return stack
    }

    static func memoryKey(_ key: PreviewCacheKey, bucket: Int) -> String {
        "\(key.relativePath)@\(bucket)"
    }
}

/// The display color space, readable from any thread.
final class DisplayColorSpace: @unchecked Sendable {
    // @unchecked: guarded by `lock`; CGColorSpace itself is immutable.
    private let lock = NSLock()
    private var space: CGColorSpace?

    var value: CGColorSpace? {
        lock.lock()
        defer { lock.unlock() }
        return space
    }

    /// Stores `newValue` and returns whether it differs from the old one.
    func exchange(_ newValue: CGColorSpace?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let changed = space != newValue
        space = newValue
        return changed
    }
}

/// Byte-limited LRU of decoded images, safe from any thread.
final class MemoryCache: @unchecked Sendable {
    // @unchecked: all state is guarded by `lock`.
    private let lock = NSLock()
    private let cache = NSCache<NSString, Box>()
    private var fullResolutionKey: NSString?
    private let drops = DropCounter()

    private final class Box {
        let image: DecodedImage
        init(_ image: DecodedImage) { self.image = image }
    }

    /// Counts what the cache evicts on its own: past its cost limit, and under
    /// memory pressure, which no setting turns off. Not what `MemoryCache`
    /// removes or replaces itself (code review C2).
    ///
    /// NSCache tells its delegate on the thread that removes or replaces an
    /// entry, and evicts past its cost limit on the thread that inserts, inside
    /// the call. So `MemoryCache` marks its own removal with its thread (and,
    /// for an insert, the one entry it replaces), and the delegate skips what
    /// the mark covers. Marks are made only under `MemoryCache.lock`, so there
    /// is at most one at a time. Internal for tests.
    final class DropCounter: NSObject, NSCacheDelegate, Sendable {
        let count = Atomic(0)
        private let mark = Mutex<(thread: UInt, own: Own)?>(nil)

        /// What a removal of the cache's own covers.
        enum Own: Sendable {
            /// Everything removed on this thread (a removal by key, or all).
            case everything
            /// Only this entry (the one an insert replaces: the same call
            /// evicts past the cost limit, which is counted).
            case only(ObjectIdentifier)
        }

        /// Runs `body` with what `own` covers, on this thread, not counted.
        /// Call it holding `MemoryCache.lock`.
        func notCounting(_ own: Own, _ body: () -> Void) {
            mark.withLock { $0 = (Self.currentThread, own) }
            defer { mark.withLock { $0 = nil } }
            body()
        }

        func cache(_ cache: NSCache<AnyObject, AnyObject>, willEvictObject obj: Any) {
            let thread = Self.currentThread
            let isOwn = mark.withLock { mark -> Bool in
                guard let mark, mark.thread == thread else { return false }
                switch mark.own {
                case .everything: return true
                case .only(let replaced): return replaced == ObjectIdentifier(obj as AnyObject)
                }
            }
            if !isOwn { count.add(1, ordering: .relaxed) }
        }

        private static var currentThread: UInt { UInt(bitPattern: pthread_self()) }
    }

    init(limit: Int) {
        cache.totalCostLimit = limit
        cache.delegate = drops
    }

    deinit {
        // NSCache holds its delegate unowned and tells it of every entry left
        // when it is freed; stored properties go after this, so clear it here
        // rather than rely on their order (code review C1).
        cache.delegate = nil
    }

    /// Entries the cache has evicted on its own so far (its limit, memory
    /// pressure), not those removed or replaced through this type. Lets tests
    /// tell an entry the cache dropped from one never stored or thrown away
    /// by the service (#274).
    var droppedCount: Int { drops.count.load(ordering: .relaxed) }

    func image(forKey key: String) -> CGImage? {
        cache.object(forKey: key as NSString)?.image.cgImage
    }

    func insert(_ image: DecodedImage, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        set(image, forKey: key as NSString)
    }

    /// Full-resolution renders are large; keep only one.
    func insertFullResolution(_ image: DecodedImage, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if let previous = fullResolutionKey, previous as String != key {
            drops.notCounting(.everything) { cache.removeObject(forKey: previous) }
        }
        fullResolutionKey = key as NSString
        set(image, forKey: key as NSString)
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        drops.notCounting(.everything) { cache.removeAllObjects() }
    }

    /// Call holding `lock`.
    private func set(_ image: DecodedImage, forKey key: NSString) {
        let box = Box(image)
        guard let replaced = cache.object(forKey: key) else {
            cache.setObject(box, forKey: key, cost: image.byteCount)
            return
        }
        withExtendedLifetime(replaced) {
            drops.notCounting(.only(ObjectIdentifier(replaced))) {
                cache.setObject(box, forKey: key, cost: image.byteCount)
            }
        }
    }
}
