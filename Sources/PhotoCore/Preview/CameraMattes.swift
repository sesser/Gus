import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Synchronization

/// The mattes a camera recorded in a photo's file (issue #332, R1): the
/// portrait effects matte and the skin, hair, teeth and glasses segmentation
/// mattes an iPhone writes into a Portrait-mode HEIC (or JPEG) as auxiliary
/// images. Read with ImageIO only; the master is opened for reading and never
/// written.
///
/// Measured on macOS 27.2 with ten iPhone 17 Pro Portrait photos: each matte
/// is 8-bit gray (`L008`) at about a third of the photo's width (1512 x 2016
/// for a 4284 x 5712 photo), stored as the photo's pixels are, before its
/// EXIF orientation (the gain map's convention, `GainMap.oriented`). A JPEG
/// with mattes written by ImageIO reads through the same call.
///
/// A matte comes back as `MaskRaster.Pixels` turned as the photo is shown, so
/// it stretches over the mask frame as a detection's result does (R4).
public enum CameraMattes {
    /// The largest side read: a matte over it is damaged, and can't make the
    /// renderer hold gigabytes (the iPhone's are 2016).
    public static let maximumSide = 8192
    /// 'L008', the only format read.
    static let grayPixelFormat = Int(kCVPixelFormatType_OneComponent8)

    /// The auxiliary image type ImageIO stores each kind under.
    public static func auxiliaryType(_ kind: CameraMatteKind) -> CFString {
        switch kind {
        case .portrait: kCGImageAuxiliaryDataTypePortraitEffectsMatte
        case .skin: kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte
        case .hair: kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte
        case .teeth: kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte
        case .glasses: kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte
        }
    }

    /// One kind of `url`.
    public static func read(_ url: URL, kind: CameraMatteKind) -> CameraMatteLookup {
        survey(url, kinds: [kind])[kind] ?? .absent
    }

    /// Every kind in `kinds` from one opening of the file. A file that is not
    /// a HEIC or JPEG (a raw, a PNG, a video) has none, and is not opened.
    public static func survey(_ url: URL, kinds: [CameraMatteKind] = CameraMatteKind.allCases)
        -> [CameraMatteKind: CameraMatteLookup] {
        func all(_ lookup: CameraMatteLookup) -> [CameraMatteKind: CameraMatteLookup] {
            Dictionary(uniqueKeysWithValues: kinds.map { ($0, lookup) })
        }
        guard let fileKind = FileKind(pathExtension: url.pathExtension), fileKind == .heic || fileKind == .jpeg else {
            return all(.absent)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            return all(.unreadable(.fileUnreadable))
        }
        // By content as well as by name, as for gain maps: ImageIO also reads
        // auxiliary images from other containers a misnamed file could be.
        guard let type = CGImageSourceGetType(source) as String?, GainMap.eligibleTypes.contains(type) else {
            return all(.absent)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        var out: [CameraMatteKind: CameraMatteLookup] = [:]
        for kind in kinds {
            guard let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, auxiliaryType(kind)) as? [CFString: Any]
            else {
                out[kind] = .absent
                continue
            }
            out[kind] = lookup(info, orientation: orientation)
        }
        return out
    }

