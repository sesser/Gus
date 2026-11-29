import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

// TEMPORARY DIAGNOSTIC, issue #286, CI run 46300911569: DELETE BEFORE THE PULL REQUEST MERGES.
//
// On the macOS 26 runner every HDR export ended `hdrFailed`: Core Image's
// `.hdrImage` JPEG had an MPF index but no ISO 21496-1 version marker that
// `GainMapAttachment` accepts. This suite prints what this macOS writes and
// reads, from synthetic files only, so the fix can be chosen from one CI run.
// Every line starts with "DIAG286 <probe>|". It records no expectations and
// never fails; each probe catches its own errors and the next one still runs.
@Suite("TEMPORARY #286 diagnostic: what this macOS writes for a gain map", .serialized,
       .enabled(if: HDRExportFidelityTests.isAvailable))
struct TemporaryGainMapWriteDiagnostic {
    // MARK: Output

    final class Out {
        let probe: String
        var lines: [String] = []
        init(_ probe: String) { self.probe = probe }
        func callAsFunction(_ line: String) { lines.append(line) }
        func flush() {
            let text = lines.map { "DIAG286 \(probe)| \($0)" }.joined(separator: "\n")
            print(text)
            fflush(stdout)
            lines.removeAll()
        }
    }

    /// Runs `body`, printing a thrown error instead of failing.
    static func probe(_ name: String, _ body: (Out) throws -> Void) {
        let out = Out(name)
        do {
            try body(out)
        } catch {
            out("THREW \(String(describing: error))")
        }
        out.flush()
    }

    // MARK: JPEG walking (lenient: reports, never throws)

    struct Segment {
        var marker: UInt8
        var offset: Int
        /// The whole segment, FF and marker included.
        var length: Int
        var payloadStart: Int
        var payloadCount: Int
    }

    struct Walk {
        var segments: [Segment] = []
        var scan: Int?
        var end: Int?
        var note: String?
    }

    static func walk(_ b: [UInt8], at start: Int) -> Walk {
        var result = Walk()
        guard start + 4 <= b.count, b[start] == 0xFF, b[start + 1] == 0xD8 else {
            result.note = "no SOI at \(start)"
            return result
        }
        var i = start + 2
        while true {
            guard i + 1 < b.count else { result.note = "ran off the end at \(i)"; return result }
            guard b[i] == 0xFF else { result.note = "no marker at \(i)"; return result }
            while i + 1 < b.count, b[i + 1] == 0xFF { i += 1 }
            guard i + 1 < b.count else { result.note = "ends in fill"; return result }
            let marker = b[i + 1]
            if marker == 0xD9 { result.end = i + 2; return result }
            if marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            guard i + 4 <= b.count else { result.note = "ends in a length at \(i)"; return result }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard length >= 2, i + 2 + length <= b.count else { result.note = "segment at \(i) runs past the end"; return result }
            result.segments.append(Segment(marker: marker, offset: i, length: 2 + length, payloadStart: i + 4,
                                           payloadCount: length - 2))
            i += 2 + length
            if marker == 0xDA {
                if result.scan == nil { result.scan = result.segments[result.segments.count - 1].offset }
                // Entropy-coded data: skip stuffed bytes, restart markers and fill.
                while i + 1 < b.count {
                    if b[i] != 0xFF { i += 1; continue }
                    let next = b[i + 1]
                    if next == 0x00 || (0xD0...0xD7).contains(next) { i += 2; continue }
                    if next == 0xFF { i += 1; continue }
                    break
                }
            }
        }
    }

    static func name(_ marker: UInt8) -> String {
        switch marker {
        case 0xE0...0xEF: return "APP\(marker - 0xE0)"
        case 0xC0: return "SOF0"
        case 0xC1: return "SOF1"
        case 0xC2: return "SOF2"
        case 0xC4: return "DHT"
        case 0xDB: return "DQT"
        case 0xDD: return "DRI"
        case 0xDA: return "SOS"
        case 0xFE: return "COM"
        default: return "FF" + String(format: "%02X", marker)
        }
    }

