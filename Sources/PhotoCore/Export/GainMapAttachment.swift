import Foundation

/// Attaches a gain map to a finished JPEG (issue #286, path B of spike
/// #311): the export's file is kept byte for byte, the Multi-Picture Format
/// index (and, in the ISO form, the ISO 21496-1 version marker) is inserted
/// as APP2 segments after its APP0 and APP1 segments, and the gain map
/// picture is appended after its end. So the base picture, its color profile
/// and every metadata block are those of the SDR export, and a viewer that
/// knows no gain maps reads the SDR export.
///
/// The gain map picture, its metadata and the segments come from a JPEG
/// Core Image wrote for the same picture with `.hdrImage` (`source`): Core
/// Image derives the gain map, this code only moves it. Which form the file
/// takes follows what Core Image wrote, never the system's version (R2,
/// ruling 17):
///
/// - **ISO 21496-1** (macOS 27.2.1): a version marker in the primary picture
///   and ISO metadata in the gain map picture. Both are carried over. The
///   picture may hold only that one ISO metadata segment (at most
///   `isoMetadataLimit` bytes; its binary content is not read), its color
///   profile, its restart-marker table and what codes its pixels (AC19: no
///   XMP, Exif, IPTC or anything else).
/// - **XMP only** (macOS 26.7.2): no ISO data at all, and the gain map
///   picture describes itself in XMP gain-map metadata. The index and the
///   picture are carried over and no marker is added. The picture may hold
///   only its XMP description (`GainMapXMP`, AC19), its color profile, its
///   restart-marker table and what codes its pixels.
///
/// In both forms the gain map picture may also hold Core Image's table of
/// its restart markers (an APP10 segment starting `AROT`, written for
/// pictures of 3,000,000 pixels or more on macOS 27.2.1; QA Q9), checked
/// entry by entry against the markers in its scan (`checkRestartTable`), and
/// Core Image's plain JFIF header as its first segment (`coreImageJFIF`,
/// written for pictures a few pixels across; RI-E4), and it must be one
/// baseline scan of coded data with restart markers only, ending the
/// picture. Anything else in the gain map picture refuses the source, so
/// the export fails rather than carry it (R8, R11).
///
/// Part of the ISO data without the rest, or neither ISO nor valid XMP,
/// refuses the source (PRD O4). The two inputs are read as untrusted: every
/// length and offset is checked against the data before it is used, and
/// anything unexpected throws rather than guesses.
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
    /// Larger than any ISO 21496-1 metadata segment (93 bytes as macOS 27.2.1
    /// writes it; the layout is a version header, flags, two headrooms and
    /// at most three channels of five rationals, about 150 bytes): a longer
    /// one could carry more than the gain map's parameters (code review C11).
    static let isoMetadataLimit = 256
    /// The payload that starts a color profile segment.
    static let iccIdentifier = Data("ICC_PROFILE\u{0}".utf8)
    /// The payload that starts Core Image's restart-marker table (APP10).
    static let restartTableIdentifier = Data("AROT".utf8)
    /// The payload that starts a JFIF segment (APP0).
    static let jfifIdentifier = Data("JFIF\u{0}".utf8)
    /// RI-E4: the whole APP0 segment Core Image writes first in a gain map
    /// picture a few pixels across (measured on macOS 27.2.1: 1 to 3 pixels
    /// wide, 1 pixel high, or a few pixels, seen up to 6 x 2, in sRGB and
    /// Display P3): JFIF version 1.02, density in dots per inch, 72 x 72, no
    /// thumbnail and nothing after those fields. A fixed header that says
    /// nothing about the photo; any other JFIF segment, or this one anywhere
    /// but straight after the start of the picture, is refused (AC19).
    static let coreImageJFIF = Data([0xFF, 0xE0, 0x00, 0x10]) + jfifIdentifier
        + Data([0x01, 0x02, 0x01, 0x00, 0x48, 0x00, 0x48, 0x00, 0x00])

    /// How the gain map is described in the file.
    enum Form: Equatable, Sendable {
        /// ISO 21496-1: a version marker in the primary picture, ISO metadata in the gain map picture.
        case iso
        /// No ISO 21496-1 data; XMP gain-map metadata in the gain map picture (ruling 17).
        case xmp
    }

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
/// (patched for the new file), the version marker segment (ISO form only)
/// and the gain map picture.
struct GainMapParts {
    /// The whole APP2 segment, marker included.
    var index: Data
    /// The whole APP2 segment, marker included; empty in the XMP form.
    var versionMarker: Data
    let form: GainMapAttachment.Form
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
        // Any ISO 21496-1 segment in the primary picture: the version marker, or something posing as it.
        let primaryISO = parsed.segments.filter { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: data) }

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
        let mapSegments: JPEGSegments
        do {
            mapSegments = try JPEGSegments(picture)
        } catch let error as JPEGSegments.Malformed {
            throw Failure.malformedSource("gain map picture: \(error.reason)")
        }
        let mapISO = mapSegments.segments.contains { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: picture) }

        if !primaryISO.isEmpty || mapISO {
            // ISO 21496-1: both halves, as before ruling 17.
            guard let marker = primaryISO.first, marker.range.count <= GainMapAttachment.isoMarkerLimit
            else { throw Failure.malformedSource("no ISO 21496-1 version marker") }
            // The gain map picture carries its own ISO 21496-1 metadata.
            guard mapISO else { throw Failure.malformedSource("gain map picture has no ISO 21496-1 metadata") }
            try Self.checkPicture(picture, mapSegments, form: .iso)
            versionMarker = Data(data[marker.range])
            form = .iso
        } else {
            // No ISO data at all: the picture's XMP must describe the gain map, and nothing else is in it.
            try Self.checkPicture(picture, mapSegments, form: .xmp)
            versionMarker = Data()
            form = .xmp
        }
        index = segment
        gainMap = picture
        bigEndian = reader.bigEndian
        entriesOffset = entries
    }

    /// AC19, R8: the gain map picture holds exactly one description of the
    /// gain map, of the file's form (the ISO 21496-1 metadata segment, or an
    /// XMP packet that describes the gain map and nothing else: `GainMapXMP`),
    /// its color profile, at most one table of its restart markers
    /// (`checkRestartTable`), Core Image's JFIF header as its first segment
    /// (`coreImageJFIF`, RI-E4), and the segments that code its pixels, then
    /// one scan that ends the picture (`JPEGScan`). Any other segment (XMP
    /// beside ISO data, Exif, IPTC, any other JFIF, another APPn, a comment,
    /// extended XMP, an index) or any marker after the scan's data but the
    /// end of the picture refuses it, so nothing about the photo can reach
    /// the export through it.
    private static func checkPicture(_ picture: Data, _ segments: JPEGSegments, form: GainMapAttachment.Form) throws {
        typealias Failure = GainMapAttachment.Failure
        let scan: JPEGScan
        do {
            scan = try JPEGScan(picture, scanStart: segments.scanStart)
        } catch let error as JPEGSegments.Malformed {
            throw Failure.malformedSource("gain map picture: \(error.reason)")
        }
        let description = form == .iso ? "its ISO 21496-1 metadata" : "its description"
        var descriptions = 0
        var restartTables = 0
        for segment in segments.segments {
            switch segment.marker {
            // Frame headers (SOFn), Huffman and arithmetic coding tables, quantization tables, restart interval.
            case 0xC0...0xC7, 0xC9...0xCF, 0xDB, 0xDD:
                continue
            case 0xE2 where segment.isAPP2(starting: GainMapAttachment.iccIdentifier, in: picture):
                continue
            case 0xE0 where segment.starts(with: GainMapAttachment.jfifIdentifier, in: picture):
                // RI-E4: Core Image's header, first after the start of the picture, byte for byte.
                let at = picture.startIndex + segment.range.lowerBound
                let bytes = picture[at..<picture.startIndex + segment.range.upperBound]
                guard segment.range.lowerBound == 2, bytes.elementsEqual(GainMapAttachment.coreImageJFIF) else {
                    // Built in steps for Xcode 26.3's type checker.
                    let shown: String = bytes.prefix(24).map { String(format: "%02x", $0) }.joined(separator: " ")
                    let more: String = bytes.count > 24 ? " …" : ""
                    let what: String = "\(segment.name(in: picture)) of \(bytes.count) bytes at byte \(segment.range.lowerBound)"
                    throw Failure.malformedSource("gain map picture holds a segment other than \(description): \(what), "
                                                  + "not the JFIF header Core Image writes first (bytes \(shown)\(more))")
                }
            case 0xEA where segment.starts(with: GainMapAttachment.restartTableIdentifier, in: picture):
                restartTables += 1
                guard restartTables == 1 else {
                    throw Failure.malformedSource("gain map picture holds more than one APP10 'AROT' segment")
                }
                try checkRestartTable(Data(picture[picture.startIndex + segment.payload.lowerBound
                                                  ..< picture.startIndex + segment.payload.upperBound]),
                                      scan: scan)
            case 0xE2 where form == .iso && segment.isAPP2(starting: GainMapAttachment.isoIdentifier, in: picture):
                descriptions += 1
                guard descriptions == 1 else {
                    throw Failure.malformedSource("gain map picture holds more than one ISO 21496-1 segment")
                }
                guard segment.range.count <= GainMapAttachment.isoMetadataLimit else {
                    throw Failure.malformedSource("gain map picture's ISO 21496-1 segment is \(segment.range.count) bytes, "
                                                  + "longer than its parameters take")
                }
            case 0xE1 where form == .xmp && segment.starts(with: GainMapXMP.identifier, in: picture):
                descriptions += 1
                guard descriptions == 1 else { throw Failure.malformedSource("gain map picture holds more than one XMP packet") }
                let packet = picture[picture.startIndex + segment.payload.lowerBound + GainMapXMP.identifier.count
                                     ..< picture.startIndex + segment.payload.upperBound]
                if case .failure(let refusal) = GainMapXMP.read(Data(packet)) {
                    throw Failure.malformedSource("gain map picture: \(refusal.reason)")
                }
            default:
                throw Failure.malformedSource("gain map picture holds a segment other than \(description): \(segment.name(in: picture))")
            }
        }
        // The ISO form found its metadata before coming here.
        guard descriptions == 1 else {
            throw Failure.malformedSource("neither ISO 21496-1 data nor XMP gain-map metadata")
        }
    }

    /// QA Q9: the restart-marker table Core Image writes in a gain map
    /// picture of 3,000,000 pixels or more (macOS 27.2.1), as its payload
    /// (after the segment's length). Measured on every size tried, from
    /// 2000 x 1500 to 14142 x 10607, portrait, odd and 1:48 sizes, sRGB and
    /// Display P3: `AROT`, two zero bytes, a big-endian 32-bit count, that
    /// many little-endian 32-bit offsets, then zeros (the segment padded to
    /// a multiple of 16 bytes). The count is the number of restart markers
    /// in the scan modulo 1024, and the offsets are those of the last that
    /// many markers, each measured from the first byte of the scan's coded
    /// data to the marker's FF, in order. Below 1,024 markers that is every
    /// marker; at 1,024 or more only those after the last multiple of 1,024
    /// (none at exactly 1,024).
    ///
    /// Accepted only when every entry is the offset of the marker it stands
    /// for (the last `count` markers, so a table that lists them all is
    /// accepted too), every byte after the entries is zero, and the payload
    /// is no longer than a table with an entry for every marker and one more
    /// plus 16 bytes of padding. So it holds nothing but where the picture's
    /// own markers are: no text and nothing about the photo (AC19). A
    /// refusal names the counts and the bytes, so a release that writes the
    /// table another way is explained by one log.
    static func checkRestartTable(_ payload: Data, scan: JPEGScan) throws {
        let bytes = [UInt8](payload)
        let markers = scan.restartCount, last = scan.lastRestarts
        func hex<S: Sequence>(_ values: S) -> String where S.Element == UInt8 {
            values.map { String(format: "%02x", $0) }.joined(separator: " ")
        }
        func refuse(_ why: String) -> GainMapAttachment.Failure {
            // Every marker's offset, or the first and last three (Xcode 26.3's type checker wants these steps).
            var shown: [String] = last.map { String($0) }
            if markers > 6 {
                let head: [String] = scan.firstRestarts.map { String($0) }, tail: [String] = last.suffix(3).map { String($0) }
                shown = head + ["…"] + tail
            }
            let places: String = shown.joined(separator: ", ")
            return .malformedSource("gain map picture's APP10 'AROT' \(why); payload \(bytes.count) bytes starting "
                                    + "\(hex(bytes.prefix(26))), \(markers) restart markers at [\(places)]")
        }
        /// The 32-bit integer at `at`, of either byte order (`at` + 4 is within `bytes`).
        func integer(at: Int, bigEndian: Bool) -> Int {
            var value = 0
            for index in 0..<4 {
                let byte = Int(bytes[at + (bigEndian ? index : 3 - index)])
                value = value << 8 | byte
            }
            return value
        }
        guard bytes.count >= 10, bytes.starts(with: GainMapAttachment.restartTableIdentifier), bytes[4] == 0, bytes[5] == 0
        else { throw refuse("has no table header") }
        let count = integer(at: 6, bigEndian: true)
        guard count <= markers else { throw refuse("counts \(count) entries, more than the scan's restart markers") }
        guard 10 + 4 * count <= bytes.count else { throw refuse("is shorter than its \(count) entries") }
        guard bytes.count <= 10 + 4 * (markers + 1) + 16 else {
            throw refuse("is longer than a table of the scan's restart markers")
        }
        // A payload holds at most 16,380 entries, fewer than the scan keeps (`JPEGScan.keptRestarts`).
        guard count <= last.count else { throw refuse("counts \(count) entries, more than a table holds") }
        let first = last.count - count
        for entry in 0..<count {
            let at = 10 + 4 * entry
            let value = integer(at: at, bigEndian: false)
            guard value == last[first + entry] else {
                throw refuse("entry \(entry) of \(count) is \(value) (bytes \(hex(bytes[at..<at + 4]))), "
                             + "but restart marker \(markers - count + entry) is at \(last[first + entry])")
            }
        }
        if let nonzero = bytes[(10 + 4 * count)...].firstIndex(where: { $0 != 0 }) {
            throw refuse("holds a byte other than zero after its \(count) entries, at offset \(nonzero): "
                         + hex(bytes[nonzero..<min(nonzero + 8, bytes.count)]))
        }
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
            marker == 0xE2 && starts(with: prefix, in: data)
        }

        /// Whether the payload starts with `prefix`.
        func starts(with prefix: Data, in data: Data) -> Bool {
            payload.count >= prefix.count
                && data[data.startIndex + payload.lowerBound..<data.startIndex + payload.lowerBound + prefix.count]
                    .elementsEqual(prefix)
        }

        /// The marker and, for an APPn segment, the identifier its payload
        /// starts with (printable ASCII up to the first NUL, at most 40
        /// characters), for a reason or a test's message: `APP1 'Exif'`.
        func name(in data: Data) -> String {
            let kind: String
            switch marker {
            case 0xE0...0xEF: kind = "APP\(marker - 0xE0)"
            case 0xFE: kind = "COM"
            default: return "FF" + String(marker, radix: 16, uppercase: true)
            }
            let start = data.startIndex + payload.lowerBound
            let bytes = data[start..<start + min(payload.count, 40)].prefix { $0 != 0 }
            let identifier = bytes.allSatisfy { (0x20...0x7E).contains($0) } ? String(decoding: bytes, as: UTF8.self) : "?"
            return "\(kind) '\(identifier)'"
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

/// The scan of a JPEG picture from its first start-of-scan marker
/// (`JPEGSegments.scanStart`) to its end (QA Q9): the coded data may hold
/// stuffed bytes (FF 00) and restart markers (FF D0 to FF D7), and must end
/// with the end-of-image marker as the picture's last two bytes. Any other
/// marker after the coded data (another scan, a table, an APPn, a comment)
/// refuses it, as does data that runs out first. Every index is checked
/// before it is read, and memory is bounded: only the first three and the
/// last `keptRestarts` restart markers' offsets are kept, whatever the scan
/// holds.
struct JPEGScan {
    /// More than a restart-marker table can list: an APP10 payload is at most
    /// 65,533 bytes, 16,380 entries after its 10-byte header.
    static let keptRestarts = 16_384

    /// Where the coded data starts: the byte after the start-of-scan segment.
    var dataStart = 0
    /// How many restart markers the scan holds.
    var restartCount = 0
    /// The offsets from `dataStart` (to each marker's FF), in order, of the
    /// last `keptRestarts` restart markers (all of them when there are no
    /// more).
    var lastRestarts: [Int] = []
    /// The offsets of the first three, for a refusal's message.
    var firstRestarts: [Int] = []

    init(_ data: Data, scanStart: Int) throws {
        defer {
            if lastRestarts.count > Self.keptRestarts { lastRestarts.removeFirst(lastRestarts.count - Self.keptRestarts) }
        }
        let bytes = [UInt8](data)
        guard scanStart >= 0, scanStart + 4 <= bytes.count, bytes[scanStart] == 0xFF, bytes[scanStart + 1] == 0xDA else {
            throw JPEGSegments.Malformed(reason: "no start-of-scan marker at byte \(scanStart)")
        }
        let length = Int(bytes[scanStart + 2]) << 8 | Int(bytes[scanStart + 3])
        guard length >= 2, scanStart + 2 + length <= bytes.count else {
            throw JPEGSegments.Malformed(reason: "start-of-scan segment at byte \(scanStart) runs past the end")
        }
        dataStart = scanStart + 2 + length
        var at = dataStart
        while at < bytes.count {
            guard bytes[at] == 0xFF else {
                at += 1
                continue
            }
            // Fill bytes: any number of FF before a marker.
            var next = at + 1
            while next < bytes.count, bytes[next] == 0xFF { next += 1 }
            guard next < bytes.count else { throw JPEGSegments.Malformed(reason: "scan ends inside a marker") }
            let marker = bytes[next]
            switch marker {
            case 0x00 where next == at + 1:
                at = next + 1
            case 0xD0...0xD7:
                let offset = next - 1 - dataStart
                restartCount += 1
                if firstRestarts.count < 3 { firstRestarts.append(offset) }
                lastRestarts.append(offset)
                // Trimmed in batches, so each offset is moved at most once.
                if lastRestarts.count >= 2 * Self.keptRestarts { lastRestarts.removeFirst(Self.keptRestarts) }
                at = next + 1
            case 0xD9 where next + 1 == bytes.count:
                return
            default:
                let shown = bytes[(next - 1)..<min(next + 7, bytes.count)].map { String(format: "%02x", $0) }.joined(separator: " ")
                throw JPEGSegments.Malformed(reason: "marker FF\(String(format: "%02X", marker)) at byte \(next - 1) "
                                             + "after the scan's coded data, where only restart markers and the end of "
                                             + "the picture may be (bytes \(shown))")
            }
        }
        throw JPEGSegments.Malformed(reason: "scan has no end-of-image marker")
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
