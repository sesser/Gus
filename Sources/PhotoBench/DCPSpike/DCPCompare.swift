import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PhotoCore
import UniformTypeIdentifiers

// SPIKE for issue #89 (R1, AC1): throwaway. The comparison against
// Lightroom's exports: per raw and profile, (a) the system decode as the app
// shows it, (b) the system decode at boost 0 with the profile's hue/sat map,
// look table and tone curve after it, (c) LibRaw with the profile's matrices
// and the same look; each with one fitted exposure gain.
extension DCPSpike {
    struct Prepared {
        var item: Case
        var rawURL: URL
        var width = 0, height = 0, box = 4
        var exports: [String: SpikeImage] = [:]
        var dcps: [String: SpikeDCP] = [:]
        /// The system decode at boost 0, lined up with Lightroom's export.
        var systemFlat: SpikeImage
        var systemWarp: Warp
        var systemKelvin: Double, systemTint: Double
        /// LibRaw through each profile's matrices (no look, no exposure), lined up; and the as-shot white it finds.
        var libRaw: [String: (linear: SpikeImage, kelvin: Double, tint: Double)] = [:]
        var libRawWarp: Warp?
    }

    static func prepare(_ item: Case, samples: URL, profilesRoot: URL, longEdge: Int, neutral: Bool) throws -> Prepared {
        let rawURL = samples.appending(path: item.raw)
        let prefix = rawURL.deletingPathExtension().lastPathComponent
        let box = longEdge / 320
        var width = 0, height = 0
        var exports: [String: SpikeImage] = [:], dcps: [String: SpikeDCP] = [:]
        print("\n=== \(item.raw)")
        for profile in item.profiles {
            let url = samples.appending(path: "\(prefix)-\(profile.slug).tif")
            guard let image = CIImage(contentsOf: url) else { throw BenchError("cannot read \(url.lastPathComponent)") }
            if width == 0 {
                let e = image.extent
                width = e.width >= e.height ? longEdge : Int((Double(longEdge) * e.width / e.height).rounded())
                height = e.width >= e.height ? Int((Double(longEdge) * e.height / e.width).rounded()) : longEdge
                width -= width % box; height -= height % box
                print("Lightroom export \(Int(e.width))x\(Int(e.height)), color space \(image.colorSpace?.name as String? ?? "?"); "
                      + "measured at \(width)x\(height), boxed \(box)x to \(width / box)x\(height / box)")
            }
            exports[profile.slug] = SpikeRender.render(image, width: width, height: height)
            dcps[profile.slug] = try SpikeDCP(data: Data(contentsOf: profilesRoot.appending(path: profile.path)))
        }
        let reference = exports[item.profiles[0].slug]!
        guard let systemDefault = systemDecode(rawURL, ev: 0, boost: nil, width: width, height: height),
              let systemFlat = systemDecode(rawURL, ev: 0, boost: 0, neutral: neutral, width: width, height: height),
              let raw = CIRAWFilter(imageURL: rawURL) else {
            throw BenchError("the system decoder gives no image for \(item.raw)")
        }
        print("system decoder: native \(Int(raw.nativeSize.width))x\(Int(raw.nativeSize.height)), as shot "
              + "\(Int(systemDefault.kelvin)) K tint \(Int(systemDefault.tint)), baselineExposure \(raw.baselineExposure), "
              + "lens correction \(raw.isLensCorrectionEnabled) (supported \(raw.isLensCorrectionSupported))")
        print("  defaults: boost \(raw.boostAmount), shadow boost \(raw.boostShadowAmount), shadowBias \(raw.shadowBias), "
              + "gamut mapping \(raw.isGamutMappingEnabled), local tone map \(raw.isLocalToneMapSupported ? "\(raw.localToneMapAmount)" : "unsupported"), "
              + "contrast \(raw.isContrastSupported ? "\(raw.contrastAmount)" : "unsupported"), detail \(raw.isDetailSupported ? "\(raw.detailAmount)" : "unsupported"), "
              + "decoder \(raw.decoderVersion.rawValue); (b)'s base: boost 0\(neutral ? ", neutral" : "")")
        let systemWarp = align(fixed: reference, moving: systemDefault.0)
        print("system vs Lightroom (at \(longEdge)): \(systemWarp.text)")
        var prepared = Prepared(item: item, rawURL: rawURL, width: width, height: height, box: box, exports: exports, dcps: dcps,
                                systemFlat: systemWarp.apply(systemFlat.0), systemWarp: systemWarp,
                                systemKelvin: Double(systemDefault.kelvin), systemTint: Double(systemDefault.tint))
        do {
            let output = try LibRawDecoder.decode(rawURL, longEdge: longEdge * 2)
            guard let color = output.step.color else { throw BenchError("LibRaw: no usable color data") }
            let probe = SpikeRender.render(output.image(), width: width, height: height)
            let warp = align(fixed: reference, moving: probe)
            prepared.libRawWarp = warp
            print("LibRaw \(output.cameraMake) \(output.cameraModel): frame \(Int(output.fullSize.width))x\(Int(output.fullSize.height)), "
                  + "lens corrections \(output.hasLensCorrections); vs Lightroom \(warp.text)")
            for profile in item.profiles {
                let swapped = color.with(profile: CameraProfile(name: profile.slug, calibrations: dcps[profile.slug]!.calibrations))
                guard var transform = swapped.transform(for: nil, channelScale: output.step.channelScale),
                      let asShot = swapped.asShot else { continue }
                transform.exposure = 1
                transform.toneCurve = nil
                let linear = warp.apply(SpikeRender.render(transform.apply(to: output.linear), width: width, height: height))
                prepared.libRaw[profile.slug] = (linear, asShot.kelvin, asShot.tint)
            }
        } catch {
            print("LibRaw: \(error)")
        }
        return prepared
    }