    static func hex(_ bytes: ArraySlice<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The printable ASCII start of a payload, up to a NUL or 44 characters.
    static func identifier(_ b: [UInt8], _ s: Segment) -> String {
        var text = ""
        var i = s.payloadStart
        while i < s.payloadStart + s.payloadCount, text.count < 44 {
            let c = b[i]
            if c == 0 { break }
            guard c >= 0x20, c < 0x7F else { break }
            text.append(Character(UnicodeScalar(c)))
            i += 1
        }
        return text
    }

    static func describe(_ b: [UInt8], _ s: Segment) -> String {
        var line = "\(name(s.marker)) @\(s.offset) len=\(s.length)"
        if (0xE0...0xEF).contains(s.marker) || s.marker == 0xFE {
            line += " id='\(identifier(b, s))'"
            if s.payloadCount <= 64 {
                line += " hex=" + hex(b[s.payloadStart..<s.payloadStart + s.payloadCount])
            }
        }
        return line
    }

    static let xmpIdentifier = Array("http://ns.adobe.com/xap/1.0/\u{0}".utf8)
    static let isoIdentifier = Array(GainMapAttachment.isoIdentifier)
    static let mpfIdentifier = Array(GainMapAttachment.mpfIdentifier)

    static func starts(_ b: [UInt8], _ s: Segment, with prefix: [UInt8]) -> Bool {
        s.payloadCount >= prefix.count && Array(b[s.payloadStart..<s.payloadStart + prefix.count]) == prefix
    }

    static func collapsed(_ text: String, limit: Int) -> String {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" })
        let joined = parts.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) + " …(\(joined.count) chars)" : joined
    }

    struct MPF {
        var tiffHeader: Int
        var bigEndian: Bool
        var tags: [String] = []
        /// attributes, size, offset, dependent 1, dependent 2
        var entries: [(UInt32, UInt32, UInt32, UInt16, UInt16)] = []
        var entriesAt: Int?
    }

    static func readMPF(_ b: [UInt8], _ s: Segment) -> MPF? {
        let t = s.payloadStart + 4
        guard t + 8 <= b.count else { return nil }
        let big: Bool
        if b[t] == 0x4D && b[t + 1] == 0x4D { big = true } else if b[t] == 0x49 && b[t + 1] == 0x49 { big = false } else { return nil }
        func u16(_ at: Int) -> UInt16? {
            guard at >= 0, at + 2 <= b.count else { return nil }
            return big ? UInt16(b[at]) << 8 | UInt16(b[at + 1]) : UInt16(b[at + 1]) << 8 | UInt16(b[at])
        }
        func u32(_ at: Int) -> UInt32? {
            guard let x = u16(at), let y = u16(at + 2) else { return nil }
            return big ? UInt32(x) << 16 | UInt32(y) : UInt32(y) << 16 | UInt32(x)
        }
        var mpf = MPF(tiffHeader: t, bigEndian: big)
        guard let ifdOffset = u32(t + 4), let count = u16(t + Int(ifdOffset)) else { return mpf }
        let ifd = t + Int(ifdOffset)
        for k in 0..<Int(count) {
            let e = ifd + 2 + 12 * k
            guard let tag = u16(e), let type = u16(e + 2), let n = u32(e + 4), let v = u32(e + 8) else { break }
            mpf.tags.append(String(format: "%04X/t%d/n%d/v%d", tag, type, n, v))
            if tag == 0xB002, type == 7 { mpf.entriesAt = t + Int(v) }
        }
        if let at = mpf.entriesAt {
            var k = 0
            while k < 8, let attr = u32(at + 16 * k), let size = u32(at + 16 * k + 4), let off = u32(at + 16 * k + 8),
                  let d1 = u16(at + 16 * k + 12), let d2 = u16(at + 16 * k + 14), at + 16 * k + 16 <= s.offset + s.length {
                mpf.entries.append((attr, size, off, d1, d2))
                k += 1
            }
        }
        return mpf
    }

