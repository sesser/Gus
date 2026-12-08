import CoreGraphics
import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #332, R3, R4, R6, R7: rendering camera matte components.
@Suite("Camera mattes: rendering", .offCooperativePool)
struct CameraMatteRenderingTests {
    // MARK: Fixtures

    /// The photo as shown is 480 x 360; stored turned (orientation 6) it is 360 x 480.
    static let shownWidth = 480, shownHeight = 360
    /// A disc off the middle of the photo as shown, so a wrong turn or mirror moves it.
    static let center = (x: 150.0, y: 140.0), radius = 60.0

    /// A disc of the photo as shown (pixels).
    struct Disc {
        var x = center.x, y = center.y, radius = CameraMatteRenderingTests.radius

        func contains(_ u: Double, _ v: Double) -> Bool {
            hypot(u * Double(shownWidth) - x, v * Double(shownHeight) - y) <= radius
        }
    }

    static func inDisc(_ u: Double, _ v: Double) -> Bool { Disc().contains(u, v) }

    /// Stored size for `orientation`: turned for 5 … 8.
    static func storedSize(_ orientation: Int) -> (width: Int, height: Int) {
        orientation >= 5 ? (shownHeight, shownWidth) : (shownWidth, shownHeight)
    }

    /// A gray picture, `subject` brighter inside the disc as shown (0 for a flat one), in the stored frame.
    static func picture(orientation: Int, subject: Double, disc: Disc = Disc()) -> CGImage {
        let (width, height) = storedSize(orientation)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let (u, v) = CameraMatteTests.shown((Double(x) + 0.5) / Double(width), (Double(y) + 0.5) / Double(height),
                                                    orientation: orientation)
                let level = UInt8(min(255, (0.4 + (disc.contains(u, v) ? subject : 0)) * 255))
                let offset = (y * width + x) * 4
                data[offset] = level; data[offset + 1] = level; data[offset + 2] = level; data[offset + 3] = 255
            }
        }
        return context.makeImage()!
    }

    /// Writes the photo with `kinds` set to the disc, each at a quarter of the photo's size.
    static func write(_ url: URL, orientation: Int = 6, kinds: [CameraMatteKind] = [.skin],
                      container: CameraMatteImages.Container = .heic, subject: Double = 0, disc: Disc = Disc()) throws {
        let (width, height) = storedSize(orientation)
        var mattes: [CameraMatteKind: CameraMatteImages.Matte] = [:]
        for kind in kinds {
            mattes[kind] = CameraMatteTests.matte(width: width / 4, height: height / 4, orientation: orientation,
                                                  inside: disc.contains)
        }
        try CameraMatteImages.write(to: url, width: width, height: height, orientation: orientation, container: container,
                                    mattes: mattes, picture: picture(orientation: orientation, subject: subject, disc: disc))
    }

    static func stack(_ components: [MaskComponent], exposure: Double = 1) -> Adjustments {
        DetectionMaskModelTests.masks(components, exposure: exposure)
    }

    static func camera(_ kind: CameraMatteKind, operation: MaskOperation = .add, invert: Bool = false) -> MaskComponent {
        MaskComponent(.cameraMatte(kind), operation: operation, invert: invert)
    }

    /// `values` over the full decode of `url`, as previews and export decode it.
    static func rendered(_ url: URL, _ values: Adjustments, store: CameraMatteStore = CameraMatteStore()) throws -> LinearImage {
        let decoded = try PreviewGenerator.decode(url, longEdge: nil, draft: false)
        let renderer = AdjustmentRenderer(cameraMattes: store)
        return ReferenceTests.renderLinear(renderer.render(values, to: decoded.image, context: decoded.context))
    }

    /// Green of `masked` over green of `plain`, per pixel.
    static func gain(_ masked: LinearImage, _ plain: LinearImage) -> [Float] {
        stride(from: 0, to: masked.pixels.count, by: 4).map { masked.pixels[$0 + 1] / max(plain.pixels[$0 + 1], 1e-6) }
    }

    /// The share of pixels farther than `margin` from the disc's edge whose
    /// gain is not what the disc says (`inside` within it, 1 outside).
    static func misses(_ gain: [Float], width: Int, height: Int, inside: Float, margin: Double,
                       center: (x: Double, y: Double) = center, radius: Double = radius) -> Double {
        var wrong = 0, counted = 0
        for y in 0..<height {
            for x in 0..<width {
                let d = hypot(Double(x) + 0.5 - center.x, Double(y) + 0.5 - center.y) - radius
                guard abs(d) > margin else { continue }
                counted += 1
                let expected: Float = d < 0 ? inside : 1
                if abs(gain[y * width + x] - expected) > 0.05 * expected { wrong += 1 }
            }
        }
        return Double(wrong) / Double(max(counted, 1))
    }

    // MARK: R4, AC4

    @Test("A quarter-size matte stored turned selects the same region as the shape drawn on the photo as shown (AC4)",
          arguments: [6, 8, 3, 1])
    func turnedQuarterMatte(orientation: Int) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "o\(orientation).heic")
            try Self.write(url, orientation: orientation)
            let plain = try Self.rendered(url, Adjustments())
            #expect(plain.width == Self.shownWidth && plain.height == Self.shownHeight)
            let matte = Self.gain(try Self.rendered(url, Self.stack([Self.camera(.skin)])), plain)
            // The same disc drawn as a hard radial gradient on the photo as shown.
            let disc = RadialGradient(center: MaskPoint(x: Self.center.x / Double(Self.shownWidth),
                                                        y: Self.center.y / Double(Self.shownHeight)),
                                      radiusX: Self.radius / Double(Self.shownWidth),
                                      radiusY: Self.radius / Double(Self.shownWidth), feather: 0)
            let drawn = Self.gain(try Self.rendered(url, Self.stack([MaskComponent(.radial(disc))])), plain)
            // One stop inside, nothing outside, beyond the filter's reach (2r of 4 px, plus a matte pixel).
            let margin = 12.0
            let matteMisses = Self.misses(matte, width: plain.width, height: plain.height, inside: 2, margin: margin)
            let drawnMisses = Self.misses(drawn, width: plain.width, height: plain.height, inside: 2, margin: margin)
            #expect(drawnMisses == 0, "the reference shape: \(drawnMisses)")
            #expect(matteMisses == 0, "orientation \(orientation): \(matteMisses) of the pixels off the disc")
        }
    }

    @Test("After a crop, a turn and a straighten the matte stays on the same pixels of the photo (AC4)")
    func followsCropAndStraighten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "crop.heic")
            try Self.write(url)
            let crop = Crop(rect: CropRect(x: 0.1, y: 0.15, width: 0.6, height: 0.7), quarterTurns: 1, angle: 4)
            var plainCropped = Adjustments()
            plainCropped.crop = crop
            var masked = Self.stack([Self.camera(.skin)])
            masked.crop = crop
            let plainFlat = try Self.rendered(url, Adjustments())
            let flat = Self.gain(try Self.rendered(url, Self.stack([Self.camera(.skin)])), plainFlat)
            // The uncropped gain, cropped, turned and straightened as the photo is.
            let flatImage = LinearImage(width: plainFlat.width, height: plainFlat.height,
                                        pixels: flat.flatMap { [$0, $0, $0, 1] })
            let moved = ReferenceTests.renderLinear(crop.apply(to: flatImage.ciImage))
            let plain = try Self.rendered(url, plainCropped)
            let cropped = Self.gain(try Self.rendered(url, masked), plain)
            #expect(moved.width == plain.width && moved.height == plain.height)
            var worst: Float = 0, inside = 0
            // Away from the frame's border, where the straighten's resampling meets transparency.
            let border = 16
            for y in border..<(moved.height - border) {
                for x in border..<(moved.width - border) {
                    let i = y * moved.width + x
                    let expected = moved.pixels[i * 4]
                    // The two take the edge through different resamplings: compare off it.
                    guard expected < 1.02 || expected > 1.98 else { continue }
                    worst = max(worst, abs(expected - cropped[i]))
                    if expected > 1.98 { inside += 1 }
                }
            }
            #expect(inside > 1000, "the subject is in the crop (\(inside) pixels)")
            #expect(worst < 0.05, "worst gain difference \(worst)")
        }
    }

    @Test("With Distortion the matte moves with the picture it marks")
    func followsDistortion() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "distortion.heic")
            // The picture has the subject where the matte has it: brighter. Near a
            // corner, where the warp moves the picture most.
            let disc = Disc(x: 80, y: 70, radius: 40)
            try Self.write(url, subject: 0.4, disc: disc)
            var plain = Adjustments()
            plain.distortion = LensDistortion(isOn: true, source: .manual, amount: 100, constrain: false)
            var masked = Self.stack([Self.camera(.skin)])
            masked.distortion = plain.distortion
            let base = try Self.rendered(url, plain)
            let gain = Self.gain(try Self.rendered(url, masked), base)
            /// The centroid of the pixels `selected` picks.
            func centroid(_ selected: (Int) -> Bool) -> (Double, Double) {
                var sx = 0.0, sy = 0.0, n = 0.0
                for i in 0..<(base.width * base.height) where selected(i) {
                    sx += Double(i % base.width) + 0.5
                    sy += Double(i / base.width) + 0.5
                    n += 1
                }
                return (sx / n, sy / n)
            }
            let subject = centroid { base.pixels[$0 * 4 + 1] > 0.4 }
            let selected = centroid { gain[$0] > 1.5 }
            #expect(hypot(subject.0 - disc.x, subject.1 - disc.y) > 4, "the warp moved the subject to \(subject)")
            #expect(hypot(subject.0 - selected.0, subject.1 - selected.1) < 1.5,
                    "subject at \(subject), selection at \(selected)")
        }
    }

    // MARK: R3, R6, C6: what selects nothing

    @Test("A kind the file lacks, an empty matte, a raw and a master that can't be read render as without the component (AC3)")
    func idleComponentsRenderAsWithout() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "teeth.heic")
            let (width, height) = Self.storedSize(6)
            try CameraMatteImages.write(to: url, width: width, height: height, orientation: 6,
                                        mattes: [.teeth: .empty(width: width / 4, height: height / 4)],
                                        picture: Self.picture(orientation: 6, subject: 0.3))
            let decoded = try PreviewGenerator.decode(url, longEdge: nil, draft: false)
            let gradient = MaskComponent(.radial(RadialGradient(center: MaskPoint(x: 0.3, y: 0.4), radiusX: 0.2,
                                                                radiusY: 0.2)))
            func render(_ values: Adjustments, context: RenderContext) -> [Float] {
                ReferenceTests.renderLinear(AdjustmentRenderer(cameraMattes: CameraMatteStore())
                    .render(values, to: decoded.image, context: context)).pixels
            }
            var raw = decoded.context
            raw.cameraMattes = nil
            var gone = decoded.context
            gone.cameraMattes = root.appending(path: "gone.heic")
            let cases: [(String, CameraMatteKind, RenderContext)] = [
                ("empty", .teeth, decoded.context), ("absent", .skin, decoded.context),
                ("no file (a raw)", .teeth, raw), ("unreadable", .teeth, gone),
            ]
            let without = render(Adjustments(), context: decoded.context)
            let gradientOnly = render(Self.stack([gradient]), context: decoded.context)
            for (name, kind, context) in cases {
                for operation in MaskOperation.allCases {
                    for invert in [false, true] {
                        let component = Self.camera(kind, operation: operation, invert: invert)
                        #expect(render(Self.stack([component]), context: context) == without,
                                "\(name) \(operation) invert \(invert) alone")
                        #expect(render(Self.stack([gradient, component]), context: context) == gradientOnly,
                                "\(name) \(operation) invert \(invert) beside a gradient")
                    }
                }
            }
        }
    }

    @Test("A stack without camera components renders byte for byte as before the file's mattes were known (AC3)")
    func existingStacksUnchanged() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "portrait.heic")
            try Self.write(url, kinds: CameraMatteKind.allCases, subject: 0.3)
            let decoded = try PreviewGenerator.decode(url, longEdge: nil, draft: false)
            #expect(decoded.context.cameraMattes == url, "an ImageIO decode names its file")
            var before = decoded.context
            before.cameraMattes = nil
            var values = Self.stack([MaskComponent(.linear(LinearGradient(start: MaskPoint(x: 0.5, y: 0),
                                                                          end: MaskPoint(x: 0.5, y: 1))))])
            values.tone.contrast = 30
            let renderer = AdjustmentRenderer(cameraMattes: CameraMatteStore())
            let with = ReferenceTests.renderLinear(renderer.render(values, to: decoded.image, context: decoded.context))
            let without = ReferenceTests.renderLinear(renderer.render(values, to: decoded.image, context: before))
            #expect(with == without)
            // A thumbnail decode names it too; a raw's decode never does.
            #expect(try PreviewGenerator.decode(url, longEdge: 200, draft: true).context.cameraMattes == url)
        }
    }

    @Test("Combined: Add, Subtract, Intersect and Invert change the effect as for any component (R2)",
          arguments: MaskOperation.allCases)
    func combines(operation: MaskOperation) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "combine.heic")
            try Self.write(url, kinds: [.portrait, .hair])
            let gradient = MaskComponent(.linear(LinearGradient(start: MaskPoint(x: 0.5, y: 0), end: MaskPoint(x: 0.5, y: 1))))
            let alone = try Self.rendered(url, Self.stack([gradient]))
            let combined = try Self.rendered(url, Self.stack([gradient, Self.camera(.hair, operation: operation)]))
            let inverted = try Self.rendered(url, Self.stack([gradient, Self.camera(.hair, operation: operation, invert: true)]))
            #expect(combined != alone)
            #expect(inverted != combined)
        }
    }

    // MARK: R7, AC7

    @Test("The camera matte's edge is the guided filter's: it matches the CPU reference within its bound (AC7)")
    func refinedMatchesReference() throws {
        let width = 256, height = 192, w = 64, h = 48
        let cx = 120.4, cy = 101.7, r = 57.3
        let guide = DetectionMaskRenderingTests.disc(width: width, height: height, cx: cx, cy: cy, radius: r)
            .map { Double(Float16($0)) }
        let pixels = DetectionMaskRenderingTests.raster(width: w, height: h, frameWidth: width, frameHeight: height,
                                                        cx: cx, cy: cy, radius: r)
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        // The guide stands in for the image entering the mask step; its perceptual
        // luminance is what the renderer guides with, so give the reference the same.
        let selection = DetectionMaskRenderingTests.image(guide, width: width, height: height)
        let renderer = MaskRenderer(maskFrame: frame, crop: Crop(), selection: selection,
                                    cameraMattes: { $0 == .skin ? pixels : nil })
        let alpha = try #require(renderer.cameraMatte(.skin))
        let actual = MaskReferenceTests.render(alpha)
        let luminance = MaskReferenceTests.render(try #require(renderer.perceptualLuminance))
        let radius = GuidedMaskFilter.radius(rasterSize: CGSize(width: w, height: h), frameSize: frame.size)
        let reference = GuidedFilterReference.filter(p: GuidedFilterReference.stretch(pixels, width: width, height: height),
                                                     guide: luminance, width: width, height: height, radius: radius)
        var worstRatio = 0.0
        for i in actual.indices {
            worstRatio = max(worstRatio, abs(actual[i] - reference.q[i]) / reference.tolerance[i])
        }
        #expect(worstRatio <= 1, "\(worstRatio) of the bound")
        // The same path as a detection's result: byte for byte.
        let detection = try #require(renderer.refined(pixels))
        #expect(MaskReferenceTests.render(detection) == actual)
        #expect(renderer.cameraMatte(.hair) == nil, "a kind with no matte contributes nothing")
    }

    // MARK: R6, AC6

    @Test("The loupe's live frame, a preview or export render and photocli render agree (AC6)")
    func loupeExportAndCommandLineAgree() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "agree.heic")
            try Self.write(url, subject: 0.3)
            let values = Self.stack([Self.camera(.skin)], exposure: 1)
            let stack = values.editStack
            let generator = PreviewGenerator()
            // Previews and export: the generator's render of the stack.
            let still = GainMapHDRTests.Pixels(try generator.image(source: url, stack: stack, longEdge: nil))
            // The loupe.
            let session = LiveRenderSession(source: url, generator: generator, longEdge: Self.shownWidth, colorSpace: nil)
            let frame = try await session.render(values)
            let live = GainMapHDRTests.Pixels(CIImage(cgImage: frame.image.cgImage))
            // photocli render, with the stack as a file.
            let stackFile = root.appending(path: "stack.json")
            try stack.jsonString().write(to: stackFile, atomically: true, encoding: .utf8)
            let out = root.appending(path: "out.png")
            let cli = CommandLineInterface(environment: .hermetic(currentDirectory: root))
            let result = await cli.run(["render", url.path, "--stack", stackFile.path, "--out", out.path])
            #expect(result.exitCode == 0, "\(result.standardError)")
            let command = GainMapHDRTests.Pixels(try #require(CIImage(contentsOf: out)))
            let plain = GainMapHDRTests.Pixels(try generator.image(source: url, stack: .identity, longEdge: nil))
            for (name, pixels) in [("loupe", live), ("photocli render", command), ("render", still)] {
                #expect(pixels.width == plain.width && pixels.height == plain.height, "\(name) size")
                guard pixels.luminance.count == plain.luminance.count else { continue }
                // One stop on the subject, nothing in the corner.
                let center = Int(Self.center.y) * plain.width + Int(Self.center.x)
                let corner = 10 * plain.width + plain.width - 10
                let gainCenter = pixels.luminance[center] / plain.luminance[center]
                let gainCorner = pixels.luminance[corner] / plain.luminance[corner]
                #expect(abs(gainCenter - 2) < 0.1 && abs(gainCorner - 1) < 0.03,
                        "\(name): \(gainCenter) on the subject, \(gainCorner) off it")
            }
            // Pixel for pixel, within the 8-bit outputs' rounding.
            for (name, pixels) in [("loupe", live), ("photocli render", command)]
            where pixels.luminance.count == still.luminance.count {
                let worst = zip(pixels.luminance, still.luminance).map { abs($0 - $1) / max($1, 0.02) }.max() ?? 0
                #expect(worst < 0.03, "\(name) differs from the render by \(worst)")
            }
        }
    }
}