    // MARK: Helpers

    /// The profile's hue/sat map, read between its two by the white balance's temperature.
    static func hueSat(_ dcp: SpikeDCP, kelvin: Double) -> SpikeHSVTable? {
        let maps = dcp.hueSatMaps
        guard let first = maps.first else { return nil }
        guard maps.count == 2 else { return first }
        let weight = CameraProfile(name: "", calibrations: dcp.calibrations).weightOfFirst(at: kelvin)
        // `weightOfFirst` is the cooler light's weight; the maps follow their illuminant tags.
        let lights = dcp.illuminants.compactMap { CameraProfile.kelvin(ofLightSource: $0) }
        let firstIsCooler = lights.count < 2 || lights[0] <= lights[1]
        return firstIsCooler ? SpikeHSVTable.blend(maps[0], maps[1], weight: weight) : SpikeHSVTable.blend(maps[1], maps[0], weight: weight)
    }

    static func luminance(_ c: SIMD3<Float>) -> Double {
        let row = WorkingSpace.toXYZ.r1
        return Double(c.x) * row.x + Double(c.y) * row.y + Double(c.z) * row.z
    }

    /// Lightroom's tone mapping as measured: the median luminance of `target`
    /// for each quarter-stop bin of `ours`' luminance (bins with 40 pixels or more).
    static func toneMapping(ours: SpikeImage, target: SpikeImage) -> [(Double, Double)] {
        var bins: [Int: [Double]] = [:]
        for i in 0..<ours.pixels.count {
            let x = luminance(ours.pixels[i]), y = luminance(target.pixels[i])
            guard x > 1e-5, x.isFinite, y.isFinite else { continue }
            bins[Int((log2(x) * 4).rounded()), default: []].append(y)
        }
        return bins.keys.sorted().compactMap { key in
            let values = bins[key]!.sorted()
            return values.count >= 40 ? (pow(2, Double(key) / 4), values[values.count / 2]) : nil
        }
    }

    /// A curve table over 0 … 1 from measured points: (0, 0) first, made
    /// monotone, linear between points and from the last point to (1, 1).
    static func curveTable(measured points: [(Double, Double)], entries: Int = 4096) -> [Float] {
        var knots: [(Double, Double)] = [(0, 0)]
        var top = 0.0
        for (x, y) in points where x > knots.last!.0 && x < 1 {
            top = max(top, min(y, 1))
            knots.append((x, top))
        }
        knots.append((1, max(top, 1)))
        var table = [Float](repeating: 0, count: entries)
        var k = 0
        for index in 0..<entries {
            let x = Double(index) / Double(entries - 1)
            while k < knots.count - 2 && x > knots[k + 1].0 { k += 1 }
            let (x0, y0) = knots[k], (x1, y1) = knots[k + 1]
            table[index] = Float(y0 + (y1 - y0) * (x - x0) / (x1 - x0))
        }
        return table
    }

