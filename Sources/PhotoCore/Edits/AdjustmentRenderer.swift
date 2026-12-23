import CoreImage
import CoreImage.CIFilterBuiltins

/// Renders `Adjustments` with built-in Core Image filters.
///
/// The order is fixed, whatever the order of operations in the stack: color
/// alignment and fringe removal (on the decoded image, `LensRenderer.swift`),
/// the heal and clone spots (`SpotRenderer`, also in the mask frame), the
/// turns, straightening and crop, white
/// balance (non-RAW; RAW files get it from their decode, `RenderContext.balancedByDecoder`), exposure, highlights and
/// shadows, dehaze, clarity, the tone table (contrast, whites, blacks, curves),
/// the color mixer, the black and white conversion, vibrance and saturation,
/// color grading, the masks (local
/// adjustments, in list order), the look-up table, the vignette, noise
/// reduction (non-RAW), sharpening (then each mask's local sharpening) and
/// grain. Modules that are turned off are rendered at their defaults, and the
/// masks' Sharpness is off with the Sharpening group (`Adjustments.effective`).
public struct AdjustmentRenderer: EditStackRenderer {
    /// Encoding for tone curves and the grading cube: Rec. 2020 primaries with the
    /// sRGB transfer curve, so curve points are spaced the way tones are seen.
    static let perceptualSpace = CGColorSpace(name: CGColorSpace.itur_2020_sRGBGamma)!
    /// Exposure left after the decoder's below this is none: the decoder's
    /// is the stack's value as a `Float`, off by its rounding (2⁻²⁴ relative,
    /// under 10⁻⁶ EV across the slider's range).
    static let exposureTolerance = 1e-6

    public let lookTables: LookTableStore?
    /// Stored detection results of mask components (issue #88); without a
    /// store they select nothing, as a missing result does.
    public let maskRasters: MaskRasterStore?
    /// Where camera matte components read the photo's mattes (issue #332),
    /// from the file `RenderContext.cameraMattes` names.
    public let cameraMattes: CameraMatteStore
    /// Noise reduction for files the RAW decoder does not handle.
    public let denoiser: any Denoiser

    public init(lookTables: LookTableStore? = nil, maskRasters: MaskRasterStore? = nil,
                cameraMattes: CameraMatteStore = .shared, denoiser: any Denoiser = CoreImageDenoiser()) {
        self.lookTables = lookTables
        self.maskRasters = maskRasters
        self.cameraMattes = cameraMattes
        self.denoiser = denoiser
    }

    public func decodeSettings(for stack: EditStack) -> RAWDecodeSettings {
        Adjustments(stack: stack).decodeSettings
    }

    public func preservesExtendedRange(_ stack: EditStack) -> Bool {
        Adjustments(stack: stack).preservesExtendedRange
    }

    public func geometry(for stack: EditStack) -> Crop {
        Adjustments(stack: stack).effective.crop
    }

    public func apply(_ stack: EditStack, to image: CIImage, context: RenderContext) throws -> CIImage {
        render(Adjustments(stack: stack), to: image, context: context)
    }

    public func degradations(for stack: EditStack, context: RenderContext) -> [RenderDegradation] {
        degradations(Adjustments(stack: stack), context: context)
    }

    /// The steps `render` leaves out of `values` (issue #397), by the tests
    /// the steps themselves make: a look-up table the store has no cube for
    /// (`beforeSharpening`), and a step whose kernels don't run (the Lens
    /// heading's, `LensKernels`; the spots', `SpotKernels`). Only what the
    /// effective values render counts, so a table at intensity 0 or a group
    /// turned off is none.
    public func degradations(_ values: Adjustments, context: RenderContext) -> [RenderDegradation] {
        let adjustments = values.effective
        guard !adjustments.isDefault else { return [] }
        var found: [RenderDegradation] = []
        if let missing = missingLookTable(adjustments.lookTable) { found.append(missing) }
        if !LensCorrectionPlan(adjustments, lens: context.lens).isIdentity, !LensKernels.isAvailable {
            found.append(.kernelUnavailable(.lensCorrections))
        }
        if !adjustments.colorAlignment.isIdentity, !LensKernels.compiles {
            found.append(.kernelUnavailable(.colorAlignment))
        }
        if !adjustments.colorFringes.isIdentity, !LensKernels.compiles {
            found.append(.kernelUnavailable(.colorFringes))
        }
        if adjustments.spots.renderedSpots.contains(where: { $0.opacity > 0 }), !SpotKernels.isAvailable {
            found.append(.kernelUnavailable(.spots))
        }
        return found
    }

    /// `table` when it would apply and the store has no cube for it: the
    /// look-up table step's own test, negated.
    func missingLookTable(_ table: LookTable) -> RenderDegradation? {
        guard let identifier = table.identifier, table.intensity > 0, lookTables?.cube(for: identifier) == nil else {
            return nil
        }
        return .missingLookTable(identifier: identifier, name: table.name)
    }

    /// The lazy graph for `adjustments` over a decoded image: the stages
    /// below in order (`LiveRenderSession` renders them separately to reuse
    /// what a drag does not change).
    public func render(_ values: Adjustments, to input: CIImage, context: RenderContext) -> CIImage {
        let adjustments = values.effective
        guard !adjustments.isDefault else { return input }
        let crop = Self.crop(adjustments, context: context)
        let selection = upstream(adjustments, to: input, crop: crop, context: context)
        let masks = adjustments.local.renderedMasks
        let estimates = localEstimates(masks, over: selection)
        var image = selection
        var sharpening: [MaskSharpening] = []
        for mask in masks {
            let step = applyMask(mask, to: image, selection: selection, estimates: estimates, maskFrame: input.extent,
                                 crop: crop, geometry: adjustments, context: context)
            image = step.image
            sharpening += step.sharpening
        }
        return downstream(adjustments, image, sharpening: sharpening, context: context)
    }

    /// The stack's turns and crop, or the camera's frame of a RAW file decoded
    /// whole for its masks.
    public static func crop(_ adjustments: Adjustments, context: RenderContext) -> Crop {
        if adjustments.crop.isIdentity, let cameraFrame = context.cameraFrame { return Crop(rect: cameraFrame) }
        return adjustments.crop
    }

    /// The Lens heading's steps (before the crop, `lens`), turns,
    /// straightening, crop and every global module before the masks (through
    /// color grading): the image the mask step starts from and its ranges
    /// select on. `adjustments` are the effective ones.
    public func upstream(_ adjustments: Adjustments, to input: CIImage, crop: Crop, context: RenderContext) -> CIImage {
        let image = crop.apply(to: Self.spotStep(adjustments, Self.lens(adjustments, input, context: context)))
        return globalSteps(adjustments, image, extent: image.extent, context: context, estimates: nil)
    }

