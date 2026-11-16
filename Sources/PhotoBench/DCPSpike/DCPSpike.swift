import CoreImage
import Foundation
import PhotoCore

// SPIKE for issue #89 (R1, AC1): throwaway, not part of the app. See
// docs/features/dcp-profiles/spike.md for what it measured and how.
//
// `photobench dcpspike --mode survey --profiles DIR`
// `photobench dcpspike --mode compare --samples DIR --profiles DIR [--size 1280]`
//
// The samples folder holds `<prefix>.<raw>` and Lightroom's 16-bit TIFF
// exports `<prefix>-<profile slug>.tif`; `cases` below names the files and
// the `.dcp` each export used. Nothing is written anywhere.
enum DCPSpike {
    static func run(_ arguments: Arguments) throws -> [String: any Sendable] {
        switch arguments.values["mode"] {
        case "survey": return try DCPSurvey.run(arguments)
        case "compare": return try compare(arguments)
        case "probe": return try probe(arguments)
        case "ratio": return try ratio(arguments)
        case "info":
            let root = try arguments.url("profiles")
            for item in cases {
                for profile in item.profiles {
                    let dcp = try SpikeDCP(data: Data(contentsOf: root.appending(path: profile.path)))
                    let d = dcp.dims(SpikeDCP.Tag.hueSatDims).map { "\($0.0)x\($0.1)x\($0.2)" } ?? "none"
                    let l = dcp.dims(SpikeDCP.Tag.lookDims).map { "\($0.0)x\($0.1)x\($0.2)" } ?? "none"
                    print("\(item.raw) \(profile.slug): camera \"\(dcp.camera ?? "")\" name \"\(dcp.name ?? "")\" illuminants \(dcp.illuminants) "
                          + "fm \(dcp.matrix(SpikeDCP.Tag.forwardMatrix1) != nil) hueSat \(d)×\(dcp.hueSatMaps.count) look \(l) enc \(dcp.int(SpikeDCP.Tag.lookEncoding) ?? -1) "
                          + "curve \(dcp.toneCurve?.count ?? 0) BEO \(dcp.baselineExposureOffset) black \(dcp.defaultBlackRender) policy \(dcp.embedPolicy) "
                          + "size \(dcp.fileSize)")
                    if let curve = dcp.toneCurve {
                        let samples = [0.0, 0.01, 0.05, 0.1, 0.18, 0.3, 0.5, 0.75, 1.0]
                        let table = SpikeColor.curveTable(curve)
                        print("   curve at " + samples.map { String(format: "%.2f→%.3f", $0, SpikeColor.curve(table, Float($0))) }.joined(separator: " "))
                    }
                }
            }
            return [:]
        default: throw BenchError("dcpspike needs --mode survey|compare")
        }
    }

    struct Case {
        var raw: String
        var camera: String
        /// Export slug and the profile's path under the CameraProfiles folder.
        var profiles: [(slug: String, path: String)]
    }

    static let cases: [Case] = [
        Case(raw: "GX85.RW2", camera: "Panasonic DMC-GX85", profiles: [
            ("adobe-standard", "Adobe Standard/Panasonic DMC-GX85 Adobe Standard.dcp"),
            ("camera-vivid", "Camera/Panasonic DMC-GX85/Panasonic DMC-GX85 Camera Vivid.dcp"),
            ("camera-l-monochrome", "Camera/Panasonic DMC-GX85/Panasonic DMC-GX85 Camera L Monochrome.dcp"),
        ]),
        Case(raw: "Canon5DMkII.CR2", camera: "Canon EOS 5D Mark II", profiles: [
            ("adobe-standard", "Adobe Standard/Canon EOS 5D Mark II Adobe Standard.dcp"),
            ("camera-standard", "Camera/Canon EOS 5D Mark II/Canon EOS 5D Mark II Camera Standard.dcp"),
            ("camera-landscape", "Camera/Canon EOS 5D Mark II/Canon EOS 5D Mark II Camera Landscape.dcp"),
        ]),
        Case(raw: "EM5MarkIII.ORF", camera: "Olympus E-M5 Mark III", profiles: [
            ("adobe-standard", "Adobe Standard/Olympus E-M5 Mark III Adobe Standard.dcp"),
            ("camera-natural", "Camera/Olympus E-M5 Mark III/Olympus E-M5 Mark III Camera Natural.dcp"),
            ("camera-vivid", "Camera/Olympus E-M5 Mark III/Olympus E-M5 Mark III Camera Vivid.dcp"),
            ("camera-monotone-Ye", "Camera/Olympus E-M5 Mark III/Olympus E-M5 Mark III Camera Monotone Ye Filter.dcp"),
        ]),
    ]

    // MARK: Pipeline

    /// What of a profile is applied after the camera colors are in linear ProPhoto.
    struct Look {
        var hueSat: SpikeHSVTable?
        var lookTable: SpikeHSVTable?
        var curve: [Float]?
        var curveMethod: SpikeColor.CurveMethod = .perChannel
        var hdr = false

        /// Linear working space in, linear working space out: hue/sat map, exposure gain, look table, tone curve.
        func apply(_ working: SpikeImage, gain: Float) -> SpikeImage {
            let (a, b, c) = SpikeColor.float(SpikeColor.workingToProPhoto)
            let (d, e, f) = SpikeColor.float(SpikeColor.proPhotoToWorking)
            return working.map { pixel in
                var p = SIMD3((pixel * a).sum(), (pixel * b).sum(), (pixel * c).sum())
                if let hueSat { p = SpikeColor.applyTable(hueSat, to: p, hdr: hdr) }
                p *= gain
                if let lookTable { p = SpikeColor.applyTable(lookTable, to: p, hdr: hdr) }
                if let curve { p = SpikeColor.applyCurve(curve, p, curveMethod) }
                return SIMD3((p * d).sum(), (p * e).sum(), (p * f).sum())
            }
        }
    }

