import CoreImage
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #286, path B: the gain map attached to today's export by our own
/// code. The file keeps every byte of the SDR export, reads back with the gain
/// map in the form macOS wrote (ISO 21496-1, or XMP gain-map metadata only:
/// ruling 17), and every malformed input throws before anything is built
/// from it.
@Suite("HDR export: attaching the gain map (issue #286)", .enabled(if: HDRExportFidelityTests.isAvailable))
struct GainMapAttachmentTests {
    /// An SDR JPEG as the export writes it and Core Image's JPEG of the same
    /// picture with a gain map.
    static func inputs() throws -> (base: Data, source: Data) {
        let picture = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        let brighter = picture.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
        ])
        let context = CIContext(options: [.workingColorSpace: RenderEngine.workingColorSpace, .workingFormat: CIFormat.RGBAh])
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let base = try #require(context.jpegRepresentation(of: picture, colorSpace: space, options: [:]))
        // As the export asks: the HDR picture tagged with the headroom the file states.
        guard #available(macOS 26, *) else { throw CocoaError(.featureUnsupported) }
        let source = try #require(context.jpegRepresentation(of: picture, colorSpace: space,
                                                             options: [.hdrImage: brighter.settingContentHeadroom(2)]))
        return (base, source)
    }

    /// The form of gain map this macOS's Core Image writes, which every HDR
    /// export must take (AC2); nil when the attaching code refuses its file
    /// (`macOSForm` says why).
    static let macOSForm: GainMapAttachment.Form? = (try? inputs()).flatMap { try? GainMapParts($0.source).form }

    /// Every APPn and comment segment of a JPEG and of the gain map picture
    /// its index names, for a failure's message: one CI run then says what
    /// a release wrote.
    static func describe(_ data: Data) -> String {
        let data = Data(data)
        guard let primary = try? JPEGSegments(data) else { return "unparsable (\(data.count) bytes)" }
        func names(_ segments: JPEGSegments, _ data: Data) -> String {
            segments.segments.filter { (0xE0...0xEF).contains($0.marker) || $0.marker == 0xFE }
                .map { "\($0.name(in: data))(\($0.range.count))" }.joined(separator: ", ")
        }
        var text = "primary [\(names(primary, data))]"
        // The gain map picture: from the first start-of-image after the primary's scan, as Core Image places it.
        if let end = data.range(of: Data([0xFF, 0xD9, 0xFF, 0xD8]), in: primary.scanStart..<data.count) {
            let picture = Data(data[(end.lowerBound + 2)...])
            if let segments = try? JPEGSegments(picture) {
                text += ", gain map [\(names(segments, picture))]"
                if let xmp = segments.segments.first(where: { $0.starts(with: GainMapXMP.identifier, in: picture) }) {
                    let packet = picture[(xmp.payload.lowerBound + GainMapXMP.identifier.count)..<xmp.payload.upperBound]
                    text += ", XMP " + String(decoding: packet.prefix(2000), as: UTF8.self)
                }
            }
        }
        return text
    }

    @Test("AC2: Core Image's file is accepted, and where macOS 27 or later wrote it, it is the ISO 21496-1 form")
    func macOSFormIsAccepted() throws {
        let (_, source) = try Self.inputs()
        let form: GainMapAttachment.Form
        do {
            form = try GainMapParts(source).form
        } catch {
            Issue.record("Core Image's file is refused: \(error); \(Self.describe(source))")
            return
        }
        // AC2: on macOS 27.2.1, where ISO 21496-1 is written, a file without it fails.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            #expect(form == .iso, "\(Self.describe(source))")
        }
    }

    @Test("The SDR export's bytes are kept, the segments inserted and the gain map appended; it reads back as a gain-map photo")
    func attachesAndReadsBack() throws {
        let (base, source) = try Self.inputs()
        let file: Data, parts: GainMapParts
        do {
            file = try GainMapAttachment.attach(base: base, from: source)
            parts = try GainMapParts(source)
        } catch {
            Issue.record("\(error); \(Self.describe(source))")
            return
        }
        let segments = try JPEGSegments(base)
        let at = try #require(segments.segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let inserted = parts.index.count + parts.versionMarker.count
        #expect(file.prefix(at) == base.prefix(at))
        #expect(file[at + inserted..<at + inserted + base.count - at] == base[at...])
        #expect(file.suffix(parts.gainMap.count) == parts.gainMap)
        #expect(try GainMapParts(file).form == parts.form)

        let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        switch parts.form {
        case .iso: #expect(iso, "\(Self.describe(file))")
        case .xmp: #expect(iso || apple, "\(Self.describe(file))")
        }
        let expanded = try #require(CIImage(data: file, options: [.expandToHDR: true]))
        #expect(expanded.contentHeadroom > 1, "\(Self.describe(file))")
        // The index names the whole first picture and where the gain map starts.
        let index = try #require(try JPEGSegments(file).segments.first { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: file) })
        #expect(index.range.lowerBound == at)
    }

    @Test("Malformed inputs throw: no start, a truncated segment, no end, an index already there, a gain map outside the file")
    func malformedInputsThrow() throws {
        let (base, source) = try Self.inputs()
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: Data([0, 1, 2, 3]), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base.prefix(40), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base.dropLast(2), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base, from: base) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base, from: source.prefix(source.count / 2)) }
        // A base that already holds an index (an HDR file attached again).
        let once = try GainMapAttachment.attach(base: base, from: source)
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: once, from: source) }
        // A segment length that runs past the end.
        var long = base
        long[4] = 0xFF
        long[5] = 0xFF
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: long, from: source) }
        // Every truncation of the source either throws or yields a readable file, never a crash.
        let lengths = Array(stride(from: 0, to: source.count, by: max(1, source.count / 97)))
        var refused = 0
        for length in lengths {
            if try Self.refusedOrReadable(base: base, from: source.prefix(length), "truncated to \(length)") {
                refused += 1
            }
        }
        // The gain map picture ends the source, so every truncation cuts it short: all refused.
        #expect(refused == lengths.count)
    }

    @Test("Corrupt bytes in the gain map index are refused or give a file that still reads; never a read past the data (the same 300 every run)")
    func corruptedIndexIsRefused() throws {
        let (base, source) = try Self.inputs()
        let parsed = try JPEGSegments(source)
        let index = try #require(parsed.segments.first { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: source) })
        // Seeded, and positions and values taken straight from the generator's words (not
        // `random(in:using:)`, whose mapping may change between Swift releases): a failure
        // names the case, and the same case fails again.
        var generator = SplitMix64(seed: 286)
        var refused = 0
        for trial in 0..<300 {
            var corrupt = source
            let at = index.payload.lowerBound + Int(generator.next() % UInt64(index.payload.count))
            let value = UInt8(truncatingIfNeeded: generator.next())
            corrupt[at] = value
            if try Self.refusedOrReadable(base: base, from: corrupt, "trial \(trial): byte \(at) = \(value)") {
                refused += 1
            }
        }
        // Most bytes of the index are its offsets, sizes, counts and identifiers: some are refused.
        #expect(refused > 0)
    }

    /// True when attaching throws `GainMapAttachment.Failure`. Otherwise the
    /// result must keep the base's bytes around the inserted segments and
    /// read back through ImageIO as a picture; any other error fails.
    static func refusedOrReadable(base: Data, from source: Data, _ comment: String,
                                  sourceLocation: SourceLocation = #_sourceLocation) throws -> Bool {
        let file: Data
        do {
            file = try GainMapAttachment.attach(base: base, from: source)
        } catch is GainMapAttachment.Failure {
            return true
        }
        let at = try #require(try JPEGSegments(base).segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let inserted = try GainMapParts(source)
        let tail = at + inserted.index.count + inserted.versionMarker.count
        #expect(file.prefix(at) == base.prefix(at), "\(comment)", sourceLocation: sourceLocation)
        #expect(file[tail..<tail + base.count - at] == base[at...], "\(comment)", sourceLocation: sourceLocation)
        let read = CGImageSourceCreateWithData(file as CFData, nil)
        #expect(read.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } != nil, "\(comment): unreadable",
                sourceLocation: sourceLocation)
        return false
    }
}

