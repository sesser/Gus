import Foundation

/// Attaches an ISO 21496-1 gain map to a finished JPEG (issue #286, path B
/// of spike #311): the export's file is kept byte for byte, two APP2
/// segments are inserted after its APP0 and APP1 segments (the
/// Multi-Picture Format index and the ISO 21496-1 version marker), and the
/// gain map picture is appended after its end. So the base picture, its
/// color profile and every metadata block are those of the SDR export, and
/// a viewer that knows no gain maps reads the SDR export.
///
/// The gain map picture, its metadata and the two segments come from a JPEG
/// Core Image wrote for the same picture with `.hdrImage` (`source`): Core
/// Image derives the gain map, this code only moves it. The two inputs are
/// read as untrusted: every length and offset is checked against the data
/// before it is used, and anything unexpected throws rather than guesses.
public enum GainMapAttachment {
    public enum Failure: Error, Equatable {
        /// The finished export is not a baseline JPEG this code can extend.
        case malformedBase(String)
        /// Core Image's file has no usable gain map picture or segments.
        case malformedSource(String)
        /// The result would not fit the 32-bit offsets of the index.
        case tooLarge
    }

    /// The payload that starts the Multi-Picture Format segment.
    static let mpfIdentifier = Data("MPF\u{0}".utf8)
    /// The payload that starts an ISO 21496-1 segment (the version marker in
    /// the primary picture, the gain map's metadata in the gain map picture).
    static let isoIdentifier = Data("urn:iso:std:iso:ts:21496:-1\u{0}".utf8)
    /// Larger than any version marker (34 bytes as Core Image writes it):
    /// a longer one is not the marker.
    static let isoMarkerLimit = 256

    /// `base` with the gain map of `source` attached.
    public static func attach(base: Data, from source: Data) throws -> Data {
        let parts = try GainMapParts(source)
        let baseSegments: JPEGSegments
        do {
            baseSegments = try JPEGSegments(base)
        } catch let error as JPEGSegments.Malformed {
            throw Failure.malformedBase(error.reason)
        }
        guard base.count >= 4, base[base.endIndex - 2] == 0xFF, base[base.endIndex - 1] == 0xD9 else {
            throw Failure.malformedBase("does not end with its end-of-image marker")
        }
        guard !baseSegments.segments.contains(where: { $0.isAPP2(starting: mpfIdentifier, in: base) }) else {
            throw Failure.malformedBase("already holds a Multi-Picture Format index")
        }
        // After JFIF (APP0), Exif and XMP (APP1), as the spike's files and Apple's place it.
        guard let next = baseSegments.segments.first(where: { $0.marker != 0xE0 && $0.marker != 0xE1 }) else {
            throw Failure.malformedBase("has no segment after its metadata")
        }
        let insertAt = next.range.lowerBound

        let total = base.count + parts.index.count + parts.versionMarker.count
        guard total + parts.gainMap.count <= Int(UInt32.max) else { throw Failure.tooLarge }
        // The index's offsets count from its TIFF header: marker, length and "MPF\0" before it.
        let tiffHeader = insertAt + 4 + mpfIdentifier.count
        var index = parts.index
        try parts.patch(&index, primarySize: UInt32(total), gainMapSize: UInt32(parts.gainMap.count),
                        gainMapOffset: UInt32(total - tiffHeader))

        var output = Data(capacity: total + parts.gainMap.count)
        output.append(base[base.startIndex..<base.startIndex + insertAt])
        output.append(index)
        output.append(parts.versionMarker)
        output.append(base[(base.startIndex + insertAt)...])
        output.append(parts.gainMap)
        return output
    }
}

/// What `GainMapAttachment` takes from Core Image's file: its index segment
/// (patched for the new file), the version marker segment and the gain map
/// picture.
struct GainMapParts {
    /// The whole APP2 segment, marker included.
    var index: Data
    /// The whole APP2 segment, marker included.
    var versionMarker: Data
    /// The gain map picture, from its start-of-image to its end-of-image marker.
    var gainMap: Data
    let bigEndian: Bool
    /// Where the two 16-byte entries start in `index`.
    let entriesOffset: Int