    /// Every segment of the primary and of each picture the MPF index names,
    /// the XMP text of the further pictures, and what the product's parser says.
    static func dumpStructure(_ data: Data, _ out: Out, xmpLimit: Int = 1500) {
        let b = [UInt8](data)
        out("bytes=\(b.count)")
        let primary = walk(b, at: 0)
        out("primary: scan@\(primary.scan.map(String.init) ?? "nil") end@\(primary.end.map(String.init) ?? "nil")"
            + (primary.note.map { " NOTE \($0)" } ?? ""))
        for s in primary.segments where s.marker != 0xDA || s.offset == primary.scan {
            out("  P " + describe(b, s))
            if s.marker == 0xE1, starts(b, s, with: xmpIdentifier) {
                let text = String(decoding: b[s.payloadStart + xmpIdentifier.count..<s.payloadStart + s.payloadCount], as: UTF8.self)
                out("  P XMP: " + collapsed(text, limit: 600))
            }
        }
        let isoInPrimary = primary.segments.filter { $0.marker == 0xE2 && starts(b, $0, with: isoIdentifier) }
        out("primary ISO APP2 segments: \(isoInPrimary.map { "@\($0.offset) len=\($0.length)" })")
        if let end = primary.end { out("bytes after primary EOI: \(b.count - end)") }
        guard let mpfSegment = primary.segments.first(where: { $0.marker == 0xE2 && starts(b, $0, with: mpfIdentifier) }),
              let mpf = readMPF(b, mpfSegment) else {
            out("no MPF index in the primary")
            if let end = primary.end, end < b.count {
                out("trailing bytes start: " + hex(b[end..<min(b.count, end + 16)]))
            }
            return
        }
        out("MPF tiff@\(mpf.tiffHeader) \(mpf.bigEndian ? "MM" : "II") tags=\(mpf.tags)")
        for (k, e) in mpf.entries.enumerated() {
            out(String(format: "  MPF entry %d: attr=%08X size=%u offset=%u dep=%u,%u", k, e.0, e.1, e.2, e.3, e.4))
        }
        for (k, e) in mpf.entries.enumerated() where k > 0 {
            let start = mpf.tiffHeader + Int(e.2)
            let w = walk(b, at: start)
            out("picture \(k) @\(start): end@\(w.end.map(String.init) ?? "nil") (entry end \(start + Int(e.1)))"
                + (w.note.map { " NOTE \($0)" } ?? ""))
            for s in w.segments where s.marker != 0xDA || s.offset == w.scan {
                var line = "  \(k) " + describe(b, s)
                if s.marker == 0xC0 || s.marker == 0xC2, s.payloadCount >= 6 {
                    let p = s.payloadStart
                    line += " h=\(Int(b[p + 1]) << 8 | Int(b[p + 2])) w=\(Int(b[p + 3]) << 8 | Int(b[p + 4])) comps=\(b[p + 5])"
                }
                if s.marker == 0xE2, starts(b, s, with: isoIdentifier), s.payloadCount > 64 {
                    line += " hex=" + hex(b[s.payloadStart..<s.payloadStart + min(s.payloadCount, 160)])
                }
                out(line)
                if s.marker == 0xE1, starts(b, s, with: xmpIdentifier) {
                    let text = String(decoding: b[s.payloadStart + xmpIdentifier.count..<s.payloadStart + s.payloadCount], as: UTF8.self)
                    out("  \(k) XMP: " + collapsed(text, limit: xmpLimit))
                }
            }
        }
        do {
            let parts = try GainMapParts(data)
            out("product GainMapParts: OK index=\(parts.index.count) marker=\(parts.versionMarker.count) map=\(parts.gainMap.count)")
        } catch {
            out("product GainMapParts: \(String(describing: error))")
        }
    }

