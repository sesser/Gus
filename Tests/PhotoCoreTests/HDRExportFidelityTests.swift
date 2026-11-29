import CoreImage
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #286: what an HDR export reads back as. The PRD's measure
/// ("Difference"): stops RMS over means of 8 × 8 pixel blocks of linear
/// luminance, blocks under 0.005 of SDR white in either picture skipped.
///
/// Sources: synthetic gain-map files of each kind (ISO 21496-1 only,
/// Apple's only in a HEIC and in a JPEG, both kinds as iPhone files carry
/// them), and with `ULTRAHDR_SAMPLE=path.jpg` a real Ultra HDR JPEG (the
/// public sample spike #311 used, never committed).
@Suite("HDR export: fidelity (issue #286)", .serialized)
struct HDRExportFidelityTests {
    /// Linear Display P3 pixels of a picture, top row first.
    struct Linear {
        var width: Int
        var height: Int
        var rgb: [Float]

        init(_ image: CIImage) {
            let input = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
            let bounds = CGRect(origin: .zero, size: image.extent.size).integral
            width = Int(bounds.width)
            height = Int(bounds.height)
            var pixels = [Float](repeating: 0, count: width * height * 4)
            Self.context.render(input, toBitmap: &pixels, rowBytes: width * 16, bounds: bounds, format: .RGBAf,
                                colorSpace: RenderEngine.hdrColorSpace)
            rgb = pixels
        }

        init(_ image: CGImage) {
            self.init(CIImage(cgImage: image))
        }

        static let context = CIContext(options: [.workingFormat: CIFormat.RGBAf,
                                                 .workingColorSpace: RenderEngine.workingColorSpace,
                                                 .cacheIntermediates: false])

        func luminance(_ index: Int) -> Float {
            0.2290 * rgb[index * 4] + 0.6917 * rgb[index * 4 + 1] + 0.0793 * rgb[index * 4 + 2]
        }

        /// Means of linear luminance over 8 × 8 blocks (whole blocks only), top row first.
        func blocks() -> (columns: Int, rows: Int, means: [Float]) {
            let columns = width / 8, rows = height / 8
            var means = [Float](repeating: 0, count: columns * rows)
            for row in 0..<rows {
                for column in 0..<columns {
                    var sum: Float = 0
                    for y in row * 8..<row * 8 + 8 {
                        for x in column * 8..<column * 8 + 8 { sum += luminance(y * width + x) }
                    }
                    means[row * columns + column] = sum / 64
                }
            }
            return (columns, rows, means)
        }

        var maximum: Float {
            var largest: Float = 0
            for index in 0..<width * height {
                largest = max(largest, rgb[index * 4], rgb[index * 4 + 1], rgb[index * 4 + 2])
            }
            return largest
        }

        /// RMS of log2(R/G) and log2(B/G) over pixels above 0.005: 0 for a gray picture.
        var chroma: Double {
            var sum = 0.0, count = 0.0
            for index in 0..<width * height {
                let (r, g, b) = (rgb[index * 4], rgb[index * 4 + 1], rgb[index * 4 + 2])
                guard g > 0.005, r > 0.005, b > 0.005 else { continue }
                let rg = log2(Double(r / g)), bg = log2(Double(b / g))
                sum += rg * rg + bg * bg
                count += 2
            }
            return count > 0 ? (sum / count).squareRoot() : 0
        }
    }

    /// The PRD's difference between two pictures of one size, over the
    /// blocks `include` keeps (column, row; all by default).
    static func difference(_ first: Linear, _ second: Linear,
                           include: (Int, Int) -> Bool = { _, _ in true }) -> (rms: Double, blocks: Int) {
        let a = first.blocks(), b = second.blocks()
        precondition(a.columns == b.columns && a.rows == b.rows, "sizes differ")
        var sum = 0.0, count = 0
        for row in 0..<a.rows {
            for column in 0..<a.columns where include(column, row) {
                let x = a.means[row * a.columns + column], y = b.means[row * a.columns + column]
                guard x >= 0.005, y >= 0.005 else { continue }
                let stops = log2(Double(x / y))
                sum += stops * stops
                count += 1
            }
        }
        return (count > 0 ? (sum / Double(count)).squareRoot() : 0, count)
    }

    // MARK: Sources

    enum Kind: String, CaseIterable, CustomStringConvertible, Sendable {
        case iso, appleHEIC, appleJPEG, both, ultraHDR
        var description: String { rawValue }
    }

    static let ultraHDRSample = ProcessInfo.processInfo.environment["ULTRAHDR_SAMPLE"]

    /// Synthetic kinds always; the Ultra HDR sample when named.
    static var kinds: [Kind] {
        Kind.allCases.filter { $0 != .ultraHDR || ultraHDRSample != nil }
    }