    init(_ source: Data) throws {
        typealias Failure = GainMapAttachment.Failure
        let data = Data(source) // indices from 0
        let parsed: JPEGSegments
        do {
            parsed = try JPEGSegments(data)
        } catch let error as JPEGSegments.Malformed {
            throw Failure.malformedSource(error.reason)
        }
        guard let mpf = parsed.segments.first(where: { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: data) })
        else { throw Failure.malformedSource("no Multi-Picture Format index") }
        guard let marker = parsed.segments.first(where: { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: data) }),
              marker.range.count <= GainMapAttachment.isoMarkerLimit
        else { throw Failure.malformedSource("no ISO 21496-1 version marker") }

        let segment = Data(data[mpf.range])
        // In the segment: FF E2, length, "MPF\0", then the TIFF header.
        let tiff = 4 + GainMapAttachment.mpfIdentifier.count
        var reader = ByteReader(segment)
        guard let order = reader.uint16(at: tiff) else { throw Failure.malformedSource("index too short") }
        switch order {
        case 0x4D4D: reader.bigEndian = true
        case 0x4949: reader.bigEndian = false
        default: throw Failure.malformedSource("index has no byte order")
        }
        guard reader.uint16(at: tiff + 2) == 0x002A, let ifdOffset = reader.uint32(at: tiff + 4),
              let ifd = Self.offset(tiff, ifdOffset, within: segment.count),
              let count = reader.uint16(at: ifd)
        else { throw Failure.malformedSource("index has no directory") }
        var images: UInt32?
        var entries: Int?
        for entry in 0..<Int(count) {
            let at = ifd + 2 + 12 * entry
            guard let tag = reader.uint16(at: at), let type = reader.uint16(at: at + 2),
                  let number = reader.uint32(at: at + 4), let value = reader.uint32(at: at + 8)
            else { throw Failure.malformedSource("index directory runs past its segment") }
            switch tag {
            case 0xB001 where type == 4 && number == 1: images = value
            case 0xB002 where type == 7: entries = number == 32 ? Self.offset(tiff, value, within: segment.count) : nil
            default: break
            }
        }
        guard images == 2, let entries, entries + 32 <= segment.count else {
            throw Failure.malformedSource("index does not list exactly two pictures")
        }
        guard let size = reader.uint32(at: entries + 16 + 4), let offset = reader.uint32(at: entries + 16 + 8),
              let start = Self.offset(mpf.range.lowerBound + tiff, offset, within: data.count),
              size >= 4, start + Int(size) <= data.count
        else { throw Failure.malformedSource("gain map picture lies outside the file") }
        let picture = Data(data[start..<start + Int(size)])
        guard picture[0] == 0xFF, picture[1] == 0xD8, picture[picture.count - 2] == 0xFF, picture[picture.count - 1] == 0xD9
        else { throw Failure.malformedSource("gain map picture is not a JPEG") }
        // The gain map picture carries its own ISO 21496-1 metadata.
        guard let mapSegments = try? JPEGSegments(picture),
              mapSegments.segments.contains(where: { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: picture) })
        else { throw Failure.malformedSource("gain map picture has no ISO 21496-1 metadata") }

        index = segment
        versionMarker = Data(data[marker.range])
        gainMap = picture
        bigEndian = reader.bigEndian
        entriesOffset = entries
    }

    /// `base + offset` when the result and 4 bytes after it lie within `limit`.
    private static func offset(_ base: Int, _ offset: UInt32, within limit: Int) -> Int? {
        let (sum, overflow) = base.addingReportingOverflow(Int(offset))
        guard !overflow, sum >= 0, sum + 4 <= limit else { return nil }
        return sum
    }

    /// Writes the primary picture's size and offset (0) and the gain map's
    /// size and offset into `index` (a copy of this index). Attributes and
    /// dependent-picture fields are kept as Core Image wrote them.
    func patch(_ index: inout Data, primarySize: UInt32, gainMapSize: UInt32, gainMapOffset: UInt32) throws {
        guard entriesOffset + 32 <= index.count else { throw GainMapAttachment.Failure.malformedSource("index changed") }
        func put(_ value: UInt32, at offset: Int) {
            let bytes = bigEndian ? withUnsafeBytes(of: value.bigEndian, Array.init)
                                  : withUnsafeBytes(of: value.littleEndian, Array.init)
            index.replaceSubrange(index.startIndex + offset..<index.startIndex + offset + 4, with: bytes)
        }
        put(primarySize, at: entriesOffset + 4)
        put(0, at: entriesOffset + 8)
        put(gainMapSize, at: entriesOffset + 16 + 4)
        put(gainMapOffset, at: entriesOffset + 16 + 8)
    }
}