    /// A gain map (issue #282, R19) taken through the steps that move picture
    /// content before the crop, so the HDR brightening lands on the picture
    /// it describes: Distortion's warp, then the spots (a healed or cloned
    /// spot takes its source's brightening, so it leaves no glow), then the
    /// turns, straightening and crop. Lens Vignetting, Color Alignment and
    /// Color Fringes move nothing a one-channel gain map holds. `map` is
    /// stretched over the decode's extent; `values` are the photo's.
    public static func gainMapGeometry(_ values: Adjustments, _ map: CIImage, context: RenderContext) -> CIImage {
        let adjustments = values.effective
        let image = spotStep(adjustments, lensGeometry(adjustments, map, context: context))
        return crop(adjustments, context: context).apply(to: image)
    }

    /// `image`, in the decode's frame, moved as Distortion's warp moves the
    /// picture (nothing else of the Lens heading moves content). `adjustments`
    /// are the effective ones.
    static func lensGeometry(_ adjustments: Adjustments, _ image: CIImage, context: RenderContext) -> CIImage {
        let plan = LensCorrectionPlan(adjustments, lens: context.lens)
        guard let warp = plan.warp, LensKernels.isAvailable else { return image }
        return applyWarp(image, warp, frame: lensFrame(of: image.extent, context: context)) ?? image
    }

    /// The mask renderer for one mask step: shapes in `maskFrame`, ranges on
    /// `selection`, detections from `maskRasters`, and camera mattes from the
    /// file the context names, moved by `geometry`'s Distortion (the effective
    /// values).
    func maskRenderer(maskFrame: CGRect, crop: Crop, selection: CIImage, geometry: Adjustments,
                      context: RenderContext) -> MaskRenderer {
        let store = cameraMattes, file = context.cameraMattes
        return MaskRenderer(maskFrame: maskFrame, crop: crop, selection: selection, rasters: maskRasters,
                            cameraMattes: { kind in
                                guard let file, case .found(let pixels) = store.lookup(file, kind: kind) else { return nil }
                                return pixels
                            },
                            cameraMatteGeometry: { Self.lensGeometry(geometry, $0, context: context) })
    }

    /// The spots over the image after the Lens heading's steps, in the mask
    /// frame. `adjustments` are the effective ones: spots turned off are gone.
    static func spotStep(_ adjustments: Adjustments, _ image: CIImage) -> CIImage {
        let spots = adjustments.spots.renderedSpots
        return spots.isEmpty ? image : SpotRenderer.apply(spots, to: image)
    }