    /// Least-squares 3 × 3 matrix taking `from` to `to`, over pixels neither dark nor near clipping.
    static func fitMatrix(from: SpikeImage, to: SpikeImage) -> Matrix3x3? {
        let a = from.boxed(4), b = to.boxed(4)
        var ata = [Double](repeating: 0, count: 9), bta = [Double](repeating: 0, count: 9)
        for i in 0..<a.pixels.count {
            let p = SIMD3<Double>(a.pixels[i]), q = SIMD3<Double>(b.pixels[i])
            guard p.min() > 0.003, p.max() < 0.7, q.min() > 0.003, q.max() < 0.7 else { continue }
            for r in 0..<3 {
                for c in 0..<3 {
                    ata[r * 3 + c] += p[r] * p[c]
                    bta[r * 3 + c] += q[r] * p[c]
                }
            }
        }
        guard let inverse = Matrix3x3(ata).inverse else { return nil }
        return Matrix3x3(bta) * inverse
    }

    struct Bands { var text: String }

    /// Median ΔE and median ΔL*, Δa*, Δb* (ours − Lightroom) by Lightroom's L* in bands of 20.
    static func bands(_ ours: [SIMD3<Double>], _ lightroom: [SIMD3<Double>]) -> String {
        var groups: [Int: [SIMD3<Double>]] = [:]
        for (a, b) in zip(ours, lightroom) { groups[min(Int(b.x / 20), 4), default: []].append(a - b) }
        func median(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        return groups.keys.sorted().map { key in
            let d = groups[key]!
            return String(format: "L%d-%d n%d ΔE%.1f ΔL%+.1f Δa%+.1f Δb%+.1f", key * 20, key * 20 + 20, d.count,
                          median(d.map { ($0 * $0).sum().squareRoot() }), median(d.map(\.x)), median(d.map(\.y)), median(d.map(\.z)))
        }.joined(separator: " | ")
    }

    static func writeSheet(_ rows: [[SpikeImage]], box: Int, to url: URL) {
        guard let first = rows.first?.first else { return }
        let tileW = first.width / box, tileH = first.height / box
        let columns = rows.map(\.count).max() ?? 0
        let width = tileW * columns, height = tileH * rows.count
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for (r, row) in rows.enumerated() {
            for (c, image) in row.enumerated() {
                let srgb = SpikeColor.apply(SpikeColor.workingToSRGB, image).boxed(box)
                for y in 0..<tileH {
                    for x in 0..<tileW {
                        let p = srgb.pixels[y * tileW + x]
                        let i = ((r * tileH + y) * width + c * tileW + x) * 4
                        for ch in 0..<3 {
                            bytes[i + ch] = UInt8((SpikeColor.srgbEncode(min(max(p[ch], 0), 1)) * 255).rounded())
                        }
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    // MARK: Compare

    static func compare(_ arguments: Arguments) throws -> [String: any Sendable] {
        let samples = try arguments.url("samples"), profilesRoot = try arguments.url("profiles")
        let longEdge = arguments.int("size", default: 1280)
        let only = arguments.values["only"]
        let output = arguments.values["output"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
        let prepared = try cases.filter { only == nil || $0.raw.hasPrefix(only!) }
            .map { try prepare($0, samples: samples, profilesRoot: profilesRoot, longEdge: longEdge,
                               neutral: arguments.flags.contains("neutral")) }

        // Lightroom's tone mapping for a profile without a tone curve (Adobe Standard), measured per camera:
        // its export's luminance against ours with the profile's map and look and no curve.
        var defaultCurves: [String: [Float]] = [:]
        print("\n=== Lightroom's tone mapping for Adobe Standard (no ProfileToneCurve), our linear luminance → Lightroom's")
        for p in prepared {
            let slug = p.item.profiles[0].slug
            guard let dcp = p.dcps[slug], dcp.toneCurve == nil else { continue }
            let base = p.libRaw[slug]?.linear ?? p.systemFlat
            let kelvin = p.libRaw[slug]?.kelvin ?? p.systemKelvin
            let look = Look(hueSat: hueSat(dcp, kelvin: kelvin), lookTable: dcp.lookTable)
            let mapping = toneMapping(ours: look.apply(base, gain: 1), target: p.exports[slug]!)
            defaultCurves[p.item.raw] = curveTable(measured: mapping)
            let shown = mapping.filter { Int((log2($0.0) * 4).rounded()) % 4 == 0 }
            print("\(p.item.raw) (\(p.libRaw[slug] == nil ? "system" : "LibRaw") base): "
                  + shown.map { String(format: "%.4f→%.4f", $0.0, $0.1) }.joined(separator: " "))
        }

        var rows: [[String: any Sendable]] = []
        for p in prepared {
            print("\n=== \(p.item.raw): results (ΔE76 over 16-px blocks at 320 px; gain fitted to the median)")
            // The system decoder's linear render against LibRaw through Adobe Standard's matrices.
            let standardSlug = p.item.profiles[0].slug
            if let lib = p.libRaw[standardSlug] {
                var curve = Look()
                curve.curve = defaultCurves[p.item.raw]
                let fixed = measure(curve.apply(lib.linear, gain: 1), box: p.box)
                let fit = fitGain { SpikeColor.difference(measure(curve.apply(p.systemFlat, gain: Float(pow(2, $0))), box: p.box), fixed) }
                print(String(format: "diagnostic: system boost 0 vs LibRaw through Adobe Standard's matrices only, both through one curve: "
                             + "ΔE median %.2f, p95 %.2f, gain %+.2f EV", fit.difference.median, fit.difference.p95, fit.ev))
                print(String(format: "  as shot: Adobe Standard's matrices %.0f K %+.1f; system decoder %.0f K %+.0f",
                             lib.kelvin, lib.tint, p.systemKelvin, p.systemTint))
                if let m = fitMatrix(from: p.systemFlat, to: lib.linear) {
                    print("  least-squares matrix system → LibRaw/Adobe Standard: " + m.rows.map {
                        String(format: "[%.3f %.3f %.3f]", $0.x, $0.y, $0.z) }.joined(separator: " "))
                }
            }

            var decodes: [Double: SpikeImage] = [:]
            func systemAt(_ ev: Double) -> SpikeImage? {
                let key = (ev * 100).rounded() / 100
                if decodes[key] == nil, let d = systemDecode(p.rawURL, ev: key, boost: nil, width: p.width, height: p.height) {
                    decodes[key] = p.systemWarp.apply(d.0)
                }
                return decodes[key]
            }
            var sheet: [[SpikeImage]] = []
            print("profile              variant                                         ΔE med   p95  gain EV")
            for profile in p.item.profiles where arguments.values["profile"] == nil || profile.slug == arguments.values["profile"] {
                let dcp = p.dcps[profile.slug]!
                let lightroomImage = p.exports[profile.slug]!
                let lightroom = measure(lightroomImage, box: p.box)
                var row: [String: any Sendable] = ["raw": p.item.raw, "profile": profile.slug,
                                                   "baselineExposureOffset": dcp.baselineExposureOffset,
                                                   "defaultBlackRender": dcp.defaultBlackRender, "hasToneCurve": dcp.toneCurve != nil]
                var tiles: [SpikeImage] = [lightroomImage]
                func report(_ variant: String, _ fit: (ev: Double, difference: SpikeColor.Difference), image: SpikeImage?) {
                    print(String(format: "%-20@ %-47@ %@ %+6.2f", profile.slug as NSString, variant as NSString, format(fit.difference), fit.ev))
                    row[variant] = ["median": fit.difference.median, "p95": fit.difference.p95, "ev": fit.ev]
                    if let image, arguments.flags.contains("bands") {
                        print("      " + bands(measure(image, box: p.box), lightroom))
                    }
                }

                // (a) The system decode as the app shows it today, its exposure fitted.
                var systemCache: [Double: [SIMD3<Double>]] = [:]
                let a = fitGain { ev in
                    let key = (ev * 100).rounded() / 100
                    if systemCache[key] == nil { systemCache[key] = systemAt(key).map { measure($0, box: p.box) } ?? [] }
                    return SpikeColor.difference(systemCache[key]!, lightroom)
                }
                let aImage = systemAt(a.ev)
                report("(a) system, no profile", a, image: aImage)
                tiles.append(aImage ?? lightroomImage)

                // The curves to try: the profile's; without one, none (the PRD's assumption) and
                // Lightroom's measured mapping from each other camera (never this one's own).
                var curves: [(String, [Float]?)] = []
                if let points = dcp.toneCurve {
                    curves.append(("profile curve", SpikeColor.curveTable(points)))
                } else {
                    curves.append(("no curve", nil))
                    for (raw, table) in defaultCurves.sorted(by: { $0.key < $1.key }) where raw != p.item.raw {
                        curves.append(("curve from \(raw.split(separator: ".")[0])", table))
                    }
                    if arguments.flags.contains("in-sample"), let own = defaultCurves[p.item.raw] { curves.append(("own measured curve", own)) }
                    // Ours: the baseline look measured from the system decoder (#170), as a table over 0 … 1.
                    if let points = BaselineLook.toneCurve {
                        curves.append(("BaselineLook curve", (0..<4096).map { Float(CameraColorTransform.toneValue(points, at: Double($0) / 4095)) }))
                    }
                }
                let hdr = dcp.dynamicRange?.range == 1
                let matrix = p.libRaw[profile.slug].flatMap { fitMatrix(from: p.systemFlat, to: $0.linear) }
                var bestB: (Double, SpikeImage)?, bestC: (Double, SpikeImage)?
                for (curveName, curve) in curves {
                    for method in SpikeColor.CurveMethod.allCases {
                        if curve == nil && method == .huePreserving { continue }
                        let label = curve == nil ? curveName : "\(curveName), \(method.rawValue)"
                        // (b) The system decode, boost 0, then the profile's map, look table and curve.
                        let lookB = Look(hueSat: hueSat(dcp, kelvin: p.systemKelvin), lookTable: dcp.lookTable, curve: curve,
                                         curveMethod: method, hdr: hdr)
                        let b = fitGain { SpikeColor.difference(measure(lookB.apply(p.systemFlat, gain: Float(pow(2, $0))), box: p.box), lightroom) }
                        let bImage = lookB.apply(p.systemFlat, gain: Float(pow(2, b.ev)))
                        report("(b) system b0 + look, \(label)", b, image: bImage)
                        if bestB == nil || b.difference.median < bestB!.0 { bestB = (b.difference.median, bImage) }
                        // (b') The same after a 3 × 3 matrix fitted from the system decode to LibRaw's (diagnostic).
                        if let matrix, arguments.flags.contains("matrix") {
                            let corrected = SpikeColor.apply(matrix, p.systemFlat)
                            let bm = fitGain { SpikeColor.difference(measure(lookB.apply(corrected, gain: Float(pow(2, $0))), box: p.box), lightroom) }
                            report("(b') system b0 × fitted matrix + look, \(label)", bm, image: nil)
                        }
                        // (c) LibRaw with the profile's matrices and look.
                        if let lib = p.libRaw[profile.slug] {
                            let lookC = Look(hueSat: hueSat(dcp, kelvin: lib.kelvin), lookTable: dcp.lookTable, curve: curve,
                                             curveMethod: method, hdr: hdr)
                            let c = fitGain { SpikeColor.difference(measure(lookC.apply(lib.linear, gain: Float(pow(2, $0))), box: p.box), lightroom) }
                            let cImage = lookC.apply(lib.linear, gain: Float(pow(2, c.ev)))
                            report("(c) LibRaw + matrices + look, \(label)", c, image: cImage)
                            if bestC == nil || c.difference.median < bestC!.0 { bestC = (c.difference.median, cImage) }
                        }
                    }
                }
                if let bestB { tiles.append(bestB.1) }
                if let bestC { tiles.append(bestC.1) }
                sheet.append(tiles)
                rows.append(row)
            }
            if let output {
                let url = output.appending(path: "\(p.item.raw.split(separator: ".")[0])-sheet.png")
                writeSheet(sheet, box: p.box, to: url)
                print("sheet (rows: profiles; columns: Lightroom, (a), best (b), best (c)): \(url.path)")
            }
        }
        return ["rows": rows]
    }
}

extension DCPSpike {
    /// What space `CIRAWFilter.linearSpaceFilter` sees: replace the image there by constant
    /// colors and read what comes out (boost 0, gamut mapping off). If that space is the
    /// camera's, the three unit colors give the decoder's camera-to-output matrix by columns.
    static func probe(_ arguments: Arguments) throws -> [String: any Sendable] {
        let samples = try arguments.url("samples")
        for item in cases {
            let url = samples.appending(path: item.raw)
            func render(constant: SIMD3<Double>?) -> SIMD3<Double>? {
                guard let raw = CIRAWFilter(imageURL: url) else { return nil }
                RAWDecodeSettings(boostAmount: 0).apply(to: raw, source: url)
                raw.isGamutMappingEnabled = false
                raw.shadowBias = 0
                raw.scaleFactor = 0.1
                if let constant {
                    let filter = CIFilter.colorMatrix()
                    filter.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
                    filter.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
                    filter.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
                    filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
                    filter.biasVector = CIVector(x: constant.x, y: constant.y, z: constant.z, w: 0)
                    raw.linearSpaceFilter = filter
                }
                guard let image = raw.outputImage else { return nil }
                let e = image.extent
                let center = image.cropped(to: CGRect(x: e.midX - 8, y: e.midY - 8, width: 16, height: 16))
                // A context of its own per render, so no decode's prepared graph is reused for another (#55).
                let picture = SpikeRender.render(center, width: 16, height: 16, context: SpikeRender.context())
                let sum = picture.pixels.reduce(SIMD3<Float>.zero, +) / Float(picture.pixels.count)
                return SIMD3<Double>(sum)
            }
            print("\n\(item.raw)")
            for constant in [SIMD3<Double>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(0.5, 0.5, 0.5), SIMD3(1, 1, 1), SIMD3(0.25, 0.25, 0.25)] {
                if let out = render(constant: constant) {
                    print(String(format: "  linear-space constant (%.2f %.2f %.2f) → working (%.4f %.4f %.4f)",
                                 constant.x, constant.y, constant.z, out.x, out.y, out.z))
                }
            }
        }
        return [:]
    }
}

extension DCPSpike {
    /// Cross-check of brightness: the median ratio of the system decode's luminance (boost 0,
    /// default settings) to LibRaw's through its built-in color step without the look, over mid-tones.
    static func ratio(_ arguments: Arguments) throws -> [String: any Sendable] {
        let samples = try arguments.url("samples")
        for item in cases {
            let url = samples.appending(path: item.raw)
            let output = try LibRawDecoder.decode(url, longEdge: 2560)
            var transform = output.step.transform(temperature: nil, tint: nil)
            transform.exposure = 1
            transform.toneCurve = nil
            let e = output.linear.extent
            let width = e.width >= e.height ? 1280 : Int(1280 * e.width / e.height)
            let height = e.width >= e.height ? Int(1280 * e.height / e.width) : 1280
            let lib = SpikeRender.render(transform.apply(to: output.linear), width: width, height: height)
            for (label, boost) in [("boost 0", Float(0)), ("default", nil)] as [(String, Float?)] {
                guard let system = systemDecode(url, ev: 0, boost: boost, width: width, height: height) else { continue }
                let warp = align(fixed: system.0, moving: lib)
                let moved = warp.apply(lib)
                var ratios: [Double] = []
                for i in 0..<moved.pixels.count {
                    let l = luminance(moved.pixels[i]), s = luminance(system.0.pixels[i])
                    if l > 0.02 && l < 0.3 && s > 0 { ratios.append(s / l) }
                }
                ratios.sort()
                let median = ratios.isEmpty ? .nan : ratios[ratios.count / 2]
                print(String(format: "%@: system %@ / LibRaw (built-in step, no look): median luminance ratio %.3f (%+.2f EV) over %d mid-tone pixels; %@",
                             item.raw, label, median, log2(median), ratios.count, warp.text))
            }
        }
        return [:]
    }
}
