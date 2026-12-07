import CoreImage
import Foundation

/// Renders the sharpening map from the full-resolution master, once input
/// pauses (docs/features/sharpen-mask-preview/prd.md R6): the map a
/// full-size export's sharpening blends with, scaled to the loupe's zoom.
///
/// The live frames' map (`LiveRenderSession`, content `.sharpeningMap`) is
/// computed on a reduced decode, where resampling has already averaged noise
/// away; this one is not. A separate actor from the live session, so a slow
/// first refinement never holds up the live frames of a drag that starts
/// meanwhile.
///
/// The full-resolution image entering the sharpening step is rendered once
/// to a half-float image and kept while only Sharpening's values change (a
/// Masking drag), so a refinement then costs only the mask. That image is
/// the master's pixel count × 8 bytes (192 MB for 24 MP); `purge` frees it.
public actor SharpeningMapRefiner {
    public let source: URL
    private let generator: PreviewGenerator
    private let colorSpace: CGColorSpace?
    private var input: Input?
    /// Whether the stack's decode settings reach this master's decode (`SystemRAWDecoder`).
    private var decoder: SystemRAWDecoder.Memo

    private struct Key: Equatable {
        var settings: RAWDecodeSettings
        /// Everything before the sharpening step.
        var renderHash: String
    }

    private struct Input {
        var key: Key
        var image: CIImage
        var context: RenderContext
        /// The decoded master's size, before turns and crop.
        var maskFrameSize: CGSize
        var machineLearning: MachineLearningNoiseReduction.Outcome
    }

    /// - Parameters:
    ///   - colorSpace: The display's color space, so frames need no conversion on screen.
    ///   - systemDecodesRaw: `SystemRAWDecoder.reads(source)` when the caller knows it; else the file is asked once.
    public init(source: URL, generator: PreviewGenerator, colorSpace: CGColorSpace?, systemDecodesRaw: Bool? = nil) {
        self.source = source
        self.generator = generator
        self.colorSpace = colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        self.decoder = SystemRAWDecoder.Memo(source, known: systemDecodesRaw)
    }

    /// The map of `adjustments` at full resolution, reduced to fit `longEdge`
    /// (the loupe's frame size at fit), or whole when `longEdge` is nil
    /// (zoomed in). Cancellable before and after the expensive stage; an
    /// input rendered before a cancellation is kept for the next request.
    ///
    /// With `hdrHeadroom` (a display's headroom now) and content `.photo`, a
    /// gain-map photo's frame is its HDR version fitted to that headroom, as
    /// `LiveRenderSession.render`'s (issue #282, review F5): a fringe slot
    /// picked again at 100% sharpens in HDR. Maps and other files ignore it.
    public func render(_ adjustments: Adjustments, longEdge: Int?, content: LiveRenderSession.Content = .sharpeningMap,
                       hdrHeadroom: Float? = nil, cancellation: RenderCancellation? = nil) throws -> LiveRenderSession.Frame {
        if content != .sharpeningMap {
            return try renderWhole(adjustments, longEdge: longEdge, content: content, hdrHeadroom: hdrHeadroom,
                                   cancellation: cancellation)
        }
        let clock = ContinuousClock()
        let started = clock.now
        guard let renderer = generator.renderer as? AdjustmentRenderer else { throw PreviewGenerator.Failure.renderFailed }
        try cancellation?.check()
        let key = key(for: adjustments, renderer: renderer)
        let filled = input?.key != key
        if filled {
            input = nil
            let settings = key.settings
            let decoded = try PreviewGenerator.decode(source, longEdge: nil, draft: false, settings: settings)
            let image = renderer.sharpeningInput(adjustments, to: decoded.image, context: decoded.context)
            input = Input(key: key, image: try materialize(image), context: decoded.context,
                          maskFrameSize: decoded.image.extent.size, machineLearning: decoded.machineLearning)
        }
        guard let entering = input else { throw PreviewGenerator.Failure.renderFailed }
        try cancellation?.check()
        return try mapFrame(adjustments, from: entering, longEdge: longEdge, filled: filled, clock: clock,
                            started: started)
    }

    /// The map of `adjustments` from the full-resolution input already kept,
    /// as `render` makes it, or nil when none is kept for them: the input
    /// was never rendered, was purged, or was rendered for other values
    /// than Sharpening and Grain. Never decodes or renders an input, so it
    /// costs only the mask (issue #72, owner ruling 2a: the map while
    /// Sharpening changes).
    public func renderFromKeptInput(_ adjustments: Adjustments, longEdge: Int?,
                                    cancellation: RenderCancellation? = nil) throws -> LiveRenderSession.Frame? {
        let clock = ContinuousClock()
        let started = clock.now
        guard let entering = input, let renderer = generator.renderer as? AdjustmentRenderer,
              entering.key == key(for: adjustments, renderer: renderer) else { return nil }
        try cancellation?.check()
        return try mapFrame(adjustments, from: entering, longEdge: longEdge, filled: false, clock: clock,
                            started: started)
    }

    /// What the kept input depends on: the decode settings and everything
    /// before the sharpening step (Sharpening and Grain come after it).
    private func key(for adjustments: Adjustments, renderer: AdjustmentRenderer) -> Key {
        let settings = decoder.decodeSettings(renderer.decodeSettings(for: adjustments.editStack))
        var before = adjustments
        before.sharpen = Sharpen()
        before.grain = Grain()
        return Key(settings: settings, renderHash: before.editStack.renderHash)
    }

    private func mapFrame(_ adjustments: Adjustments, from entering: Input, longEdge: Int?, filled: Bool,
                          clock: ContinuousClock, started: ContinuousClock.Instant) throws -> LiveRenderSession.Frame {
        var mask = AdjustmentRenderer.sharpeningMask(entering.image, adjustments.sharpen, scale: entering.context.scale)
        if let longEdge { mask = mask.scaledToFit(longEdge: longEdge) }
        guard let rendered = generator.engine.makeCGImage(AdjustmentRenderer.sharpeningMapDisplay(mask),
                                                          colorSpace: colorSpace)
        else { throw PreviewGenerator.Failure.renderFailed }
        let elapsed = (clock.now - started).components
        return LiveRenderSession.Frame(image: DecodedImage(cgImage: rendered), histogram: nil, content: .sharpeningMap,
                                       hasOverlay: false, adjustments: adjustments,
                                       maskFrameSize: entering.maskFrameSize, scale: 1,
                                       seconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                                       filledCache: filled, machineLearning: entering.machineLearning,
                                       isFullResolutionMap: true)
    }

    /// The fringe map, or the photo itself (a replaced slot's preview while
    /// picking, chromatic-aberration design §4), from the full-resolution
    /// master: rendered whole each time, nothing kept.
    private func renderWhole(_ adjustments: Adjustments, longEdge: Int?, content: LiveRenderSession.Content,
                             hdrHeadroom: Float?, cancellation: RenderCancellation?) throws -> LiveRenderSession.Frame {
        let clock = ContinuousClock()
        let started = clock.now
        guard let renderer = generator.renderer as? AdjustmentRenderer else { throw PreviewGenerator.Failure.renderFailed }
        try cancellation?.check()
        let settings = decoder.decodeSettings(renderer.decodeSettings(for: adjustments.editStack))
        let decoded = try PreviewGenerator.decode(source, longEdge: nil, draft: false, settings: settings)
        var image = content == .fringeMap
            ? AdjustmentRenderer.sharpeningMapDisplay(renderer.fringeMap(adjustments, to: decoded.image, context: decoded.context))
            : renderer.render(adjustments, to: decoded.image, context: decoded.context)
        // A gain-map photo in HDR: its gain map applied last, as every HDR frame's.
        var hdr: (headroom: Float, file: Float, ceiling: Float)?
        if let hdrHeadroom, content == .photo, let map = GainMap.load(source) {
            let placed = map.placed(over: decoded.image.extent, values: adjustments, context: decoded.context)
            let made = map.hdr(image, placed: placed, displayHeadroom: hdrHeadroom)
            image = made.image
            hdr = (made.headroom, map.headroom, map.ceiling)
        }
        if let longEdge { image = image.scaledToFit(longEdge: longEdge) }
        try cancellation?.check()
        let output = if let hdr {
            generator.engine.makeHDRCGImage(image, contentHeadroom: hdr.headroom)
        } else {
            generator.engine.makeCGImage(image, colorSpace: colorSpace)
        }
        guard let rendered = output else { throw PreviewGenerator.Failure.renderFailed }
        let elapsed = (clock.now - started).components
        return LiveRenderSession.Frame(image: DecodedImage(cgImage: rendered), histogram: nil, content: content,
                                       hasOverlay: false, adjustments: adjustments,
                                       maskFrameSize: decoded.image.extent.size, scale: 1,
                                       seconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                                       filledCache: true, machineLearning: decoded.machineLearning,
                                       headroom: hdr?.headroom, fileHeadroom: hdr?.file, ceiling: hdr?.ceiling)
    }

    /// Frees the full-resolution input (the map was hidden).
    public func purge() {
        input = nil
    }

    /// Whether the full-resolution input is held: for tests.
    var holdsInput: Bool { input != nil }

    /// Renders `image` once to a half-float image in the working space.
    ///
    /// `deferred: false`, so what is kept is pixels. Core Image's default
    /// defers an image with a side over 4096 pixels, and `CIImage(cgImage:)`
    /// reads a deferred half-float image at once only up to about 17 MP (both
    /// measured, neither documented). A kept input over that stays lazy until
    /// the mask graph pulls it in tiles, and cells of a real camera raw's map
    /// then came back flipped or misplaced
    /// (docs/features/sharpening-map-tiles/status.md).
    func materialize(_ image: CIImage) throws -> CIImage {
        let extent = image.extent.integral
        guard !extent.isInfinite, !extent.isEmpty,
              let rendered = generator.engine.withContext({
                  $0.createCGImage(image, from: extent, format: .RGBAh, colorSpace: RenderEngine.workingColorSpace,
                                   deferred: false)
              })
        else { throw PreviewGenerator.Failure.renderFailed }
        return CIImage(cgImage: rendered).transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }
}
