import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// One module rendered over one scene with representative values.
struct GoldenCase: Sendable, CustomTestStringConvertible {
    var name: String
    var scene: TestScene
    var adjustments: Adjustments
    /// What the scene's "file" says about its lens (Auto's tables, issue #87).
    var lens: CameraLensState?

    var testDescription: String { name }

    init(_ name: String, _ scene: TestScene, lens: CameraLensState? = nil, _ edit: (inout Adjustments) -> Void) {
        self.name = name
        self.scene = scene
        self.lens = lens
        var adjustments = Adjustments()
        edit(&adjustments)
        self.adjustments = adjustments
    }

    /// The XF 35mm f/2's tables as Auto reads them (`SyntheticRAF`), green only.
    static var fujifilm35: CameraLensState {
        guard let raf = FujifilmRAF(data: SyntheticRAF.xe3()) else { return .tables(.none) }
        return CameraLensState.fujifilm(raf)
    }

    /// A mask of `shapes` with local values from `values`, ids fixed so stacks repeat.
    static func mask(_ shapes: [MaskShape], operations: [MaskOperation] = [], inverts: [Bool] = [], amount: Double = 100,
                     _ values: (inout LocalValues) -> Void) -> Mask {
        var local = LocalValues()
        values(&local)
        let components = shapes.enumerated().map { index, shape in
            MaskComponent(shape, operation: index < operations.count ? operations[index] : .add,
                          invert: index < inverts.count ? inverts[index] : false)
        }
        return Mask(id: UUID(uuidString: "00000000-0000-4000-8000-000000000000")!, amount: amount,
                    components: components, adjustments: local)
    }

    /// A spot of the 256 × 192 scenes, in their pixels, its id fixed so stacks repeat.
    static func spot(_ index: Int, x: Double, y: Double, radius: Double, sourceX: Double, sourceY: Double,
                     mode: SpotMode = .heal, feather: Double = Spot.defaultFeather, opacity: Double = 100) -> Spot {
        let width = Double(TestScene.defaultWidth), height = Double(TestScene.defaultHeight)
        return Spot(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!, mode: mode,
                    center: MaskPoint(x: x / width, y: y / height), size: radius / max(width, height),
                    source: MaskPoint(x: sourceX / width, y: sourceY / height), feather: feather, opacity: opacity)
    }