/// Issue #286, ruling 17: the two forms of Core Image's file and every
/// refusal, built byte by byte, so they run on any macOS whatever form its
/// Core Image writes (macOS 27.2.1 writes ISO 21496-1, 26.7.2 XMP only).
@Suite("HDR export: the ISO and XMP-only forms of the gain map (issue #286, ruling 17)")
struct GainMapFormTests {
    // MARK: Building sources

    static func segment(_ marker: UInt8, _ payload: Data) -> Data {
        let length = payload.count + 2
        return Data([0xFF, marker, UInt8(length >> 8), UInt8(length & 0xFF)]) + payload
    }

    static func hex(_ text: String) -> Data {
        let digits = Array(text.filter(\.isHexDigit))
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }

    /// The version marker as macOS 27.2.1 writes it (34 bytes).
    static let isoMarker = segment(0xE2, GainMapAttachment.isoIdentifier + Data(count: 4))
    /// ISO 21496-1 metadata as macOS 27.2.1 writes it in the gain map picture.
    static let isoMetadata = segment(0xE2, GainMapAttachment.isoIdentifier + hex("""
        000000004000000000000000010000000100000001007e75f30080000000ffd1d3010000000000000100000001000029f140000000000029f140000000
        """))
    /// A color profile segment (a gray profile; the bytes are not read).
    static let profile: Data = {
        let icc = CGColorSpace(name: CGColorSpace.linearGray)?.copyICCData() as Data? ?? Data(count: 128)
        return segment(0xE2, GainMapAttachment.iccIdentifier + Data([1, 1]) + icc)
    }()

