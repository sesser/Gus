import CoreGraphics
import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #332: camera matte components in the stack (R2, R5) and reading
/// the mattes from a HEIC or JPEG master (R1, AC1).
@Suite("Camera mattes: model and reading", .offCooperativePool)
struct CameraMatteTests {
    // MARK: Fixtures

    /// Where a point of the stored frame is shown under EXIF `orientation`
    /// (unit coordinates, origin top left; TIFF 6.0's table).
    static func shown(_ x: Double, _ y: Double, orientation: Int) -> (Double, Double) {
        switch orientation {
        case 2: (1 - x, y)
        case 3: (1 - x, 1 - y)
        case 4: (x, 1 - y)
        case 5: (y, x)
        case 6: (1 - y, x)
        case 7: (1 - y, 1 - x)
        case 8: (y, 1 - x)
        default: (x, y)
        }
    }

    /// A matte of the stored frame, `width` × `height`, set (255) where `inside`
    /// says the shown point (unit coordinates of the photo as shown) is.
    static func matte(width: Int, height: Int, orientation: Int,
                      inside: @escaping (Double, Double) -> Bool) -> CameraMatteImages.Matte {
        CameraMatteImages.Matte(width: width, height: height) { x, y in
            let (u, v) = shown(x, y, orientation: orientation)
            return inside(u, v) ? 255 : 0
        }
    }

    /// The test's region: the left half of the photo as shown, above its middle.
    static func topLeft(_ u: Double, _ v: Double) -> Bool { u < 0.5 && v < 0.5 }

    // MARK: The stack (R2, R5, AC5)

