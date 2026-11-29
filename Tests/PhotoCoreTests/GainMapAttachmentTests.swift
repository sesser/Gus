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
                .map { segment -> String in
                    // An APP0's bytes (RI-E4: which JFIF header a release writes) and where it is.
                    guard segment.marker == 0xE0 else { return "\(segment.name(in: data))(\(segment.range.count))" }
                    let bytes = data[segment.range].prefix(32).map { String(format: "%02x", $0) }.joined(separator: " ")
                    return "\(segment.name(in: data))(\(segment.range.count) at \(segment.range.lowerBound): \(bytes))"
                }
                .joined(separator: ", ")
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

    /// QA Q9, Q10: an SDR JPEG and Core Image's `.hdrImage` JPEG, as the
    /// export asks for it, of a textured `width` × `height` picture brighter
    /// toward its center: real sizes, where Core Image writes what it
    /// doesn't for the small pictures above.
    static func inputs(width: Int, height: Int) throws -> (base: Data, source: Data) {
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let noise = try #require(CIFilter(name: "CIRandomGenerator")?.outputImage).cropped(to: frame)
        let picture = noise.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.2, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.2, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.2, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0.3, y: 0.35, z: 0.25, w: 1),
        ]).cropped(to: frame)
        let lift = try #require(CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: CGFloat(width) / 2, y: CGFloat(height) / 2), "inputRadius0": 0,
            "inputRadius1": CGFloat(max(width, height)) / 2,
            "inputColor0": CIColor(red: 3, green: 3, blue: 3), "inputColor1": CIColor(red: 1, green: 1, blue: 1),
        ])?.outputImage).cropped(to: frame)
        let brighter = picture.applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": lift]).cropped(to: frame)
        let context = CIContext(options: [.workingColorSpace: RenderEngine.workingColorSpace, .workingFormat: CIFormat.RGBAh])
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let base = try #require(context.jpegRepresentation(of: picture, colorSpace: space, options: [:]))
        guard #available(macOS 26, *) else { throw CocoaError(.featureUnsupported) }
        let source = try #require(context.jpegRepresentation(of: picture, colorSpace: space,
                                                             options: [.hdrImage: brighter.settingContentHeadroom(3)]))
        return (base, source)
    }

    /// `picture`, a gain map picture of `form`, described in the other form:
    /// its ISO 21496-1 segment replaced by macOS 26.7.2's XMP packet, or its
    /// XMP packet by macOS 27.2.1's ISO segment. Everything else, the
    /// restart-marker table and the scan included, is kept byte for byte.
    static func otherForm(of picture: Data, form: GainMapAttachment.Form) throws -> Data {
        let picture = Data(picture)
        let replacement = form == .iso ? GainMapFormTests.xmp(GainMapFormTests.macOS26CollapsedPacket) : GainMapFormTests.isoMetadata
        var out = Data()
        var at = 0
        for segment in try JPEGSegments(picture).segments where form == .iso
            ? segment.isAPP2(starting: GainMapAttachment.isoIdentifier, in: picture) : segment.marker == 0xE1 {
            out.append(picture[at..<segment.range.lowerBound])
            out.append(replacement)
            at = segment.range.upperBound
        }
        out.append(picture[at...])
        return out
    }

    /// A source in the form other than `parts.form`, with `parts`' gain map picture (`otherForm`).
    static func otherFormSource(_ parts: GainMapParts) throws -> Data {
        try GainMapFormTests.source(primary: GainMapFormTests.base(), marker: parts.form == .iso ? nil : GainMapFormTests.isoMarker,
                                    gainMap: otherForm(of: parts.gainMap, form: parts.form))
    }

    @Test("QA Q9, Q10: Core Image's file for a picture of real size (12 MP, an odd portrait, a tall one whose gain map has over 1,024 restart markers on macOS 27, checked there) is accepted with its gain map picture carried byte for byte, in the form this Mac writes and in the other",
          arguments: [(4032, 3024), (3025, 4033), (400, 8201)])
    func realSizesAttach(_ width: Int, _ height: Int) throws {
        let size = "\(width) x \(height)"
        let (base, source) = try Self.inputs(width: width, height: height)
        let parts: GainMapParts
        do {
            parts = try GainMapParts(source)
        } catch {
            Issue.record("\(size): Core Image's file is refused: \(error); \(Self.describe(source))")
            return
        }
        #expect(parts.form == Self.macOSForm, "\(size): \(Self.describe(source))")
        // Where macOS 27.2.1 writes its restart-marker table (3,000,000 pixels or more), it is there, so the
        // check of it runs here. Elsewhere the segments are in the message, for a log to say what was written.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            let tables = try JPEGSegments(parts.gainMap).segments.filter { $0.marker == 0xEA }
            #expect(tables.count == 1 && tables.allSatisfy { $0.starts(with: Data("AROT".utf8), in: parts.gainMap) },
                    "\(size): \(Self.describe(source))")
            // Code review C13: the tall case is the one whose table lists fewer markers than the scan holds.
            if height > 8192 { try Self.expectTableListsFewerThanTheScan(parts.gainMap, size) }
        }
        let file = try GainMapAttachment.attach(base: base, from: source)
        #expect(file.suffix(parts.gainMap.count) == parts.gainMap, "\(size)")
        let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        #expect(parts.form == .iso ? iso : iso || apple, "\(size): \(Self.describe(file))")
        #expect(try #require(CIImage(data: file, options: [.expandToHDR: true])).contentHeadroom > 1, "\(size)")
        // The other form's checks on the same real picture.
        let otherSource = try Self.otherFormSource(parts)
        do {
            let otherParts = try GainMapParts(otherSource)
            let otherFile = try GainMapAttachment.attach(base: base, from: otherSource)
            #expect(otherParts.form != parts.form && otherFile.suffix(otherParts.gainMap.count) == otherParts.gainMap, "\(size)")
        } catch {
            Issue.record("\(size), the other form: \(error)")
        }
    }

    /// Code review C13, for a gain map picture taller than 8,192 pixels as
    /// macOS 27.2.1 writes it: its scan holds more than 1,024 restart markers
    /// (counted by the tests' own walk, `GainMapFormTests.restartOffsets`) and
    /// its restart-marker table lists fewer than that, so the case of a table
    /// that doesn't list every marker runs on Core Image's real bytes. Called
    /// on macOS 27 or later only: what macOS 26 writes there is not measured.
    static func expectTableListsFewerThanTheScan(_ picture: Data, _ comment: String,
                                                 sourceLocation: SourceLocation = #_sourceLocation) throws {
        let picture = Data(picture)
        let markers = try GainMapFormTests.restartOffsets(picture).count
        #expect(markers > 1024, "\(comment): \(markers) restart markers", sourceLocation: sourceLocation)
        let table = try #require(try JPEGSegments(picture).segments.first {
            $0.marker == 0xEA && $0.starts(with: GainMapAttachment.restartTableIdentifier, in: picture)
        }, "\(comment): no restart-marker table", sourceLocation: sourceLocation)
        // After `AROT` and two zero bytes, the entries' count (big-endian).
        let count = picture[table.payload.lowerBound + 6..<table.payload.lowerBound + 10].reduce(0) { $0 << 8 | Int($1) }
        #expect(count < markers, "\(comment): the table lists \(count) of \(markers) markers", sourceLocation: sourceLocation)
    }

    @Test("RI-E4: Core Image's file for a picture a few pixels across is accepted with its gain map picture carried byte for byte, in the form this Mac writes and in the other, and reads back with a gain map and headroom above 1",
          arguments: [(1, 1), (3, 2), (2, 3), (3, 100), (5, 2), (2000, 1)])
    func tinySizesAttach(_ width: Int, _ height: Int) throws {
        let size = "\(width) x \(height)"
        let (base, source) = try Self.inputs(width: width, height: height)
        let parts: GainMapParts
        do {
            parts = try GainMapParts(source)
        } catch {
            Issue.record("\(size): Core Image's file is refused: \(error); \(Self.describe(source))")
            return
        }
        #expect(parts.form == Self.macOSForm, "\(size): \(Self.describe(source))")
        // macOS 27.2.1 writes its JFIF header first here, so the check of it runs. What another release
        // writes is in the message (the APP0's bytes), and it need not write the header at all.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            #expect(parts.gainMap.dropFirst(2).prefix(GainMapFormTests.coreImageJFIF.count) == GainMapFormTests.coreImageJFIF,
                    "\(size): \(Self.describe(source))")
        }
        let file = try GainMapAttachment.attach(base: base, from: source)
        #expect(file.suffix(parts.gainMap.count) == parts.gainMap, "\(size)")
        let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        #expect(parts.form == .iso ? iso : iso || apple, "\(size): \(Self.describe(file))")
        #expect(try #require(CIImage(data: file, options: [.expandToHDR: true])).contentHeadroom > 1, "\(size): \(Self.describe(file))")
        let otherSource = try Self.otherFormSource(parts)
        do {
            let otherParts = try GainMapParts(otherSource)
            let otherFile = try GainMapAttachment.attach(base: base, from: otherSource)
            #expect(otherParts.form != parts.form && otherFile.suffix(otherParts.gainMap.count) == otherParts.gainMap, "\(size)")
        } catch {
            Issue.record("\(size), the other form: \(error)")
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
    /// picture of `GainMapAttachmentTests.inputs()`, as CI run 46304172577
    /// printed it: whitespace collapsed (each run of spaces and line breaks
    /// printed as one space, the ends trimmed), 1,005 bytes. Not verbatim: the
    /// real packet is 1,158 bytes (its APP1 segment's length, 1,189, less
    /// the length bytes and the identifier). The real bytes were read by
    /// `GainMapXMP` first in CI run 46308386047 (macOS 26.7.2), which
    /// accepted them; their exact whitespace is not known here.
    static let macOS26CollapsedPacket = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="XMP Core 6.0.0"> <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"> <rdf:Description rdf:about="" xmlns:apdi="http://ns.apple.com/pixeldatainfo/1.0/" xmlns:HDRToneMap="http://ns.adobe.com/hdr-gain-map/1.0/"> <apdi:NativeFormat>1278226488</apdi:NativeFormat> <apdi:AuxiliaryImageType>urn:com:apple:photo:2020:aux:hdrgainmap</apdi:AuxiliaryImageType> <apdi:StoredFormat>1278226488</apdi:StoredFormat> <HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax> <HDRToneMap:Version>1</HDRToneMap:Version> <HDRToneMap:OffsetHDR>0.000010</HDRToneMap:OffsetHDR> <HDRToneMap:Gamma>1.000000</HDRToneMap:Gamma> <HDRToneMap:OffsetSDR>0.000010</HDRToneMap:OffsetSDR> <HDRToneMap:BaseRenditionIsHDR>0</HDRToneMap:BaseRenditionIsHDR> <HDRToneMap:BaseHeadroom>0.000000</HDRToneMap:BaseHeadroom> <HDRToneMap:AlternateHeadroom>1.000000</HDRToneMap:AlternateHeadroom> <HDRToneMap:GainMapMin>0.987970</HDRToneMap:GainMapMin> </rdf:Description> </rdf:RDF> </x:xmpmeta>
        """

    /// The same twelve properties as ImageIO serializes them on macOS
    /// 27.2.1 (`CGImageMetadataCreateXMPData` of `macOS26CollapsedPacket`,
    /// and the gain map picture of an Apple gain map ImageIO writes there):
    /// indented over several lines, ending with a line break, 1,156 bytes,
    /// byte for byte.
    static let macOS27IndentedPacket = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="XMP Core 6.0.0">
           <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
              <rdf:Description rdf:about=""
                    xmlns:apdi="http://ns.apple.com/pixeldatainfo/1.0/"
                    xmlns:HDRToneMap="http://ns.adobe.com/hdr-gain-map/1.0/">
                 <apdi:NativeFormat>1278226488</apdi:NativeFormat>
                 <apdi:AuxiliaryImageType>urn:com:apple:photo:2020:aux:hdrgainmap</apdi:AuxiliaryImageType>
                 <apdi:StoredFormat>1278226488</apdi:StoredFormat>
                 <HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax>
                 <HDRToneMap:Version>1</HDRToneMap:Version>
                 <HDRToneMap:OffsetHDR>0.000010</HDRToneMap:OffsetHDR>
                 <HDRToneMap:Gamma>1.000000</HDRToneMap:Gamma>
                 <HDRToneMap:OffsetSDR>0.000010</HDRToneMap:OffsetSDR>
                 <HDRToneMap:BaseRenditionIsHDR>0</HDRToneMap:BaseRenditionIsHDR>
                 <HDRToneMap:BaseHeadroom>0.000000</HDRToneMap:BaseHeadroom>
                 <HDRToneMap:AlternateHeadroom>1.000000</HDRToneMap:AlternateHeadroom>
                 <HDRToneMap:GainMapMin>0.987970</HDRToneMap:GainMapMin>
              </rdf:Description>
           </rdf:RDF>
        </x:xmpmeta>

        """

    static func xmp(_ packet: String) -> Data {
        xmp(bytes: Data(packet.utf8))
    }

    static func xmp(bytes packet: Data) -> Data {
        segment(0xE1, GainMapXMP.identifier + packet)
    }

    /// `macOS26CollapsedPacket` with `old` replaced by `new` (which must be there).
    static func packet(replacing old: String, with new: String) -> String {
        precondition(macOS26CollapsedPacket.contains(old), old)
        return macOS26CollapsedPacket.replacingOccurrences(of: old, with: new)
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
        case .xmp: return try source(primary: base(), marker: nil, gainMap: gainMap([xmp(macOS26CollapsedPacket), profile], pixels: pixels))
        }
    }

    // MARK: RI-E4: Core Image's JFIF header in a tiny gain map picture

    /// The APP0 segment macOS 27.2.1's Core Image writes first in a gain map
    /// picture a few pixels across, byte for byte as measured (RI-E4): JFIF
    /// 1.02, dots per inch, 72 x 72, no thumbnail. Written out here, so the
    /// tests don't take the product's word for it.
    static let coreImageJFIF = hex("FFE0 0010 4A464946 00 0102 01 0048 0048 00 00")

    /// An APP0 JFIF segment: version, units, densities and thumbnail as given, then `after`.
    static func jfif(version: UInt8 = 2, units: UInt8 = 1, density: UInt16 = 72, thumbnail: UInt8 = 0,
                     after: Data = Data()) -> Data {
        // Appended in steps for Xcode 26.3's type checker.
        let size: [UInt8] = [UInt8(density >> 8), UInt8(density & 0xFF)]
        var payload = GainMapAttachment.jfifIdentifier
        payload.append(contentsOf: [1, version, units])
        payload.append(contentsOf: size)
        payload.append(contentsOf: size)
        payload.append(contentsOf: [thumbnail, thumbnail])
        payload.append(Data(count: 3 * Int(thumbnail) * Int(thumbnail)))
        payload.append(after)
        return segment(0xE0, payload)
    }

    // MARK: QA Q9: Core Image's restart-marker table

    /// The restart markers of a JPEG's first scan, each as the offset of its
    /// FF from the first byte of the scan's coded data. A walk of its own, so
    /// the tests don't take the product's word for where they are.
    static func restartOffsets(_ jpeg: Data) throws -> [Int] {
        let bytes = [UInt8](jpeg)
        let scan = try JPEGSegments(Data(bytes)).scanStart
        let start = scan + 2 + (Int(bytes[scan + 2]) << 8 | Int(bytes[scan + 3]))
        var offsets: [Int] = []
        var at = start
        while at + 1 < bytes.count {
            if bytes[at] == 0xFF, (0xD0...0xD7).contains(bytes[at + 1]) { offsets.append(at - start) }
            at += bytes[at] == 0xFF ? 2 : 1
        }
        return offsets
    }

    /// The payload of Core Image's restart-marker table for `pixels` as
    /// macOS 27.2.1 writes it in a gain map picture of 3,000,000 pixels or
    /// more (QA Q9; measured from 2000 x 1500 to 14142 x 10607): `AROT`, two
    /// zero bytes, the number of markers modulo 1,024 (big-endian), the
    /// offsets of the last that many markers (little-endian), then zeros so
    /// the segment is a multiple of 16 bytes. `count` lists another number
    /// of the last markers.
    static func restartTablePayload(for pixels: Data, count: Int? = nil) throws -> Data {
        let offsets = try restartOffsets(pixels)
        let count = count ?? offsets.count % 1024
        func big(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) } }
        func little(_ value: Int) -> [UInt8] { [0, 8, 16, 24].map { UInt8(truncatingIfNeeded: value >> $0) } }
        var payload = Data("AROT".utf8) + [0, 0] + big(count)
        for offset in offsets.suffix(count) { payload.append(contentsOf: little(offset)) }
        let size = (14 + 4 * offsets.count + 15) / 16 * 16
        return payload + Data(count: max(0, size - 4 - payload.count))
    }

    static func restartTable(for pixels: Data, count: Int? = nil) throws -> Data {
        segment(0xEA, try restartTablePayload(for: pixels, count: count))
    }

    /// `pixels` (a JPEG ending with its end-of-image marker) with `inserted`
    /// between its scan's coded data and that marker.
    static func afterTheScan(_ pixels: Data, _ inserted: Data) -> Data {
        pixels.dropLast(2) + inserted + [0xFF, 0xD9]
    }

    /// A gray picture whose scan has 1,049 restart markers, one per row of
    /// blocks: Core Image's table then lists only the last 25.
    static func tallPicture(height: Int = 8400) throws -> Data {
        try grayPicture(width: 16, height: height)
    }

    // MARK: Tests

    @Test("QA Q9: Core Image's restart-marker table is accepted in both forms and carried byte for byte: below 1,024 markers, at exactly 1,024 (an empty table), above (the last markers), and a table listing every marker",
          arguments: [GainMapAttachment.Form.iso, .xmp])
    func restartTableIsAccepted(_ form: GainMapAttachment.Form) throws {
        let base = try Self.base()
        let small = try Self.grayPicture(), tall = try Self.tallPicture(), exact = try Self.tallPicture(height: 8193)
        #expect(try Self.restartOffsets(small).count == 5)
        #expect(try Self.restartOffsets(tall).count == 1049)
        #expect(try Self.restartOffsets(exact).count == 1024)
        let cases: [(name: String, pixels: Data, table: Data)] = [
            ("5 markers", small, try Self.restartTable(for: small)),
            ("1,049 markers, the last 25 listed", tall, try Self.restartTable(for: tall)),
            ("1,024 markers, none listed", exact, try Self.restartTable(for: exact)),
            ("1,049 markers, all listed", tall, try Self.restartTable(for: tall, count: 1049)),
        ]
        #expect(Self.restartTableSegmentsAreAsMeasured(cases.map(\.table)))
        for (name, pixels, table) in cases {
            let description = form == .iso ? Self.isoMetadata : Self.xmp(Self.macOS26CollapsedPacket)
            let picture = Self.gainMap([description, Self.profile, table], pixels: pixels)
            let source = try Self.source(primary: base, marker: form == .iso ? Self.isoMarker : nil, gainMap: picture)
            do {
                let file = try GainMapAttachment.attach(base: base, from: source)
                #expect(file.suffix(picture.count) == picture, "\(name)")
                #expect(try GainMapParts(file).form == form, "\(name)")
            } catch {
                Issue.record("\(name): \(error)")
            }
        }
    }

    /// The tables built above have the measured layout: the segment a
    /// multiple of 16 bytes, `AROT` and two zero bytes first.
    static func restartTableSegmentsAreAsMeasured(_ tables: [Data]) -> Bool {
        tables.allSatisfy { table in
            table.count % 16 == 0 && table.prefix(2) == Data([0xFF, 0xEA]) && table.dropFirst(4).prefix(6) == Data("AROT\u{0}\u{0}".utf8)
        }
    }

    @Test("QA Q9: the scan's walk keeps a bounded number of restart offsets however many markers it holds, and the table is checked against the last ones")
    func scanWalkIsBounded() throws {
        // A scan of 40,000 restart markers, three coded bytes and a stuffed FF before each: far more than
        // any picture of Core Image's, and more than twice what the walk keeps.
        let markers = 40_000
        var scan = Data([0xFF, 0xD8]) + Self.hex("FFDA 0008 01 01 00 00 3F 00")
        let dataStart = scan.count
        var offsets: [Int] = []
        for marker in 0..<markers {
            scan.append(contentsOf: [0x12, 0xFF, 0x00, 0x34])
            offsets.append(scan.count - dataStart)
            scan.append(contentsOf: [0xFF, 0xD0 + UInt8(marker % 8)])
        }
        scan.append(contentsOf: [0x56, 0xFF, 0xD9])
        let walked = try JPEGScan(scan, scanStart: 2)
        #expect(walked.dataStart == dataStart && walked.restartCount == markers)
        #expect(walked.firstRestarts == Array(offsets.prefix(3)))
        #expect(walked.lastRestarts == Array(offsets.suffix(JPEGScan.keptRestarts)))
        // Core Image's layout (40,000 modulo 1,024 = 64 entries) is accepted, an entry off by one is not.
        var payload = Data("AROT".utf8) + [0, 0, 0, 0, 0, 64]
        for offset in offsets.suffix(64) { payload.append(contentsOf: (0..<4).map { UInt8(truncatingIfNeeded: offset >> (8 * $0)) }) }
        #expect(throws: Never.self) { try GainMapParts.checkRestartTable(payload, scan: walked) }
        var wrong = payload
        wrong[10] &+= 1
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapParts.checkRestartTable(wrong, scan: walked) }
        // A count no payload can hold is refused as longer than the payload, before any entry is read.
        var huge = payload
        huge.replaceSubrange(6..<10, with: [0, 0, 0x9C, 0x40])
        #expect(throws: GainMapAttachment.Failure.malformedSource(
            "gain map picture's APP10 'AROT' is shorter than its 40000 entries; payload 266 bytes starting "
                + Array(huge.prefix(26)).map { String(format: "%02x", $0) }.joined(separator: " ")
                + ", 40000 restart markers at [\(offsets[0]), \(offsets[1]), \(offsets[2]), …, "
                + "\(offsets[markers - 3]), \(offsets[markers - 2]), \(offsets[markers - 1])]")) {
            try GainMapParts.checkRestartTable(huge, scan: walked)
        }
    }

    @Test("RI-E4: Core Image's JFIF header first in the gain map picture is accepted in both forms, carried byte for byte, and the file reads back with a gain map and headroom above 1",
          arguments: [GainMapAttachment.Form.iso, .xmp])
    func coreImageJFIFHeaderIsAccepted(_ form: GainMapAttachment.Form) throws {
        #expect(Self.coreImageJFIF.count == 18 && Self.jfif() == Self.coreImageJFIF)
        #expect(GainMapAttachment.coreImageJFIF == Self.coreImageJFIF)
        let base = try Self.base(), pixels = try Self.grayPicture()
        let description = form == .iso ? Self.isoMetadata : Self.xmp(Self.macOS26CollapsedPacket)
        // As Core Image orders a tiny gain map picture's segments: JFIF, the description, the profile.
        let table = try Self.restartTable(for: pixels)
        let cases: [(name: String, segments: [Data])] = [
            ("with a profile", [Self.coreImageJFIF, description, Self.profile]),
            ("with a profile and a restart table", [Self.coreImageJFIF, description, Self.profile, table]),
        ]
        for (name, segments) in cases {
            let picture = Self.gainMap(segments, pixels: pixels)
            let source = try Self.source(primary: base, marker: form == .iso ? Self.isoMarker : nil, gainMap: picture)
            let file: Data
            do {
                file = try GainMapAttachment.attach(base: base, from: source)
            } catch {
                Issue.record("\(name): \(error)")
                continue
            }
            #expect(file.suffix(picture.count) == picture, "\(name)")
            #expect(try GainMapParts(file).form == form, "\(name)")
            let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
            let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
            #expect(form == .iso ? iso : iso || apple, "\(name): \(GainMapAttachmentTests.describe(file))")
            guard #available(macOS 26, *) else { continue }
            #expect(try #require(CIImage(data: file, options: [.expandToHDR: true])).contentHeadroom > 1, "\(name)")
        }
    }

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
            let found = try #require(HDRExportJobTests.xmpProperties(Data(Self.macOS26CollapsedPacket.utf8)))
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
        func bytesSource(_ packet: Data) throws -> Data { try xmpSource([xmp(bytes: packet), profile]) }
        func isoSource(_ segments: [Data]) throws -> Data {
            try source(primary: base, marker: isoMarker, gainMap: gainMap(segments, pixels: pixels))
        }
        let begin = "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>"
        let end = "<?xpacket end=\"w\"?>"
        let toolkit = #"x:xmptk="XMP Core 6.0.0""#
        let probeDTD = #"<!DOCTYPE x:xmpmeta SYSTEM "http://127.0.0.1:9/x.dtd">"#
        let gainMapMax = "<HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax>"
        let description = #"<rdf:Description rdf:about="" "#
        let exif = segment(0xE1, Data("Exif\u{0}\u{0}".utf8) + Data("MM\u{0}*\u{0}\u{0}\u{0}\u{8}\u{0}\u{0}".utf8))
        return [
            // O4: part of the ISO data, or neither ISO nor XMP.
            Refused(name: "the version marker without ISO metadata",
                    source: try source(primary: base, marker: isoMarker, gainMap: gainMap([xmp(macOS26CollapsedPacket), profile], pixels: pixels))),
            Refused(name: "ISO metadata without the version marker",
                    source: try source(primary: base, marker: nil, gainMap: gainMap([isoMetadata, profile], pixels: pixels))),
            Refused(name: "ISO metadata without the marker, beside XMP",
                    source: try source(primary: base, marker: nil, gainMap: gainMap([xmp(macOS26CollapsedPacket), isoMetadata], pixels: pixels))),
            Refused(name: "a version marker too long to be one",
                    source: try source(primary: base, marker: segment(0xE2, GainMapAttachment.isoIdentifier + Data(count: 300)),
                                       gainMap: gainMap([isoMetadata], pixels: pixels))),
            Refused(name: "neither ISO nor XMP", source: try xmpSource([profile])),
            Refused(name: "no segment at all in the gain map picture", source: try xmpSource([])),
            // AC19: another segment in the gain map picture.
            Refused(name: "Exif beside the XMP", source: try xmpSource([xmp(macOS26CollapsedPacket), exif])),
            Refused(name: "IPTC (APP13) beside the XMP",
                    source: try xmpSource([xmp(macOS26CollapsedPacket), segment(0xED, Data("Photoshop 3.0\u{0}8BIM".utf8))])),
            Refused(name: "a comment beside the XMP", source: try xmpSource([xmp(macOS26CollapsedPacket), segment(0xFE, Data("Pat Doe".utf8))])),
            Refused(name: "JFIF beside the XMP",
                    source: try xmpSource([segment(0xE0, Data("JFIF\u{0}\u{1}\u{1}\u{0}\u{0}\u{1}\u{0}\u{1}\u{0}\u{0}".utf8)), xmp(macOS26CollapsedPacket)])),
            Refused(name: "an APP3 beside the XMP", source: try xmpSource([xmp(macOS26CollapsedPacket), segment(0xE3, Data("Meta".utf8))])),
            Refused(name: "extended XMP beside the XMP",
                    source: try xmpSource([xmp(macOS26CollapsedPacket),
                                           segment(0xE1, Data("http://ns.adobe.com/xmp/extension/\u{0}".utf8) + Data(count: 40))])),
            Refused(name: "two XMP packets", source: try xmpSource([xmp(macOS26CollapsedPacket), xmp(macOS26CollapsedPacket)])),
            Refused(name: "an index in the gain map picture",
                    source: try xmpSource([xmp(macOS26CollapsedPacket), index(primarySize: 0, gainMapSize: 0, gainMapOffset: 0)])),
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
                    source: try packetSource(#"<!DOCTYPE x:xmpmeta [<!ENTITY a "Pat">]>"# + macOS26CollapsedPacket)),
            Refused(name: "an external entity",
                    source: try packetSource(#"<!DOCTYPE x:xmpmeta SYSTEM "file:///etc/passwd">"# + macOS26CollapsedPacket)),
            Refused(name: "a processing instruction inside", source: try packetSource(packet(replacing: gainMapMax,
                                                                                               with: gainMapMax + "<?x Pat?>"))),
            Refused(name: "a CDATA section", source: try packetSource(packet(replacing: "0.999300", with: "<![CDATA[0.5]]>"))),
            Refused(name: "cut short", source: try packetSource(String(macOS26CollapsedPacket.prefix(600)))),
            Refused(name: "not XML", source: try packetSource("Pat Doe")),
            Refused(name: "empty", source: try packetSource("")),
            // Code review C9: the packet wrapper, the toolkit name and the encoding carry no text.
            Refused(name: "a wrapper id that is not the standard one",
                    source: try packetSource("<?xpacket begin=\"\u{FEFF}\" id=\"Pat Doe Probetown\"?>" + macOS26CollapsedPacket + end)),
            Refused(name: "text after the wrapper's end",
                    source: try packetSource(begin + macOS26CollapsedPacket + "<?xpacket end=\"w\" Shore beach?>")),
            Refused(name: "a wrapper begin with another attribute",
                    source: try packetSource("<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\" note=\"Pat\"?>" + macOS26CollapsedPacket)),
            Refused(name: "two wrapper begins", source: try packetSource(begin + begin + macOS26CollapsedPacket + end)),
            Refused(name: "a wrapper end before the XMP", source: try packetSource(end + macOS26CollapsedPacket)),
            Refused(name: "a wrapper begin after the XMP", source: try packetSource(macOS26CollapsedPacket + begin)),
            Refused(name: "a toolkit name with text",
                    source: try packetSource(packet(replacing: toolkit, with: #"x:xmptk="Pat Doe, Probetown""#))),
            Refused(name: "a toolkit name with a word in its version",
                    source: try packetSource(packet(replacing: toolkit, with: #"x:xmptk="XMP Core Shore""#))),
            Refused(name: "UTF-16 with a byte order mark and a document type",
                    source: try bytesSource(try #require((probeDTD + macOS26CollapsedPacket).data(using: .utf16)))),
            Refused(name: "UTF-16 without a byte order mark",
                    source: try bytesSource(try #require((probeDTD + macOS26CollapsedPacket).data(using: .utf16BigEndian)))),
            Refused(name: "bytes that are not UTF-8",
                    source: try bytesSource(Data([0x4C, 0x6F, 0xA7, 0x94]) + Data(macOS26CollapsedPacket.utf8))),
            Refused(name: "a declaration naming UTF-7",
                    source: try packetSource(#"<?xml version="1.0" encoding="UTF-7"?>+ADw-!DOCTYPE x:xmpmeta SYSTEM +ACI-http://127.0.0.1:9/x.dtd+ACI-+AD4-"#
                                             + macOS26CollapsedPacket)),
            Refused(name: "a declaration naming UTF-16",
                    source: try packetSource("\u{FEFF}" + #"<?xml version="1.0" encoding="UTF-16"?>"# + macOS26CollapsedPacket)),
            Refused(name: "a declaration with another attribute",
                    source: try packetSource(#"<?xml version="1.0" note="Pat Doe"?>"# + macOS26CollapsedPacket)),
            Refused(name: "a trailing NUL", source: try packetSource(macOS26CollapsedPacket + "\u{0}")),
            // Security review L2: XMLParser drops a leading U+FEFF from a name, so its twin hides real text.
            Refused(name: "a byte order mark before a property attribute",
                    source: try packetSource(packet(replacing: gainMapMax, with: "").replacingOccurrences(
                        of: description, with: description + "\u{FEFF}HDRToneMap:GainMapMax=\"1.5\" "
                            + #"HDRToneMap:GainMapMax="Pat Doe, 12 Shore Rd, Probetown" "#))),
            Refused(name: "a byte order mark before the toolkit name",
                    source: try packetSource(packet(replacing: toolkit, with: "\u{FEFF}" + toolkit + #" x:xmptk="Pat Doe""#))),
            Refused(name: "a byte order mark before rdf:about",
                    source: try packetSource(packet(replacing: #"rdf:about="""#,
                                                    with: "\u{FEFF}rdf:about=\"\" " + #"rdf:about="file:///Shore.jpg""#))),
            Refused(name: "a byte order mark as the second character", source: try packetSource(" \u{FEFF}" + macOS26CollapsedPacket)),
            Refused(name: "a no-break space between elements",
                    source: try packetSource(packet(replacing: "> <rdf:RDF", with: ">\u{00A0}<rdf:RDF"))),
            Refused(name: "a combining mark in the toolkit version",
                    source: try packetSource(packet(replacing: toolkit, with: "x:xmptk=\"XMP Core 6\u{301}.0.0\""))),
            // Code review C12 through a reference, and the whitespace channel.
            Refused(name: "a character reference in the toolkit version",
                    source: try packetSource(packet(replacing: toolkit, with: #"x:xmptk="XMP Core 6&#x301;.0.0""#))),
            Refused(name: "a character reference between elements",
                    source: try packetSource(packet(replacing: "> <rdf:RDF", with: ">&#xA0;<rdf:RDF"))),
            // Code review C11: the ISO segment is bounded like the marker.
            Refused(name: "an ISO segment longer than its parameters take",
                    source: try isoSource([segment(0xE2, GainMapAttachment.isoIdentifier + Data(count: 60)
                                                   + Data("Pat Doe Probetown".utf8) + Data(count: 60_000)), profile])),
            Refused(name: "an ISO segment one byte over the limit",
                    source: try isoSource([segment(0xE2, GainMapAttachment.isoIdentifier
                                                   + Data(count: GainMapAttachment.isoMetadataLimit - 4 - GainMapAttachment.isoIdentifier.count + 1))])),
            // AC19 in the ISO 21496-1 form (product manager's ruling of 2026-11-29): beside the ISO
            // metadata, only the color profile and what codes the pixels.
            Refused(name: "XMP with only the gain map's own properties beside ISO data",
                    source: try isoSource([isoMetadata, xmp(macOS26CollapsedPacket), profile])),
            Refused(name: "Exif beside ISO data", source: try isoSource([isoMetadata, exif, profile])),
            Refused(name: "IPTC (APP13) beside ISO data",
                    source: try isoSource([isoMetadata, segment(0xED, Data("Photoshop 3.0\u{0}8BIM".utf8))])),
            Refused(name: "a comment beside ISO data", source: try isoSource([isoMetadata, segment(0xFE, Data("Pat Doe".utf8))])),
            Refused(name: "JFIF beside ISO data",
                    source: try isoSource([segment(0xE0, Data("JFIF\u{0}\u{1}\u{1}\u{0}\u{0}\u{1}\u{0}\u{1}\u{0}\u{0}".utf8)), isoMetadata])),
            Refused(name: "an APP3 beside ISO data", source: try isoSource([isoMetadata, segment(0xE3, Data("Meta".utf8))])),
            Refused(name: "two ISO metadata segments", source: try isoSource([isoMetadata, isoMetadata, profile])),
            Refused(name: "an index in the ISO gain map picture",
                    source: try isoSource([isoMetadata, index(primarySize: 0, gainMapSize: 0, gainMapOffset: 0)])),
        ] + (try qaQ9Refusals(base: base, pixels: pixels)) + (try riE4Refusals(base: base, pixels: pixels))
    }

    /// RI-E4: only Core Image's JFIF header, exactly, and only first; any
    /// other JFIF segment, or the header anywhere else, is refused.
    static func riE4Refusals(base: Data, pixels: Data) throws -> [Refused] {
        func isoSource(_ segments: [Data]) throws -> Data {
            try source(primary: base, marker: isoMarker, gainMap: gainMap(segments, pixels: pixels))
        }
        func xmpSource(_ segments: [Data]) throws -> Data {
            try source(primary: base, marker: nil, gainMap: gainMap(segments, pixels: pixels))
        }
        let packet = xmp(macOS26CollapsedPacket)
        let jfxx = segment(0xE0, Data("JFXX\u{0}".utf8) + [0x10] + Data(count: 4))
        return [
            Refused(name: "Core Image's JFIF header after the ISO metadata", source: try isoSource([isoMetadata, coreImageJFIF, profile])),
            Refused(name: "Core Image's JFIF header after the XMP", source: try xmpSource([packet, coreImageJFIF, profile])),
            Refused(name: "Core Image's JFIF header twice", source: try isoSource([coreImageJFIF, coreImageJFIF, isoMetadata])),
            Refused(name: "a JFIF header of version 1.01", source: try isoSource([jfif(version: 1), isoMetadata, profile])),
            Refused(name: "a JFIF header of 300 dpi", source: try xmpSource([jfif(density: 300), packet, profile])),
            Refused(name: "a JFIF header with no units", source: try isoSource([jfif(units: 0), isoMetadata, profile])),
            Refused(name: "a JFIF header with a thumbnail", source: try isoSource([jfif(thumbnail: 1), isoMetadata, profile])),
            Refused(name: "a JFIF header with a byte after it", source: try xmpSource([jfif(after: Data([0])), packet, profile])),
            Refused(name: "a JFIF header with text after it", source: try isoSource([jfif(after: Data("Pat Doe".utf8)), isoMetadata])),
            Refused(name: "a JFIF extension after Core Image's header", source: try isoSource([coreImageJFIF, jfxx, isoMetadata])),
        ]
    }

    /// QA Q9: Core Image's restart-marker table holds where the scan's
    /// markers are and nothing else, and nothing follows the scan's coded data
    /// but the end of the picture.
    static func qaQ9Refusals(base: Data, pixels: Data) throws -> [Refused] {
        let payload = try restartTablePayload(for: pixels)
        func table(_ edit: (inout Data) -> Void) -> Data {
            var edited = payload
            edit(&edited)
            return segment(0xEA, edited)
        }
        func isoSource(_ segments: [Data], pixels: Data = pixels) throws -> Data {
            try source(primary: base, marker: isoMarker, gainMap: gainMap(segments, pixels: pixels))
        }
        func xmpSource(_ segments: [Data], pixels: Data = pixels) throws -> Data {
            try source(primary: base, marker: nil, gainMap: gainMap(segments, pixels: pixels))
        }
        let text = Data("Pat Doe".utf8)
        let textAfterEntries = table { $0.replaceSubrange(30..<37, with: text) }
        // A tall picture's table listing its first 25 markers where Core Image lists the last 25.
        let tall = try tallPicture()
        var firstListed = try restartTablePayload(for: tall)
        for (entry, offset) in try restartOffsets(tall).prefix(25).enumerated() {
            for byte in 0..<4 { firstListed[10 + 4 * entry + byte] = UInt8(truncatingIfNeeded: offset >> (8 * byte)) }
        }
        let exif = segment(0xE1, Data("Exif\u{0}\u{0}".utf8) + Data("MM\u{0}*\u{0}\u{0}\u{0}\u{8}\u{0}\u{0}".utf8))
        return [
            Refused(name: "a restart table with an entry off by one",
                    source: try isoSource([isoMetadata, profile, table { $0[18] &+= 1 }])),
            Refused(name: "a restart table with text after its entries",
                    source: try isoSource([isoMetadata, profile, textAfterEntries])),
            Refused(name: "a restart table counting more entries than the scan has markers",
                    source: try isoSource([isoMetadata, profile, table { $0[9] = 6 }])),
            Refused(name: "a restart table cut short", source: try isoSource([isoMetadata, profile, segment(0xEA, payload.prefix(22))])),
            Refused(name: "a restart table longer than its markers take",
                    source: try isoSource([isoMetadata, profile, segment(0xEA, payload + Data(count: 100))])),
            Refused(name: "a restart table with text in its header",
                    source: try isoSource([isoMetadata, profile, table { $0[4] = 0x50; $0[5] = 0x61 }])),
            Refused(name: "a restart table listing a tall picture's first markers, not its last",
                    source: try isoSource([isoMetadata, profile, segment(0xEA, firstListed)], pixels: tall)),
            Refused(name: "two restart tables", source: try isoSource([isoMetadata, profile, table { _ in }, table { _ in }])),
            Refused(name: "a restart table with text after its entries, XMP-only form",
                    source: try xmpSource([xmp(macOS26CollapsedPacket), profile, textAfterEntries])),
            Refused(name: "an APP10 that is not the restart table", source: try isoSource([isoMetadata, segment(0xEA, text)])),
            Refused(name: "Exif after the scan's coded data",
                    source: try isoSource([isoMetadata, profile], pixels: afterTheScan(pixels, exif))),
            Refused(name: "a comment after the scan's coded data",
                    source: try isoSource([isoMetadata, profile], pixels: afterTheScan(pixels, segment(0xFE, text)))),
            Refused(name: "a second scan",
                    source: try isoSource([isoMetadata, profile], pixels: afterTheScan(pixels, hex("FFDA 0008 01 01 00 00 3F 00") + text))),
            Refused(name: "text after an end-of-image marker inside the picture",
                    source: try isoSource([isoMetadata, profile], pixels: afterTheScan(pixels, Data([0xFF, 0xD9]) + text))),
            Refused(name: "Exif after the scan's coded data, XMP-only form",
                    source: try xmpSource([xmp(macOS26CollapsedPacket), profile], pixels: afterTheScan(pixels, exif))),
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
        "a wrapper id that is not the standard one": "packet wrapper holds something other than its standard data",
        "text after the wrapper's end": "packet wrapper holds something other than its standard data",
        "a wrapper begin with another attribute": "packet wrapper holds something other than its standard data",
        "two wrapper begins": "packet wrapper holds something other than its standard data",
        "a wrapper end before the XMP": "packet wrapper holds something other than its standard data",
        "a wrapper begin after the XMP": "packet wrapper holds something other than its standard data",
        "a toolkit name with text": "toolkit name is not Apple's form",
        "a toolkit name with a word in its version": "toolkit name is not Apple's form",
        "UTF-16 with a byte order mark and a document type": "packet is not UTF-8",
        "UTF-16 without a byte order mark": "packet holds a NUL byte",
        "bytes that are not UTF-8": "packet is not UTF-8",
        "a declaration naming UTF-7": "XML declaration other than version 1.0 in UTF-8",
        "a declaration naming UTF-16": "XML declaration other than version 1.0 in UTF-8",
        "a declaration with another attribute": "XML declaration other than version 1.0 in UTF-8",
        "a trailing NUL": "packet holds a NUL byte",
        "a byte order mark before a property attribute": "non-ASCII byte at offset 158: ef bb bf 48",
        "a byte order mark before the toolkit name": "non-ASCII byte at offset 36: ef bb bf 78",
        "a byte order mark before rdf:about": "non-ASCII byte at offset 145: ef bb bf 72",
        "a byte order mark as the second character": "non-ASCII byte at offset 1: ef bb bf 3c",
        "a no-break space between elements": "non-ASCII byte at offset 61: c2 a0 3c 72",
        "a combining mark in the toolkit version": "non-ASCII byte at offset 55: cc 81 2e 30",
        "a character reference in the toolkit version": "character reference at offset 55",
        "a character reference between elements": "character reference at offset 61",
        "an ISO segment longer than its parameters take": "ISO 21496-1 segment is 60109 bytes, longer than its parameters take",
        "an ISO segment one byte over the limit": "ISO 21496-1 segment is 257 bytes",
        "XMP with only the gain map's own properties beside ISO data":
            "other than its ISO 21496-1 metadata: APP1 'http://ns.adobe.com/xap/1.0/'",
        "Exif beside ISO data": "other than its ISO 21496-1 metadata: APP1 'Exif'",
        "IPTC (APP13) beside ISO data": "other than its ISO 21496-1 metadata: APP13",
        "a comment beside ISO data": "other than its ISO 21496-1 metadata: COM",
        "JFIF beside ISO data": "other than its ISO 21496-1 metadata: APP0",
        "an APP3 beside ISO data": "other than its ISO 21496-1 metadata: APP3",
        "two ISO metadata segments": "more than one ISO 21496-1 segment",
        "an index in the ISO gain map picture": "other than its ISO 21496-1 metadata: APP2 'MPF'",
        "a restart table with an entry off by one": "APP10 'AROT' entry 2 of 5 is",
        "a restart table with text after its entries":
            "holds a byte other than zero after its 5 entries, at offset 30: 50 61 74 20 44 6f 65 00",
        "a restart table counting more entries than the scan has markers":
            "counts 6 entries, more than the scan's restart markers; payload 44 bytes starting 41 52 4f 54 00 00 00 00 00 06",
        "a restart table cut short": "is shorter than its 5 entries; payload 22 bytes",
        "a restart table longer than its markers take": "is longer than a table of the scan's restart markers; payload 144 bytes",
        "a restart table with text in its header": "APP10 'AROT' has no table header; payload 44 bytes starting 41 52 4f 54 50 61",
        "a restart table listing a tall picture's first markers, not its last": "entry 0 of 25 is",
        "two restart tables": "more than one APP10 'AROT' segment",
        "a restart table with text after its entries, XMP-only form": "holds a byte other than zero after its 5 entries, at offset 30",
        "an APP10 that is not the restart table": "other than its ISO 21496-1 metadata: APP10 'Pat Doe'",
        "Exif after the scan's coded data": "gain map picture: marker FFE1 at byte",
        "a comment after the scan's coded data": "gain map picture: marker FFFE at byte",
        "a second scan": "gain map picture: marker FFDA at byte",
        "text after an end-of-image marker inside the picture": "gain map picture: marker FFD9 at byte",
        "Exif after the scan's coded data, XMP-only form": "gain map picture: marker FFE1 at byte",
        "Core Image's JFIF header after the ISO metadata":
            "other than its ISO 21496-1 metadata: APP0 'JFIF' of 18 bytes at byte 95, not the JFIF header Core Image writes first",
        "Core Image's JFIF header after the XMP":
            "other than its description: APP0 'JFIF' of 18 bytes at byte 1040, not the JFIF header Core Image writes first",
        "Core Image's JFIF header twice": "APP0 'JFIF' of 18 bytes at byte 20, not the JFIF header",
        "a JFIF header of version 1.01":
            "APP0 'JFIF' of 18 bytes at byte 2, not the JFIF header Core Image writes first "
            + "(bytes ff e0 00 10 4a 46 49 46 00 01 01 01 00 48 00 48 00 00)",
        "a JFIF header of 300 dpi":
            "other than its description: APP0 'JFIF' of 18 bytes at byte 2, not the JFIF header Core Image writes first "
            + "(bytes ff e0 00 10 4a 46 49 46 00 01 02 01 01 2c 01 2c 00 00)",
        "a JFIF header with no units": "(bytes ff e0 00 10 4a 46 49 46 00 01 02 00 00 48 00 48 00 00)",
        "a JFIF header with a thumbnail":
            "APP0 'JFIF' of 21 bytes at byte 2, not the JFIF header Core Image writes first "
            + "(bytes ff e0 00 13 4a 46 49 46 00 01 02 01 00 48 00 48 01 01 00 00 00)",
        "a JFIF header with a byte after it":
            "APP0 'JFIF' of 19 bytes at byte 2, not the JFIF header Core Image writes first "
            + "(bytes ff e0 00 11 4a 46 49 46 00 01 02 01 00 48 00 48 00 00 00)",
        "a JFIF header with text after it":
            "APP0 'JFIF' of 25 bytes at byte 2, not the JFIF header Core Image writes first "
            + "(bytes ff e0 00 17 4a 46 49 46 00 01 02 01 00 48 00 48 00 00 50 61 74 20 44 6f …)",
        "a JFIF extension after Core Image's header": "other than its ISO 21496-1 metadata: APP0 'JFXX'",
    ]

    @Test("O4, AC19, C9: partial ISO data, neither form, and anything but the gain map's own description in either form are refused")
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

    @Test("AC19, C10: what Core Image may write is accepted: ImageIO's indented form, the packet wrapper, a UTF-8 mark or declaration, values as attributes, three-channel lists, no profile")
    func acceptsTheGainMapsOwnDescription() throws {
        let base = try Self.base(), pixels = try Self.grayPicture()
        let gainMapMax = "<HDRToneMap:GainMapMax>0.999300</HDRToneMap:GainMapMax>"
        // The pinned serialization is the one this file names, byte for byte.
        #expect(Self.macOS27IndentedPacket.utf8.count == 1_156)
        #expect(Self.macOS26CollapsedPacket.utf8.count == 1_005)
        // And however this Mac's ImageIO serializes the same twelve properties (on CI, macOS 26's).
        let parsed = try #require(CGImageMetadataCreateFromXMPData(Data(Self.macOS26CollapsedPacket.utf8) as CFData))
        let thisMac = try #require(CGImageMetadataCreateXMPData(parsed, nil) as Data?)
        #expect(throws: Never.self, "\(String(decoding: thisMac, as: UTF8.self))") { _ = try GainMapXMP.read(thisMac).get() }
        let packets = [
            Self.macOS27IndentedPacket,
            "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>" + Self.macOS26CollapsedPacket + "<?xpacket end=\"w\"?>",
            "<?xpacket begin='' id='W5M0MpCehiHzreSzNTczkc9d'?>\n" + Self.macOS27IndentedPacket
                + String(repeating: " ", count: 100) + "\n<?xpacket end='r' ?>",
            "\u{FEFF}" + Self.macOS27IndentedPacket,
            #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n" + Self.macOS27IndentedPacket,
            "\r\n\t" + Self.macOS26CollapsedPacket.replacingOccurrences(of: "> <", with: ">\r\n\t<") + "\n\n",
            Self.packet(replacing: #"x:xmptk="XMP Core 6.0.0""#, with: ""),
            Self.packet(replacing: #"x:xmptk="XMP Core 6.0.0""#, with: #"x:xmptk="XMP  Core 6.1""#),
            "\u{FEFF}<?xpacket begin='\u{FEFF}' id='W5M0MpCehiHzreSzNTczkc9d'?>" + Self.macOS27IndentedPacket + "<?xpacket end='w'?>",
            Self.packet(replacing: gainMapMax, with: "").replacingOccurrences(
                of: #"rdf:about="" "#, with: #"rdf:about="" HDRToneMap:GainMapMax="1.5" "#),
            Self.packet(replacing: gainMapMax, with: "<HDRToneMap:GainMapMax> <rdf:Seq> <rdf:li>1.0</rdf:li> <rdf:li>0.9</rdf:li> <rdf:li>1e0</rdf:li> </rdf:Seq> </HDRToneMap:GainMapMax>"),
            Self.packet(replacing: "<HDRToneMap:BaseRenditionIsHDR>0</HDRToneMap:BaseRenditionIsHDR>", with: "<HDRToneMap:BaseRenditionIsHDR>False</HDRToneMap:BaseRenditionIsHDR>"),
        ]
        for packet in packets {
            let source = try Self.source(primary: base, marker: nil, gainMap: Self.gainMap([Self.xmp(packet)], pixels: pixels))
            #expect(throws: Never.self, "\(packet)") { _ = try GainMapAttachment.attach(base: base, from: source) }
        }
        // C11's bound is inclusive: an ISO segment of exactly `isoMetadataLimit` bytes is the ISO form.
        let longest = Self.segment(0xE2, GainMapAttachment.isoIdentifier
                                   + Data(count: GainMapAttachment.isoMetadataLimit - 4 - GainMapAttachment.isoIdentifier.count))
        #expect(longest.count == GainMapAttachment.isoMetadataLimit)
        let isoSource = try Self.source(primary: base, marker: Self.isoMarker, gainMap: Self.gainMap([longest, Self.profile], pixels: pixels))
        #expect(throws: Never.self) { _ = try GainMapAttachment.attach(base: base, from: isoSource) }
        // C12: the toolkit version's digits are ASCII digits, compared by scalar.
        #expect(GainMapXMP.isToolkitName("XMP Core 6.0.0"))
        #expect(!GainMapXMP.isToolkitName("XMP Core 6\u{301}.0.0"))
        #expect(!GainMapXMP.isToolkitName("XMP Core \u{0666}.0"))
        let values = try GainMapXMP.read(Data(Self.packet(replacing: gainMapMax, with: "<HDRToneMap:GainMapMax><rdf:Seq><rdf:li>1</rdf:li><rdf:li>2</rdf:li></rdf:Seq></HDRToneMap:GainMapMax>").utf8)).get()
        #expect(values[GainMapXMP.Property(namespace: GainMapXMP.gainMapNamespace, name: "GainMapMax")] == "1,2")
        #expect(values.count == 12)
    }
}