    /// A matte from ImageIO's description of it.
    static func lookup(_ info: [CFString: Any], orientation: Int) -> CameraMatteLookup {
        guard let description = info[kCGImageAuxiliaryDataInfoDataDescription] as? [String: Any],
              let data = info[kCGImageAuxiliaryDataInfoData] as? Data else { return .unreadable(.damaged) }
        func integer(_ key: String) -> Int? { (description[key] as? NSNumber)?.intValue }
        guard let format = integer("PixelFormat") else { return .unreadable(.damaged) }
        guard format == grayPixelFormat else { return .unreadable(.unsupportedFormat(format)) }
        // Sizes are checked before any arithmetic on them: a description's
        // stride is not trusted, and Swift traps on overflow (code review C2).
        guard let width = integer("Width"), let height = integer("Height"), let rowBytes = integer("BytesPerRow"),
              width > 0, height > 0, width <= maximumSide, height <= maximumSide,
              rowBytes >= width, rowBytes <= data.count else { return .unreadable(.damaged) }
        let (lastRow, overflows) = rowBytes.multipliedReportingOverflow(by: height - 1)
        guard !overflows, lastRow <= data.count - width else { return .unreadable(.damaged) }
        var levels = [UInt8](repeating: 0, count: width * height)
        var isSet = false
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for y in 0..<height {
                let row = base.advanced(by: y * rowBytes)
                for x in 0..<width {
                    let level = row[x]
                    levels[y * width + x] = level
                    if level > emptyLevel { isSet = true }
                }
            }
        }
        guard isSet else { return .empty }
        return .found(oriented(MaskRaster.Pixels(width: width, height: height, levels: levels), exifOrientation: orientation))
    }

    /// The highest level that counts as not set: a matte with no level above
    /// it is Empty (design §5 and ruling DQ-2: highest level 31 or less of
    /// 255), selects nothing and is left out of its mask (design §6). The
    /// owner's iPhone Portrait photos hold faint traces (peaks 3 to 25) where
    /// there are no teeth or glasses, and real mattes peak at 70 or more.
    public static let emptyLevel: UInt8 = 31

    /// `pixels`, stored as the photo's pixels are, turned and mirrored as an
    /// EXIF orientation (1 … 8) shows them; others leave it as stored.
    public static func oriented(_ pixels: MaskRaster.Pixels, exifOrientation orientation: Int) -> MaskRaster.Pixels {
        guard (2...8).contains(orientation) else { return pixels }
        let sw = pixels.width, sh = pixels.height
        let swaps = orientation >= 5
        let dw = swaps ? sh : sw, dh = swaps ? sw : sh
        var levels = [UInt8](repeating: 0, count: dw * dh)
        pixels.levels.withUnsafeBufferPointer { stored in
            for dy in 0..<dh {
                for dx in 0..<dw {
                    // Where the shown pixel (dx, dy) is stored (TIFF 6.0's orientation table).
                    let (sx, sy): (Int, Int) = switch orientation {
                    case 2: (sw - 1 - dx, dy)
                    case 3: (sw - 1 - dx, sh - 1 - dy)
                    case 4: (dx, sh - 1 - dy)
                    case 5: (dy, dx)
                    case 6: (dy, sh - 1 - dx)
                    case 7: (sw - 1 - dy, sh - 1 - dx)
                    default: (sw - 1 - dy, dx)
                    }
                    levels[dy * dw + dx] = stored[sy * sw + sx]
                }
            }
        }
        return MaskRaster.Pixels(width: dw, height: dh, levels: levels)
    }
}

/// What a photo's file holds for one camera matte kind.
public enum CameraMatteLookup: Sendable, Equatable {
    /// The matte, turned as the photo is shown, with some level set.
    case found(MaskRaster.Pixels)
    /// The file has the matte and none of it is set (no teeth showing).
    case empty
    /// The file does not carry it (any photo that is not an iPhone Portrait
    /// photo, a raw, an export).
    case absent
    /// The file can't be read now, or the matte is damaged.
    case unreadable(CameraMatteFailure)

    public var state: CameraMatteState {
        switch self {
        case .found: .found
        case .empty: .empty
        case .absent: .absent
        case .unreadable: .unreadable
        }
    }

    /// Whether the photo offers the kind: it is in the file and could be read.
    public var isOffered: Bool { state == .found || state == .empty }
}

/// The state a camera matte component's caption says (design §5).
public enum CameraMatteState: String, Sendable, Equatable, CaseIterable {
    case found, empty, absent, unreadable
}

/// Why a camera matte can't be read.
public enum CameraMatteFailure: Error, Sendable, Equatable {
    /// The original can't be opened (its volume went away) or is not an image ImageIO reads.
    case fileUnreadable
    /// The matte is in a pixel format this build doesn't read (its four-character code).
    case unsupportedFormat(Int)
    /// The matte's description or bytes don't hold together.
    case damaged
}

/// Camera mattes as renderers read them (issue #332): read from the master
/// on first use, then kept in memory, at most `byteCapacity` bytes of
/// pixels and `entryCapacity` entries (Empty and Not in the photo hold no
/// pixels, but each is a key), the least recently used dropped first. Keyed
/// by the file's path, size and modification date, so a file replaced in
/// place is read again.
///
/// `lookup` reads the file when the matte is not in memory, so it blocks:
/// renderers call it off the main actor while they build a graph, as
/// `MaskRasterStore.lookup`. A failed read is never remembered.
public final class CameraMatteStore: Sendable {
    /// The one store a process's renderers share: the mattes are the file's,
    /// whatever library or renderer asks.
    public static let shared = CameraMatteStore()