    /// Working space to linear sRGB clipped to 0 … 1, boxed to 320 on the long edge, as block Lab.
    static func measure(_ working: SpikeImage, box: Int) -> [SIMD3<Double>] {
        let srgb = SpikeColor.apply(SpikeColor.workingToSRGB, working).map { pointwiseMin(pointwiseMax($0, .zero), SIMD3(repeating: 1)) }
        return SpikeColor.blockLab(srgb.boxed(box))
    }

    /// The gain (in stops) that minimizes the median ΔE: a 0.1-stop grid over ±2.5, then 0.01 around the best.
    static func fitGain(_ evaluate: (Double) -> SpikeColor.Difference) -> (ev: Double, difference: SpikeColor.Difference) {
        var best = (ev: 0.0, difference: evaluate(0))
        for step in stride(from: -2.5, through: 2.5, by: 0.1) {
            let d = evaluate(step)
            if d.median < best.difference.median { best = (step, d) }
        }
        let center = best.ev
        for step in stride(from: center - 0.1, through: center + 0.1, by: 0.01) {
            let d = evaluate(step)
            if d.median < best.difference.median { best = (step, d) }
        }
        return best
    }

    /// Where an aligned picture reads its source: scale and radial term about the center, then a shift.
    struct Warp {
        var scale = 1.0, k1 = 0.0, dx = 0.0, dy = 0.0, ncc = 0.0
        func apply(_ image: SpikeImage) -> SpikeImage { image.warped(scale: scale, k1: k1, dx: dx, dy: dy) }
        var text: String { String(format: "scale %.4f, radial %+.3f, shift %.1f, %.1f px, ncc %.4f", scale, k1, dx, dy, ncc) }
    }

    /// Luminance-based alignment: the scale and radial distortion about the center and the
    /// shift that best line `moving` up with `fixed` (normalized cross-correlation of
    /// sRGB-encoded luminance; a coarse search at a quarter of the size, refined at half).
    static func align(fixed: SpikeImage, moving: SpikeImage) -> Warp {
        func luma(_ image: SpikeImage) -> SpikeImage {
            let (_, g, _) = SpikeColor.float(WorkingSpace.toXYZ)
            return image.map { SIMD3(repeating: SpikeColor.srgbEncode(min(max(($0 * g).sum(), 0), 1))) }
        }
        func search(_ factor: Int, scales: [Double], radials: [Double], shifts: [Double], around: Warp) -> Warp {
            let a = luma(fixed).boxed(factor), b = luma(moving).boxed(factor)
            let f = Double(factor)
            func ncc(_ w: Warp) -> Double {
                let moved = b.warped(scale: w.scale, k1: w.k1, dx: w.dx / f, dy: w.dy / f)
                let margin = 48 / factor
                var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0, n = 0.0
                for y in margin..<(a.height - margin) {
                    for x in margin..<(a.width - margin) {
                        let p = Double(a.pixels[y * a.width + x].x), q = Double(moved.pixels[y * a.width + x].x)
                        sa += p; sb += q; saa += p * p; sbb += q * q; sab += p * q; n += 1
                    }
                }
                let cov = sab / n - sa / n * sb / n
                return cov / ((saa / n - sa * sa / n / n).squareRoot() * (sbb / n - sb * sb / n / n).squareRoot())
            }
            var best = around
            best.ncc = ncc(best)
            for s in scales {
                for k in radials {
                    for dy in shifts {
                        for dx in shifts {
                            var w = Warp(scale: around.scale + s, k1: around.k1 + k, dx: around.dx + dx, dy: around.dy + dy)
                            w.ncc = ncc(w)
                            if w.ncc > best.ncc { best = w }
                        }
                    }
                }
            }
            return best
        }
        let coarse = search(4, scales: Array(stride(from: -0.04, through: 0.04, by: 0.005)),
                            radials: Array(stride(from: -0.06, through: 0.06, by: 0.01)),
                            shifts: Array(stride(from: -12.0, through: 12, by: 4)), around: Warp())
        return search(2, scales: Array(stride(from: -0.004, through: 0.004, by: 0.001)),
                      radials: Array(stride(from: -0.008, through: 0.008, by: 0.002)),
                      shifts: Array(stride(from: -3.0, through: 3, by: 1)), around: coarse)
    }

    // MARK: Decodes

    /// The system decoder at `ev` stops of its exposure, boost as given (nil: its default).
    /// With `neutral`, also everything the decoder adds that a profile would
    /// replace: gamut mapping off, local tone map, local contrast and shadow bias at 0.
    static func systemDecode(_ url: URL, ev: Double, boost: Float?, neutral: Bool = false, width: Int, height: Int)
        -> (SpikeImage, kelvin: Float, tint: Float)? {
        guard let raw = CIRAWFilter(imageURL: url) else { return nil }
        RAWDecodeSettings(boostAmount: boost).apply(to: raw, source: url)
        raw.exposure = Float(ev)
        if neutral {
            raw.isGamutMappingEnabled = false
            if raw.isLocalToneMapSupported { raw.localToneMapAmount = 0 }
            if raw.isContrastSupported { raw.contrastAmount = 0 }
            raw.shadowBias = 0
        }
        let native = raw.nativeSize
        raw.scaleFactor = Float(min(1, Double(max(width, height)) * 1.25 / Double(max(native.width, native.height))))
        guard let image = raw.outputImage else { return nil }
        return (SpikeRender.render(image, width: width, height: height), raw.neutralTemperature, raw.neutralTint)
    }

    static func format(_ d: SpikeColor.Difference) -> String { String(format: "%5.2f %6.2f", d.median, d.p95) }

}
