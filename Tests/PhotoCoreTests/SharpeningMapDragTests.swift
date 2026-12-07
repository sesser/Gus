import CoreImage
import Foundation
import PhotoFixtures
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
            await #expect(throws: CancellationError.self) {
                _ = try await refiner.renderFromKeptInput(Self.values(masking: 30), longEdge: 600, cancellation: token)
            }
        }
    }

    @Test("Only a kept-input frame over the live frames' budget turns them off")
    func budget() throws {
        let image = DecodedImage(cgImage: try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                                                 bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .makeImage()))
        func frame(seconds: Double, full: Bool) -> LiveRenderSession.Frame {
            LiveRenderSession.Frame(image: image, histogram: nil, content: .sharpeningMap, hasOverlay: false,
                                    adjustments: Adjustments(), maskFrameSize: CGSize(width: 1, height: 1), scale: 1,
                                    seconds: seconds, filledCache: false, machineLearning: .notRequested,
                                    isFullResolutionMap: full)
        }
        #expect(SharpeningMapLiveFrame.budget == LiveRenderSession.draftDropThreshold)
        #expect(SharpeningMapLiveFrame.isOverBudget(frame(seconds: 0.11, full: true)))
        #expect(!SharpeningMapLiveFrame.isOverBudget(frame(seconds: 0.09, full: true)))
        #expect(!SharpeningMapLiveFrame.isOverBudget(frame(seconds: 0.5, full: false)))
    }
}
