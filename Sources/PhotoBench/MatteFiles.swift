import CoreGraphics
import Foundation
import PhotoCore
import PhotoFixtures

/// Writes synthetic photos with camera mattes (issue #332, design §12.1), for
/// checks in the app on a scratch library: a drawn portrait whose mattes sit
/// on what it shows.
///
/// - `portrait-all.heic`: all five kinds; Teeth empty (nothing set).
/// - `portrait-jpeg.jpg`: the same in a JPEG (its own base name, so an import keeps both).
/// - `portrait-some.heic`: Skin and Hair only.
/// - `portrait-turned.heic`: all five, stored turned (EXIF orientation 6).
/// - `plain.jpg`: no camera data.
/// - `pair.dng` and `pair.heic`: a RAW+JPEG-style pair (the HEIC has Portrait Subject and Skin,
///   so it differs from `portrait-all.heic` and is not taken for a duplicate).
enum MatteFiles {
    /// The portrait as shown, in unit coordinates (origin top left).
    struct Portrait {
        static let face = CGRect(x: 0.32, y: 0.28, width: 0.36, height: 0.36)
        static let hair = CGRect(x: 0.28, y: 0.18, width: 0.44, height: 0.14)
        static let glasses = CGRect(x: 0.34, y: 0.38, width: 0.32, height: 0.07)
        static let teeth = CGRect(x: 0.44, y: 0.54, width: 0.12, height: 0.03)
        static let body = CGRect(x: 0.2, y: 0.6, width: 0.6, height: 0.4)

        static func inEllipse(_ rect: CGRect, _ u: Double, _ v: Double) -> Bool {
            let x = (u - rect.midX) / (rect.width / 2), y = (v - rect.midY) / (rect.height / 2)
            return x * x + y * y <= 1
        }

        /// Each kind's level at a shown point.
        static func level(_ kind: CameraMatteKind, _ u: Double, _ v: Double) -> UInt8 {
            switch kind {
            case .portrait: inEllipse(face, u, v) || inEllipse(hair, u, v) || body.contains(CGPoint(x: u, y: v)) ? 255 : 0
            case .skin: inEllipse(face, u, v) && !glasses.contains(CGPoint(x: u, y: v)) ? 255 : 0
            case .hair: inEllipse(hair, u, v) && !inEllipse(face, u, v) ? 255 : 0
            case .teeth: 0
            case .glasses: glasses.contains(CGPoint(x: u, y: v)) ? 255 : 0
            }
        }

        /// The picture's color at a shown point (sRGB, 0 … 1).
        static func color(_ u: Double, _ v: Double) -> (Double, Double, Double) {
            let point = CGPoint(x: u, y: v)
            if glasses.contains(point) { return (0.1, 0.1, 0.12) }
            if inEllipse(hair, u, v), !inEllipse(face, u, v) { return (0.25, 0.15, 0.08) }
            if inEllipse(face, u, v) { return (0.86, 0.66, 0.55) }
            if body.contains(point) { return (0.2, 0.3, 0.55) }
            return (0.55 + 0.2 * v, 0.62 + 0.1 * v, 0.7)
        }
    }

    static func run(_ arguments: Arguments) async throws -> [String: any Sendable] {
        guard let output = arguments.values["output"] else { throw BenchError("mattes needs --output DIR") }
        let folder = URL(fileURLWithPath: (output as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (width, height) = arguments.size("size", default: (1200, 1600))
        var written: [String] = []
        func write(_ name: String, kinds: [CameraMatteKind], orientation: Int = 1,
                   container: CameraMatteImages.Container = .heic) throws {
            // Stored turned for 5 … 8; the mattes a third of the photo's width, as an iPhone's.
            let (storedWidth, storedHeight) = orientation >= 5 ? (height, width) : (width, height)
            var mattes: [CameraMatteKind: CameraMatteImages.Matte] = [:]
            for kind in kinds {
                mattes[kind] = CameraMatteImages.Matte(width: storedWidth / 3, height: storedHeight / 3) { x, y in
                    let (u, v) = shown(x, y, orientation: orientation)
                    return Portrait.level(kind, u, v)
                }
            }
            let url = folder.appending(path: name)
            try CameraMatteImages.write(to: url, width: storedWidth, height: storedHeight, orientation: orientation,
                                        container: container, mattes: mattes,
                                        picture: picture(width: storedWidth, height: storedHeight, orientation: orientation))
            written.append(name)
        }
        try write("portrait-all.heic", kinds: CameraMatteKind.allCases)
        try write("portrait-jpeg.jpg", kinds: CameraMatteKind.allCases, container: .jpeg)
        try write("portrait-some.heic", kinds: [.skin, .hair])
        try write("portrait-turned.heic", kinds: CameraMatteKind.allCases, orientation: 6)
        try write("pair.heic", kinds: [.portrait, .skin])
        try SyntheticImages.writeJPEG(to: folder.appending(path: "plain.jpg"), width: width, height: height, seed: 332)
        written.append("plain.jpg")
        try SyntheticDNG.write(to: folder.appending(path: "pair.dng"),
                               options: .init(width: width, height: height, seed: 332))
        written.append("pair.dng")
        print("Wrote \(written.joined(separator: ", ")) to \(folder.path)")
        return ["files": written]
    }

    /// Where a stored point (unit coordinates) is shown under EXIF `orientation`.
    static func shown(_ x: Double, _ y: Double, orientation: Int) -> (Double, Double) {
        switch orientation {
        case 6: (1 - y, x)
        case 8: (y, 1 - x)
        case 3: (1 - x, 1 - y)
        default: (x, y)
        }
    }

    /// The drawn portrait in the stored frame.
    static func picture(width: Int, height: Int, orientation: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0..<height {
            for x in 0..<width {
                let (u, v) = shown((Double(x) + 0.5) / Double(width), (Double(y) + 0.5) / Double(height),
                                   orientation: orientation)
                let (r, g, b) = Portrait.color(u, v)
                let offset = (y * width + x) * 4
                data[offset] = UInt8(r * 255)
                data[offset + 1] = UInt8(g * 255)
                data[offset + 2] = UInt8(b * 255)
                data[offset + 3] = 255
            }
        }
        return context.makeImage()
    }
}
