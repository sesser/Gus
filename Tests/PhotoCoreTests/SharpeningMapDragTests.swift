import CoreImage
import Foundation
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// The sharpening map while Sharpening's values change (issue #72, owner
/// ruling 2a): drawn from the full-resolution input the refiner keeps, so a
/// drag shows what the refinement on release shows.
@Suite("Sharpening map during a drag", .offCooperativePool)
struct SharpeningMapDragTests {
    /// A noisy synthetic raw: flat stripes (sRGB 0.25 and 0.75) with sharp
    /// edges and photosite noise 0.01, where the reduced decode averages the
    /// noise away and the estimate holds back far more than full size does.
    static func withNoisyRaw(_ body: (URL, PreviewGenerator) async throws -> Void) async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let url = folder.appending(path: "noisy.dng")
            try SyntheticDNG.write(to: url, options: .init(width: 1600, height: 1200, seed: 5, noise: 0.01,
                                                           scene: .stripes(period: 200)))
            try await body(url, PreviewGenerator(engine: RenderEngine(contextCount: 1, name: "map-drag-test")))
        }
    }

    static func values(masking: Double) -> Adjustments {
        var values = Adjustments()
        values.sharpen = Sharpen(amount: 60, radius: 1, detail: 25, masking: masking)
        return values
    }

    /// The refiner renders after a pause (filling its input); a drag of
    /// Masking follows. Each drag frame at fit is compared with the map
    /// computed directly on the full-resolution decode and reduced to the
    /// frame's size: the tolerance is `refinedIsFullResolution`'s (one more
    /// half-float rounding of the sharpening input, no adjustments upstream
    /// but the gain the helper derives).
    @Test("At fit, a Masking drag's map frames are the full-size map reduced (issue #72)",
          arguments: [30.0, 45])
    func dragMatchesFullSize(masking: Double) async throws {
        try await Self.withNoisyRaw { url, generator in
            let session = LiveRenderSession(source: url, generator: generator, longEdge: 600, colorSpace: nil)
            let refiner = SharpeningMapRefiner(source: url, generator: generator, colorSpace: nil)
            // Shown, then refined after the pause at Masking 10.
            _ = try await session.render(Self.values(masking: 10), content: .sharpeningMap)
            _ = try await refiner.render(Self.values(masking: 10), longEdge: session.longEdge)

            let values = Self.values(masking: masking)
            let frame = try await SharpeningMapLiveFrame.render(values, session: session, refiner: refiner,
                                                                longEdge: session.longEdge, usesKeptInput: true,
                                                                interactive: true)
            let renderer = AdjustmentRenderer()
            let decoded = try PreviewGenerator.decode(url, longEdge: nil, draft: false)
            let expected = renderer.sharpeningMap(values, to: decoded.image, context: decoded.context)
                .scaledToFit(longEdge: session.longEdge)
            let direct = try #require(generator.engine.makeCGImage(AdjustmentRenderer.sharpeningMapDisplay(expected)))
            #expect(frame.image.cgImage.width == direct.width && frame.image.cgImage.height == direct.height)
            let allowed = SharpeningMapSessionTests.allowedSteps(
                roundings: 1, upstream: LiveSessionTests.gain(after: { var copy = values; copy.sharpen.amount = 0; return copy }()),
                masking: masking)
            let difference = try SharpeningMapSessionTests.difference(frame.image.cgImage, direct)
            #expect(difference.worst <= allowed, "worst \(difference.worst), allowed \(allowed), mean \(difference.mean)")
            #expect(difference.mean < 0.5, "mean \(difference.mean)")
        }
    }

    @Test("Without a kept input for the values, the frame is the estimate, and nothing is decoded")
    func fallsBackToTheEstimate() async throws {
        try await Self.withNoisyRaw { url, generator in
            let session = LiveRenderSession(source: url, generator: generator, longEdge: 600, colorSpace: nil)
            let refiner = SharpeningMapRefiner(source: url, generator: generator, colorSpace: nil)
            let values = Self.values(masking: 30)
            func frame(_ values: Adjustments, refiner: SharpeningMapRefiner?, usesKeptInput: Bool = true) async throws
                -> LiveRenderSession.Frame {
                try await SharpeningMapLiveFrame.render(values, session: session, refiner: refiner,
                                                        longEdge: session.longEdge, usesKeptInput: usesKeptInput,
                                                        interactive: true)
            }
            // No refiner, and a refiner that has not refined yet: the estimate; the latter still holds nothing.
            #expect(try await !frame(values, refiner: nil).isFullResolutionMap)
            #expect(try await !frame(values, refiner: refiner).isFullResolutionMap)
            #expect(await !refiner.holdsInput)

            _ = try await refiner.render(Self.values(masking: 10), longEdge: session.longEdge)
            // Sharpening and Grain only: from the input.
            var sharpeningOnly = values
            sharpeningOnly.sharpen.radius = 1.6
            sharpeningOnly.grain.strength = 30
            let kept = try await frame(sharpeningOnly, refiner: refiner)
            #expect(kept.isFullResolutionMap && !kept.filledCache && kept.content == .sharpeningMap)
            #expect(kept.histogram == nil && !kept.showsPhoto)
            // Another control changed: the estimate, and the input is neither replaced nor dropped.
            var exposed = values
            exposed.exposure.ev = 0.4
            let estimate = try await frame(exposed, refiner: refiner)
            #expect(!estimate.isFullResolutionMap && estimate.content == .sharpeningMap)
            #expect(await refiner.holdsInput)
            #expect(try await frame(values, refiner: refiner).isFullResolutionMap)
            // Turned off (frames over budget): the estimate.
            #expect(try await !frame(values, refiner: refiner, usesKeptInput: false).isFullResolutionMap)
            // Purged (the map was hidden): the estimate.
            await refiner.purge()
            #expect(try await !frame(values, refiner: refiner).isFullResolutionMap)
        }
    }

    /// Holds a refinement inside its fill (`SharpeningMapRefiner`'s
    /// `willFill`) until the test lets it go, or for at most `limit` seconds
    /// so that a test of code that waits for the fill fails instead of
    /// hanging.
    final class FillGate: Sendable {
        static let limit = 30.0
        let armed = Mutex(false)
        /// The fill was let go by the limit, not by the test.
        let timedOut = Mutex(false)
        let entered: AsyncStream<Void>
        private let enteredContinuation: AsyncStream<Void>.Continuation
        private let release = DispatchSemaphore(value: 0)

        init() {
            (entered, enteredContinuation) = AsyncStream.makeStream()
        }

        /// The refiner's hook: blocks the fill while armed.
        func hold() {
            guard armed.withLock({ $0 }) else { return }
            enteredContinuation.yield()
            if release.wait(timeout: .now() + Self.limit) == .timedOut { timedOut.withLock { $0 = true } }
        }

        func letGo() {
            armed.withLock { $0 = false }
            release.signal()
        }
    }

    /// Code review C1: a live map frame asked for while a refinement fills
    /// its input (a full-resolution decode, seconds for a slow raw) must not
    /// wait for the fill. The fill is held until the frames have come back,
    /// so the assertion is one of order, not of time: frames that waited
    /// for it could come back only once `FillGate.limit` let it go.
    @Test("A live map frame asked for during a refinement's fill does not wait for it (code review C1)")
    func framesDoNotWaitForAFill() async throws {
        try await Self.withNoisyRaw { url, generator in
            let gate = FillGate()
            let session = LiveRenderSession(source: url, generator: generator, longEdge: 600, colorSpace: nil)
            let refiner = SharpeningMapRefiner(source: url, generator: generator, colorSpace: nil, systemDecodesRaw: nil,
                                               willFill: { gate.hold() })
            let kept = Self.values(masking: 10)
            _ = try await refiner.render(kept, longEdge: session.longEdge)

            // Exposure changed and input paused: the refinement fills a new input, and is held there.
            var exposed = Self.values(masking: 10)
            exposed.exposure.ev = 0.4
            gate.armed.withLock { $0 = true }
            let refining = Task { try await refiner.render(exposed, longEdge: session.longEdge) }
            var entered = gate.entered.makeAsyncIterator()
            _ = await entered.next()

            // A drag of Masking meanwhile: the estimate, at once; and nothing kept for the old values either.
            var dragged = exposed
            dragged.sharpen.masking = 30
            let frame = try await SharpeningMapLiveFrame.render(dragged, session: session, refiner: refiner,
                                                                longEdge: session.longEdge, usesKeptInput: true,
                                                                interactive: true)
            let old = try refiner.renderFromKeptInput(kept, longEdge: session.longEdge)
            let waited = gate.timedOut.withLock { $0 }
            gate.letGo()
            #expect(!waited, "the frames came back only after the fill was let go")
            #expect(!frame.isFullResolutionMap && frame.content == .sharpeningMap)
            #expect(old == nil)

            // Once filled, the new input serves the drag's frames.
            #expect(try await refining.value.filledCache)
            let after = try await SharpeningMapLiveFrame.render(dragged, session: session, refiner: refiner,
                                                                longEdge: session.longEdge, usesKeptInput: true,
                                                                interactive: true)
            #expect(after.isFullResolutionMap)
        }
    }

    @Test("Zoomed in, the frame is the whole full-resolution map, as the refinement's")
    func zoomedIsWhole() async throws {
        try await Self.withNoisyRaw { url, generator in
            let session = LiveRenderSession(source: url, generator: generator, longEdge: 600, colorSpace: nil)
            let refiner = SharpeningMapRefiner(source: url, generator: generator, colorSpace: nil)
            _ = try await refiner.render(Self.values(masking: 10), longEdge: nil)
            let values = Self.values(masking: 30)
            let frame = try await SharpeningMapLiveFrame.render(values, session: session, refiner: refiner,
                                                                longEdge: nil, usesKeptInput: true, interactive: true)
            let refined = try await refiner.render(values, longEdge: nil)
            #expect(frame.isFullResolutionMap && frame.image.cgImage.width == 1600)
            // The same graph over the same kept pixels.
            #expect(try SharpeningMapSessionTests.difference(frame.image.cgImage, refined.image.cgImage).worst == 0)
        }
    }

    @Test("A cancelled request makes no frame from the kept input")
    func cancelled() async throws {
        try await Self.withNoisyRaw { url, generator in
            let refiner = SharpeningMapRefiner(source: url, generator: generator, colorSpace: nil)
            _ = try await refiner.render(Self.values(masking: 10), longEdge: 600)
            let token = RenderCancellation()
            token.cancel()
            #expect(throws: CancellationError.self) {
                _ = try refiner.renderFromKeptInput(Self.values(masking: 30), longEdge: 600, cancellation: token)
            }
        }
    }

    static func frame(seconds: Double, full: Bool) throws -> LiveRenderSession.Frame {
        let image = DecodedImage(cgImage: try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                                                 bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .makeImage()))
        return LiveRenderSession.Frame(image: image, histogram: nil, content: .sharpeningMap, hasOverlay: false,
                                       adjustments: Adjustments(), maskFrameSize: CGSize(width: 1, height: 1), scale: 1,
                                       seconds: seconds, filledCache: false, machineLearning: .notRequested,
                                       isFullResolutionMap: full)
    }

    @Test("A kept-input frame is over the live frames' budget only past it")
    func budget() throws {
        #expect(SharpeningMapLiveFrame.budget == LiveRenderSession.draftDropThreshold)
        #expect(SharpeningMapLiveFrame.isOverBudget(try Self.frame(seconds: 0.11, full: true)))
        #expect(!SharpeningMapLiveFrame.isOverBudget(try Self.frame(seconds: 0.09, full: true)))
        #expect(!SharpeningMapLiveFrame.isOverBudget(try Self.frame(seconds: 0.5, full: false)))
    }

    /// Designer review F1: one slow frame (a stall) must not send the map
    /// back to the estimate; a run of `overBudgetRun` does, until a reset.
    @Test("Only a run of three kept-input frames over budget turns them off, until a reset (review F1)")
    func overBudgetRun() throws {
        let slow = try Self.frame(seconds: 0.15, full: true)
        let quick = try Self.frame(seconds: 0.04, full: true)
        let estimate = try Self.frame(seconds: 0.5, full: false)
        #expect(SharpeningMapLiveFrame.overBudgetRun == 3)
        var frames = SharpeningMapLiveFrame.KeptFrames()
        func land(_ frame: LiveRenderSession.Frame) -> SharpeningMapLiveFrame.KeptFrames.Landing {
            frames.land(frame, askedLongEdge: 600, currentLongEdge: 600)
        }
        // Two slow ones, then a quick one: the run starts again.
        #expect(land(slow) == .fullResolution && land(slow) == .fullResolution)
        #expect(frames.usesKeptInput && frames.overBudgetRun == 2)
        #expect(land(quick) == .fullResolution && frames.overBudgetRun == 0)
        // Estimates in between neither break nor extend a run.
        #expect(land(slow) == .fullResolution && land(estimate) == .estimate && land(slow) == .fullResolution)
        #expect(frames.usesKeptInput && frames.overBudgetRun == 2)
        // The third in a row turns them off; a quick frame landing late (asked for before) does not undo it.
        #expect(land(slow) == .fullResolution && !frames.usesKeptInput)
        #expect(land(quick) == .fullResolution && !frames.usesKeptInput)
        // A refinement's frame is not landed here; a reset (zoom, photo, map shown anew) turns them on.
        frames.reset()
        #expect(frames.usesKeptInput && frames.overBudgetRun == 0)
    }

    /// Code review C2: a kept-input frame asked for at one zoom that lands
    /// after the zoom changed is not the map for the new zoom.
    @Test("A kept-input frame asked for before a zoom change lands as an estimate and leaves the budget alone (C2)",
          arguments: [(Int?.some(600), Int?.none), (Int?.none, Int?.some(600))])
    func zoomChangedWhileRendering(asked: Int?, now: Int?) throws {
        var frames = SharpeningMapLiveFrame.KeptFrames()
        let slow = try Self.frame(seconds: 0.15, full: true)
        _ = frames.land(slow, askedLongEdge: now, currentLongEdge: now)
        _ = frames.land(slow, askedLongEdge: now, currentLongEdge: now)
        #expect(frames.overBudgetRun == 2)
        // At the old size: refined after, as an estimate, and not counted (a third would turn frames off).
        #expect(frames.land(slow, askedLongEdge: asked, currentLongEdge: now) == .estimate)
        #expect(frames.usesKeptInput && frames.overBudgetRun == 2)
        // At the size shown: counted.
        #expect(frames.land(slow, askedLongEdge: now, currentLongEdge: now) == .fullResolution)
        #expect(!frames.usesKeptInput)
    }
}