    @Test("Each kind is stored as its shape name alone and round-trips, with operation and Invert")
    func roundTrip() throws {
        let components = CameraMatteKind.allCases.enumerated().map { index, kind in
            MaskComponent(.cameraMatte(kind), operation: MaskOperation.allCases[index % 3], invert: index == 1)
        }
        let adjustments = DetectionMaskModelTests.masks(components)
        let json = try MaskModelTests.fixed(adjustments.editStack).jsonString()
        #expect(json.contains(#"{"shape":"cameraPortrait"}"#), "the stored data is the kind only (AC5)")
        #expect(json.contains(#"{"invert":true,"operation":"subtract","shape":"cameraSkin"}"#))
        #expect(json.contains(#"{"operation":"intersect","shape":"cameraHair"}"#))
        #expect(Adjustments(stack: try EditStack.decode(from: json)) == adjustments)
        #expect(adjustments.local.maskRasterDigests.isEmpty, "no stored result, no maskRaster row")
        #expect(CameraMatteKind.allCases.map(\.rawValue)
                == ["cameraPortrait", "cameraSkin", "cameraHair", "cameraTeeth", "cameraGlasses"])
        #expect(CameraMatteKind.allCases.allSatisfy { MaskShape.names.contains($0.rawValue) })
    }

    @Test("A key on a camera component, or a camera kind this build doesn't know, makes the stack unreadable",
          arguments: [
            #"[{"id":"00000000-0000-4000-8000-000000000001","components":[{"shape":"cameraSkin","raster":"\#(String(repeating: "a1", count: 32))"}]}]"#,
            #"[{"id":"00000000-0000-4000-8000-000000000001","components":[{"shape":"cameraHair","feather":10}]}]"#,
            // What a build without a kind sees: a newer build's name it doesn't know (the way builds
            // before this one read every camera kind). It refuses the stack and never writes over it.
            #"[{"id":"00000000-0000-4000-8000-000000000001","components":[{"shape":"cameraSky"}]}]"#,
          ])
    func strictReading(masks: String) {
        do {
            _ = try EditStack.decode(from: MaskModelTests.stack(masks: masks))
            Issue.record("read a stack it should refuse")
        } catch {
            #expect(EditStack.ReadFailure(error) == .damaged)
        }
    }

    // MARK: Reading the file (R1, AC1)

    @Test("Every matte is read from a HEIC and a JPEG, turned as the photo is; the master is unchanged (AC1)",
          arguments: [CameraMatteImages.Container.heic, .jpeg])
    func readsEachMatte(container: CameraMatteImages.Container) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: container == .heic ? "portrait.heic" : "portrait.jpg")
            // Stored 120 x 160, shown 160 x 120 (orientation 6); the mattes a quarter of that.
            let orientation = 6
            var mattes: [CameraMatteKind: CameraMatteImages.Matte] = [:]
            for kind in CameraMatteKind.allCases {
                mattes[kind] = Self.matte(width: 30, height: 40, orientation: orientation, inside: Self.topLeft)
            }
            try CameraMatteImages.write(to: url, width: 120, height: 160, orientation: orientation, container: container,
                                        mattes: mattes)
            let before = try Data(contentsOf: url)
            let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date

            let survey = CameraMattes.survey(url)
            for kind in CameraMatteKind.allCases {
                guard case .found(let pixels)? = survey[kind] else {
                    Issue.record("\(kind) not found: \(String(describing: survey[kind]))")
                    continue
                }
                #expect(pixels.width == 40 && pixels.height == 30, "turned as shown")
                // Shown top left set, elsewhere clear, away from the lossy edge.
                #expect(pixels.levels[5 * 40 + 5] > 240 && pixels.levels[25 * 40 + 35] < 15)
                #expect(pixels.levels[5 * 40 + 35] < 15 && pixels.levels[25 * 40 + 5] < 15)
            }
            #expect(try Data(contentsOf: url) == before, "the master's bytes are unchanged")
            #expect(Digest.sha256Hex(try Data(contentsOf: url)) == Digest.sha256Hex(before))
            #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == modified)
        }
    }

    @Test("A photo without mattes, a raw and a missing file: none offered and nothing fails (AC1, R3)")
    func noMattes() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let plain = root.appending(path: "plain.jpg")
            try SyntheticImages.writeJPEG(to: plain, width: 160, height: 120, seed: 3320)
            #expect(CameraMattes.survey(plain).values.allSatisfy { $0 == .absent })
            // A gain-map HEIC (an iPhone photo that is not Portrait mode) has none either.
            let gainMap = root.appending(path: "gainmap.heic")
            try HDRTestImages.writeAppleGainMap(to: gainMap, width: 160, height: 120, seed: 3321)
            #expect(CameraMattes.survey(gainMap).values.allSatisfy { $0 == .absent })
            // Only some kinds: the others are absent.
            let some = root.appending(path: "some.heic")
            try CameraMatteImages.write(to: some, width: 160, height: 120,
                                        mattes: [.skin: .region(CGRect(x: 0, y: 0, width: 0.5, height: 1), width: 40, height: 30)])
            let survey = CameraMattes.survey(some)
            #expect(survey[.skin]?.state == .found)
            #expect([CameraMatteKind.portrait, .hair, .teeth, .glasses].allSatisfy { survey[$0] == .absent })
            // A file named as a raw is never opened for mattes.
            let raw = root.appending(path: "some.dng")
            try FileManager.default.copyItem(at: some, to: raw)
            #expect(CameraMattes.survey(raw).values.allSatisfy { $0 == .absent })
            // A master that isn't there can't be read.
            let missing = root.appending(path: "gone.heic")
            #expect(CameraMattes.read(missing, kind: .skin) == .unreadable(.fileUnreadable))
            #expect(CameraMatteStore().lookup(missing, kind: .skin) == .unreadable(.fileUnreadable))
        }
    }

    @Test("A matte with nothing set is Empty; one level set is Found", arguments: [CameraMatteImages.Container.heic, .jpeg])
    func empty(container: CameraMatteImages.Container) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: container == .heic ? "teeth.heic" : "teeth.jpg")
            try CameraMatteImages.write(to: url, width: 160, height: 120, container: container,
                                        mattes: [.teeth: .empty(width: 40, height: 30),
                                                 .glasses: .region(CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
                                                                   width: 40, height: 30)])
            let survey = CameraMattes.survey(url)
            #expect(survey[.teeth] == .empty)
            #expect(survey[.teeth]?.isOffered == true, "an empty matte is still offered (design §3)")
            #expect(survey[.glasses]?.state == .found)
        }
    }

    /// Ruling DQ-2 (design §13.1): Empty is a highest level of 31 or less
    /// of 255, Found 32 or more, for every kind. Read from the bytes ImageIO
    /// hands over, since both containers store mattes lossily (a level of 31
    /// may come back as 32), so a file could not pin the boundary.
    @Test("A matte peaking at 31 is Empty and at 32 is Found", arguments: CameraMatteKind.allCases)
    func emptyThreshold(kind: CameraMatteKind) {
        #expect(CameraMattes.emptyLevel == 31)
        let width = 8, height = 4, rowBytes = 10
        func info(peak: UInt8, everywhere: Bool, padding: UInt8 = 0) -> [CFString: Any] {
            var bytes = [UInt8](repeating: padding, count: rowBytes * height)
            for y in 0..<height {
                for x in 0..<width { bytes[y * rowBytes + x] = everywhere ? peak : (x + y) % 3 == 0 ? 7 : 0 }
            }
            bytes[2 * rowBytes + 5] = peak
            let description: [String: Any] = ["Width": width, "Height": height, "BytesPerRow": rowBytes,
                                              "PixelFormat": CameraMattes.grayPixelFormat]
            return [kCGImageAuxiliaryDataInfoDataDescription: description,
                    kCGImageAuxiliaryDataInfoData: Data(bytes)]
        }
        for everywhere in [false, true] {
            #expect(CameraMattes.lookup(info(peak: 0, everywhere: everywhere), orientation: 1) == .empty, "\(kind)")
            #expect(CameraMattes.lookup(info(peak: 31, everywhere: everywhere), orientation: 1) == .empty, "\(kind)")
            #expect(CameraMattes.lookup(info(peak: 32, everywhere: everywhere), orientation: 1).state == .found, "\(kind)")
            #expect(CameraMattes.lookup(info(peak: 255, everywhere: everywhere), orientation: 1).state == .found, "\(kind)")
        }
        // Bytes past each row's width are padding, not levels.
        #expect(CameraMattes.lookup(info(peak: 31, everywhere: false, padding: 255), orientation: 1) == .empty)
        // A Found matte keeps its faint levels: only the peak decides the state.
        guard case .found(let pixels) = CameraMattes.lookup(info(peak: 32, everywhere: false), orientation: 1) else {
            Issue.record("32 should be Found")
            return
        }
        #expect(pixels.levels[2 * width + 5] == 32)
        #expect(pixels.levels[0] == 7)
    }

    @Test("A matte in another pixel format, or whose bytes are short, can't be read")
    func damaged() {
        let good: [String: Any] = ["Width": 4, "Height": 2, "BytesPerRow": 4, "PixelFormat": CameraMattes.grayPixelFormat]
        func info(_ description: [String: Any], bytes: Int = 8) -> [CFString: Any] {
            [kCGImageAuxiliaryDataInfoDataDescription: description,
             kCGImageAuxiliaryDataInfoData: Data(repeating: 200, count: bytes)]
        }
        #expect(CameraMattes.lookup(info(good), orientation: 1).state == .found)
        var half = good
        half["PixelFormat"] = 0x4C30_3068
        #expect(CameraMattes.lookup(info(half), orientation: 1) == .unreadable(.unsupportedFormat(0x4C30_3068)))
        #expect(CameraMattes.lookup(info(good, bytes: 7), orientation: 1) == .unreadable(.damaged))
        var huge = good
        huge["Width"] = CameraMattes.maximumSide + 1
        huge["BytesPerRow"] = CameraMattes.maximumSide + 1
        #expect(CameraMattes.lookup(info(huge, bytes: 2 * (CameraMattes.maximumSide + 1)), orientation: 1)
                == .unreadable(.damaged))
        #expect(CameraMattes.lookup([:], orientation: 1) == .unreadable(.damaged))
    }

    @Test("A stride larger than the bytes, or one whose product overflows, can't be read and doesn't trap (code review C2)",
          arguments: [Int.max, 1 << 62, (Int.max / 2) + 1, 9])
    func strideOverflow(rowBytes: Int) {
        let description: [String: Any] = ["Width": 4, "Height": 3, "BytesPerRow": rowBytes,
                                          "PixelFormat": CameraMattes.grayPixelFormat]
        let info: [CFString: Any] = [kCGImageAuxiliaryDataInfoDataDescription: description,
                                     kCGImageAuxiliaryDataInfoData: Data(repeating: 200, count: 16)]
        // 9 fits the bytes (9 <= 16) but its last row doesn't (9 × 2 + 4 > 16).
        #expect(CameraMattes.lookup(info, orientation: 1) == .unreadable(.damaged))
    }

    @Test("The matte is turned as Core Image turns the photo for each EXIF orientation", arguments: 1...8)
    func orientation(_ orientation: Int) {
        // Asymmetric, so every turn and mirror gives a different array.
        let stored = MaskRaster.Pixels(width: 3, height: 2, levels: [10, 20, 30, 40, 50, 60])
        let turned = CameraMattes.oriented(stored, exifOrientation: orientation)
        let values = stored.levels.map { Float($0) }
        let image = CIImage(bitmapData: values.withUnsafeBytes { Data($0) }, bytesPerRow: 3 * 4,
                            size: CGSize(width: 3, height: 2), format: .Rf, colorSpace: nil)
            .oriented(forExifOrientation: Int32(orientation))
        let origin = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let expected = MaskReferenceTests.render(origin).map { UInt8($0.rounded()) }
        #expect(turned.width == Int(image.extent.width) && turned.height == Int(image.extent.height))
        #expect(turned.levels == expected, "orientation \(orientation)")
    }

    // MARK: The store

    @Test("The store reads a file once, reads it again when it is replaced in place, and never keeps a failure")
    func store() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "portrait.heic")
            let left = CameraMatteImages.Matte.region(CGRect(x: 0, y: 0, width: 0.5, height: 1), width: 40, height: 30)
            try CameraMatteImages.write(to: url, width: 160, height: 120, mattes: [.skin: left])
            let store = CameraMatteStore()
            guard case .found(let first) = store.lookup(url, kind: .skin) else {
                Issue.record("skin not found")
                return
            }
            #expect(store.heldBytes == 40 * 30)
            #expect(store.lookup(url, kind: .hair) == .absent)
            #expect(store.heldBytes == 40 * 30, "an absent matte holds no pixels")
            // Replaced in place (another size and date): read again, not the old matte.
            let right = CameraMatteImages.Matte.region(CGRect(x: 0.5, y: 0, width: 0.5, height: 1), width: 48, height: 36)
            try CameraMatteImages.write(to: url, width: 160, height: 120, mattes: [.skin: right])
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: url.path)
            guard case .found(let second) = store.lookup(url, kind: .skin) else {
                Issue.record("skin not found after the file changed")
                return
            }
            #expect(second.width == 48 && second != first)
            // Gone: unreadable, and nothing new is kept.
            try FileManager.default.removeItem(at: url)
            let held = store.heldBytes
            #expect(store.lookup(url, kind: .skin) == .unreadable(.fileUnreadable))
            #expect(store.heldBytes == held)
        }
    }

    @Test("The store keeps at most its byte capacity, the least recently used dropped first")
    func storeCapacity() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = CameraMatteStore(byteCapacity: 2 * 40 * 30)
            var urls: [URL] = []
            for index in 0..<3 {
                let url = root.appending(path: "p\(index).heic")
                try CameraMatteImages.write(to: url, width: 160, height: 120, seed: UInt64(index + 1),
                                            mattes: [.hair: .region(CGRect(x: 0, y: 0, width: 0.5, height: 1),
                                                                    width: 40, height: 30)])
                urls.append(url)
                _ = store.lookup(url, kind: .hair)
            }
            #expect(store.heldBytes == 2 * 40 * 30)
        }
    }

    @Test("The store keeps at most its entry capacity, Empty and Not in the photo included (code review C3)")
    func storeEntryCapacity() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = CameraMatteStore(entryCapacity: 7)
            var urls: [URL] = []
            for index in 0..<3 {
                // No mattes: all five kinds Not in the photo, no pixels, five keys each.
                let url = root.appending(path: "plain\(index).heic")
                try CameraMatteImages.write(to: url, width: 64, height: 48, seed: UInt64(index + 1), mattes: [:])
                urls.append(url)
                #expect(store.survey(url).values.allSatisfy { $0 == .absent })
                #expect(store.heldEntries <= 7)
            }
            #expect(store.heldEntries == 7)
            #expect(store.heldBytes == 0)
            // The most recent photo's five are the ones kept: read back from memory
            // (a cancelled survey reads nothing, so only kept entries come back).
            #expect(store.survey(urls[2], isCancelled: { true }).count == 5)
            #expect(store.survey(urls[0], isCancelled: { true }).isEmpty, "the oldest photo's entries were dropped")
        }
    }

    @Test("A cancelled survey reads nothing, or keeps nothing it read (code review C4)")
    func storeCancelled() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "portrait.heic")
            try CameraMatteImages.write(to: url, width: 160, height: 120,
                                        mattes: [.skin: .region(CGRect(x: 0, y: 0, width: 0.5, height: 1), width: 40, height: 30)])
            let store = CameraMatteStore()
            // Cancelled before the read: nothing read, nothing kept.
            #expect(store.survey(url, isCancelled: { true }).isEmpty)
            #expect(store.heldEntries == 0)
            // Cancelled while reading: what was read is returned (the caller drops it), nothing is kept.
            let asked = AskCount()
            let cancelledAfterTheRead: () -> Bool = {
                asked.count += 1
                return asked.count > 1
            }
            let read = store.survey(url, isCancelled: cancelledAfterTheRead)
            #expect(asked.count == 2)
            #expect(read[.skin]?.state == .found)
            #expect(store.heldEntries == 0 && store.heldBytes == 0)
            // Not cancelled: kept.
            _ = store.survey(url)
            #expect(store.heldEntries == 5 && store.heldBytes == 40 * 30)
        }
    }

    @Test("A master that goes away with its mattes in memory can't be read; back, it reads from memory (code review C1)")
    func storeFileGoesAway() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "portrait.heic")
            let away = root.appending(path: "elsewhere.heic")
            try CameraMatteImages.write(to: url, width: 160, height: 120,
                                        mattes: [.skin: .region(CGRect(x: 0, y: 0, width: 0.5, height: 1), width: 40, height: 30)])
            let store = CameraMatteStore()
            let opened = store.survey(url)
            #expect(opened[.skin]?.state == .found)
            // The volume goes away: every kind reads Can't be read (the editor's
            // second survey), even with the mattes still in memory.
            try FileManager.default.moveItem(at: url, to: away)
            let gone = store.survey(url)
            #expect(gone.count == CameraMatteKind.allCases.count)
            #expect(gone.values.allSatisfy { $0 == .unreadable(.fileUnreadable) })
            // It comes back (same size and date): the same mattes, from memory,
            // since a survey that may not read still finds them.
            try FileManager.default.moveItem(at: away, to: url)
            #expect(store.survey(url, isCancelled: { true }) == opened)
        }
    }
}

/// How many times a survey asked whether it was cancelled.
private final class AskCount {
    var count = 0
}