    /// White balance through color grading over `image`. With `estimates`
    /// (a mask's branch) local tone and dehaze use them instead of measuring
    /// `image`.
    func globalSteps(_ adjustments: Adjustments, _ input: CIImage, extent: CGRect, context: RenderContext,
                     estimates: LocalEstimates?) -> CIImage {
        var image = input
        if !context.balancedByDecoder {
            image = Self.relativeWhiteBalance(image, adjustments.whiteBalance)
        }
        // What the decoder did not apply: all of it but a system raw's Exposure below 0 (issue #346).
        let exposure = adjustments.exposure.ev - context.decoderExposure
        if abs(exposure) > Self.exposureTolerance {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(exposure)
            image = filter.outputImage ?? image
        }
        let tone = adjustments.tone
        let local = LocalToneCurve(shadows: tone.shadows / 100, recovery: max(-tone.highlights, 0) / 100)
        if !local.isIdentity {
            image = Self.localTone(image, local, extent: extent, smoothed: estimates?.luminance)
        }
        let presence = adjustments.presence
        if presence.dehaze != 0 {
            image = Self.dehaze(image, amount: presence.dehaze / 100, extent: extent, haze: estimates?.haze)
        }
        if presence.clarity != 0 {
            image = Self.clarity(image, amount: presence.clarity / 100, extent: extent)
        }
        let toneTable = ToneTable(contrast: tone.contrast / 100,
                              highlights: max(tone.highlights, 0) / 100, whites: tone.whites / 100,
                              blacks: tone.blacks / 100, curve: adjustments.toneCurve)
        if !toneTable.isIdentity {
            image = Self.curves(image, toneTable)
        }
        // Before saturation, so a black-and-white conversion (saturation at −100)
        // takes the mixer's luminance changes as its mix.
        if !adjustments.colorMixer.isIdentity {
            image = Self.cube(image, ColorMixerCube.make(adjustments.colorMixer), colorSpace: Self.perceptualSpace)
        }
        // After the mixer, whose luminance changes move the grays (PRD R7);
        // Color Grading, below, tints them. Off renders nothing (R13).
        if adjustments.blackAndWhite.isOn {
            image = Self.blackAndWhite(image, adjustments.blackAndWhite)
        }
        if presence.vibrance != 0 {
            let filter = CIFilter.vibrance()
            filter.inputImage = image
            filter.amount = Float(presence.vibrance / 100)
            image = filter.outputImage ?? image
        }
        let saturation = presence.saturation / 100
        if saturation != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.saturation = Float(1 + saturation)
            filter.brightness = 0
            filter.contrast = 1
            image = filter.outputImage ?? image
        }
        if !adjustments.colorGrade.isIdentity {
            image = Self.cube(image, ColorGradeCube.make(adjustments.colorGrade), colorSpace: Self.perceptualSpace)
        }
        return image.cropped(to: extent)
    }

    /// Whole-image estimates the masks' local tone and dehaze use, measured
    /// once on the image entering the mask step (never on a masked area);
    /// only those some mask needs.
    public func localEstimates(_ masks: [Mask], over selection: CIImage) -> LocalEstimates {
        let extent = selection.extent
        var estimates = LocalEstimates()
        if masks.contains(where: { !LocalToneCurve(shadows: $0.adjustments.shadows / 100,
                                                    recovery: max(-$0.adjustments.highlights, 0) / 100).isIdentity }) {
            estimates.luminance = Self.smoothedLuminance(selection, extent: extent)
        }
        if masks.contains(where: { $0.adjustments.dehaze > 0 }) {
            estimates.haze = Self.hazeMap(selection, extent: extent)
        }
        return estimates
    }

    /// One mask over `image`: its alpha, the image with its local values, and
    /// its local sharpening for `downstream`.
    /// `geometry`: the effective values, whose Distortion moves camera mattes.
    public func applyMask(_ mask: Mask, to image: CIImage, selection: CIImage, estimates: LocalEstimates,
                          maskFrame: CGRect, crop: Crop, geometry: Adjustments, context: RenderContext)
        -> (image: CIImage, alpha: CIImage, sharpening: [MaskSharpening]) {
        // Masks are made in the mask frame (the image before the crop) and
        // select ranges on the image as it enters this step, the same for each.
        let masks = maskRenderer(maskFrame: maskFrame, crop: crop, selection: selection, geometry: geometry,
                                 context: context)
        // Nothing contributes (detections with no usable result, issue #88
        // R6, R14): the image as without the mask, exactly.
        guard let alpha = masks.contributingAlpha(mask) else { return (image, masks.constant(0), []) }
        let result = applyLocal(image, mask.adjustments, alpha: alpha, context: context, extent: image.extent,
                                estimates: estimates)
        let sharpening = mask.adjustments.sharpen > 0 ? [MaskSharpening(amount: mask.adjustments.sharpen, alpha: alpha)] : []
        return (result, alpha, sharpening)
    }

    /// Everything after the masks: the look-up table, vignette, noise
    /// reduction, sharpening (then each mask's), grain.
    public func downstream(_ adjustments: Adjustments, _ input: CIImage, sharpening: [MaskSharpening],
                           context: RenderContext) -> CIImage {
        var image = beforeSharpening(adjustments, input, context: context)
        let extent = input.extent
        if adjustments.sharpen.amount > 0 {
            image = Self.sharpen(image, adjustments.sharpen, scale: context.scale, extent: extent)
        }
        for local in sharpening {
            // The global radius, detail and masking at the local amount, after noise reduction.
            var settings = adjustments.sharpen
            settings.amount = local.amount
            image = Self.blend(Self.sharpen(image, settings, scale: context.scale, extent: extent), over: image,
                               alpha: local.alpha, extent: extent)
        }
        if !adjustments.grain.isIdentity {
            image = Self.grain(image, adjustments.grain, extent: extent)
        }
        return image.cropped(to: extent)
    }

    /// The steps after the masks and before sharpening: the look-up table,
    /// vignette and noise reduction. Its result is what the sharpening step,
    /// and so the sharpening map, works on.
    public func beforeSharpening(_ adjustments: Adjustments, _ input: CIImage, context: RenderContext) -> CIImage {
        var image = input
        let extent = input.extent
        let table = adjustments.lookTable
        if let identifier = table.identifier, table.intensity > 0, let cube = lookTables?.cube(for: identifier) {
            image = Self.lookTable(image, cube, intensity: table.intensity / 100, colorSpace: table.colorSpace)
        }
        if !adjustments.vignette.isIdentity {
            image = Self.vignette(image, adjustments.vignette, extent: extent)
        }
        if !context.isRaw, let luminance = adjustments.noiseReduction.luminance, luminance > 0 {
            image = denoiser.denoise(image, amount: luminance / 100, context: context).cropped(to: extent)
        }
        return image
    }

    // MARK: Sharpening map

    /// The image entering the sharpening step for `values` over a decoded
    /// image: `render` up to and including noise reduction.
    public func sharpeningInput(_ values: Adjustments, to input: CIImage, context: RenderContext) -> CIImage {
        let adjustments = values.effective
        guard !adjustments.isDefault else { return input }
        let crop = Self.crop(adjustments, context: context)
        let selection = upstream(adjustments, to: input, crop: crop, context: context)
        let masks = adjustments.local.renderedMasks
        let estimates = localEstimates(masks, over: selection)
        var image = selection
        for mask in masks {
            image = applyMask(mask, to: image, selection: selection, estimates: estimates, maskFrame: input.extent,
                              crop: crop, geometry: adjustments, context: context).image
        }
        return beforeSharpening(adjustments, image, context: context)
    }

    /// The sharpening map of `values` over a decoded image: the mask
    /// (`sharpeningMask`) for the stored Sharpening values, which are used
    /// even while the group is turned off (design §11), over the image
    /// entering the sharpening step. Grey, 0 … 1, not yet for display
    /// (`sharpeningMapDisplay`).
    public func sharpeningMap(_ values: Adjustments, to input: CIImage, context: RenderContext) -> CIImage {
        Self.sharpeningMask(sharpeningInput(values, to: input, context: context), values.sharpen, scale: context.scale)
    }

    /// A sharpening mask (grey, 0 … 1) as an image to show: mask value v
    /// becomes the grey that the sRGB curve (the interface's, and Display
    /// P3's) encodes as v, so equal steps of the mask look like equal steps
    /// of lightness and 0.5 is the interface's middle grey. In standard
    /// range: nothing is brighter than white.
    public static func sharpeningMapDisplay(_ mask: CIImage) -> CIImage {
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = mask
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 1)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        let decode = CIFilter.sRGBToneCurveToLinear()
        decode.inputImage = clamp.outputImage
        return decode.outputImage?.cropped(to: mask.extent) ?? mask
    }

    // MARK: Masks

    /// The alpha of the mask `id` of `values` over the rendered frame (grey,
    /// 0 … 1), from the image as it enters the mask step: for the overlay
    /// that shows a mask. Nil when there is no such mask.
    public func maskAlpha(_ values: Adjustments, id: UUID, to input: CIImage, context: RenderContext) -> CIImage? {
        let adjustments = values.effective
        guard let mask = adjustments.local.masks.first(where: { $0.id == id }) else { return nil }
        var crop = adjustments.crop
        if crop.isIdentity, let cameraFrame = context.cameraFrame { crop = Crop(rect: cameraFrame) }
        // Everything before the mask step, nothing after it.
        var upstream = adjustments
        upstream.local = LocalAdjustments()
        upstream.lookTable = LookTable()
        upstream.vignette = Vignette()
        upstream.noiseReduction = NoiseReduction()
        upstream.sharpen = Sharpen()
        upstream.grain = Grain()
        upstream.crop = crop
        let selection = upstream.isDefault ? crop.apply(to: input) : render(upstream, to: input, context: context)
        return maskRenderer(maskFrame: input.extent, crop: crop, selection: selection, geometry: adjustments,
                            context: context).alpha(mask)
    }

    /// One mask's local values over `image`: exposure exactly, as a gain
    /// 2^(EV · α) multiplied in linear light (as the vignette's gain map), then
    /// the other modules on the whole image, blended by α. Local tone and
    /// dehaze use `estimates`, measured on the whole image entering the mask
    /// step, never on the masked area.
    func applyLocal(_ image: CIImage, _ values: LocalValues, alpha: CIImage, context: RenderContext,
                    extent: CGRect, estimates: LocalEstimates) -> CIImage {
        var result = image
        if values.exposure != 0 {
            let ev = values.exposure
            let gain = MaskRenderer.table(alpha, domain: 0...1) { pow(2, ev * $0) }
            let multiply = CIFilter.multiplyCompositing()
            multiply.inputImage = gain
            multiply.backgroundImage = result
            result = multiply.outputImage?.settingAlphaOne(in: extent).cropped(to: extent) ?? result
        }
        let modules = values.modules
        if !modules.isDefault {
            // Relative white balance applies to RAW files too: their Kelvin is the decoder's, and stays global.
            let adjusted = globalSteps(modules, result, extent: extent,
                                       context: RenderContext(scale: context.scale, isRaw: false), estimates: estimates)
            result = Self.blend(adjusted, over: result, alpha: alpha, extent: extent)
        }
        return result
    }

    /// base + α · (adjusted − base).
    static func blend(_ adjusted: CIImage, over base: CIImage, alpha: CIImage, extent: CGRect) -> CIImage {
        let filter = CIFilter.blendWithMask()
        filter.inputImage = adjusted
        filter.backgroundImage = base
        filter.maskImage = alpha
        return filter.outputImage?.cropped(to: extent) ?? base
    }

    // MARK: Steps

    /// Relative warmth and tint for files that are not RAW.
    static func relativeWhiteBalance(_ image: CIImage, _ balance: WhiteBalance) -> CIImage {
        guard balance.relativeTemperature != 0 || balance.relativeTint != 0 else { return image }
        // Warmer means rendering as if the light were lower in Kelvin: shift in mireds.
        let mired = 1_000_000 / 6500 + balance.relativeTemperature / 100 * 60
        let filter = CIFilter.temperatureAndTint()
        filter.inputImage = image
        filter.neutral = CIVector(x: 6500, y: 0)
        // The filter's positive tint is greener; ours is more magenta.
        filter.targetNeutral = CIVector(x: 1_000_000 / mired, y: -balance.relativeTint / 100 * 50)
        return filter.outputImage ?? image
    }

    /// Shadows and highlight recovery: a gain per pixel from an edge-aware,
    /// smoothed luminance (`smoothedLuminance`, of `image` unless given), so
    /// tones move by region and local detail is kept.
    static func localTone(_ image: CIImage, _ curve: LocalToneCurve, extent: CGRect, smoothed: CIImage? = nil) -> CIImage {
        guard let smoothed = smoothed ?? smoothedLuminance(image, extent: extent) else { return image }
        let gain = CIFilter.colorCurves()
        gain.inputImage = smoothed
        gain.curvesData = curve.gainTable().withUnsafeBytes { Data($0) }
        gain.curvesDomain = CIVector(x: 0, y: CGFloat(LocalToneCurve.domainMaximum))
        gain.colorSpace = RenderEngine.workingColorSpace
        let multiply = CIFilter.multiplyCompositing()
        multiply.inputImage = gain.outputImage
        multiply.backgroundImage = image
        // The upsampled mask's alpha is a hair under one.
        return multiply.outputImage?.settingAlphaOne(in: extent).cropped(to: extent) ?? image
    }

    /// Width of the margin of repeated edge pixels the luminance estimate is
    /// measured with, in pixels of the reduced copy (so 16 pixels of a frame
    /// 256 pixels long or smaller, 75 of a 1200-pixel frame).
    ///
    /// Outside the frame the image is transparent. Without a margin, the
    /// reduction and the edge-preserving upsample read past the edge, so the
    /// estimate came out partly transparent over the frame's outer pixels
    /// (alpha 0.908 at a corner of a 1200-pixel frame). The gain is
    /// multiplied in premultiplied, so any Shadows or negative Highlights
    /// darkened the border by up to 9% (issue #73). The margin also kept
    /// macOS 26 and 27 from giving the outermost columns a step that macOS 15
    /// did not give (finding 5 of docs/archive/PHASE6_PLAN.md; 16 pixels then,
    /// at every size).
    ///
    /// At 12 reduced pixels and more, the estimate's alpha at the edge is
    /// what it is inside: 0.99999994 for frames up to 1200 pixels, within
    /// 3 × 10⁻⁴ of the inside for 3000 and 6000 (where the upsample leaves
    /// it at 0.9996 everywhere). Below 8 pixels it was erratic.
    static let luminanceMargin = 16.0

    /// The luminance guide smoothed on a fixed-size copy and upsampled along
    /// the image's edges, so every tier looks the same: measured on the frame
    /// with a margin of its edge pixels repeated (`luminanceMargin`), and
    /// cropped to the frame. The reduced copy's scale is the frame's, so the
    /// margin changes nothing inside it.
    static func smoothedLuminance(_ image: CIImage, extent: CGRect) -> CIImage? {
        let longest = max(extent.width, extent.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 256 / longest)
        let margin = (luminanceMargin / scale).rounded(.up)
        let padded = extent.insetBy(dx: -margin, dy: -margin)
        guard let guide = luminanceGuide(image.cropped(to: extent).clampedToExtent().cropped(to: padded), extent: padded)
        else { return nil }
        let reduce = CIFilter.lanczosScaleTransform()
        reduce.inputImage = guide
        reduce.scale = Float(scale)
        reduce.aspectRatio = 1
        guard let small = reduce.outputImage else { return nil }
        let upsample = CIFilter.edgePreserveUpsample()
        upsample.inputImage = guide
        upsample.smallImage = small
        upsample.spatialSigma = 3
        upsample.lumaSigma = 0.12
        return upsample.outputImage?.cropped(to: extent)
    }

    /// Luminance to a low power, as a grey image: the guide for edge-aware upsampling.
    static func luminanceGuide(_ image: CIImage, extent: CGRect) -> CIImage? {
        let luminance = CIFilter.colorMatrix()
        luminance.inputImage = image
        let row = CIVector(x: 0.2627, y: 0.6780, z: 0.0593, w: 0)
        luminance.rVector = row
        luminance.gVector = row
        luminance.bVector = row
        luminance.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        luminance.biasVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = luminance.outputImage
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 1)
        clamp.maxComponents = CIVector(x: 16, y: 16, z: 16, w: 1)
        // Luminance to a low power: averages are not pulled up by bright areas.
        let encode = CIFilter.gammaAdjust()
        encode.inputImage = clamp.outputImage
        encode.power = Float(LocalToneCurve.encodingPower)
        // The bias makes the matrix's output infinite.
        return encode.outputImage?.cropped(to: extent)
    }

    /// Positive amounts invert the haze model I = J·t + A·(1 − t), as J = I·g − A·(g − 1)
    /// with g = 1/t. The airlight A is the brightest level of the dark channel (each
    /// pixel's lowest component, at its minimum over a small neighborhood), and t
    /// falls as the dark channel nears A, so bright, colorless regions lose the most
    /// veil. The dark channel is found on a fixed-size copy, so every tier looks the
    /// same, and upsampled along the image's edges. Negative amounts add a grey veil.
    static func dehaze(_ image: CIImage, amount: Double, extent: CGRect,
                       haze estimate: (map: CIImage, airlight: CIImage)? = nil) -> CIImage {
        if amount < 0 {
            let k = CGFloat(-amount * 0.5)
            let filter = CIFilter.colorMatrix()
            filter.inputImage = image
            filter.rVector = CIVector(x: 1 - k, y: 0, z: 0, w: 0)
            filter.gVector = CIVector(x: 0, y: 1 - k, z: 0, w: 0)
            filter.bVector = CIVector(x: 0, y: 0, z: 1 - k, w: 0)
            filter.biasVector = CIVector(x: k * 0.3, y: k * 0.3, z: k * 0.3, w: 0)
            return filter.outputImage ?? image
        }
        guard let (map, airlight) = estimate ?? hazeMap(image, extent: extent) else { return image }
        let tables = DehazeTables(amount: amount)
        func lookUp(_ values: [Float]) -> CIImage? {
            let filter = CIFilter.colorCurves()
            filter.inputImage = map
            filter.curvesData = values.withUnsafeBytes { Data($0) }
            filter.curvesDomain = CIVector(x: 0, y: 1)
            filter.colorSpace = RenderEngine.workingColorSpace
            return filter.outputImage
        }
        let gained = CIFilter.multiplyCompositing()
        gained.inputImage = lookUp(tables.gain)
        gained.backgroundImage = image
        let offset = CIFilter.multiplyCompositing()
        offset.inputImage = lookUp(tables.offset)
        offset.backgroundImage = airlight
        // The subtract blend mode clamps to 0 … 1. Addition works on premultiplied
        // values, so each term is doubled at half opacity: the sum is opaque.
        func halfOpacity(_ term: CIImage?, scale: CGFloat) -> CIImage? {
            let filter = CIFilter.colorMatrix()
            filter.inputImage = term
            filter.rVector = CIVector(x: scale, y: 0, z: 0, w: 0)
            filter.gVector = CIVector(x: 0, y: scale, z: 0, w: 0)
            filter.bVector = CIVector(x: 0, y: 0, z: scale, w: 0)
            filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 0.5)
            return filter.outputImage
        }
        let subtract = CIFilter.additionCompositing()
        subtract.inputImage = halfOpacity(offset.outputImage, scale: -2)
        subtract.backgroundImage = halfOpacity(gained.outputImage, scale: 2)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = subtract.outputImage
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 64, y: 64, z: 64, w: 1)
        // The upsampled haze's alpha is a hair under one.
        return clamp.outputImage?.settingAlphaOne(in: extent).cropped(to: extent) ?? image
    }

    /// The haze (the dark channel relative to the airlight, 0 … 1) upsampled
    /// along the image's edges, and the airlight as an infinite grey image.
    static func hazeMap(_ image: CIImage, extent: CGRect) -> (map: CIImage, airlight: CIImage)? {
        guard let guide = luminanceGuide(image, extent: extent),
              let (haze, airlight) = hazeEstimate(image, extent: extent)
        else { return nil }
        let upsample = CIFilter.edgePreserveUpsample()
        upsample.inputImage = guide
        upsample.smallImage = haze
        upsample.spatialSigma = 3
        upsample.lumaSigma = 0.12
        guard let map = upsample.outputImage else { return nil }
        return (map, airlight)
    }

    /// The dark channel relative to the airlight (0 … 1) on a reduced copy, and the
    /// airlight as an infinite grey image.
    ///
    /// The reduced copy is made from the image with its edge pixels repeated
    /// outward, so it is opaque up to its edge. Reduced from the image alone,
    /// it read the transparent pixels past the frame and its outermost pixels
    /// came out partly transparent (alpha 0.88). The clamp below, whose alpha
    /// floor is one, then divided their colors by that alpha where Core Image
    /// computed it, and left them premultiplied where it took the image for
    /// opaque (in one graph after a step that sets alpha to one, such as local
    /// tone). So the haze at the frame's edge differed by up to 0.09 between a
    /// whole render and the live session's cached stages, and jumped when
    /// Shadows or Highlights left zero (issue #73).
    static func hazeEstimate(_ image: CIImage, extent: CGRect) -> (haze: CIImage, airlight: CIImage)? {
        let longest = max(extent.width, extent.height)
        guard longest > 0 else { return nil }
        let reduce = CIFilter.lanczosScaleTransform()
        reduce.scale = Float(min(1, 256 / longest))
        reduce.aspectRatio = 1
        // The reduced frame, as the filter gives it for the frame alone (nothing is rendered for it).
        reduce.inputImage = image.cropped(to: extent)
        guard let smallExtent = reduce.outputImage?.extent, !smallExtent.isInfinite else { return nil }
        reduce.inputImage = image.cropped(to: extent).clampedToExtent()
        guard let small = reduce.outputImage?.cropped(to: smallExtent) else { return nil }

        // The lowest of the three components, never below zero (resampling rings).
        func component(_ vector: CIVector) -> CIImage? {
            let filter = CIFilter.colorMatrix()
            filter.inputImage = small
            filter.rVector = vector
            filter.gVector = vector
            filter.bVector = vector
            filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            return filter.outputImage
        }
        let lowest = CIFilter.minimumCompositing()
        lowest.inputImage = component(CIVector(x: 1, y: 0, z: 0, w: 0))
        lowest.backgroundImage = component(CIVector(x: 0, y: 1, z: 0, w: 0))
        let lowestOfThree = CIFilter.minimumCompositing()
        lowestOfThree.inputImage = lowest.outputImage
        lowestOfThree.backgroundImage = component(CIVector(x: 0, y: 0, z: 1, w: 0))
        let floor = CIFilter.colorClamp()
        floor.inputImage = lowestOfThree.outputImage
        floor.minComponents = CIVector(x: 0, y: 0, z: 0, w: 1)
        floor.maxComponents = CIVector(x: 16, y: 16, z: 16, w: 1)
        let patch = CIFilter.morphologyMinimum()
        // The clamp's alpha floor makes its output infinite.
        patch.inputImage = floor.outputImage?.cropped(to: smallExtent).clampedToExtent()
        patch.radius = 3
        let smooth = CIFilter.gaussianBlur()
        smooth.inputImage = patch.outputImage
        smooth.radius = 3
        guard let dark = smooth.outputImage?.cropped(to: smallExtent) else { return nil }

        let brightest = CIFilter.areaMaximum()
        brightest.inputImage = dark
        brightest.extent = smallExtent
        let airlightFloor = CIFilter.colorClamp()
        airlightFloor.inputImage = brightest.outputImage
        airlightFloor.minComponents = CIVector(x: 0.02, y: 0.02, z: 0.02, w: 1)
        airlightFloor.maxComponents = CIVector(x: 16, y: 16, z: 16, w: 1)
        guard let level = brightest.outputImage?.extent,
              let airlight = airlightFloor.outputImage?.cropped(to: level).clampedToExtent()
        else { return nil }
        // Background ÷ input, at most one.
        let relative = CIFilter.divideBlendMode()
        relative.inputImage = airlight
        relative.backgroundImage = dark
        guard let haze = relative.outputImage?.cropped(to: smallExtent) else { return nil }
        return (haze, airlight)
    }

    /// Large-radius unsharp mask in the perceptual encoding, p + i · (p − G(p)).
    /// The radius follows the image size, so every tier shows the same local
    /// contrast. `CIUnsharpMask` takes no negative intensity (its minimum is 0),
    /// so negative amounts blend toward the same Gaussian instead: the formula
    /// with i < 0.
    static func clarity(_ image: CIImage, amount: Double, extent: CGRect) -> CIImage {
        let encode = CIFilter.linearToSRGBToneCurve()
        encode.inputImage = image.clampedToExtent()
        guard let perceptual = encode.outputImage else { return image }
        let radius = Float(max(extent.width, extent.height) * 0.012)
        let intensity = Float(amount * 0.6)
        let sharpened: CIImage?
        if intensity >= 0 {
            let mask = CIFilter.unsharpMask()
            mask.inputImage = perceptual
            mask.radius = radius
            mask.intensity = intensity
            sharpened = mask.outputImage
        } else {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = perceptual
            blur.radius = radius
            let mix = CIFilter.dissolveTransition()
            mix.inputImage = perceptual
            mix.targetImage = blur.outputImage
            mix.time = -intensity
            sharpened = mix.outputImage
        }
        let decode = CIFilter.sRGBToneCurveToLinear()
        decode.inputImage = sharpened
        return decode.outputImage?.cropped(to: extent) ?? image
    }

    static func curves(_ image: CIImage, _ table: ToneTable) -> CIImage {
        let values = table.rgbTable()
        let filter = CIFilter.colorCurves()
        filter.inputImage = image
        filter.curvesData = values.withUnsafeBytes { Data($0) }
        filter.curvesDomain = CIVector(x: 0, y: CGFloat(ToneTable.domainMaximum))
        filter.colorSpace = perceptualSpace
        return filter.outputImage ?? image
    }

    static func cube(_ image: CIImage, _ cube: ColorCube, colorSpace: CGColorSpace) -> CIImage {
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(cube.dimension)
        filter.cubeData = cube.data
        filter.colorSpace = colorSpace
        return filter.outputImage ?? image
    }

    /// Applies a look-up table made for `colorSpace`, mixed with the input by
    /// `intensity` (0 … 1).
    public static func lookTable(_ image: CIImage, _ table: ColorCube, intensity: Double,
                                 colorSpace: LookTable.ColorSpace = .sRGB) -> CIImage {
        let looked = cube(image, table, colorSpace: colorSpace.cgColorSpace)
        guard intensity < 1 else { return looked }
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = image
        mix.targetImage = looked
        mix.time = Float(intensity)
        return mix.outputImage ?? looked
    }

    /// An exposure falloff toward the edges: a gain map multiplied in linear
    /// light. Distances are measured so that 1 is a corner, whatever the shape.
    static func vignette(_ image: CIImage, _ settings: Vignette, extent: CGRect) -> CIImage {
        guard extent.width > 0, extent.height > 0 else { return image }
        let midpoint = 0.3 + settings.size / 100 * 0.6
        let inner = max(0, midpoint - 0.35)
        let outer = midpoint + 0.35
        let roundness = settings.roundness / 100
        guard var mask = ellipseMask(extent: extent, inner: inner, outer: outer, roundness: max(roundness, 0))
        else { return image }
        if roundness < 0, let rectangle = rectangleMask(extent: extent, inner: inner, outer: outer) {
            let mix = CIFilter.dissolveTransition()
            mix.inputImage = mask
            mix.targetImage = rectangle
            mix.time = Float(-roundness)
            mask = mix.outputImage ?? mask
        }

        // Smoothstep of the mask to a gain of up to two stops at the edges.
        let stops = settings.amount / 100 * 2
        let count = 256
        var table = [Float](repeating: 1, count: count * 3)
        for i in 0..<count {
            let x = Double(i) / Double(count - 1)
            let value = Float(pow(2, stops * x * x * (3 - 2 * x)))
            table[i * 3] = value
            table[i * 3 + 1] = value
            table[i * 3 + 2] = value
        }
        let gain = CIFilter.colorCurves()
        gain.inputImage = mask.cropped(to: extent)
        gain.curvesData = table.withUnsafeBytes { Data($0) }
        gain.curvesDomain = CIVector(x: 0, y: 1)
        gain.colorSpace = RenderEngine.workingColorSpace
        let multiply = CIFilter.multiplyCompositing()
        multiply.inputImage = gain.outputImage
        multiply.backgroundImage = image
        return multiply.outputImage?.settingAlphaOne(in: extent).cropped(to: extent) ?? image
    }

    /// Black inside, white outside: an ellipse through the corners with the
    /// frame's proportions (roundness 0) or a circle (1).
    static func ellipseMask(extent: CGRect, inner: Double, outer: Double, roundness: Double) -> CIImage? {
        let halfWidth = extent.width / 2
        let halfHeight = extent.height / 2
        let diagonal = hypot(halfWidth, halfHeight)
        let axisX = halfWidth * 2.squareRoot() * (1 - roundness) + diagonal * roundness
        let axisY = halfHeight * 2.squareRoot() * (1 - roundness) + diagonal * roundness
        // A unit gradient, stretched into the ellipse.
        let unit = 1000.0
        let gradient = CIFilter.radialGradient()
        gradient.center = .zero
        gradient.radius0 = Float(inner * unit)
        gradient.radius1 = Float(outer * unit)
        gradient.color0 = CIColor(red: 0, green: 0, blue: 0)
        gradient.color1 = CIColor(red: 1, green: 1, blue: 1)
        return gradient.outputImage?.transformed(by: CGAffineTransform(translationX: extent.midX, y: extent.midY)
            .scaledBy(x: axisX / unit, y: axisY / unit))
    }

    /// Black inside, white outside: a rounded rectangle following the frame.
    static func rectangleMask(extent: CGRect, inner: Double, outer: Double) -> CIImage? {
        // Along each axis the ellipse through the corners crosses the edge's
        // midpoint at 1/√2: scale so both shapes start falling off at the same place.
        let reach = 2.squareRoot()
        let center = CGPoint(x: extent.midX, y: extent.midY)
        var inside: CIImage?
        for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
            let half = dx != 0 ? extent.width / 2 : extent.height / 2
            let gradient = CIFilter.smoothLinearGradient()
            gradient.point0 = CGPoint(x: center.x + dx * half * inner * reach, y: center.y + dy * half * inner * reach)
            gradient.point1 = CGPoint(x: center.x + dx * half * outer * reach, y: center.y + dy * half * outer * reach)
            gradient.color0 = CIColor(red: 1, green: 1, blue: 1)
            gradient.color1 = CIColor(red: 0, green: 0, blue: 0)
            guard let side = gradient.outputImage else { return nil }
            if let current = inside {
                let multiply = CIFilter.multiplyCompositing()
                multiply.inputImage = side
                multiply.backgroundImage = current
                inside = multiply.outputImage
            } else {
                inside = side
            }
        }
        let invert = CIFilter.colorInvert()
        invert.inputImage = inside
        return invert.outputImage
    }

    /// Grain in the perceptual encoding: random noise grown to the grain size,
    /// softened by low roughness, weighted by tone and added with a linear-light
    /// blend (base + 2 × grain − 1, so mid grey adds nothing).
    static func grain(_ image: CIImage, _ settings: Grain, extent: CGRect) -> CIImage {
        let longest = max(extent.width, extent.height)
        // The generator's alpha is random too: make it opaque before any color math.
        guard longest > 0, let random = CIFilter.randomGenerator().outputImage?.settingAlphaOne(in: .infinite)
        else { return image }
        // Size 1 is about 1/2400 of the long edge: fine grain on a 35 mm frame.
        let cell = settings.size * longest / 2400
        // Grain smaller than a pixel averages out: render it at a pixel, weaker.
        let pixelCell = max(cell, 1)
        let roughness = settings.roughness / 100
        let amplitude = settings.strength / 100 * 0.15 * min(cell, 1) * (1 + (1 - roughness) * 1.5)

        func octave(_ size: Double, offset: Double) -> CIImage {
            random.transformed(by: CGAffineTransform(translationX: extent.minX + offset, y: extent.minY + offset)
                .scaledBy(x: size, y: size))
        }
        // Rough grain is fine and crisp; smooth grain mixes in larger, softer clumps.
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = octave(pixelCell, offset: 0)
        mix.targetImage = octave(pixelCell * 2.5, offset: 517)
        mix.time = Float((1 - roughness) * 0.5)
        guard var noise = mix.outputImage else { return image }
        if roughness < 1 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = noise
            blur.radius = Float(pixelCell * 0.6 * (1 - roughness))
            noise = blur.outputImage ?? noise
        }

        // Centered on 0.5, monochrome mixed with independent channels.
        let color = CGFloat(settings.color / 100)
        let a = CGFloat(amplitude)
        let shape = CIFilter.colorMatrix()
        shape.inputImage = noise
        shape.rVector = CIVector(x: a, y: 0, z: 0, w: 0)
        shape.gVector = CIVector(x: a * (1 - color), y: a * color, z: 0, w: 0)
        shape.bVector = CIVector(x: a * (1 - color), y: 0, z: a * color, w: 0)
        shape.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        shape.biasVector = CIVector(x: 0.5 - a / 2, y: 0.5 - a / 2, z: 0.5 - a / 2, w: 1)
        let grey = CIFilter.colorMatrix()
        grey.inputImage = noise
        grey.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        grey.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        grey.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        grey.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        grey.biasVector = CIVector(x: 0.5, y: 0.5, z: 0.5, w: 1)

        let encode = CIFilter.linearToSRGBToneCurve()
        encode.inputImage = image
        guard let perceptual = encode.outputImage else { return image }
        // How much grain each tone gets.
        let luminance = CIFilter.colorMatrix()
        luminance.inputImage = perceptual
        let row = CIVector(x: 0.2627, y: 0.6780, z: 0.0593, w: 0)
        luminance.rVector = row
        luminance.gVector = row
        luminance.bVector = row
        luminance.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        let weights = CIFilter.colorCurves()
        weights.inputImage = luminance.outputImage
        weights.curvesData = grainWeights(settings).withUnsafeBytes { Data($0) }
        weights.curvesDomain = CIVector(x: 0, y: 1)
        weights.colorSpace = RenderEngine.workingColorSpace
        let weighted = CIFilter.blendWithMask()
        weighted.inputImage = shape.outputImage
        weighted.backgroundImage = grey.outputImage
        weighted.maskImage = weights.outputImage
        let blend = CIFilter.linearLightBlendMode()
        blend.inputImage = weighted.outputImage?.cropped(to: extent)
        blend.backgroundImage = perceptual
        let decode = CIFilter.sRGBToneCurveToLinear()
        decode.inputImage = blend.outputImage
        return decode.outputImage?.settingAlphaOne(in: extent).cropped(to: extent) ?? image
    }

    /// Grain weight (0 … 1) over perceptual luminance, from the three tonal amounts.
    static func grainWeights(_ settings: Grain) -> [Float] {
        let count = 256
        var table = [Float](repeating: 0, count: count * 3)
        for i in 0..<count {
            let luma = Double(i) / Double(count - 1)
            let shadows = 1 - ToneTable.smoothstep(0.15, 0.45, luma)
            let highlights = ToneTable.smoothstep(0.55, 0.85, luma)
            let midtones = max(0, 1 - shadows - highlights)
            let value = Float((shadows * settings.shadows + midtones * settings.midtones
                + highlights * settings.highlights) / 100)
            table[i * 3] = value
            table[i * 3 + 1] = value
            table[i * 3 + 2] = value
        }
        return table
    }

    /// Unsharp mask in the perceptual encoding. Amount scales the whole effect.
    /// Detail is the share of each halo kept: where a pixel overshoots the
    /// range of its neighborhood (the bright and dark rims at strong edges),
    /// only that share of the overshoot stays, while texture inside the range
    /// is sharpened in full. Masking limits sharpening to edges.
    static func sharpen(_ image: CIImage, _ settings: Sharpen, scale: Double, extent: CGRect) -> CIImage {
        // Sharpening for full-resolution pixels has no visible effect on small renditions.
        guard scale >= 0.2 else { return image }
        let radius = sharpeningRadius(settings.radius, scale: scale)
        guard let neighborhood = SharpeningNeighborhood(image, radius: radius) else { return image }
        let base = neighborhood.base
        let mask = CIFilter.unsharpMask()
        mask.inputImage = base
        mask.radius = Float(radius)
        mask.intensity = Float(settings.amount / 100)
        guard var sharpened = mask.outputImage else { return image }

        let share = haloShare(detail: settings.detail)
        if share < 1 {
            // The sharpened value held to its neighborhood's range ...
            let floor = CIFilter.maximumCompositing()
            floor.inputImage = sharpened
            floor.backgroundImage = neighborhood.low
            let ceiling = CIFilter.minimumCompositing()
            ceiling.inputImage = floor.outputImage
            ceiling.backgroundImage = neighborhood.high
            // ... plus the share of the overshoot that Detail keeps.
            if let inRange = ceiling.outputImage {
                let keep = CIFilter.blendWithMask()
                keep.inputImage = sharpened
                keep.backgroundImage = inRange
                keep.maskImage = constant(share)
                sharpened = keep.outputImage ?? sharpened
            }
        }

        if let edgeMask = maskingMask(neighborhood, masking: settings.masking, radius: radius) {
            let blend = CIFilter.blendWithMask()
            blend.inputImage = sharpened
            blend.backgroundImage = base
            blend.maskImage = edgeMask
            sharpened = blend.outputImage ?? sharpened
        }
        let decode = CIFilter.sRGBToneCurveToLinear()
        decode.inputImage = sharpened
        return decode.outputImage?.cropped(to: extent) ?? image
    }

    /// The perceptually encoded image sharpening works on and the range of
    /// each pixel's neighborhood in it, which Detail and Masking both read.
    struct SharpeningNeighborhood {
        /// The encoded image, clamped to its extent (infinite).
        var base: CIImage
        /// The neighborhood's minimum and maximum.
        var low: CIImage?
        var high: CIImage?

        /// `radius` is the blur radius in rendered pixels (`sharpeningRadius`).
        init?(_ image: CIImage, radius: Double) {
            let encode = CIFilter.linearToSRGBToneCurve()
            encode.inputImage = image.clampedToExtent()
            guard let base = encode.outputImage else { return nil }
            self.base = base
            let neighborhood = Float(max(1, radius))
            let low = CIFilter.morphologyMinimum()
            low.inputImage = base
            low.radius = neighborhood
            let high = CIFilter.morphologyMaximum()
            high.inputImage = base
            high.radius = neighborhood
            self.low = low.outputImage
            self.high = high.outputImage
        }
    }

    /// The mask the sharpening step blends with (sharpened where 1, the
    /// input where 0), for `masking` 0 … 100; nil at 0, where the step
    /// sharpens everything and blends with nothing.
    static func maskingMask(_ neighborhood: SharpeningNeighborhood, masking: Double, radius: Double) -> CIImage? {
        guard masking > 0 else { return nil }
        return edgeMask(low: neighborhood.low, high: neighborhood.high, masking: masking / 100, radius: radius)
    }

    /// How much of the sharpening `settings` Masking lets through at each
    /// pixel of `image` (the image as it enters the sharpening step), from 0
    /// (none) to 1 (full), as a grey image over `image`'s extent: the mask
    /// `sharpen` blends with, through the same code. Full everywhere at
    /// Masking 0. Computed at every scale, also below the scale where
    /// `sharpen` skips sharpening; Amount and Detail do not change it.
    public static func sharpeningMask(_ image: CIImage, _ settings: Sharpen, scale: Double) -> CIImage {
        let extent = image.extent
        let radius = sharpeningRadius(settings.radius, scale: scale)
        guard let neighborhood = SharpeningNeighborhood(image, radius: radius),
              let mask = maskingMask(neighborhood, masking: settings.masking, radius: radius)
        else { return constant(1).cropped(to: extent) }
        return mask.cropped(to: extent)
    }

    /// The blur radius in rendered pixels for `radius` full-resolution pixels. A
    /// reduced rendition is already softened by its resampling, which a radius
    /// scaled down with it would not reach: the two add like Gaussians.
    static func sharpeningRadius(_ radius: Double, scale: Double) -> Double {
        guard scale < 1 else { return radius }
        let resampling = 0.5 * (1 - scale)
        return max((radius * scale * radius * scale + resampling * resampling).squareRoot(), 0.25)
    }

    /// The share (0 … 1) of a halo's overshoot that Detail (0 … 100) keeps.
    static func haloShare(detail: Double) -> Double {
        min(max(detail / 100, 0), 1)
    }

    /// The neighborhood range (perceptual) at which Masking (0 … 1) starts to
    /// let sharpening through; it is full at twice that. Noise and fine
    /// texture span a few hundredths, strong edges several tenths; the curve
    /// spends the lower half of the slider on the former.
    static func maskingThreshold(_ masking: Double) -> Double {
        0.25 * pow(min(max(masking, 0), 1), 1.5)
    }

    /// A grey image of `value` in the working space, for a constant blend.
    static func constant(_ value: Double) -> CIImage {
        CIImage(color: CIColor(red: value, green: value, blue: value, colorSpace: RenderEngine.workingColorSpace)!)
    }

    /// White where the range of the neighborhood (from `low` to `high`, the
    /// perceptually encoded image's local minimum and maximum) reaches twice
    /// the threshold `masking` sets, black below the threshold, a ramp between;
    /// widened to cover the halos an edge gets at `radius`.
    static func edgeMask(low: CIImage?, high: CIImage?, masking: Double, radius: Double) -> CIImage? {
        // high - low, never negative.
        let range = CIFilter.differenceBlendMode()
        range.inputImage = high
        range.backgroundImage = low
        let threshold = maskingThreshold(masking)
        let gain = 1 / max(threshold, 0.005)
        // Average the channels, then map the threshold to 0 and twice it to 1.
        let mono = CIFilter.colorMatrix()
        mono.inputImage = range.outputImage
        let row = CIVector(x: gain / 3, y: gain / 3, z: gain / 3, w: 0)
        mono.rVector = row
        mono.gVector = row
        mono.bVector = row
        mono.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let bias = -threshold * gain
        mono.biasVector = CIVector(x: bias, y: bias, z: bias, w: 1)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = mono.outputImage
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 1)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        let widen = CIFilter.morphologyMaximum()
        widen.inputImage = clamp.outputImage
        widen.radius = Float(max(1, 2 * radius))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = widen.outputImage
        blur.radius = Float(radius * 0.5)
        return blur.outputImage
    }
}