    /// About twenty iPhone mattes (3 MB each), four photos' worth.
    public static let defaultByteCapacity = 64 << 20
    /// About a hundred photos' five kinds. Bounds the memory of Empty and Not
    /// in the photo entries, which count no bytes, and the scan of `order`
    /// done under the lock (code review C3).
    public static let defaultEntryCapacity = 512

    public let byteCapacity: Int
    public let entryCapacity: Int

    struct Key: Hashable {
        var path: String
        var size: UInt64
        var modified: Date
        var kind: CameraMatteKind
    }

    private struct Cache {
        var entries: [Key: CameraMatteLookup] = [:]
        /// Keys, least recently used first.
        var order: [Key] = []
        var bytes = 0
    }
    private let cache = Mutex(Cache())

    public init(byteCapacity: Int = defaultByteCapacity, entryCapacity: Int = defaultEntryCapacity) {
        self.byteCapacity = byteCapacity
        self.entryCapacity = max(1, entryCapacity)
    }

    /// The matte of `kind` in `url`. Reads the file when it is not in memory.
    public func lookup(_ url: URL, kind: CameraMatteKind) -> CameraMatteLookup {
        survey(url, kinds: [kind])[kind] ?? .absent
    }

    /// Every kind of `url` (the editor's list when a photo opens, design §3),
    /// reading the file once for those not in memory.
    ///
    /// `isCancelled` is asked before the file is read and again before what
    /// was read is kept: a survey for a photo the person has already left
    /// reads nothing, or keeps nothing, so it can't evict the mattes of the
    /// photo on screen (code review C4). What it returns then is incomplete
    /// and only for a caller that drops it.
    public func survey(_ url: URL, kinds: [CameraMatteKind] = CameraMatteKind.allCases,
                       isCancelled: () -> Bool = { false }) -> [CameraMatteKind: CameraMatteLookup] {
        guard let stamp = Self.stamp(url) else {
            return Dictionary(uniqueKeysWithValues: kinds.map { ($0, .unreadable(.fileUnreadable)) })
        }
        func key(_ kind: CameraMatteKind) -> Key {
            Key(path: url.standardizedFileURL.path, size: stamp.size, modified: stamp.modified, kind: kind)
        }
        var out: [CameraMatteKind: CameraMatteLookup] = [:]
        for kind in kinds {
            if let cached = cached(key(kind)) { out[kind] = cached }
        }
        let missing = kinds.filter { out[$0] == nil }
        guard !missing.isEmpty, !isCancelled() else { return out }
        let read = CameraMattes.survey(url, kinds: missing)
        let keeps = !isCancelled()
        for (kind, lookup) in read {
            out[kind] = lookup
            if case .unreadable = lookup { continue }
            if keeps { insert(lookup, for: key(kind)) }
        }
        return out
    }

    /// Drops everything (tests).
    public func removeAll() {
        cache.withLock { $0 = Cache() }
    }

    /// Bytes of pixels held now (tests).
    var heldBytes: Int { cache.withLock { $0.bytes } }

    /// Entries held now, pixels or not (tests).
    var heldEntries: Int { cache.withLock { $0.entries.count } }

    private func cached(_ key: Key) -> CameraMatteLookup? {
        cache.withLock { cache in
            guard let entry = cache.entries[key] else { return nil }
            if let index = cache.order.firstIndex(of: key) {
                cache.order.remove(at: index)
                cache.order.append(key)
            }
            return entry
        }
    }

    private func insert(_ lookup: CameraMatteLookup, for key: Key) {
        let size = Self.bytes(lookup)
        guard size <= byteCapacity else { return }
        cache.withLock { cache in
            if let old = cache.entries.updateValue(lookup, forKey: key) {
                cache.bytes -= Self.bytes(old)
            } else {
                cache.order.append(key)
            }
            cache.bytes += size
            while cache.bytes > byteCapacity || cache.order.count > entryCapacity, !cache.order.isEmpty {
                let dropped = cache.order.removeFirst()
                if let entry = cache.entries.removeValue(forKey: dropped) { cache.bytes -= Self.bytes(entry) }
            }
        }
    }

    private static func bytes(_ lookup: CameraMatteLookup) -> Int {
        if case .found(let pixels) = lookup { return pixels.levels.count }
        return 0
    }

    /// The file's size and modification date, or nil when it can't be reached.
    private static func stamp(_ url: URL) -> (size: UInt64, modified: Date)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date else { return nil }
        return (size, modified)
    }
}