    /// The XMP packet macOS 26.7.2's Core Image wrote in the gain map
    /// picture of `GainMapAttachmentTests.inputs()` (CI run 46304172577),
    /// verbatim.
    static let macOS26Packet = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="XMP Core 6.0.0"> <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"> <rdf:Description rdf:about="" xmlns:apdi="http://ns.apple.com/pixeldatainfo/1.0/" xmlns:HDRToneMap="http://ns.adobe.com/hdr-gain-map/1.0/"> <apdi:NativeFormat>1278226488</apdi:NativeFormat> <apdi:AuxiliaryImageType>urn:com:apple:photo:2020:aux:hdrgainmap</apdi:AuxiliaryImageType> <apdi:StoredFormat>1278226488</apdi:StoredFormat> <HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax> <HDRToneMap:Version>1</HDRToneMap:Version> <HDRToneMap:OffsetHDR>0.000010</HDRToneMap:OffsetHDR> <HDRToneMap:Gamma>1.000000</HDRToneMap:Gamma> <HDRToneMap:OffsetSDR>0.000010</HDRToneMap:OffsetSDR> <HDRToneMap:BaseRenditionIsHDR>0</HDRToneMap:BaseRenditionIsHDR> <HDRToneMap:BaseHeadroom>0.000000</HDRToneMap:BaseHeadroom> <HDRToneMap:AlternateHeadroom>1.000000</HDRToneMap:AlternateHeadroom> <HDRToneMap:GainMapMin>0.987970</HDRToneMap:GainMapMin> </rdf:Description> </rdf:RDF> </x:xmpmeta>
        """

    static func xmp(_ packet: String) -> Data {
        segment(0xE1, GainMapXMP.identifier + Data(packet.utf8))
    }

    /// `macOS26Packet` with `old` replaced by `new` (which must be there).
    static func packet(replacing old: String, with new: String) -> String {
        precondition(macOS26Packet.contains(old), old)
        return macOS26Packet.replacingOccurrences(of: old, with: new)
    }

    /// A JPEG's segments up to its scan with every APPn and comment left out.
    static func bare(_ jpeg: Data) throws -> Data {
        let jpeg = Data(jpeg)
        let segments = try JPEGSegments(jpeg)
        var out = Data([0xFF, 0xD8])
        for segment in segments.segments where !(0xE0...0xEF).contains(segment.marker) && segment.marker != 0xFE {
            out.append(jpeg[segment.range])
        }
        out.append(jpeg[segments.scanStart...])
        return out
    }

    /// A one-channel JPEG of `width` × `height` at `level`, with no APPn or comment segment.
    static func grayPicture(width: Int = 64, height: Int = 48, level: UInt8 = 255) throws -> Data {
        let space = CGColorSpaceCreateDeviceGray()
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                             space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: CGFloat(level) / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return try bare(data as Data)
    }

    /// A gain map picture: `segments` after its start-of-image, then the pixels.
    static func gainMap(_ segments: [Data], pixels: Data) -> Data {
        Data([0xFF, 0xD8]) + segments.reduce(Data(), +) + pixels.dropFirst(2)
    }

    /// A Multi-Picture Format index as Core Image writes it (big-endian, two entries).
    static func index(primarySize: UInt32, gainMapSize: UInt32, gainMapOffset: UInt32) -> Data {
        var tiff = Data("MM".utf8) + [0x00, 0x2A, 0, 0, 0, 8]
        func u16(_ value: UInt16) { tiff.append(contentsOf: [UInt8(value >> 8), UInt8(value & 0xFF)]) }
        func u32(_ value: UInt32) { u16(UInt16(value >> 16)); u16(UInt16(value & 0xFFFF)) }
        u16(3)
        u16(0xB000); u16(7); u32(4); tiff.append(contentsOf: Array("0100".utf8))
        u16(0xB001); u16(4); u32(1); u32(2)
        u16(0xB002); u16(7); u32(32); u32(50)
        u32(0)
        u32(0x0003_0000); u32(primarySize); u32(0); u16(0); u16(0)
        u32(0); u32(gainMapSize); u32(gainMapOffset); u16(0); u16(0)
        return segment(0xE2, GainMapAttachment.mpfIdentifier + tiff)
    }

    /// A file shaped as Core Image writes one: `primary` with the index
    /// (and `marker`, when given) inserted after its APP0 and APP1 segments,
    /// then `gainMap`.
    static func source(primary: Data, marker: Data?, gainMap: Data) throws -> Data {
        let primary = Data(primary)
        let at = try #require(try JPEGSegments(primary).segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let marker = marker ?? Data()
        let placeholder = index(primarySize: 0, gainMapSize: 0, gainMapOffset: 0)
        let total = primary.count + placeholder.count + marker.count
        let tiffHeader = at + 4 + GainMapAttachment.mpfIdentifier.count
        let index = index(primarySize: UInt32(total), gainMapSize: UInt32(gainMap.count),
                          gainMapOffset: UInt32(total - tiffHeader))
        return primary.prefix(at) + index + marker + primary[at...] + gainMap
    }

    /// The SDR export stand-in, and a primary picture for the sources: an
    /// ImageIO JPEG with JFIF and Exif, no index.
    static func base() throws -> Data {
        let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.4, green: 0.5, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "base"],
        ] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// A source in the ISO form (`iso`) or the XMP-only form (`xmp`), as the two releases write them.
    static func source(_ form: GainMapAttachment.Form, pixels: Data? = nil) throws -> Data {
        let pixels = try pixels ?? grayPicture()
        switch form {
        case .iso: return try source(primary: base(), marker: isoMarker, gainMap: gainMap([isoMetadata, profile], pixels: pixels))
        case .xmp: return try source(primary: base(), marker: nil, gainMap: gainMap([xmp(macOS26Packet), profile], pixels: pixels))
        }
    }

    // MARK: Tests

    @Test("Ruling 17: both forms attach; the ISO form inserts the index and the marker, the XMP-only form the index alone",
          arguments: [GainMapAttachment.Form.iso, .xmp])
    func bothFormsAttach(_ form: GainMapAttachment.Form) throws {
        let base = try Self.base(), source = try Self.source(form)
        let parts = try GainMapParts(source)
        #expect(parts.form == form)
        #expect(parts.versionMarker == (form == .iso ? Self.isoMarker : Data()))
        let file = try GainMapAttachment.attach(base: base, from: source)
        let at = try #require(try JPEGSegments(base).segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let inserted = parts.index.count + parts.versionMarker.count
        #expect(file.count == base.count + inserted + parts.gainMap.count)
        #expect(file.prefix(at) == base.prefix(at))
        let index = try #require(try JPEGSegments(file).segments.first { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: file) })
        #expect(index.range == at..<at + parts.index.count)
        #expect(file[at + parts.index.count..<at + inserted] == parts.versionMarker)
        #expect(file[at + inserted..<at + inserted + base.count - at] == base[at...])
        #expect(file.suffix(parts.gainMap.count) == parts.gainMap)
        // The patched index leads to the appended picture, and the result is of the same form.
        let again = try GainMapParts(file)
        #expect(again.gainMap == parts.gainMap && again.form == form)
        // The XMP-only form holds no ISO 21496-1 data anywhere in its header segments.
        let primary = try JPEGSegments(file).segments
        let isoInPrimary = primary.contains { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: file) }
        let map = try JPEGSegments(parts.gainMap).segments
        let isoInMap = map.contains { $0.isAPP2(starting: GainMapAttachment.isoIdentifier, in: parts.gainMap) }
        #expect(isoInPrimary == (form == .iso) && isoInMap == (form == .iso))
        // AC19's test reads the XMP-only form's packet with ImageIO: macOS 26.7.2's packet passes it.
        if form == .xmp {
            let found = try #require(HDRExportJobTests.xmpProperties(Data(Self.macOS26Packet.utf8)))
            #expect(found.count == 12 && Set(found) == HDRExportJobTests.gainMapXMPProperties, "\(found)")
        }
    }

    @Test("Ruling 17: an attached XMP-only gain map reads back on this Mac as a gain-map photo with headroom above 1")
    func xmpFormReadsBack() throws {
        let file = try GainMapAttachment.attach(base: Self.base(), from: Self.source(.xmp))
        let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        #expect(iso || apple)
        guard #available(macOS 26, *) else { return }
        let expanded = try #require(CIImage(data: file, options: [.expandToHDR: true]))
        #expect(expanded.contentHeadroom > 1)
    }

    /// One source that must be refused, and why.
    struct Refused {
        var name: String
        var source: Data
    }

    static func refusals() throws -> [Refused] {
        let base = try Self.base(), pixels = try grayPicture()
        func xmpSource(_ segments: [Data]) throws -> Data {
            try source(primary: base, marker: nil, gainMap: gainMap(segments, pixels: pixels))
        }
        func packetSource(_ packet: String) throws -> Data { try xmpSource([xmp(packet), profile]) }
        let gainMapMax = "<HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax>"
        let description = #"<rdf:Description rdf:about="" "#
        let exif = segment(0xE1, Data("Exif\u{0}\u{0}".utf8) + Data("MM\u{0}*\u{0}\u{0}\u{0}\u{8}\u{0}\u{0}".utf8))
        return [
            // O4: part of the ISO data, or neither ISO nor XMP.
            Refused(name: "the version marker without ISO metadata",
                    source: try source(primary: base, marker: isoMarker, gainMap: gainMap([xmp(macOS26Packet), profile], pixels: pixels))),
            Refused(name: "ISO metadata without the version marker",
                    source: try source(primary: base, marker: nil, gainMap: gainMap([isoMetadata, profile], pixels: pixels))),
            Refused(name: "ISO metadata without the marker, beside XMP",
                    source: try source(primary: base, marker: nil, gainMap: gainMap([xmp(macOS26Packet), isoMetadata], pixels: pixels))),
            Refused(name: "a version marker too long to be one",
                    source: try source(primary: base, marker: segment(0xE2, GainMapAttachment.isoIdentifier + Data(count: 300)),
                                       gainMap: gainMap([isoMetadata], pixels: pixels))),
            Refused(name: "neither ISO nor XMP", source: try xmpSource([profile])),
            Refused(name: "no segment at all in the gain map picture", source: try xmpSource([])),
            // AC19: another segment in the gain map picture.
            Refused(name: "Exif beside the XMP", source: try xmpSource([xmp(macOS26Packet), exif])),
            Refused(name: "IPTC (APP13) beside the XMP",
                    source: try xmpSource([xmp(macOS26Packet), segment(0xED, Data("Photoshop 3.0\u{0}8BIM".utf8))])),
            Refused(name: "a comment beside the XMP", source: try xmpSource([xmp(macOS26Packet), segment(0xFE, Data("Pat Doe".utf8))])),
            Refused(name: "JFIF beside the XMP",
                    source: try xmpSource([segment(0xE0, Data("JFIF\u{0}\u{1}\u{1}\u{0}\u{0}\u{1}\u{0}\u{1}\u{0}\u{0}".utf8)), xmp(macOS26Packet)])),
            Refused(name: "an APP3 beside the XMP", source: try xmpSource([xmp(macOS26Packet), segment(0xE3, Data("Meta".utf8))])),
            Refused(name: "extended XMP beside the XMP",
                    source: try xmpSource([xmp(macOS26Packet),
                                           segment(0xE1, Data("http://ns.adobe.com/xmp/extension/\u{0}".utf8) + Data(count: 40))])),
            Refused(name: "two XMP packets", source: try xmpSource([xmp(macOS26Packet), xmp(macOS26Packet)])),
            Refused(name: "an index in the gain map picture",
                    source: try xmpSource([xmp(macOS26Packet), index(primarySize: 0, gainMapSize: 0, gainMapOffset: 0)])),
            // AC19: another property, namespace or construct in the XMP.
            Refused(name: "a property of another namespace",
                    source: try packetSource(packet(replacing: gainMapMax, with: gainMapMax
                        + #"<dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">Shore</dc:title>"#))),
            Refused(name: "another namespace declared, unused",
                    source: try packetSource(packet(replacing: description,
                                                    with: description + #"xmlns:dc="http://purl.org/dc/elements/1.1/" "#))),
            Refused(name: "another property of the gain map namespace",
                    source: try packetSource(packet(replacing: gainMapMax, with: gainMapMax + "<HDRToneMap:Note>Pat Doe</HDRToneMap:Note>"))),
            Refused(name: "another property as an attribute",
                    source: try packetSource(packet(replacing: description, with: description + #"HDRToneMap:Owner="Pat" "#))),
            Refused(name: "an attribute with no namespace",
                    source: try packetSource(packet(replacing: description, with: description + #"owner="Pat" "#))),
            Refused(name: "text in a number", source: try packetSource(packet(replacing: "0.999300", with: "Pat Doe"))),
            Refused(name: "text in a pixel format", source: try packetSource(packet(replacing: ">1278226488<", with: ">beach<"))),
            Refused(name: "text in the picture's type",
                    source: try packetSource(packet(replacing: "urn:com:apple:photo:2020:aux:hdrgainmap", with: "Probetown, Oregon"))),
            Refused(name: "a repeated property", source: try packetSource(packet(replacing: gainMapMax, with: gainMapMax + gainMapMax))),
            Refused(name: "no headroom",
                    source: try packetSource(packet(replacing: "<HDRToneMap:AlternateHeadroom>1.000000</HDRToneMap:AlternateHeadroom>",
                                                    with: ""))),
            Refused(name: "another resource described", source: try packetSource(packet(replacing: #"rdf:about="""#,
                                                                                         with: #"rdf:about="file:///Shore.jpg""#))),
            Refused(name: "a nested element in a value",
                    source: try packetSource(packet(replacing: "0.999300", with: "<HDRToneMap:Gamma>1</HDRToneMap:Gamma>"))),
            Refused(name: "a list for a single value",
                    source: try packetSource(packet(replacing: "<HDRToneMap:Version>1</HDRToneMap:Version>",
                                                    with: "<HDRToneMap:Version><rdf:Seq><rdf:li>1</rdf:li></rdf:Seq></HDRToneMap:Version>"))),
            Refused(name: "a list of four channels",
                    source: try packetSource(packet(replacing: gainMapMax, with: "<HDRToneMap:GainMapMax><rdf:Seq>"
                        + String(repeating: "<rdf:li>1</rdf:li>", count: 4) + "</rdf:Seq></HDRToneMap:GainMapMax>"))),
            Refused(name: "a comment", source: try packetSource(packet(replacing: gainMapMax, with: gainMapMax + "<!-- Pat Doe -->"))),
            Refused(name: "a document type with an entity",
                    source: try packetSource(#"<!DOCTYPE x:xmpmeta [<!ENTITY a "Pat">]>"# + macOS26Packet)),
            Refused(name: "an external entity",
                    source: try packetSource(#"<!DOCTYPE x:xmpmeta SYSTEM "file:///etc/passwd">"# + macOS26Packet)),
            Refused(name: "a processing instruction inside", source: try packetSource(packet(replacing: gainMapMax,
                                                                                               with: gainMapMax + "<?x Pat?>"))),
            Refused(name: "a CDATA section", source: try packetSource(packet(replacing: "0.999300", with: "<![CDATA[0.5]]>"))),
            Refused(name: "cut short", source: try packetSource(String(macOS26Packet.prefix(600)))),
            Refused(name: "not XML", source: try packetSource("Pat Doe")),
            Refused(name: "empty", source: try packetSource("")),
        ]
    }

    /// Why each of `refusals()` is refused: a part of the reason, so a source refused by accident fails.
    static let reasons: [String: String] = [
        "the version marker without ISO metadata": "gain map picture has no ISO 21496-1 metadata",
        "ISO metadata without the version marker": "no ISO 21496-1 version marker",
        "ISO metadata without the marker, beside XMP": "no ISO 21496-1 version marker",
        "a version marker too long to be one": "no ISO 21496-1 version marker",
        "neither ISO nor XMP": "neither ISO 21496-1 data nor XMP",
        "no segment at all in the gain map picture": "neither ISO 21496-1 data nor XMP",
        "Exif beside the XMP": "other than its description: APP1 'Exif'",
        "IPTC (APP13) beside the XMP": "other than its description: APP13",
        "a comment beside the XMP": "other than its description: COM",
        "JFIF beside the XMP": "other than its description: APP0",
        "an APP3 beside the XMP": "other than its description: APP3",
        "extended XMP beside the XMP": "other than its description: APP1 'http://ns.adobe.com/xmp/extension/'",
        "two XMP packets": "more than one XMP packet",
        "an index in the gain map picture": "other than its description: APP2 'MPF'",
        "a property of another namespace": "declares another namespace",
        "another namespace declared, unused": "declares another namespace",
        "another property of the gain map namespace": "XMP holds http://ns.adobe.com/hdr-gain-map/1.0/Note",
        "another property as an attribute": "XMP holds http://ns.adobe.com/hdr-gain-map/1.0/Owner",
        "an attribute with no namespace": "has no namespace",
        "text in a number": "GainMapMax is not a valid value",
        "text in a pixel format": "NativeFormat is not a valid value",
        "text in the picture's type": "AuxiliaryImageType is not a valid value",
        "a repeated property": "repeats GainMapMax",
        "no headroom": "lacks AlternateHeadroom",
        "another resource described": "describes another resource",
        "a nested element in a value": "value of GainMapMax holds",
        "a list for a single value": "value of Version holds",
        "a list of four channels": "more than three items",
        "a comment": "markup declaration",
        "a document type with an entity": "markup declaration",
        "an external entity": "markup declaration",
        "a processing instruction inside": "processing instruction",
        "a CDATA section": "markup declaration",
        "cut short": "not well-formed",
        "not XML": "not well-formed",
        "empty": "packet is empty",
    ]

    @Test("O4, AC19: partial ISO data, neither form, and anything but the gain map's own description in the XMP-only form are refused")
    func refusesEverythingElse() throws {
        let base = try Self.base()
        let refusals = try Self.refusals()
        #expect(Set(refusals.map(\.name)) == Set(Self.reasons.keys) && refusals.count == Self.reasons.count)
        for refused in refusals {
            do {
                _ = try GainMapAttachment.attach(base: base, from: refused.source)
                Issue.record("\(refused.name): accepted")
            } catch GainMapAttachment.Failure.malformedSource(let reason) {
                let expected = try #require(Self.reasons[refused.name], "\(refused.name)")
                #expect(reason.contains(expected), "\(refused.name): \(reason)")
            } catch {
                Issue.record("\(refused.name): \(error)")
            }
        }
    }

    @Test("AC19: what Core Image may write is accepted: the packet wrapper, values as attributes, three-channel lists, no profile")
    func acceptsTheGainMapsOwnDescription() throws {
        let base = try Self.base(), pixels = try Self.grayPicture()
        let gainMapMax = "<HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax>"
        let packets = [
            "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>" + Self.macOS26Packet + "<?xpacket end=\"w\"?>",
            Self.packet(replacing: gainMapMax, with: "").replacingOccurrences(
                of: #"rdf:about="" "#, with: #"rdf:about="" HDRToneMap:GainMapMax="1.5" "#),
            Self.packet(replacing: gainMapMax, with: "<HDRToneMap:GainMapMax> <rdf:Seq> <rdf:li>1.0</rdf:li> <rdf:li>0.9</rdf:li> <rdf:li>1e0</rdf:li> </rdf:Seq> </HDRToneMap:GainMapMax>"),
            Self.packet(replacing: "<HDRToneMap:BaseRenditionIsHDR>0</HDRToneMap:BaseRenditionIsHDR>", with: "<HDRToneMap:BaseRenditionIsHDR>False</HDRToneMap:BaseRenditionIsHDR>"),
        ]
        for packet in packets {
            let source = try Self.source(primary: base, marker: nil, gainMap: Self.gainMap([Self.xmp(packet)], pixels: pixels))
            #expect(throws: Never.self, "\(packet)") { _ = try GainMapAttachment.attach(base: base, from: source) }
        }
        let values = try GainMapXMP.read(Data(Self.packet(replacing: gainMapMax, with: "<HDRToneMap:GainMapMax><rdf:Seq><rdf:li>1</rdf:li><rdf:li>2</rdf:li></rdf:Seq></HDRToneMap:GainMapMax>").utf8)).get()
        #expect(values[GainMapXMP.Property(namespace: GainMapXMP.gainMapNamespace, name: "GainMapMax")] == "1,2")
        #expect(values.count == 12)
    }
}