    /// Built-in look-up tables are installed here on first use.
    static let lookTables = LookTableStore(directory: FileManager.default.temporaryDirectory
        .appending(path: "golden-look-tables-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory))

    /// The identifier of the built-in table `key` (`BuiltInLookTables`).
    static func builtInTable(_ key: String) -> String {
        BuiltInLookTables.all.first { $0.key == key }?.identifier ?? ""
    }

    func render() -> CIImage {
        AdjustmentRenderer(lookTables: Self.lookTables, maskRasters: Self.maskRasters)
            .render(adjustments, to: scene.image().ciImage, context: RenderContext(lens: lens))
    }

    // MARK: Detection masks (issue #88)

    /// A stored result as a coarse model gives one: `inside` sampled at each
    /// result pixel's center over the 256 × 192 scenes, hard and stair-stepped.
    static func raster(width: Int, height: Int, request: MaskRaster.Request = .foreground,
                       _ inside: (Double, Double) -> Bool) -> MaskRaster {
        let sx = Double(TestScene.defaultWidth) / Double(width), sy = Double(TestScene.defaultHeight) / Double(height)
        let levels = (0..<(width * height)).map { index -> UInt8 in
            inside((Double(index % width) + 0.5) * sx, (Double(index / width) + 0.5) * sy) ? 255 : 0
        }
        return try! MaskRaster(levels: levels, width: width, height: height, instances: 1, request: request)
    }

    /// The patch chart's third column, second and third rows.
    static let patchSubject = raster(width: 24, height: 16) { x, y in (85..<127).contains(x) && (48..<143).contains(y) }
    /// The edge target's star.
    static let starSubject = raster(width: 32, height: 24) { x, y in hypot(x - 128, y - 144) < 44 }
    /// A band over the landscape's hills, 4:3 as People's results are.
    static let hillPeople = raster(width: 32, height: 24, request: .person) { x, y in
        let v = y / Double(TestScene.defaultHeight), u = x / Double(TestScene.defaultWidth)
        return v > 0.38 + 0.04 * sin(u * 9) && v < 0.52 + 0.06 * sin(u * 5 + 1)
    }

    static let maskRasters = MaskRasterStore(rasters: [patchSubject, starSubject, hillPeople])

    static func detection(_ kind: MaskDetectionKind, _ raster: MaskRaster) -> MaskShape {
        .detection(MaskDetection(kind: kind, raster: raster.digest))
    }
}

/// Settings the RAW decoder applies, over the synthetic Bayer DNG
/// (`SyntheticDNG`, seed 7). Decoded at full size through `PreviewGenerator`,
/// as previews and exports are. 320 × 240, not the scenes' 256 × 192: the
/// decoder returns an empty image for that DNG (and for 258 × 194), while
/// 300 × 200 and larger decode.
struct RAWGoldenCase: Sendable, CustomTestStringConvertible {
    var name: String
    var adjustments: Adjustments

    var testDescription: String { name }

    init(_ name: String, _ edit: (inout Adjustments) -> Void) {
        self.name = name
        var adjustments = Adjustments()
        edit(&adjustments)
        self.adjustments = adjustments
    }

    static let master: URL = {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "golden-bayer-\(ProcessInfo.processInfo.processIdentifier).dng", directoryHint: .notDirectory)
        try? SyntheticDNG.write(to: url, options: .init(width: 320, height: 240, seed: 7))
        return url
    }()

    func render() throws -> CIImage {
        try PreviewGenerator(engine: Goldens.engine).image(source: Self.master, stack: adjustments.editStack,
                                                           longEdge: nil)
    }
}

/// Characterization goldens: today's rendering of every adjustment module,
/// pinned so that a change shows up. They make no claim that the rendering
/// is right; the CPU references in `ReferenceTests` do that, module by module.
@Suite("Goldens", .offCooperativePool)
struct GoldenTests {
    /// The machine that made the goldens reproduces them bit for bit. Two Metal
    /// contexts with different priorities on the same Mac differed by up to
    /// 0.0005 (dehaze, whose airlight is a reduction), so the tolerance is four
    /// times that, for another GPU or macOS release. It stays under one 8-bit
    /// step (1/255 ≈ 0.0039) and far under a visible OkLab difference (about
    /// 0.02), so a change to a module's math or constants still fails.
    static let tolerance = GoldenTolerance(
        maxChannel: 0.002, minimumPSNR: 60, meanDeltaE: 0.0005, maxDeltaE: 0.004,
        reason: "GPU floating-point noise between Macs or macOS releases only")

