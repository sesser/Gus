import CryptoKit
import Foundation
import ImageIO
import Testing
@testable import PhotoCore

/// Issue #332 on real files, which the repository does not hold: iPhone
/// Portrait photos with mattes, and photos with no camera data (an iPhone
/// photo taken without Portrait, a Pixel Portrait JPEG, whose Dynamic Depth
/// container has a depth map and no mattes).
///
/// `CAMERA_MATTE_SAMPLES=a.heic:b.heic CAMERA_MATTE_NONE=c.heic:d.jpg swift test --filter CameraMatteSampleTests`
///
/// The files are only read: each test checks they are unchanged.
@Suite("Camera mattes in real files", .offCooperativePool)
struct CameraMatteSampleTests {
    static func paths(_ name: String) -> [URL] {
        (ProcessInfo.processInfo.environment[name] ?? "").split(separator: ":").map { URL(fileURLWithPath: String($0)) }
    }

    static func fingerprint(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    static func stack(_ kind: CameraMatteKind) -> EditStack {
        DetectionMaskModelTests.masks([MaskComponent(.cameraMatte(kind))], exposure: 1).editStack
    }

    /// The highest level of `kind`'s matte in `url`, read straight from
    /// ImageIO's bytes (row padding left out), or nil without one.
    static func peak(_ url: URL, _ kind: CameraMatteKind) -> UInt8? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, CameraMattes.auxiliaryType(kind))
                as? [CFString: Any],
              let description = info[kCGImageAuxiliaryDataInfoDataDescription] as? [String: Any],
              let data = info[kCGImageAuxiliaryDataInfoData] as? Data,
              let width = (description["Width"] as? NSNumber)?.intValue,
              let height = (description["Height"] as? NSNumber)?.intValue,
              let rowBytes = (description["BytesPerRow"] as? NSNumber)?.intValue,
              data.count >= rowBytes * (height - 1) + width else { return nil }
        var peak: UInt8 = 0
        for y in 0..<height {
            for x in 0..<width { peak = max(peak, data[y * rowBytes + x]) }
        }
        return peak
    }

    /// Ruling DQ-2 on the owner's iPhone 17 Pro Portrait samples, by file
    /// name (other files get only the peak rule): Teeth and Glasses with
    /// nothing there peak at 3 to 25 and are Empty; the weakest real ones,
    /// IMG_0624's teeth (a slight smile, 70) and IMG_0615's glasses (75), are Found.
    static let ownerSamples: [String: [CameraMatteKind: CameraMatteState]] = [
        "IMG_0613.heic": [.teeth: .found, .glasses: .empty],
        "IMG_0614.heic": [.teeth: .found, .glasses: .empty],
        "IMG_0615.heic": [.teeth: .found, .glasses: .found],
        "IMG_0617.heic": [.teeth: .empty, .glasses: .empty],
        "IMG_0618.heic": [.teeth: .found, .glasses: .empty],
        "IMG_0621.heic": [.teeth: .empty, .glasses: .found],
        "IMG_0622.heic": [.teeth: .found, .glasses: .found],
        "IMG_0624.heic": [.teeth: .found, .glasses: .found],
        "IMG_0626.heic": [.teeth: .empty, .glasses: .found],
        "IMG_0627.heic": [.teeth: .found, .glasses: .found],
    ]

    @Test("A Portrait photo's mattes are Empty at a peak of 31 or less and Found above (DQ-2)",
          .enabled(if: ProcessInfo.processInfo.environment["CAMERA_MATTE_SAMPLES"] != nil,
                   "Set CAMERA_MATTE_SAMPLES to Portrait photos with mattes, a:b"))
    func emptyThreshold() throws {
        var named = 0
        for url in Self.paths("CAMERA_MATTE_SAMPLES") {
            let before = try Self.fingerprint(url)
            let survey = CameraMattes.survey(url)
            for kind in CameraMatteKind.allCases {
                guard let peak = Self.peak(url, kind) else {
                    #expect(survey[kind] == .absent, "\(url.lastPathComponent) \(kind)")
                    continue
                }
                let expected: CameraMatteState = peak <= CameraMattes.emptyLevel ? .empty : .found
                #expect(survey[kind]?.state == expected, "\(url.lastPathComponent) \(kind): peak \(peak)")
            }
            if let states = Self.ownerSamples[url.lastPathComponent] {
                named += 1
                for (kind, state) in states {
                    #expect(survey[kind]?.state == state, "\(url.lastPathComponent) \(kind)")
                }
            }
            #expect(try Self.fingerprint(url) == before, "\(url.lastPathComponent) was changed")
        }
        print("CameraMatteSampleTests: \(named) of the owner's samples checked by name")
    }

    @Test("A Portrait photo offers the Portrait Subject, and a mask from it changes the render",
          .enabled(if: ProcessInfo.processInfo.environment["CAMERA_MATTE_SAMPLES"] != nil,
                   "Set CAMERA_MATTE_SAMPLES to Portrait photos with mattes, a:b"))
    func portraits() throws {
        for url in Self.paths("CAMERA_MATTE_SAMPLES") {
            let before = try Self.fingerprint(url)
            let survey = CameraMattes.survey(url)
            #expect(survey[.portrait]?.state == .found, "\(url.lastPathComponent): \(survey.mapValues(\.state))")
            #expect(!survey.values.contains { $0.state == .unreadable }, "\(url.lastPathComponent)")
            let generator = PreviewGenerator()
            let plain = try generator.jpegData(source: url, stack: .identity, tier: .preview)
            let masked = try generator.jpegData(source: url, stack: Self.stack(.portrait), tier: .preview)
            #expect(plain != masked, "\(url.lastPathComponent): the mask changed nothing")
            #expect(try Self.fingerprint(url) == before, "\(url.lastPathComponent) was changed")
        }
    }

    @Test("A photo with no camera data offers nothing, and a camera mask on it renders as no mask",
          .enabled(if: ProcessInfo.processInfo.environment["CAMERA_MATTE_NONE"] != nil,
                   "Set CAMERA_MATTE_NONE to photos without mattes, a:b"))
    func noCameraData() throws {
        for url in Self.paths("CAMERA_MATTE_NONE") {
            let before = try Self.fingerprint(url)
            let survey = CameraMattes.survey(url)
            #expect(!survey.values.contains { $0.isOffered }, "\(url.lastPathComponent): \(survey.mapValues(\.state))")
            #expect(survey.values.allSatisfy { $0.state == .absent }, "\(url.lastPathComponent)")
            let generator = PreviewGenerator()
            let plain = try generator.jpegData(source: url, stack: .identity, tier: .preview)
            let masked = try generator.jpegData(source: url, stack: Self.stack(.portrait), tier: .preview)
            #expect(plain == masked, "\(url.lastPathComponent): a mask with no data changed the render")
            #expect(try Self.fingerprint(url) == before, "\(url.lastPathComponent) was changed")
        }
    }
}