/// The marker segments of a JPEG from its start-of-image marker up to its
/// first start-of-scan, each bounds-checked. Scan data is never walked, so
/// bytes inside it that look like markers are never misread (spike, trap 6).
struct JPEGSegments {
    struct Malformed: Error, Equatable {
        var reason: String
    }

    struct Segment: Equatable {
        /// The byte after FF (E0 for APP0).
        var marker: UInt8
        /// The whole segment: FF, the marker, the length and the payload.
        var range: Range<Int>
        /// The payload, after the two length bytes.
        var payload: Range<Int>

        func isAPP2(starting prefix: Data, in data: Data) -> Bool {
            marker == 0xE2 && payload.count >= prefix.count
                && data[data.startIndex + payload.lowerBound..<data.startIndex + payload.lowerBound + prefix.count]
                    .elementsEqual(prefix)
        }
    }

    /// In file order, offsets from the data's start.
    var segments: [Segment] = []
    /// Where the start-of-scan marker is.
    var scanStart = 0

    init(_ data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { throw Malformed(reason: "no start-of-image marker") }
        var at = 2
        while true {
            guard at < bytes.count, bytes[at] == 0xFF else { throw Malformed(reason: "no marker at byte \(at)") }
            // Fill bytes: any number of FF before a marker.
            while at + 1 < bytes.count, bytes[at + 1] == 0xFF { at += 1 }
            guard at + 1 < bytes.count else { throw Malformed(reason: "ends inside a marker") }
            let marker = bytes[at + 1]
            switch marker {
            case 0xDA:
                scanStart = at
                return
            case 0xD8, 0xD9, 0x01, 0xD0...0xD7, 0x00:
                throw Malformed(reason: "unexpected marker \(String(marker, radix: 16)) before the scan")
            default:
                guard at + 4 <= bytes.count else { throw Malformed(reason: "ends inside a segment length") }
                let length = Int(bytes[at + 2]) << 8 | Int(bytes[at + 3])
                guard length >= 2, at + 2 + length <= bytes.count else {
                    throw Malformed(reason: "segment at byte \(at) runs past the end")
                }
                segments.append(Segment(marker: marker, range: at..<at + 2 + length, payload: at + 4..<at + 2 + length))
                at += 2 + length
            }
        }
    }
}

/// Reads integers of the index's byte order, nil past the end.
private struct ByteReader {
    let data: [UInt8]
    var bigEndian = true

    init(_ data: Data) {
        self.data = [UInt8](data)
    }

    func uint16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        let (a, b) = (UInt16(data[offset]), UInt16(data[offset + 1]))
        return bigEndian ? a << 8 | b : b << 8 | a
    }

    func uint32(at offset: Int) -> UInt32? {
        guard let high = uint16(at: bigEndian ? offset : offset + 2),
              let low = uint16(at: bigEndian ? offset + 2 : offset) else { return nil }
        return UInt32(high) << 16 | UInt32(low)
    }
}