extension Adjustments {
    /// What the RAW decoder should apply for these adjustments (modules that
    /// are turned off leave the decoder's defaults).
    public var decodeSettings: RAWDecodeSettings {
        effective.rawDecodeSettings
    }

    /// Exposure below 0 on a raw the system decoder reads is the decoder's,
    /// applied before its tone curve (issue #346, owner ruling DQ1: E1). A
    /// gain after the decode cannot bring back what the decoder's shoulder
    /// rolled off, and the decoder's extended range, which the rule was
    /// before, renders the highlights up to about three times brighter, so
    /// Exposure −0.05 brightened them. Positive values stay a gain after the
    /// decode, as on every other file.
    static func decoderExposure(_ ev: Double) -> Float? {
        ev < 0 ? Float(ev) : nil
    }

    private var rawDecodeSettings: RAWDecodeSettings {
        var settings = RAWDecodeSettings()
        // The crop's rectangle and the masks are in the frame of the whole sensor.
        settings.fullFrame = !crop.isIdentity || !local.renderedMasks.isEmpty || !spots.renderedSpots.isEmpty
            // Color alignment is centered on the lens's axis, the middle of the
            // whole sensor, whatever the camera cropped (R9).
            || !colorAlignment.isIdentity
        if whiteBalance.preset != .asShot {
            settings.temperature = whiteBalance.temperature.map(Float.init)
            settings.tint = whiteBalance.tint.map(Float.init)
        }
        // No boost amount: a stored Look never renders, every photo has the
        // decoder's default (issue #219, R2).
        // Keep what the sensor recorded above white, for recovery to bring
        // back. Its brighter shoulder still shows as Highlights leaves 0 (#354).
        if tone.highlights < 0 {
            settings.extendedDynamicRange = 1
        }
        settings.exposure = Self.decoderExposure(exposure.ev)
        settings.decoderVersion = decode.decoderVersion
        settings.machineLearning = noiseReduction.machineLearning || decode.legacyMachineLearningVersion != nil
        settings.luminanceNoiseReduction = noiseReduction.luminance.map { Float($0 / 100) }
        settings.colorNoiseReduction = noiseReduction.color.map { Float($0 / 100) }
        return settings
    }
}