    /// What ImageIO and Core Image read from a file.
    static func dumpReading(_ data: Data, _ out: Out, metadataLimit: Int = 1500) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { out("ImageIO: no source"); return }
        out("ImageIO: type=\(CGImageSourceGetType(source).map { $0 as String } ?? "nil") count=\(CGImageSourceGetCount(source))")
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] {
            out("  properties keys: \(properties.keys.sorted())")
            if let apple = properties[kCGImagePropertyMakerAppleDictionary as String] { out("  MakerApple: \(apple)") }
        }
        let types: [(String, CFString)] = [("ISO", kCGImageAuxiliaryDataTypeISOGainMap), ("Apple", kCGImageAuxiliaryDataTypeHDRGainMap)]
        for (label, type) in types {
            guard let aux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type) as? [CFString: Any] else {
                out("  aux \(label): absent")
                continue
            }
            let bytes = (aux[kCGImageAuxiliaryDataInfoData] as? Data)?.count ?? -1
            out("  aux \(label): present keys=\(aux.keys.map { $0 as String }.sorted()) data=\(bytes)")
            if let description = aux[kCGImageAuxiliaryDataInfoDataDescription] { out("    description: \(collapsed("\(description)", limit: 400))") }
            if let metadataValue = aux[kCGImageAuxiliaryDataInfoMetadata] {
                let metadata = metadataValue as! CGImageMetadata
                if let xmp = CGImageMetadataCreateXMPData(metadata, nil) {
                    out("    metadata: " + collapsed(String(decoding: xmp as Data, as: UTF8.self), limit: metadataLimit))
                }
            }
        }
        if #available(macOS 26, *) {
            if let expanded = CIImage(data: data, options: [.expandToHDR: true]) {
                out("  CIImage expandToHDR: headroom=\(expanded.contentHeadroom) extent=\(expanded.extent)")
            } else {
                out("  CIImage expandToHDR: nil")
            }
        }
        let map = CIImage(data: data, options: [.auxiliaryHDRGainMap: true])
        out("  CIImage auxiliaryHDRGainMap: \(map.map { "\($0.extent)" } ?? "nil")")
    }

    /// One line: what a written file holds, for the variants.
    static func summary(_ data: Data?) -> String {
        guard let data else { return "nil (not written)" }
        let b = [UInt8](data)
        let primary = walk(b, at: 0)
        let app = primary.segments.filter { (0xE0...0xEF).contains($0.marker) }
            .map { "\(name($0.marker))'\(identifier(b, $0).prefix(28))'(\($0.length))" }
        var pictures = 1
        var mapInfo = ""
        if let m = primary.segments.first(where: { $0.marker == 0xE2 && starts(b, $0, with: mpfIdentifier) }), let mpf = readMPF(b, m) {
            pictures = mpf.entries.count
            for (k, e) in mpf.entries.enumerated() where k > 0 {
                let w = walk(b, at: mpf.tiffHeader + Int(e.2))
                let ids = w.segments.filter { (0xE0...0xEF).contains($0.marker) }
                    .map { "\(name($0.marker))'\(identifier(b, $0).prefix(28))'(\($0.length))" }
                mapInfo += " pic\(k)=\(ids)"
            }
        }
        var reading = ""
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
            reading = " auxISO=\(iso) auxApple=\(apple)"
        }
        if #available(macOS 26, *), let expanded = CIImage(data: data, options: [.expandToHDR: true]) {
            reading += " headroom=\(expanded.contentHeadroom)"
        }
        return "bytes=\(b.count) primaryAPP=\(app) mpfPictures=\(pictures)\(mapInfo)\(reading)"
    }

    /// The PRD's measure between a file's reading and a picture of the same size.
    static func stops(_ reading: CIImage?, _ reference: CIImage) -> String {
        guard let reading else { return "no reading" }
        guard reading.extent.size == reference.extent.size else { return "sizes differ \(reading.extent.size) \(reference.extent.size)" }
        let result = HDRExportFidelityTests.difference(.init(reading), .init(reference))
        return String(format: "%.4f stops RMS (8x8, %d blocks)", result.rms, result.blocks)
    }

    // MARK: The export's inputs

    struct Prepared {
        var sdr: Data
        var pictures: ExportRenderer.Pictures
        var map: GainMap
        var settings: ExportSettings
        var renderer: ExportRenderer
        var source: URL
        var folder: URL
    }

    static let folder: URL = {
        let url = FileManager.default.temporaryDirectory.appending(path: "diag286-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// The SDR export's bytes and the pictures `ExportRenderer.export` makes for
    /// a synthetic original of `kind`, plain, full size, Display P3, no metadata.
    static func prepare(_ kind: HDRExportFidelityTests.Kind, _ out: Out) throws -> Prepared {
        let folder = Self.folder.appending(path: kind.rawValue + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = try HDRExportFidelityTests.source(kind, in: folder)
        let settings = HDRExportFidelityTests.settings()
        let renderer = ExportRenderer()
        let stack = Adjustments().editStack
        guard let map = try GainMap.read(url) else { throw CocoaError(.fileReadCorruptFile) }
        out("original \(url.lastPathComponent): GainMap headroom=\(map.headroom) ceiling=\(map.ceiling) map=\(map.image.extent)")
        let sdrURL = folder.appending(path: "sdr.jpg")
        try renderer.export(source: url, stack: stack, values: SidecarValues(), settings: settings, to: sdrURL,
                            replacing: false, hdr: false)
        let pictures = try renderer.pictures(source: url, stack: stack, settings: settings, gainMap: map)
        out("pictures: base=\(pictures.base.extent) hdr=\(pictures.hdr.map { "\($0.extent)" } ?? "nil")")
        return Prepared(sdr: try Data(contentsOf: sdrURL), pictures: pictures, map: map, settings: settings,
                        renderer: renderer, source: url, folder: folder)
    }

    /// Core Image's JPEG exactly as `ExportRenderer.export` asks for it.
    static func coreImageSource(_ p: Prepared) -> Data? {
        guard let hdr = p.pictures.hdr else { return nil }
        return ExportRenderer.gainMapSource(base: p.pictures.base, hdr: hdr, headroom: p.map.headroom,
                                            colorSpace: p.settings.colorSpace.cgColorSpace, engine: p.renderer.generator.engine)
    }

    // MARK: Our own version marker (the hypothesis that only the primary's marker is missing)

    /// The 36-byte segment macOS 27.2.1's Core Image writes in the primary:
    /// FF E2, length 34, the identifier, then 00 00 00 00 (minimum and writer
    /// version 0), as this suite's local run printed it.
    static let ownMarker: [UInt8] = [0xFF, 0xE2, 0x00, 0x22] + isoIdentifier + [0x00, 0x00, 0x00, 0x00]

    /// `source` with any ISO segment of its primary removed and `ownMarker`
    /// inserted after its MPF segment, the MPF entries moved to match; nil
    /// with the reason in `out` when that can't be done.
    static func withOwnMarker(_ source: Data, _ out: Out) -> Data? {
        let b = [UInt8](source)
        let primary = walk(b, at: 0)
        guard let m = primary.segments.first(where: { $0.marker == 0xE2 && starts(b, $0, with: mpfIdentifier) }),
              let mpf = readMPF(b, m), let entriesAt = mpf.entriesAt, mpf.entries.count >= 2 else {
            out("own marker: n/a, no usable MPF index")
            return nil
        }
        let removed = primary.segments.filter { $0.marker == 0xE2 && starts(b, $0, with: isoIdentifier) }
        guard removed.allSatisfy({ $0.offset > m.offset }) else { out("own marker: n/a, an ISO segment before MPF"); return nil }
        let secondStart = mpf.tiffHeader + Int(mpf.entries[1].2)
        let picture = walk(b, at: secondStart)
        let hasISO = picture.segments.contains { $0.marker == 0xE2 && starts(b, $0, with: isoIdentifier) }
        out("own marker: gain map picture carries ISO metadata: \(hasISO); removing \(removed.count) primary ISO segment(s)")
        var output: [UInt8] = []
        var at = 0
        let insertAt = m.offset + m.length
        output += b[0..<insertAt]
        at = insertAt
        output += ownMarker
        for s in removed.sorted(by: { $0.offset < $1.offset }) {
            output += b[at..<s.offset]
            at = s.offset + s.length
        }
        output += b[at...]
        let delta = ownMarker.count - removed.reduce(0) { $0 + $1.length }
        func put(_ value: UInt32, _ offset: Int) {
            let v = mpf.bigEndian ? value.bigEndian : value.littleEndian
            withUnsafeBytes(of: v) { raw in for k in 0..<4 { output[offset + k] = raw[k] } }
        }
        put(UInt32(Int(mpf.entries[0].1) + delta), entriesAt + 4)
        put(UInt32(Int(mpf.entries[1].2) + delta), entriesAt + 16 + 8)
        return Data(output)
    }

    /// Attaches `source`'s gain map to the SDR export with the product's code
    /// and reads the result back against the export's own pictures.
    static func attachAndRead(_ p: Prepared, from source: Data, _ out: Out) {
        do {
            let file = try GainMapAttachment.attach(base: p.sdr, from: source)
            out("attach: OK \(file.count) bytes; " + summary(file))
            if let hdr = p.pictures.hdr {
                if #available(macOS 26, *) {
                    out("  HDR reading vs intended: " + stops(CIImage(data: file, options: [.expandToHDR: true]), hdr))
                }
            }
            out("  SDR reading vs base: " + stops(CIImage(data: file), p.pictures.base))
            out("  SDR bytes kept: \(file.count - p.sdr.count > 0) first/last equal: "
                + "\(file.prefix(2) == p.sdr.prefix(2))")
        } catch {
            out("attach: \(String(describing: error))")
        }
    }

    static let kinds: [HDRExportFidelityTests.Kind] = [.iso, .appleHEIC, .appleJPEG, .both]

    // MARK: Probes

    @Test("0. environment")
    func environment() {
        Self.probe("env") { out in
            out("os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
            out("ownMarker=\(Self.hex(Self.ownMarker[...]))")
        }
    }

    @Test("1. Core Image's .hdrImage JPEG for the attachment test's flat picture")
    func flat() {
        Self.probe("flat") { out in
            let (base, source) = try GainMapAttachmentTests.inputs()
            out("base bytes=\(base.count)")
            Self.dumpStructure(source, out)
            Self.dumpReading(source, out)
        }
    }

    @Test("2. Core Image's .hdrImage JPEG as the export makes it, per original kind, and the export end to end")
    func perKind() {
        for kind in Self.kinds {
            Self.probe("kind-\(kind.rawValue)") { out in
                let p = try Self.prepare(kind, out)
                defer { try? FileManager.default.removeItem(at: p.folder) }
                out("original reading: " + Self.summary(try Data(contentsOf: p.source)))
                guard let source = Self.coreImageSource(p) else { out("gainMapSource: nil"); return }
                Self.dumpStructure(source, out, xmpLimit: kind == .iso ? 2500 : 1200)
                Self.dumpReading(source, out)
                Self.attachAndRead(p, from: source, out)
                do {
                    try p.renderer.export(source: p.source, stack: Adjustments().editStack, values: SidecarValues(),
                                          settings: p.settings, to: p.folder.appending(path: "hdr.jpg"), replacing: false, hdr: true)
                    out("export(hdr: true): OK")
                } catch {
                    out("export(hdr: true): \(String(describing: error))")
                }
            }
            Self.probe("ownmarker-\(kind.rawValue)") { out in
                let p = try Self.prepare(kind, out)
                defer { try? FileManager.default.removeItem(at: p.folder) }
                guard let source = Self.coreImageSource(p) else { out("gainMapSource: nil"); return }
                guard let patched = Self.withOwnMarker(source, out) else { return }
                out("patched source: " + Self.summary(patched))
                Self.attachAndRead(p, from: patched, out)
                out("map stated headroom expected=\(p.map.headroom) (log2 \(log2(p.map.headroom)))")
            }
        }
    }

    @Test("3. Core Image variants")
    func coreImageVariants() {
        let setup = Out("civar")
        let prepared = try? Self.prepare(.iso, setup)
        setup.flush()
        guard let p = prepared, let hdr = p.pictures.hdr else { return }
        defer { try? FileManager.default.removeItem(at: p.folder) }
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        func jpeg(_ options: [CIImageRepresentationOption: Any], space: CGColorSpace = p3) -> Data? {
            p.renderer.generator.engine.withContext { $0.jpegRepresentation(of: p.pictures.base, colorSpace: space, options: options) }
        }
        guard #available(macOS 26, *) else { return }
        let tagged = hdr.settingContentHeadroom(p.map.headroom)
        Self.probe("civar-a-asExport") { out in out(Self.summary(jpeg([.hdrImage: tagged]))) }
        Self.probe("civar-b-noHeadroomTag") { out in out(Self.summary(jpeg([.hdrImage: hdr]))) }
        Self.probe("civar-c-asRGB") { out in
            out(Self.summary(jpeg([.hdrImage: tagged, .hdrGainMapAsRGB: true])))
        }
        Self.probe("civar-d-quality") { out in out(Self.summary(jpeg([.hdrImage: tagged, quality: 0.9]))) }
        Self.probe("civar-e-sRGB") { out in out(Self.summary(jpeg([.hdrImage: tagged], space: srgb))) }
        Self.probe("civar-f-heif") { out in
            let data = p.renderer.generator.engine.withContext {
                $0.heifRepresentation(of: p.pictures.base, format: .RGBA8, colorSpace: p3, options: [.hdrImage: tagged])
            }
            out("heif: " + Self.summary(data))
        }
        Self.probe("civar-g-gainMapImage") { out in
            guard let reference = jpeg([.hdrImage: tagged]),
                  let gain = CIImage(data: reference, options: [.auxiliaryHDRGainMap: true]) else { out("no reference gain map"); return }
            out("gain map image \(gain.extent) props=\(gain.properties.keys.sorted())")
            out(Self.summary(jpeg([.hdrGainMapImage: gain])))
        }
        Self.probe("civar-h-writeJPEGRepresentation") { out in
            let url = p.folder.appending(path: "ci-write.jpg")
            try p.renderer.generator.engine.withContext {
                try $0.writeJPEGRepresentation(of: p.pictures.base, to: url, colorSpace: p3, options: [.hdrImage: tagged])
            }
            out(Self.summary(try Data(contentsOf: url)))
        }
        Self.probe("civar-i-hdrAsBase") { out in
            // Core Image given the HDR picture as the image and nothing else (does it tone map and add a map?).
            let data = p.renderer.generator.engine.withContext { $0.jpegRepresentation(of: tagged, colorSpace: p3, options: [:]) }
            out(Self.summary(data))
        }
    }

    @Test("4. ImageIO auxiliary data on the export's base (path A)")
    func imageIOAuxiliary() {
        let setup = Out("aux")
        let prepared = try? Self.prepare(.iso, setup)
        setup.flush()
        guard let p = prepared, let hdr = p.pictures.hdr,
              let base = p.renderer.generator.engine.makeCGImage(p.pictures.base, colorSpace: p.settings.colorSpace.cgColorSpace,
                                                                 bitsPerComponent: p.settings.bitsPerComponent),
              let ciFile = Self.coreImageSource(p), let ciSource = CGImageSourceCreateWithData(ciFile as CFData, nil) else { return }
        defer { try? FileManager.default.removeItem(at: p.folder) }
        let isoAux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(ciSource, 0, kCGImageAuxiliaryDataTypeISOGainMap)
        let appleAux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(ciSource, 0, kCGImageAuxiliaryDataTypeHDRGainMap)
        func write(_ aux: CFDictionary, as type: CFString) -> Data? {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, base, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            CGImageDestinationAddAuxiliaryDataInfo(destination, type, aux)
            return CGImageDestinationFinalize(destination) ? data as Data : nil
        }
        func report(_ data: Data?, _ out: Out) {
            out(Self.summary(data))
            guard let data else { return }
            if #available(macOS 26, *) {
                out("  HDR reading vs intended: " + Self.stops(CIImage(data: data, options: [.expandToHDR: true]), hdr))
            }
            out("  SDR reading vs base: " + Self.stops(CIImage(data: data), p.pictures.base))
            // Path B with ImageIO's file as the source of the marker and the gain map picture.
            out("  path B from this file:")
            Self.attachAndRead(p, from: data, out)
        }
        Self.probe("aux-a-isoAsISO") { out in
            guard let isoAux else { out("n/a: Core Image's file has no ISO aux"); return }
            report(write(isoAux, as: kCGImageAuxiliaryDataTypeISOGainMap), out)
        }
        Self.probe("aux-b-appleAsISO") { out in
            guard let appleAux else { out("n/a: Core Image's file has no Apple aux"); return }
            report(write(appleAux, as: kCGImageAuxiliaryDataTypeISOGainMap), out)
        }
        Self.probe("aux-c-appleAsApple") { out in
            guard let appleAux else { out("n/a: Core Image's file has no Apple aux"); return }
            report(write(appleAux, as: kCGImageAuxiliaryDataTypeHDRGainMap), out)
        }
        Self.probe("aux-d-fromOriginalISO") { out in
            // The original's own ISO aux (fixture HEIC): does ImageIO write ISO JPEG metadata on this macOS at all?
            guard let original = CGImageSourceCreateWithURL(p.source as CFURL, nil),
                  let aux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(original, 0, kCGImageAuxiliaryDataTypeISOGainMap) else {
                out("n/a: the original has no ISO aux"); return
            }
            let data = write(aux, as: kCGImageAuxiliaryDataTypeISOGainMap)
            out(Self.summary(data))
            if let data {
                Self.dumpStructure(data, out, xmpLimit: 400)
                out("  path B from this file (the original's map is stored unturned: its HDR figure means nothing):")
                Self.attachAndRead(p, from: data, out)
            }
        }
    }

    @Test("5. ImageIO encode requests (last: these may misbehave)")
    func imageIOEncodeRequests() {
        let setup = Out("enc")
        let prepared = try? Self.prepare(.iso, setup)
        guard let p = prepared, let hdr = p.pictures.hdr,
              let base = p.renderer.generator.engine.makeCGImage(p.pictures.base, colorSpace: p.settings.colorSpace.cgColorSpace,
                                                                 bitsPerComponent: p.settings.bitsPerComponent) else { setup.flush(); return }
        defer { try? FileManager.default.removeItem(at: p.folder) }
        guard #available(macOS 26, *) else { setup.flush(); return }
        let tagged = hdr.settingContentHeadroom(p.map.headroom)
        let hdrCG = p.renderer.generator.engine.withContext {
            $0.createCGImage(tagged, from: tagged.extent, format: .RGBAh, colorSpace: RenderEngine.hdrColorSpace)
        }
        setup("hdr CGImage: \(hdrCG.map { "\($0.width)x\($0.height) bpc=\($0.bitsPerComponent) headroom=\($0.contentHeadroom)" } ?? "nil")")
        setup.flush()
        guard let hdrCG else { return }
        func write(_ adds: [(CGImage, [CFString: Any])]) -> Data? {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, adds.count, nil) else { return nil }
            for (image, properties) in adds { CGImageDestinationAddImage(destination, image, properties as CFDictionary) }
            return CGImageDestinationFinalize(destination) ? data as Data : nil
        }
        func report(_ data: Data?, _ out: Out) {
            out(Self.summary(data))
            guard let data else { return }
            out("  HDR reading vs intended: " + Self.stops(CIImage(data: data, options: [.expandToHDR: true]), hdr))
            out("  SDR reading vs base: " + Self.stops(CIImage(data: data), p.pictures.base))
        }
        let request = kCGImageDestinationEncodeRequest
        let toGainMap = kCGImageDestinationEncodeToISOGainmap
        Self.probe("enc-a-hdrToISOGainmap") { out in
            report(write([(hdrCG, [request: toGainMap])]), out)
        }
        Self.probe("enc-b-hdrWithBaseInOptions") { out in
            report(write([(hdrCG, [request: toGainMap,
                                   kCGImageDestinationEncodeRequestOptions: [kCGImageDestinationEncodeGenerateGainMapWithBaseImage: base]])]), out)
        }
        Self.probe("enc-c-hdrWithBaseTopLevel") { out in
            report(write([(hdrCG, [request: toGainMap, kCGImageDestinationEncodeGenerateGainMapWithBaseImage: base])]), out)
        }
        Self.probe("enc-d-baseFlaggedThenHDR") { out in
            report(write([(base, [kCGImageDestinationEncodeIsBaseImage: true]), (hdrCG, [request: toGainMap])]), out)
        }
        Self.probe("enc-e-hdrBaseIsSDR") { out in
            report(write([(hdrCG, [request: toGainMap,
                                   kCGImageDestinationEncodeRequestOptions: [kCGImageDestinationEncodeBaseIsSDR: true,
                                                                             kCGImageDestinationEncodeGenerateGainMapWithBaseImage: base]])]), out)
        }
    }
}
