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

    /// The mean of log2(first / second) over the same blocks: positive when
    /// `first` is brighter.
    static func signedMean(_ first: Linear, _ second: Linear) -> Double {
        let a = first.blocks(), b = second.blocks()
        precondition(a.columns == b.columns && a.rows == b.rows, "sizes differ")
        var sum = 0.0, count = 0
        for index in a.means.indices {
            let x = a.means[index], y = b.means[index]
            guard x >= 0.005, y >= 0.005 else { continue }
            sum += log2(Double(x / y))
            count += 1
        }
        return count > 0 ? sum / Double(count) : 0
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
    /// Every turned source is written by ImageIO, so it decodes upright,
    /// 1200 × 1600 (`turnedSourcesDecodeUpright`): a HEIC Core Image writes
    /// with an orientation decodes in its unturned frame, cropped (#316).
    static func source(_ kind: Kind, in folder: URL) throws -> URL {
        let size = (width: 1600, height: 1200)
        switch kind {
        case .iso:
            let url = folder.appending(path: "iso.heic")
            try HDRTestImages.writeISOGainMapThroughImageIO(to: url, width: size.width, height: size.height, seed: 2861,
                                                            orientation: 6)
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
        // The metadata level doesn't reach the gain map (R8): the base keeps every block.
        Case(name: "plain, full, Display P3, all metadata", settings: { settings { $0.metadata = .all } }),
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

    /// The gap the owner accepted for sources with Apple's gain map only
    /// (RI-E1, option (a), 2026-11-28): "up to about 0.07 stops". Measured
    /// 0.052 to 0.068 on the synthetic Apple-only sources; the cause is the
    /// two rules `appleOnlyMapsAreFittedByAnotherRule` shows, not the writer.
    static let appleOnlyFitAllowance = 0.075

    @Test("AC16: the file states the original's headroom; fitted to 1.5 and 2 it is within 0.05 of the app's fit (ISO maps), as ruled for Apple-only maps (RI-E1)",
          .enabled(if: Self.isAvailable), arguments: kinds)
    func statesTheOriginalsHeadroom(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            let settings = Self.settings()
            let made = try Self.export(url, Adjustments(), settings, to: root)
            let stated = try Self.hdrReading(made.file).contentHeadroom
            print("measure AC16 \(kind) | stated \(stated) | original \(made.map.headroom) | ceiling \(made.map.ceiling)")
            // The headroom half holds for every source kind.
            #expect(abs(stated / made.map.headroom - 1) <= 0.01, "\(kind): the file states \(stated), the original \(made.map.headroom)")
            let generator = PreviewGenerator()
            let appleOnly = kind == .appleHEIC || kind == .appleJPEG
            // SDR and full brightness: both rules agree there, so every kind meets 0.05.
            for display: Float in [1, made.map.headroom] {
                let ours = try #require(try generator.gainMapHDRImage(source: url, stack: EditStack(), longEdge: nil,
                                                                      displayHeadroom: display))
                let result = Self.difference(Linear(try Self.fitted(made.file, headroom: display)), Linear(ours.image))
                print("measure AC16 \(kind) | display \(display) (end point) | \(String(format: "%.4f", result.rms)) stops")
                #expect(result.rms <= 0.05, "\(kind), display \(display): \(result.rms) stops")
            }
            for display: Float in [1.5, 2] {
                let ours = try #require(try generator.gainMapHDRImage(source: url, stack: EditStack(), longEdge: nil,
                                                                      displayHeadroom: display))
                let read = Linear(try Self.fitted(made.file, headroom: display)), loupe = Linear(ours.image)
                let result = Self.difference(read, loupe)
                let brighter = Self.signedMean(read, loupe)
                print("measure AC16 \(kind) | display \(display) | \(String(format: "%.4f", result.rms)) stops over"
                      + " \(result.blocks) blocks | export brighter by \(String(format: "%.4f", brighter)) on average")
                if appleOnly {
                    // RI-E1, accepted as measured: AC16's fitted half doesn't apply to Apple-only
                    // sources. The export, fitted by the ISO rule, may show up to about 0.07 stops
                    // brighter than the loupe's fit by Apple's rule, never darker.
                    #expect(result.rms <= Self.appleOnlyFitAllowance, "\(kind), display \(display): \(result.rms) stops")
                    #expect(brighter > 0, "\(kind), display \(display): the export is darker than the loupe (\(brighter))")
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
    /// `sdr` fitted to `display` by the log rule and by the linear rule,
    /// each pixel's full-brightness gain read from `full`. Its own function,
    /// in steps, for the CI toolchain's type checker (Xcode 26.3).
    static func rules(sdr: Linear, full: Linear, display: Double, headroom: Double) -> (log: Linear, linear: Linear) {
        var logRule = sdr, linearRule = sdr
        let weight: Double = log2(display) / log2(headroom)
        let share: Double = (display - 1) / (headroom - 1)
        for index in sdr.rgb.indices where index % 4 != 3 {
            let base = Double(sdr.rgb[index])
            guard base > 1e-4 else { continue }
            let gain: Double = max(1, Double(full.rgb[index]) / base)
            let logGain: Double = pow(gain, weight)
            let linearGain: Double = 1 + (gain - 1) * share
            logRule.rgb[index] = Float(min(display, base * logGain))
            linearRule.rgb[index] = Float(min(display, base * linearGain))
        }
        return (logRule, linearRule)
    }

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
                let (logRule, linearRule) = Self.rules(sdr: sdr, full: full, display: display, headroom: headroom)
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

    // MARK: A spot's area on its own (PRD, open questions)

    /// The ratio of the HDR to the SDR reading's mean luminance over the
    /// pixels within `radius` of `center` (pixels, y down), in stops.
    static func stops(_ hdr: Linear, _ sdr: Linear, center: CGPoint, radius: Double) -> Double {
        var high = 0.0, low = 0.0
        let r2 = radius * radius
        for y in max(0, Int(center.y - radius))..<min(hdr.height, Int(center.y + radius) + 1) {
            for x in max(0, Int(center.x - radius))..<min(hdr.width, Int(center.x + radius) + 1) {
                let dx = Double(x) + 0.5 - center.x, dy = Double(y) + 0.5 - center.y
                guard dx * dx + dy * dy <= r2 else { continue }
                high += Double(hdr.luminance(y * hdr.width + x))
                low += Double(sdr.luminance(y * sdr.width + x))
            }
        }
        return log2(high / low)
    }

    /// A difference over the whole picture could miss a spot whose
    /// brightening didn't move with it, so the spot is measured alone. The
    /// gain map takes the same fix as the picture (`GainMap.placed`): a Clone
    /// spot copied from the bright part is brightened as the bright part is,
    /// a Heal spot there as its surroundings are (Heal matches the fix to
    /// them). Read back, the spot's area is within 0.05 of the reference too.
    @Test("A spot's own area: its brightening follows the fix, and it reads back as the reference",
          .enabled(if: Self.isAvailable), arguments: [SpotMode.clone, .heal])
    func spotAreaFollowsTheFix(_ mode: SpotMode) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            // Upright 1600 × 1200; × 4 over the left half of the top third, × 1.5 elsewhere.
            let url = root.appending(path: "spot.heic")
            try HDRTestImages.writePatternedGainMap(to: url, width: 1600, height: 1200, seed: 2865, kind: .iso)
            var values = Adjustments()
            let center = MaskPoint(x: 0.75, y: 0.7), source = MaskPoint(x: 0.25, y: 0.17)
            values.spots.spots = [Spot(mode: mode, center: center, size: 0.05, source: source, feather: 0, opacity: 100)]
            let made = try Self.export(url, values, Self.settings(), to: root)
            let hdr = Linear(try Self.hdrReading(made.file)), sdr = Linear(try Self.sdrReading(made.file))
            let reference = Linear(made.reference)
            let radius = 0.05 * 1600 * 0.7 // well inside the spot's 80 px radius
            func point(_ p: MaskPoint) -> CGPoint { CGPoint(x: p.x * 1600, y: p.y * 1200) }
            let inSpot = Self.stops(hdr, sdr, center: point(center), radius: radius)
            let atSource = Self.stops(hdr, sdr, center: point(source), radius: radius)
            let beside = Self.stops(hdr, sdr, center: CGPoint(x: point(center).x + 200, y: point(center).y), radius: radius)
            // The reference's own blocks inside the spot.
            let spotRect = CGRect(x: point(center).x - radius, y: point(center).y - radius, width: 2 * radius, height: 2 * radius)
            let local = Self.difference(hdr, reference) { column, row in
                spotRect.contains(CGRect(x: column * 8, y: row * 8, width: 8, height: 8))
            }
            print("measure spot \(mode) | in the spot \(String(format: "%.3f", inSpot)) stops, at its source"
                  + " \(String(format: "%.3f", atSource)), beside it \(String(format: "%.3f", beside)) | against the"
                  + " reference \(String(format: "%.4f", local.rms)) over \(local.blocks) blocks")
            #expect(local.blocks >= 64)
            #expect(local.rms <= 0.05, "\(mode): \(local.rms) stops in the spot")
            // × 4 is 2 stops, × 1.5 is 0.58: far apart, so a brightening left behind shows.
            let follows = mode == .clone ? atSource : beside
            let other = mode == .clone ? beside : atSource
            #expect(abs(inSpot - follows) < 0.1, "\(mode): \(inSpot) stops in the spot, \(follows) expected")
            #expect(abs(inSpot - other) > 1, "\(mode): \(inSpot) stops in the spot, close to \(other)")
        }
    }

    @Test("The turned sources decode upright, so the cases above measure turned photos (#316)",
          .enabled(if: Self.isAvailable), arguments: [Kind.iso, .appleHEIC, .both])
    func turnedSourcesDecodeUpright(_ kind: Kind) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.source(kind, in: root)
            let rendered = try PreviewGenerator().image(source: url, stack: EditStack(), longEdge: nil).extent
            #expect(rendered.size == CGSize(width: 1200, height: 1600), "\(kind): \(rendered.size)")
        }
    }

    // MARK: Where the brightening lands (R5; QA Q2)

    /// Sources whose brightening marks one blue rectangle and nothing else
    /// (`HDRTestImages.writeMarkedGainMap`): 800 × 600 stored, the rectangle
    /// off center, upright or turned by EXIF 6.
    enum Marked: String, CaseIterable, CustomStringConvertible, Sendable {
        case isoUpright, isoTurned, appleTurnedJPEG
        var description: String { rawValue }
    }

    static func markedSource(_ kind: Marked, in folder: URL) throws -> URL {
        let region = CGRect(x: 0.15, y: 0.2, width: 0.3, height: 0.25)
        let url = folder.appending(path: kind == .appleTurnedJPEG ? "marked.jpg" : "marked.heic")
        switch kind {
        case .isoUpright:
            try HDRTestImages.writeMarkedGainMap(to: url, width: 800, height: 600, region: region)
        case .isoTurned:
            try HDRTestImages.writeMarkedGainMap(to: url, width: 800, height: 600, region: region, orientation: 6)
        case .appleTurnedJPEG:
            try HDRTestImages.writeMarkedGainMap(to: url, width: 800, height: 600, region: region, orientation: 6,
                                                 container: .jpeg, kind: .apple)
        }
        return url
    }

    struct Geometry: Sendable, CustomStringConvertible {
        var name: String
        var values: @Sendable () -> Adjustments
        var description: String { name }
    }

    static let geometries: [Geometry] = [
        Geometry(name: "unedited") { Adjustments() },
        Geometry(name: "crop, a quarter turn, Straighten 3°, Distortion 60") {
            var values = Adjustments()
            values.distortion = LensDistortion(isOn: true, source: .manual, amount: 60, constrain: false)
            values.crop = Crop(rect: CropRect(x: 0.05, y: 0.08, width: 0.85, height: 0.84), quarterTurns: 1, angle: 3)
            return values
        },
        Geometry(name: "crop, three quarter turns, Straighten −4°, Distortion −40 constrained") {
            var values = Adjustments()
            values.distortion = LensDistortion(isOn: true, source: .manual, amount: -40, constrain: true)
            values.crop = Crop(rect: CropRect(x: 0, y: 0.1, width: 0.9, height: 0.85), quarterTurns: 3, angle: -4)
            return values
        },
    ]

    /// Where the file's own SDR picture shows the blue rectangle and where
    /// its HDR reading is brighter than its SDR reading by more than one
    /// stop: how much the two agree (intersection over union), and how many
    /// pixels are in one and not the other farther than `margin` pixels from
    /// the rectangle's edge. Only the exported file is read: the picture's
    /// geometry and the gain map's are made by different code (the render
    /// and `GainMap.placed`), so a gain map placed wrong shows here, while it
    /// would be wrong in `pictures().hdr` as well and AC4 would not see it.
    static func overlap(_ file: URL, margin: Int) throws -> (blue: Int, iou: Double, far: Int, size: CGSize) {
        let sdr = Linear(try sdrReading(file)), hdr = Linear(try hdrReading(file))
        let (w, h) = (sdr.width, sdr.height)
        var blue = [Bool](repeating: false, count: w * h), lifted = blue
        for i in 0..<w * h {
            let (r, b) = (sdr.rgb[i * 4], sdr.rgb[i * 4 + 2])
            blue[i] = b > 2 * r && b > 0.08
            let low = sdr.luminance(i)
            lifted[i] = low > 0.01 && hdr.luminance(i) / low > 2
        }
        var both = 0, either = 0, far = 0, count = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                if blue[i] { count += 1 }
                if blue[i] && lifted[i] { both += 1 }
                if blue[i] || lifted[i] { either += 1 }
                guard blue[i] != lifted[i] else { continue }
                // Near the edge when both blue and not blue lie within `margin`.
                var seen = (blue: false, other: false)
                for yy in max(0, y - margin)...min(h - 1, y + margin) {
                    for xx in max(0, x - margin)...min(w - 1, x + margin) {
                        if blue[yy * w + xx] { seen.blue = true } else { seen.other = true }
                    }
                }
                if !(seen.blue && seen.other) { far += 1 }
            }
        }
        return (count, Double(both) / Double(max(either, 1)), far, CGSize(width: w, height: h))
    }

    @Test("R5: the brightening lands on the same picture content under crop, quarter turns, Straighten, Distortion and resizing, read from the file alone",
          .enabled(if: Self.isAvailable), arguments: Marked.allCases, geometries)
    func brighteningFollowsThePicture(_ kind: Marked, _ geometry: Geometry) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = try Self.markedSource(kind, in: root)
            for resized in [false, true] {
                let settings = Self.settings {
                    if resized {
                        $0.sizing = .longEdge
                        $0.edgeLength = 400
                        $0.sharpening = .standard
                    }
                }
                let out = root.appending(path: "out-\(resized).jpg")
                try ExportRenderer().export(source: url, stack: geometry.values().editStack, values: SidecarValues(),
                                            settings: settings, to: out, replacing: false, hdr: true)
                let result = try Self.overlap(out, margin: 4)
                print("measure geometry \(kind) | \(geometry.name) | \(resized ? "400 px" : "full") | \(result.size)"
                      + " | blue \(result.blue) px | IoU \(String(format: "%.3f", result.iou)) | far \(result.far)")
                // A turned source comes out upright: portrait when no quarter turn is added.
                if geometry.name == "unedited", kind != .isoUpright {
                    #expect(result.size.height > result.size.width, "\(kind): \(result.size)")
                }
                // The rectangle is there to compare with: at least 2% of the picture.
                #expect(Double(result.blue) > 0.02 * result.size.width * result.size.height, "\(kind), \(geometry.name)")
                // A one-pixel band around the rectangle is about 4% of it at 400 px (measured 0.960 to
                // 0.983); a gain map left unturned or uncropped overlaps it far less, and `far` counts
                // any shift of more than `margin` pixels.
                #expect(result.iou >= 0.9, "\(kind), \(geometry.name), resized \(resized): IoU \(result.iou)")
                #expect(result.far == 0, "\(kind), \(geometry.name), resized \(resized): \(result.far) px away from the edge")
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