/// Reduces luminance noise in an image that did not come from the RAW decoder
/// (which has its own). A protocol so a learned denoiser can replace it.
public protocol Denoiser: Sendable {
    /// `amount` is 0 … 1.
    func denoise(_ image: CIImage, amount: Double, context: RenderContext) -> CIImage
}

/// Core Image's noise reduction: smooths flat areas, keeps edges above a threshold.
public struct CoreImageDenoiser: Denoiser {
    public init() {}

    public func denoise(_ image: CIImage, amount: Double, context: RenderContext) -> CIImage {
        let filter = CIFilter.noiseReduction()
        filter.inputImage = image.clampedToExtent()
        filter.noiseLevel = Float(amount * 0.04)
        filter.sharpness = 0.4
        return filter.outputImage ?? image
    }
}

/// Estimates over the whole image entering the mask step (`localEstimates`).
public struct LocalEstimates: @unchecked Sendable {
    // @unchecked: CIImage is an immutable recipe, safe to share.
    /// Smoothed luminance for local tone, when a mask needs it.
    public var luminance: CIImage?
    /// The haze map and airlight for dehaze, when a mask needs them.
    public var haze: (map: CIImage, airlight: CIImage)?

    public init(luminance: CIImage? = nil, haze: (map: CIImage, airlight: CIImage)? = nil) {
        self.luminance = luminance
        self.haze = haze
    }
}

/// A mask's local sharpening, applied at the sharpening step.
public struct MaskSharpening: @unchecked Sendable {
    public var amount: Double
    public var alpha: CIImage
}
