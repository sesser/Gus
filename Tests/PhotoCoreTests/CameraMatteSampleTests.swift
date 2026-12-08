import CryptoKit
import Foundation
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