    static let cases: [GoldenCase] = [
        GoldenCase("exposure-minus1-grayRamp", .grayRamp) { $0.exposure.ev = -1 },
        GoldenCase("exposure-plus1-hueRamp", .hueRamp) { $0.exposure.ev = 1 },
        GoldenCase("exposure-plus0.5-patchChart", .patchChart) { $0.exposure.ev = 0.5 },

        GoldenCase("whiteBalance-warmer-patchChart", .patchChart) { $0.whiteBalance.relativeTemperature = 50 },
        GoldenCase("whiteBalance-magenta-patchChart", .patchChart) { $0.whiteBalance.relativeTint = 40 },
        GoldenCase("whiteBalance-coolerGreener-hazyLandscape", .hazyLandscape) {
            $0.whiteBalance.relativeTemperature = -40
            $0.whiteBalance.relativeTint = -30
        },

        GoldenCase("tone-contrast-grayRamp", .grayRamp) { $0.tone.contrast = 50 },
        GoldenCase("tone-lessContrast-patchChart", .patchChart) { $0.tone.contrast = -40 },
        GoldenCase("tone-recoverHighlights-grayRamp", .grayRamp) { $0.tone.highlights = -70 },
        GoldenCase("tone-brighterHighlights-hazyLandscape", .hazyLandscape) { $0.tone.highlights = 40 },
        GoldenCase("tone-shadows-hazyLandscape", .hazyLandscape) { $0.tone.shadows = 60 },
        GoldenCase("tone-whitesBlacks-grayRamp", .grayRamp) {
            $0.tone.whites = 40
            $0.tone.blacks = -30
        },

        GoldenCase("clarity-plus60-edgeTarget", .edgeTarget) { $0.presence.clarity = 60 },
        GoldenCase("clarity-minus40-hazyLandscape", .hazyLandscape) { $0.presence.clarity = -40 },
        GoldenCase("dehaze-plus60-hazyLandscape", .hazyLandscape) { $0.presence.dehaze = 60 },
        GoldenCase("dehaze-minus40-hazyLandscape", .hazyLandscape) { $0.presence.dehaze = -40 },
        GoldenCase("vibrance-plus60-hueRamp", .hueRamp) { $0.presence.vibrance = 60 },
        GoldenCase("vibrance-minus50-patchChart", .patchChart) { $0.presence.vibrance = -50 },
        GoldenCase("saturation-minus50-hueRamp", .hueRamp) { $0.presence.saturation = -50 },
        GoldenCase("saturation-plus40-patchChart", .patchChart) { $0.presence.saturation = 40 },

        GoldenCase("toneCurve-sCurve-grayRamp", .grayRamp) {
            $0.toneCurve.rgb = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.25, y: 0.18),
                                CurvePoint(x: 0.75, y: 0.85), CurvePoint(x: 1, y: 1)]
        },
        GoldenCase("toneCurve-red-patchChart", .patchChart) {
            $0.toneCurve.red = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.6), CurvePoint(x: 1, y: 1)]
            $0.toneCurve.blue = [CurvePoint(x: 0, y: 0.08), CurvePoint(x: 1, y: 0.92)]
        },

        GoldenCase("colorMixer-hueRamp", .hueRamp) {
            $0.colorMixer[.orange] = ColorMixer.Shift(hue: 40)
            $0.colorMixer[.blue] = ColorMixer.Shift(saturation: -60)
            $0.colorMixer[.green] = ColorMixer.Shift(luminance: 50)
        },
        GoldenCase("colorMixer-patchChart", .patchChart) {
            $0.colorMixer[.red] = ColorMixer.Shift(hue: -30, saturation: 30, luminance: -20)
            $0.colorMixer[.aqua] = ColorMixer.Shift(hue: 50, saturation: 40)
        },

        // Black & White (issue #218): the plain luminance mix, a quick-set and a mix of two.
        GoldenCase("blackAndWhite-noFilter-patchChart", .patchChart) { $0.blackAndWhite = BlackAndWhite(isOn: true) },
        GoldenCase("blackAndWhite-red-hazyLandscape", .hazyLandscape) {
            $0.blackAndWhite = BlackAndWhite(isOn: true, [.red: 100])
        },
        GoldenCase("blackAndWhite-yellowGreen-hueRamp", .hueRamp) {
            $0.blackAndWhite = BlackAndWhite(isOn: true, [.yellow: 40, .green: 30])
        },

        GoldenCase("colorGrade-splitTone-grayRamp", .grayRamp) {
            $0.colorGrade.shadows = GradeWheel(hue: 200, amount: 40)
            $0.colorGrade.highlights = GradeWheel(hue: 40, amount: 30)
        },
        GoldenCase("colorGrade-midtones-patchChart", .patchChart) {
            $0.colorGrade.midtones = GradeWheel(hue: 300, amount: 25, luminance: 20)
            $0.colorGrade.balance = 30
            $0.colorGrade.blending = 70
        },

        GoldenCase("vignette-dark-hazyLandscape", .hazyLandscape) { $0.vignette.amount = -60 },
        GoldenCase("vignette-lightRound-patchChart", .patchChart) {
            $0.vignette = Vignette(amount: 40, size: 30, roundness: 100)
        },
        GoldenCase("vignette-rectangle-grayRamp", .grayRamp) {
            $0.vignette = Vignette(amount: -80, size: 70, roundness: -100)
        },

        GoldenCase("sharpen-default-edgeTarget", .edgeTarget) { $0.sharpen.amount = 100 },
        GoldenCase("sharpen-detailMasking-edgeTarget", .edgeTarget) {
            $0.sharpen = Sharpen(amount: 120, radius: 1.5, detail: 80, masking: 60)
        },

        // Grain's noise comes from CIRandomGenerator, which is a fixed pattern:
        // renders repeat exactly (`GoldenHarnessTests.rendersAreRepeatable`).
        GoldenCase("grain-default-grayRamp", .grayRamp) { $0.grain.strength = 100 },
        GoldenCase("grain-coarseColor-patchChart", .patchChart) {
            $0.grain = Grain(strength: 150, roughness: 20, color: 80, size: 3)
        },

        GoldenCase("lookTable-tealOrange-hueRamp", .hueRamp) {
            $0.lookTable = LookTable(identifier: GoldenCase.builtInTable("tealOrange"))
        },
        GoldenCase("lookTable-fadeHalf-patchChart", .patchChart) {
            $0.lookTable = LookTable(identifier: GoldenCase.builtInTable("fade"), intensity: 50)
        },
        GoldenCase("lookTable-crossProcessProPhoto-grayRamp", .grayRamp) {
            $0.lookTable = LookTable(identifier: GoldenCase.builtInTable("crossProcess"), colorSpace: .proPhoto)
        },

        // Files that are not RAW: Core Image's noise reduction (`CoreImageDenoiser`).
        GoldenCase("noiseReduction-60-hazyLandscape", .hazyLandscape) { $0.noiseReduction.luminance = 60 },
        GoldenCase("noiseReduction-100-edgeTarget", .edgeTarget) { $0.noiseReduction.luminance = 100 },

        // Masks: a local adjustment through each shape, and one of everything.
        GoldenCase("mask-linear-hazyLandscape", .hazyLandscape) {
            $0.local.masks = [GoldenCase.mask([.linear(LinearGradient(start: MaskPoint(x: 0.5, y: 0),
                                                                       end: MaskPoint(x: 0.5, y: 0.55)))]) {
                $0.exposure = -1
                $0.dehaze = 30
            }]
        },
        GoldenCase("mask-radial-patchChart", .patchChart) {
            $0.local.masks = [GoldenCase.mask([.radial(RadialGradient(center: MaskPoint(x: 0.4, y: 0.55), radiusX: 0.3,
                                                                      radiusY: 0.18, rotation: 25, feather: 60))]) {
                $0.exposure = 0.8
                $0.contrast = 30
                $0.temperature = 40
            }]
        },
        GoldenCase("mask-brush-edgeTarget", .edgeTarget) {
            $0.local.masks = [GoldenCase.mask([.brush(Brush(strokes: [
                BrushStroke(points: [MaskPoint(x: 0.1, y: 0.3), MaskPoint(x: 0.6, y: 0.4), MaskPoint(x: 0.9, y: 0.8)],
                            size: 0.08, feather: 70, flow: 60),
                BrushStroke(points: [MaskPoint(x: 0.5, y: 0.1), MaskPoint(x: 0.5, y: 0.9)], size: 0.03, erase: true),
            ]))]) {
                $0.clarity = -80
                $0.saturation = -50
            }]
        },
        GoldenCase("mask-luminance-grayRamp", .grayRamp) {
            $0.local.masks = [GoldenCase.mask([.luminanceRange(LuminanceRange(lower: 0.6, upper: 1, smoothness: 0.15))]) {
                $0.highlights = -60
                $0.whites = -30
            }]
        },
        GoldenCase("mask-color-hueRamp", .hueRamp) {
            $0.local.masks = [GoldenCase.mask([.colorRange(ColorRange(samples: MaskReferenceTests.sampled(
                .hueRamp, at: [(40, 30)]), tolerance: 50))]) {
                $0.saturation = 70
                $0.tint = 30
            }]
        },
        GoldenCase("mask-combined-hazyLandscape", .hazyLandscape) {
            $0.exposure.ev = 0.3
            $0.local.masks = [
                GoldenCase.mask([.linear(LinearGradient(start: MaskPoint(x: 0.5, y: 1), end: MaskPoint(x: 0.5, y: 0.5),
                                                        feather: 40)),
                                 .luminanceRange(LuminanceRange(lower: 0, upper: 0.5, smoothness: 0.2))],
                                operations: [.add, .intersect], amount: 70) {
                    $0.shadows = 50
                    $0.vibrance = 40
                    $0.sharpen = 60
                },
                GoldenCase.mask([.radial(RadialGradient(center: MaskPoint(x: 0.7, y: 0.3), radiusX: 0.2, radiusY: 0.2,
                                                        feather: 0)),
                                 .brush(Brush(strokes: [BrushStroke(points: [MaskPoint(x: 0.6, y: 0.3),
                                                                             MaskPoint(x: 0.8, y: 0.3)], size: 0.04)]))],
                                operations: [.add, .subtract], inverts: [true, false]) {
                    $0.exposure = -0.5
                    $0.clarity = 40
                },
            ]
        },
        GoldenCase("mask-cropStraighten-patchChart", .patchChart) {
            $0.crop = Crop(rect: CropRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75), quarterTurns: 1, angle: 6)
            $0.local.masks = [GoldenCase.mask([.radial(RadialGradient(center: MaskPoint(x: 0.3, y: 0.4), radiusX: 0.15,
                                                                      radiusY: 0.25, rotation: -20))]) {
                $0.exposure = 1
            }]
        },

        // Detection masks (docs/features/ai-masks, AC7): synthetic stored
        // results, coarse and stair-stepped, brought to the scene's edges by the
        // guided filter; Background turned around; People less a radial under a
        // turn, straightening and crop (the result stays in the mask frame).
        GoldenCase("mask-subject-patchChart", .patchChart) {
            $0.local.masks = [GoldenCase.mask([GoldenCase.detection(.subject, GoldenCase.patchSubject)]) {
                $0.exposure = 1
            }]
        },
        GoldenCase("mask-background-edgeTarget", .edgeTarget) {
            $0.local.masks = [GoldenCase.mask([GoldenCase.detection(.background, GoldenCase.starSubject)]) {
                $0.exposure = -0.5
            }]
        },
        GoldenCase("mask-peopleSubtractCropTurn-hazyLandscape", .hazyLandscape) {
            $0.crop = Crop(rect: CropRect(x: 0.05, y: 0.1, width: 0.85, height: 0.8), quarterTurns: 1, angle: 4)
            $0.local.masks = [GoldenCase.mask([GoldenCase.detection(.people, GoldenCase.hillPeople),
                                               .radial(RadialGradient(center: MaskPoint(x: 0.5, y: 0.45), radiusX: 0.15,
                                                                      radiusY: 0.1))],
                                              operations: [.add, .subtract]) {
                $0.exposure = 0.7
                $0.saturation = 30
            }]
        },

        // Spots (docs/features/healing): a heal and a clone of the specks, and
        // a heal under a turn and straightening, rendered before the crop (AC4).
        GoldenCase("spots-heal-dustySky", .dustySky) {
            $0.spots.spots = [GoldenCase.spot(0, x: 80, y: 60, radius: 9, sourceX: 110, sourceY: 60),
                              GoldenCase.spot(1, x: 170, y: 100, radius: 11, sourceX: 170, sourceY: 140, feather: 30)]
        },
        GoldenCase("spots-clone-dustySky", .dustySky) {
            $0.spots.spots = [GoldenCase.spot(0, x: 40, y: 150, radius: 8, sourceX: 70, sourceY: 150, mode: .clone,
                                              opacity: 80)]
        },
        GoldenCase("spots-healCropTurn-dustySky", .dustySky) {
            $0.crop = Crop(rect: CropRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75), quarterTurns: 1, angle: 6)
            $0.spots.spots = [GoldenCase.spot(0, x: 170, y: 100, radius: 11, sourceX: 140, sourceY: 100)]
        },

        // Distortion and Lens Vignetting (docs/features/lens-corrections, AC13):
        // manual barrel and pincushion on a grid, with and without Constrain to
        // image, a manual vignetting gain, a Fujifilm table through Auto, and a
        // correction under a spot and a crop (the spot's frame is the corrected one).
        GoldenCase("lensDistortion-barrel-lensGrid", .lensGrid) {
            $0.distortion = LensDistortion(isOn: true, source: .manual, amount: 60)
        },
        GoldenCase("lensDistortion-pincushionOpen-lensGrid", .lensGrid) {
            $0.distortion = LensDistortion(isOn: true, source: .manual, amount: -50, constrain: false)
        },
        GoldenCase("lensVignetting-lighten-grayRamp", .grayRamp) {
            $0.lensVignetting = LensVignetting(isOn: true, source: .manual, amount: 70)
        },
        GoldenCase("lensCorrections-fujifilmAuto-lensGrid", .lensGrid, lens: GoldenCase.fujifilm35) {
            $0.distortion = LensDistortion(isOn: true)
            $0.lensVignetting = LensVignetting(isOn: true)
        },
        GoldenCase("lensDistortion-spotCrop-dustySky", .dustySky) {
            $0.distortion = LensDistortion(isOn: true, source: .manual, amount: 80)
            $0.crop = Crop(rect: CropRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75))
            $0.spots.spots = [GoldenCase.spot(0, x: 80, y: 60, radius: 9, sourceX: 110, sourceY: 60)]
        },

        GoldenCase("crop-straighten-patchChart", .patchChart) {
            $0.crop = Crop(rect: CropRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75), angle: 5)
        },
        GoldenCase("crop-turnStraighten-edgeTarget", .edgeTarget) {
            $0.crop = Crop(rect: CropRect(x: 0.05, y: 0.2, width: 0.9, height: 0.6), quarterTurns: 1, angle: -3)
        },
    ]

    /// The decoder's own settings: Kelvin white balance, its exposure (asked
    /// for by negative Exposure, issue #346), extended range (asked for by
    /// negative Highlights), and its noise reduction. A stored Look no
    /// longer renders (issue #219), so it has no golden. Not covered:
    /// `decoderVersion` (the versions offered depend on the macOS release; see
    /// `DecoderFingerprint`) and the whole-sensor decode (`CameraFrame`, which
    /// only Olympus, OM System and Panasonic files have).
    static let rawCases: [RAWGoldenCase] = [
        RAWGoldenCase("raw-asShot") { _ in },
        RAWGoldenCase("raw-kelvin3200") { $0.whiteBalance = WhiteBalance(preset: .custom, temperature: 3200, tint: 0) },
        RAWGoldenCase("raw-kelvin8000-tint30") {
            $0.whiteBalance = WhiteBalance(preset: .custom, temperature: 8000, tint: 30)
        },
        RAWGoldenCase("raw-tungstenPreset") { $0.whiteBalance = .raw(.tungsten) },
        RAWGoldenCase("raw-exposureMinus1") { $0.exposure.ev = -1 },
        RAWGoldenCase("raw-extendedRange-highlightsMinus50") { $0.tone.highlights = -50 },
        RAWGoldenCase("raw-noiseReduction") { $0.noiseReduction = NoiseReduction(luminance: 80, color: 80) },
    ]

    @Test("Module renders match their goldens", arguments: cases)
    func moduleMatchesGolden(_ golden: GoldenCase) throws {
        try Goldens.check(golden.name, golden.render(), tolerance: Self.tolerance)
    }

    /// This Mac's decoder, for the RAW goldens' fingerprints.
    static let decoder = DecoderFingerprint.current(decoding: RAWGoldenCase.master)
    static let rawComparison = RAWGoldenComparison(names: rawCases.map(\.name), current: decoder)

    /// Compared only on the macOS build and decoder version that made the
    /// goldens (`DecoderFingerprint`); elsewhere skipped with both named, and
    /// `RAWDecodeTests` checks what each setting does instead. Updating
    /// rewrites the fingerprints along with the goldens.
    @Test("RAW decode settings match their goldens",
          .enabled(if: Goldens.isUpdating || rawComparison.isComparable, Comment(rawValue: rawComparison.skipReason)),
          arguments: rawCases)
    func rawDecodeMatchesGolden(_ golden: RAWGoldenCase) throws {
        try Goldens.check(golden.name, golden.render(), tolerance: Self.tolerance)
        if Goldens.isUpdating, DecoderFingerprint.stored(forGolden: golden.name) != Self.decoder {
            try Self.decoder.write(forGolden: golden.name)
            print("golden fingerprint written: \(DecoderFingerprint.url(forGolden: golden.name).path) (\(Self.decoder))")
        }
    }

    /// One fingerprint for the set, so the goldens are compared all together or
    /// not at all: a golden updated on another Mac must bring the others along.
    @Test("RAW goldens share one fingerprint")
    func rawFingerprintsAgree() throws {
        let stored = Self.rawCases.map { DecoderFingerprint.stored(forGolden: $0.name) }
        for (golden, fingerprint) in zip(Self.rawCases, stored) {
            #expect(fingerprint != nil, "\(golden.name) has no fingerprint (UPDATE_GOLDENS=1 writes it)")
        }
        #expect(Set(stored.compactMap { $0.map(\.description) }).count <= 1,
                "RAW goldens come from different decoders: \(stored.compactMap { $0?.description })")
    }

    /// A setting the decoder ignored would pin the as-shot render under another
    /// name: each case must change the image.
    @Test("Every RAW decode setting changes the decode")
    func rawSettingsTakeEffect() throws {
        let engine = Goldens.engine
        let asShot = try EncodedImage(rendering: Self.rawCases[0].render(), engine: engine)
        for golden in Self.rawCases.dropFirst() {
            let rendered = try EncodedImage(rendering: golden.render(), engine: engine)
            #expect(rendered != asShot, "\(golden.name) renders as shot")
        }
    }
}