    /// A gain-map photo of `kind` in `folder`: 1600 × 1200 stored, turned by
    /// EXIF 6 for the HEICs, a bright patch (× 4) in a dimmer (× 1.5) picture.
    static func source(_ kind: Kind, in folder: URL) throws -> URL {
        let size = (width: 1600, height: 1200)
        switch kind {
        case .iso:
            let url = folder.appending(path: "iso.heic")
            try HDRTestImages.writePatternedGainMap(to: url, width: size.width, height: size.height, seed: 2861,
                                                    orientation: 6, kind: .iso)
            return url
        case .appleHEIC:
            let url = folder.appending(path: "apple.heic")
            try HDRTestImages.writePatternedGainMap(to: url, width: size.width, height: size.height, seed: 2862,
                                                    orientation: 6, kind: .apple)
            return url
        case .appleJPEG:
            let url = folder.appending(path: "apple.jpg")
            try HDRTestImages.writePatternedGainMap(to: url, width: size.width, height: size.height, seed: 2863,
                                                    container: .jpeg, kind: .apple)
            return url
        case .both:
            let url = folder.appending(path: "both.heic")
            try HDRTestImages.writeBothGainMaps(to: url, width: size.width, height: size.height, seed: 2864,
                                                orientation: 6)
            return url
        case .ultraHDR:
            let url = folder.appending(path: "ultra.jpg")
            try FileManager.default.copyItem(at: URL(fileURLWithPath: try #require(ultraHDRSample)), to: url)
            return url
        }
    }

    // MARK: Cases

    struct Case: Sendable, CustomStringConvertible {
        var name: String
        var settings: @Sendable () -> ExportSettings
        var values: @Sendable () -> Adjustments = { Adjustments() }
        var description: String { name }
    }

    static func settings(_ change: (inout ExportSettings) -> Void = { _ in }) -> ExportSettings {
        var settings = ExportSettings()
        settings.colorSpace = .displayP3
        settings.metadata = .none
        settings.hdr = true
        change(&settings)
        return settings
    }

    /// A crop with a quarter turn and Straighten, Distortion, a heal spot over
    /// the bright part, exposure and contrast (the spike's "edited").
    static func edited() -> Adjustments {
        var values = Adjustments()
        values.exposure.ev = 0.4
        values.tone.contrast = 20
        values.distortion = LensDistortion(isOn: true, source: .manual, amount: 60, constrain: false)
        values.crop = Crop(rect: CropRect(x: 0.05, y: 0.08, width: 0.85, height: 0.84), quarterTurns: 1, angle: 3)
        values.spots.spots = [Spot(mode: .heal, center: MaskPoint(x: 0.2, y: 0.2), size: 0.05,
                                   source: MaskPoint(x: 0.6, y: 0.7), feather: 20, opacity: 100)]
        return values
    }

    static let cases: [Case] = [
        Case(name: "plain, full, Display P3", settings: { settings() }),
        Case(name: "plain, full, sRGB", settings: { settings { $0.colorSpace = .sRGB } }),
        Case(name: "edited, full, Display P3", settings: { settings() }, values: { edited() }),
        Case(name: "edited, 900 px, sharpened, sRGB", settings: {
            settings {
                $0.colorSpace = .sRGB
                $0.sizing = .longEdge
                $0.edgeLength = 900
                $0.sharpening = .standard
            }
        }, values: { edited() }),
        Case(name: "plain, 1000 px, sharpened", settings: {
            settings {
                $0.sizing = .longEdge
                $0.edgeLength = 1000
                $0.sharpening = .standard
            }
        }),
    ]

    /// Exports `values` on `url` with `settings` to `folder`, returning the
    /// file and the reference: the renderer's own HDR picture (the gain map
    /// applied last, at full brightness, to the export's base before encoding).
    static func export(_ url: URL, _ values: Adjustments, _ settings: ExportSettings, to folder: URL,
                       renderer: ExportRenderer = ExportRenderer()) throws -> (file: URL, reference: CIImage, map: GainMap) {
        let map = try #require(try GainMap.read(url))
        let out = folder.appending(path: "out-\(UUID().uuidString).jpg")
        try renderer.export(source: url, stack: values.editStack, values: SidecarValues(), settings: settings, to: out,
                            replacing: false, hdr: true)
        let pictures = try renderer.pictures(source: url, stack: values.editStack, settings: settings, gainMap: map)
        return (out, try #require(pictures.hdr), map)
    }

    static func hdrReading(_ file: URL) throws -> CIImage {
        try #require(CIImage(contentsOf: file, options: [.applyOrientationProperty: true, .expandToHDR: true]))
    }

    static func sdrReading(_ file: URL) throws -> CIImage {
        try #require(CIImage(contentsOf: file, options: [.applyOrientationProperty: true]))
    }

    // MARK: AC4

    @Test("AC4: read back in HDR, the file is within 0.05 of the gain map applied last to its own base",
          .enabled(if: Self.isAvailable), arguments: kinds, cases)
    func readsBackAsTheReference(_ kind: Kind, _ testCase: Case) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            let made = try Self.export(url, testCase.values(), testCase.settings(), to: root)
            let read = Linear(try Self.hdrReading(made.file))
            let reference = Linear(made.reference)
            let result = Self.difference(read, reference)
            print("measure AC4 \(kind) | \(testCase.name) | \(String(format: "%.4f", result.rms)) stops over \(result.blocks) blocks"
                  + " | headroom \(made.map.headroom) ceiling \(made.map.ceiling) | brightest read \(read.maximum),"
                  + " reference \(reference.maximum)")
            #expect(result.blocks > 100)
            #expect(result.rms <= 0.05, "\(kind), \(testCase.name): \(result.rms) stops")
        }
    }

    // MARK: AC16

    /// The file's picture fitted to a display of `headroom` by the system's
    /// gain map rule, limited to what the display shows.
    static func fitted(_ file: URL, headroom: Float) throws -> CIImage {
        let base = try sdrReading(file)
        let map = try #require(CIImage(contentsOf: file, options: [.auxiliaryHDRGainMap: true]))
        return GainMap.clamped(base.applyingGainMap(map, headroom: headroom), maximum: headroom)
    }

    @Test("AC16: the file states the original's headroom, and fitted to 1.5 and 2 it is within 0.05 of the app's fit",
          .enabled(if: Self.isAvailable), arguments: kinds)
    func statesTheOriginalsHeadroom(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            let settings = Self.settings()
            let made = try Self.export(url, Adjustments(), settings, to: root)
            let stated = try Self.hdrReading(made.file).contentHeadroom
            print("measure AC16 \(kind) | stated \(stated) | original \(made.map.headroom) | ceiling \(made.map.ceiling)")
            #expect(abs(stated / made.map.headroom - 1) <= 0.01, "\(kind): the file states \(stated), the original \(made.map.headroom)")
            let generator = PreviewGenerator()
            for display: Float in [1.5, 2] {
                let ours = try #require(try generator.gainMapHDRImage(source: url, stack: EditStack(), longEdge: nil,
                                                                      displayHeadroom: display))
                let result = Self.difference(Linear(try Self.fitted(made.file, headroom: display)), Linear(ours.image))
                print("measure AC16 \(kind) | display \(display) | \(String(format: "%.4f", result.rms)) stops over \(result.blocks) blocks")
                if kind == .appleHEIC || kind == .appleJPEG {
                    // Requirements issue RI-E1 (status.md): an Apple-only gain map is fitted by
                    // another rule than any ISO 21496-1 file (`appleOnlyMapsAreFittedByAnotherRule`),
                    // 0.052 to 0.068 stops off at 1.5 and 2. Open until the product manager rules.
                    withKnownIssue("RI-E1: Apple-only gain maps fit by a linear rule, ISO ones by a log rule") {
                        #expect(result.rms <= 0.05, "\(kind), display \(display): \(result.rms) stops")
                    }
                } else {
                    #expect(result.rms <= 0.05, "\(kind), display \(display): \(result.rms) stops")
                }
            }
        }
    }

    /// Why AC16 fails for Apple-only sources (RI-E1): Core Image fits an
    /// Apple gain map to a display of headroom D by a linear rule, gain
    /// 1 + (G − 1)(D − 1)/(H − 1), and an ISO 21496-1 one by a log rule,
    /// G^(log D / log H), both from the same full-brightness gain G. They
    /// agree at D = 1 and D = H only. Predicted from the app's own
    /// full-brightness HDR version, so the export plays no part.
    @Test("RI-E1: an Apple-only gain map is fitted by a linear rule, an ISO one by a log rule",
          .enabled(if: Self.isAvailable), arguments: [Kind.appleHEIC, .appleJPEG, .iso])
    func appleOnlyMapsAreFittedByAnotherRule(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            let generator = PreviewGenerator()
            let headroom = Double(try #require(try GainMap.read(url)).headroom)
            let full = Linear(try #require(try generator.gainMapHDRImage(source: url, stack: EditStack(), longEdge: nil,
                                                                         displayHeadroom: 100)).image)
            let sdr = Linear(GainMap.clamped(try generator.image(source: url, stack: EditStack(), longEdge: nil), maximum: 1))
            for display in [1.5, 2.0] {
                let fitted = Linear(try #require(try generator.gainMapHDRImage(source: url, stack: EditStack(), longEdge: nil,
                                                                               displayHeadroom: Float(display))).image)
                var logRule = sdr, linearRule = sdr
                let weight = log2(display) / log2(headroom)
                for index in sdr.rgb.indices where index % 4 != 3 {
                    let base = Double(sdr.rgb[index])
                    guard base > 1e-4 else { continue }
                    let gain = max(1, Double(full.rgb[index]) / base)
                    logRule.rgb[index] = Float(min(display, base * pow(gain, weight)))
                    linearRule.rgb[index] = Float(min(display, base * (1 + (gain - 1) * (display - 1) / (headroom - 1))))
                }
                let toLog = Self.difference(fitted, logRule).rms, toLinear = Self.difference(fitted, linearRule).rms
                print("measure RI-E1 \(kind) | headroom \(headroom) display \(display) | the app's fit against the log rule"
                      + " \(String(format: "%.4f", toLog)), against the linear rule \(String(format: "%.4f", toLinear))")
                if kind == .iso {
                    #expect(toLog < 0.005 && toLinear > 0.02)
                } else {
                    #expect(toLinear < 0.005 && toLog > 0.04)
                }
            }
        }
    }

    // MARK: AC6

    @Test("AC6: under the opaque parts of a watermark, the HDR and SDR readings differ by at most 0.05",
          .enabled(if: Self.isAvailable), arguments: kinds)
    func watermarkKeepsItsBrightness(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            // Three opaque bands (white, mid gray, red) and a white band at 50%, 400 × 200.
            let png = root.appending(path: "mark.png")
            let bands = [CIColor(red: 1, green: 1, blue: 1), CIColor(red: 0.5, green: 0.5, blue: 0.5),
                         CIColor(red: 1, green: 0, blue: 0), CIColor(red: 1, green: 1, blue: 1, alpha: 0.5)]
            var mark = CIImage.empty()
            for (index, color) in bands.enumerated() {
                mark = CIImage(color: color).cropped(to: CGRect(x: index * 100, y: 0, width: 100, height: 200))
                    .composited(over: mark)
            }
            try CIContext().writePNGRepresentation(of: mark, to: png, format: .RGBA8,
                                                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            let store = WatermarkStore(directory: root.appending(path: "Watermarks"))
            var watermark = try store.importFile(at: png)
            watermark.opacity = 1
            watermark.size = 45
            watermark.margin = 2
            // Over the bright part of every source: top left of the upright picture.
            watermark.anchor = .topLeft
            let settings = Self.settings {
                $0.watermarkEnabled = true
                $0.watermark = watermark
            }
            let renderer = ExportRenderer(watermarks: store)
            let made = try Self.export(url, Adjustments(), settings, to: root, renderer: renderer)
            let hdr = Linear(try Self.hdrReading(made.file))
            let sdr = Linear(try Self.sdrReading(made.file))
            // The opaque bands' rectangle (the left three quarters of the mark), top row first, one block in.
            let size = CGSize(width: hdr.width, height: hdr.height)
            let rect = WatermarkLayout.rect(imageSize: size, watermarkSize: CGSize(width: 400, height: 200),
                                            watermark: watermark, flipped: true)
            let opaque = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.75, height: rect.height).insetBy(dx: 2, dy: 2)
            let under = Self.difference(hdr, sdr) { column, row in
                opaque.contains(CGRect(x: column * 8, y: row * 8, width: 8, height: 8))
            }
            // The picture beside the mark is brightened, so the test can tell.
            let beside = Self.difference(hdr, sdr) { column, row in
                !rect.insetBy(dx: -16, dy: -16).intersects(CGRect(x: column * 8, y: row * 8, width: 8, height: 8))
            }
            print("measure AC6 \(kind) | under the opaque parts \(String(format: "%.4f", under.rms)) stops over"
                  + " \(under.blocks) blocks | elsewhere \(String(format: "%.3f", beside.rms))")
            #expect(under.blocks > 50)
            #expect(under.rms <= 0.05, "\(kind): \(under.rms) stops under the watermark")
            #expect(beside.rms > 0.3, "\(kind): the picture elsewhere is brightened by \(beside.rms) stops only")
        }
    }

    // MARK: AC5 (Black & White)

    @Test("AC5: a Black & White photo's HDR pixels are neutral", .enabled(if: Self.isAvailable), arguments: kinds)
    func blackAndWhiteStaysGray(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            var values = Adjustments()
            values.blackAndWhite.isOn = true
            let made = try Self.export(url, values, Self.settings(), to: root)
            let read = Linear(try Self.hdrReading(made.file))
            print("measure AC5 \(kind) | chroma of the HDR reading \(String(format: "%.5f", read.chroma))")
            #expect(read.chroma < 0.01, "\(kind): \(read.chroma)")
            #expect(read.maximum > 1.2, "\(kind): the HDR reading goes to \(read.maximum) only")
        }
    }

    /// HDR export writes on macOS 26 or later (`HDRExportRule`).
    static var isAvailable: Bool {
        if #available(macOS 26, *) { true } else { false }
    }
}
