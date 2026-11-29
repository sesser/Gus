import CoreImage
import CryptoKit
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #286: HDR exports through the job, `photocli` and publishing, on
/// gain-map photos in a library. Which photos get a gain map, what an HDR
/// file keeps of the SDR export, failures, Stop and the masters.
@Suite("HDR export: files (issue #286)", .serialized, .enabled(if: HDRExportFidelityTests.isAvailable))
struct HDRExportJobTests {
    struct Library {
        let root: URL
        let folder: URL
        let catalog: Catalog
        let job: ExportJob

        func version(_ fileName: String) async throws -> Int64 {
            let items = try await catalog.libraryItems(matching: LibraryFilter(groupsPairs: false))
            return try #require(items.first { $0.fileName == fileName }).versionID
        }

        func versions(_ names: [String]) async throws -> [Int64] {
            var ids: [Int64] = []
            for name in names { ids.append(try await version(name)) }
            return ids
        }

        func run(_ names: [String], _ settings: ExportSettings, to output: String = "Out",
                 policy: ExportConflictPolicy = .keepBoth, job: ExportJob? = nil) async throws -> ExportSummary {
            let request = ExportRequest(versionIDs: try await versions(names), settings: settings,
                                        destination: root.appending(path: output), policy: policy)
            return await (job ?? self.job).run(request)
        }
    }

    /// iso.heic and apple.jpg with HDR on; plain.jpg (no gain map); off.heic
    /// (a gain map, HDR off).
    static func makeLibrary(_ root: URL) async throws -> Library {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Written by ImageIO, so it decodes upright (a turned HEIC Core Image writes doesn't, #316).
        try HDRTestImages.writeISOGainMapThroughImageIO(to: folder.appending(path: "iso.heic"), width: 320, height: 240,
                                                        seed: 1, orientation: 6)
        try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "apple.jpg"), width: 320, height: 240, seed: 2,
                                                container: .jpeg, kind: .apple)
        try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "off.heic"), width: 320, height: 240, seed: 3,
                                                kind: .iso)
        var exif = SyntheticImages.Exif(dateTimeOriginal: "2024:05:01 10:00:00")
        exif.latitude = 45.5
        exif.longitude = -122.6
        try SyntheticImages.writeJPEG(to: folder.appending(path: "plain.jpg"), width: 320, height: 240, seed: 4, exif: exif)
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        let library = Library(root: root, folder: folder, catalog: catalog,
                              job: ExportJob(catalog: catalog, renderer: ExportRenderer()))
        for name in ["iso.heic", "apple.jpg"] {
            try await catalog.setEditStack(Self.hdrOn, forVersion: try await library.version(name), historyLabel: "Turn On HDR")
        }
        // Library fields on the plain photo and on both HDR photos, so the exports at every metadata
        // level but None carry an IPTC block with several records (whose order can differ between
        // two exports, #302) and an XMP packet: the comparisons below must hold with them.
        for name in ["plain.jpg", "iso.heic", "apple.jpg"] {
            let version = try await library.version(name)
            let image = try #require(try await catalog.details(forVersion: version)?.image.id)
            try await catalog.applySidecarValues(Self.libraryFields, toImage: image)
        }
        return library
    }

    static let libraryFields = SidecarValues(keywords: ["dog", "beach"], creator: "Pat Doe", rights: "© Pat Doe",
                                             caption: "At the shore", usageTerms: "Ask first", title: "Shore")

    /// Exposure +0.3 with the HDR choice on.
    static var hdrOn: EditStack {
        var values = Adjustments()
        values.exposure.ev = 0.3
        values.hdr.isOn = true
        return values.editStack
    }

    static func settings(_ change: (inout ExportSettings) -> Void = { _ in }) -> ExportSettings {
        var settings = ExportSettings()
        settings.hdr = true
        change(&settings)
        return settings
    }

    /// How a file reads back with a gain map: the form its bytes hold (nil
    /// when `GainMapParts` can't take it apart), whether ImageIO reads an ISO
    /// 21496-1 gain map, and the headroom Core Image reads.
    struct ReadBack {
        var form: GainMapAttachment.Form?
        var iso: Bool
        var headroom: Float
    }

    /// Nil when ImageIO reads no gain map of either kind.
    static func gainMap(_ url: URL) -> ReadBack? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        guard iso || apple else { return nil }
        let headroom = CIImage(contentsOf: url, options: [.expandToHDR: true])?.contentHeadroom ?? 0
        let form = (try? Data(contentsOf: url)).flatMap { try? GainMapParts($0).form }
        return ReadBack(form: form, iso: iso, headroom: headroom)
    }

    /// AC2 (ruling 17): the file reads back with a gain map and headroom
    /// above 1, in the form this Mac's Core Image writes
    /// (`GainMapAttachmentTests.macOSForm`, ISO 21496-1 on macOS 27 or
    /// later); in the ISO form ImageIO reads it as ISO 21496-1.
    static func meetsAC2(_ url: URL) -> Bool {
        guard let read = gainMap(url), read.headroom > 1, let form = read.form,
              form == GainMapAttachmentTests.macOSForm else { return false }
        return form == .xmp || read.iso
    }

    /// For a failure's message: how `url` read back and its segments.
    static func explain(_ url: URL) -> String {
        let read = gainMap(url).map { "form \($0.form.map { "\($0)" } ?? "unknown"), iso \($0.iso), headroom \($0.headroom)" }
        return "\(url.lastPathComponent): \(read ?? "no gain map"), expected form "
            + "\(GainMapAttachmentTests.macOSForm.map { "\($0)" } ?? "none: Core Image's file is refused"); "
            + ((try? Data(contentsOf: url)).map(GainMapAttachmentTests.describe) ?? "unreadable")
    }

    /// An HDR file with its two inserted segments and its gain map taken out:
    /// path B keeps the SDR export's bytes, so this is that file.
    static func strippedOfGainMap(_ data: Data) throws -> Data {
        let parts = try GainMapParts(data)
        let primary = data.prefix(data.count - parts.gainMap.count)
        let segments = try JPEGSegments(primary)
        var out = Data()
        var at = 0
        for segment in segments.segments where segment.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: primary)
            || segment.isAPP2(starting: GainMapAttachment.isoIdentifier, in: primary) {
            out.append(primary[at..<segment.range.lowerBound])
            at = segment.range.upperBound
        }
        out.append(primary[at...])
        return out
    }

    /// The quantization tables (DQT segments) of a JPEG's primary picture.
    static func quantizationTables(_ data: Data) throws -> [Data] {
        let segments = try JPEGSegments(data)
        return segments.segments.filter { $0.marker == 0xDB }.map { Data(data[$0.range]) }
    }

    static func properties(_ url: URL) throws -> [String: Any] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
    }

    /// A JPEG export taken apart as AC1, AC3 and AC8 compare it. The
    /// compressed picture: from the first segment that is not APPn or a
    /// comment (frame header, Huffman and quantization tables, restart
    /// interval) through the scan to the end of the data. The color
    /// profile's segments (none for sRGB) and the JFIF segment. The
    /// metadata segments by marker and size only: the order of records
    /// inside a block can differ between two exports of one photo (#302:
    /// the IPTC block's records and its digest), so their bytes are not
    /// compared; their fields and values are, through ImageIO
    /// (`expectSameMetadata`).
    struct ExportParts: Equatable {
        struct Block: Equatable {
            var marker: UInt8
            var size: Int
        }

        var picture: Data
        var profile: Data
        var jfif: Data?
        var metadataBlocks: [Block]

        /// `data`: a whole SDR export, or an HDR export's primary picture
        /// with its two inserted segments taken out (`strippedOfGainMap`).
        init(_ data: Data) throws {
            let data = Data(data) // indices from 0, as `JPEGSegments` counts them
            let segments = try JPEGSegments(data).segments
            let start = segments.first { !(0xE0...0xEF).contains($0.marker) && $0.marker != 0xFE }?.range.lowerBound
            let pictureStart = try #require(start, "no segment after the metadata")
            picture = data[pictureStart...]
            let iccIdentifier = Data("ICC_PROFILE\u{0}".utf8)
            profile = segments.filter { $0.isAPP2(starting: iccIdentifier, in: data) }
                .reduce(into: Data()) { $0.append(data[$1.range]) }
            let jfifIdentifier = Data("JFIF\u{0}".utf8)
            jfif = segments.first { $0.marker == 0xE0 && data[$0.payload].starts(with: jfifIdentifier) }
                .map { Data(data[$0.range]) }
            metadataBlocks = segments.filter { $0.range.upperBound <= pictureStart }
                .map { Block(marker: $0.marker, size: $0.range.count) }
        }
    }

    /// The IPTC (IIM) block of a JPEG's APP13 segment, as AC8 compares it
    /// (RI-E3): its records sorted, so their order (#302) is not compared;
    /// the block's other Photoshop resources byte for byte, except the
    /// digest of the records (resource 0x0425), which follows their order.
    struct IIMBlock: Equatable {
        struct Resource: Equatable {
            var id: UInt16
            var data: Data
        }

        /// Each record whole (1C, record number, dataset number, length,
        /// value), sorted by its bytes.
        var records: [[UInt8]]
        var otherResources: [Resource]
        /// The digest resource's size (nil when there is none).
        var digestSize: Int?

        /// nil when the JPEG has no Photoshop APP13 segment.
        init?(_ jpeg: Data) throws {
            let data = Data(jpeg)
            let identifier = Data("Photoshop 3.0\u{0}".utf8)
            guard let segment = try JPEGSegments(data).segments.first(where: {
                $0.marker == 0xED && data[$0.payload].starts(with: identifier)
            }) else { return nil }
            let bytes = [UInt8](data[segment.payload])
            func uint16(_ at: Int) -> Int { Int(bytes[at]) << 8 | Int(bytes[at + 1]) }
            var records: [[UInt8]] = [], others: [Resource] = [], digestSize: Int?
            var at = identifier.count
            while at < bytes.count {
                try #require(at + 12 <= bytes.count && bytes[at..<at + 4].elementsEqual("8BIM".utf8),
                             "Photoshop resource at \(at)")
                let id = UInt16(uint16(at + 4))
                let nameLength = Int(bytes[at + 6])
                at += 6 + (nameLength + 2) / 2 * 2 // the name, a Pascal string padded to an even length
                try #require(at + 4 <= bytes.count)
                let size = uint16(at) << 16 | uint16(at + 2)
                at += 4
                try #require(at + size <= bytes.count, "resource \(id) runs past the segment")
                let value = Array(bytes[at..<at + size])
                switch id {
                case 0x0404:
                    var record = 0
                    while record < value.count {
                        try #require(record + 5 <= value.count && value[record] == 0x1C, "IIM record at \(record)")
                        let length = Int(value[record + 3]) << 8 | Int(value[record + 4])
                        try #require(length & 0x8000 == 0, "extended IIM record length") // never written by ImageIO
                        try #require(record + 5 + length <= value.count)
                        records.append(Array(value[record..<record + 5 + length]))
                        record += 5 + length
                    }
                case 0x0425: digestSize = size
                default: others.append(Resource(id: id, data: Data(value)))
                }
                at += (size + 1) / 2 * 2
            }
            self.records = records.sorted { $0.lexicographicallyPrecedes($1) }
            self.otherResources = others
            self.digestSize = digestSize
        }

        /// Whether a record of IIM record 2 (application) has `dataset`.
        func has(dataset: UInt8) -> Bool { records.contains { $0[1] == 2 && $0[2] == dataset } }
    }

    /// ImageIO's XMP view of a file (`CGImageSourceCopyMetadataAtIndex`, which
    /// also holds the tags ImageIO makes from Exif and IPTC): each top-level
    /// tag by its prefixed name, with its value, nested values and
    /// qualifiers as text (an unordered array's items sorted). Empty when
    /// ImageIO gives no view.
    static func xmpView(_ url: URL) throws -> [String: String] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else { return [:] }
        var tags: [String: String] = [:]
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
            tags[path as String] = xmpText(tag)
            return true
        }
        return tags
    }

    /// One XMP tag as text: its value (items of an array, fields of a
    /// structure, each with its name) and its qualifiers (`xml:lang`).
    static func xmpText(_ tag: CGImageMetadataTag) -> String {
        func tags(_ value: Any?) -> [CGImageMetadataTag] {
            ((value as? [AnyObject]) ?? []).map { unsafeDowncast($0, to: CGImageMetadataTag.self) }
        }
        func name(_ tag: CGImageMetadataTag) -> String {
            "\(CGImageMetadataTagCopyPrefix(tag).map { $0 as String } ?? ""):\(CGImageMetadataTagCopyName(tag).map { $0 as String } ?? "")"
        }
        let value = CGImageMetadataTagCopyValue(tag)
        var text: String
        switch CGImageMetadataTagGetType(tag) {
        case .arrayUnordered:
            text = "[" + tags(value).map(xmpText).sorted().joined(separator: ", ") + "]"
        case .arrayOrdered, .alternateArray, .alternateText:
            text = "[" + tags(value).map(xmpText).joined(separator: ", ") + "]"
        case .structure:
            let fields = ((value as? [String: AnyObject]) ?? [:]).values
                .map { unsafeDowncast($0, to: CGImageMetadataTag.self) }
            text = "{" + fields.map { "\(name($0))=\(xmpText($0))" }.sorted().joined(separator: ", ") + "}"
        default:
            text = value.map { "\($0)" } ?? ""
        }
        let qualifiers = tags(CGImageMetadataTagCopyQualifiers(tag)).map { "\(name($0))=\(xmpText($0))" }.sorted()
        return qualifiers.isEmpty ? text : text + " (" + qualifiers.joined(separator: ", ") + ")"
    }

    /// AC1 and AC8: `file` reads back with `twin`'s metadata fields and
    /// values (ImageIO's dictionaries, so the order of records inside a
    /// block is not compared), profile name and resolution. An HDR file may
    /// add only what describes its gain map (`gainMapKeys`, and in the
    /// XMP-only form `xmpFormKeys`), and ImageIO may leave out its
    /// `{JFIF}` entry (RI-E2, ruled 2026-11-28): the segment itself is
    /// compared byte for byte in `ExportParts`. `unreadIPTC`: the `{IPTC}`
    /// keys ImageIO reports for `twin` and not for `file`, exactly (RI-E3,
    /// ruled 2026-11-28, and Q7, ruled 2026-11-29: ImageIO doesn't read a
    /// gain-map JPEG's IIM block); every other key and value must match.
    /// ImageIO's XMP view is compared the same way: `unreadXMP` are the tags
    /// it has for `twin` and not for `file`, exactly; nothing may be added,
    /// and every other tag has the same value.
    static func expectSameMetadata(_ file: URL, as twin: URL, _ comment: String, unreadIPTC: Set<String> = [],
                                   unreadXMP: Set<String> = [],
                                   sourceLocation: SourceLocation = #_sourceLocation) throws {
        var read = try properties(file)
        var expected = try properties(twin)
        let added = Set(read.keys).subtracting(expected.keys)
        let form = (try? Data(contentsOf: file)).flatMap { try? GainMapParts($0).form }
        let unexpected = unexpectedAdditions(read.filter { added.contains($0.key) }, form: form)
        #expect(unexpected.isEmpty, "\(comment): added \(unexpected.map { "\($0) = \(read[$0] ?? "")" })",
                sourceLocation: sourceLocation)
        for key in added { read[key] = nil }
        if read["{JFIF}"] == nil { expected["{JFIF}"] = nil }
        let iptcKey = kCGImagePropertyIPTCDictionary as String
        let readIPTC = read[iptcKey] as? [String: Any] ?? [:]
        var expectedIPTC = expected[iptcKey] as? [String: Any] ?? [:]
        let unread = Set(expectedIPTC.keys).subtracting(readIPTC.keys)
        #expect(unread == unreadIPTC, "\(comment): IPTC fields ImageIO reads only from the SDR export",
                sourceLocation: sourceLocation)
        for key in unread { expectedIPTC[key] = nil }
        expected[iptcKey] = expectedIPTC.isEmpty && read[iptcKey] == nil ? nil : expectedIPTC
        #expect(NSDictionary(dictionary: read).isEqual(to: expected), "\(comment)", sourceLocation: sourceLocation)

        let readXMP = try xmpView(file)
        var expectedXMP = try xmpView(twin)
        let addedXMP = Set(readXMP.keys).subtracting(expectedXMP.keys)
        #expect(addedXMP.isEmpty, "\(comment): XMP tags added \(addedXMP.sorted())", sourceLocation: sourceLocation)
        let unreadTags = Set(expectedXMP.keys).subtracting(readXMP.keys)
        #expect(unreadTags == unreadXMP, "\(comment): XMP tags ImageIO has only for the SDR export",
                sourceLocation: sourceLocation)
        for key in unreadTags { expectedXMP[key] = nil }
        #expect(readXMP == expectedXMP, "\(comment): XMP values", sourceLocation: sourceLocation)
    }

    /// AC1 (two SDR exports) and AC3 with AC8 (an HDR export with its gain
    /// map taken out against the SDR export): at metadata None the whole
    /// files are byte for byte equal (no IPTC block is written there, so
    /// nothing can be reordered); at every other level the picture, the
    /// profile and the JFIF segment are byte for byte equal, the same
    /// metadata blocks are there at the same sizes, the IPTC block holds the
    /// same records (in any order) and resources, and the metadata reads
    /// back with the same fields and values (but `unreadIPTC`, RI-E3).
    static func expectSameExport(_ data: Data, of file: URL, as twin: URL, metadata: ExportSettings.Metadata,
                                 _ comment: String, unreadIPTC: Set<String> = [], unreadXMP: Set<String> = [],
                                 sourceLocation: SourceLocation = #_sourceLocation) throws {
        let twinData = try Data(contentsOf: twin)
        if metadata == .none {
            #expect(data == twinData, "\(comment): byte for byte", sourceLocation: sourceLocation)
        }
        let parts = try ExportParts(data), twinParts = try ExportParts(twinData)
        #expect(parts.picture == twinParts.picture, "\(comment): picture", sourceLocation: sourceLocation)
        #expect(parts.profile == twinParts.profile, "\(comment): profile", sourceLocation: sourceLocation)
        #expect(parts.jfif == twinParts.jfif, "\(comment): JFIF segment", sourceLocation: sourceLocation)
        #expect(parts.metadataBlocks == twinParts.metadataBlocks, "\(comment): metadata blocks",
                sourceLocation: sourceLocation)
        #expect(try IIMBlock(data) == IIMBlock(twinData), "\(comment): IPTC block", sourceLocation: sourceLocation)
        try expectSameMetadata(file, as: twin, comment, unreadIPTC: unreadIPTC, unreadXMP: unreadXMP,
                               sourceLocation: sourceLocation)
    }

    static func hiddenFiles(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".") }
    }

    // MARK: AC2, R3, AC1

    @Test("AC2, R2, R3: photos with HDR on get an ISO gain map stating their headroom; the others are the SDR export's files")
    func onlyPhotosWithHDROnGetAGainMap() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let names = ["iso.heic", "apple.jpg", "plain.jpg", "off.heic"]
            for metadata in [ExportSettings.Metadata.none, .all] {
                let hdr = try await library.run(names, Self.settings { $0.metadata = metadata }, to: "HDR-\(metadata)")
                let sdr = try await library.run(names, Self.settings { $0.metadata = metadata; $0.hdr = false },
                                                to: "SDR-\(metadata)")
                #expect(hdr.failures.isEmpty && hdr.written.count == 4 && sdr.written.count == 4)
                #expect(Set(hdr.writtenInHDR.map(\.lastPathComponent)) == ["iso.jpg", "apple.jpg"])
                #expect(sdr.writtenInHDR.isEmpty)
                for url in hdr.written {
                    let name = url.lastPathComponent
                    let twin = root.appending(path: "SDR-\(metadata)/\(name)")
                    if metadata == .all, name != "off.jpg" {
                        // The comparison has records to reorder: an IPTC block with several.
                        let iptc = try Self.properties(twin)[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
                        #expect(iptc?[kCGImagePropertyIPTCKeywords as String] as? [String] == ["beach", "dog"], "\(name)")
                        #expect(iptc?[kCGImagePropertyIPTCCopyrightNotice as String] as? String == "© Pat Doe", "\(name)")
                    }
                    if hdr.writtenInHDR.contains(url) {
                        let read = try #require(Self.gainMap(url), "\(Self.explain(url))")
                        let original = try #require(try GainMap.read(library.folder.appending(path: name == "iso.jpg" ? "iso.heic" : "apple.jpg")))
                        #expect(Self.meetsAC2(url), "\(Self.explain(url))")
                        #expect(abs(read.headroom / original.headroom - 1) <= 0.01, "\(name): \(read.headroom)")
                        // AC3, AC8: with its gain map taken out, the base is the SDR export of the same run.
                        try Self.expectSameExport(Self.strippedOfGainMap(Data(contentsOf: url)), of: url, as: twin,
                                                  metadata: metadata, "\(name), \(metadata)",
                                                  unreadXMP: Self.unreadXMPWithLibraryFields[metadata] ?? [])
                    } else {
                        // R3, AC1 within one run: a photo without HDR on is the same export either way.
                        #expect(Self.gainMap(url) == nil, "\(name)")
                        try Self.expectSameExport(Data(contentsOf: url), of: url, as: twin, metadata: metadata,
                                                  "\(name), \(metadata)")
                    }
                }
            }
        }
    }

    // MARK: AC3, AC8, AC17

    @Test("AC3, AC8, AC17: at every metadata level and two qualities the HDR file keeps the SDR export's picture, profile, metadata, resolution and quality tables",
          arguments: ExportSettings.Metadata.allCases)
    func keepsTheSDRExport(_ metadata: ExportSettings.Metadata) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            var tables: [Double: [Data]] = [:]
            for quality in [0.9, 0.5] {
                for name in ["iso.heic", "apple.jpg"] {
                    let settings = Self.settings {
                        $0.metadata = metadata
                        $0.jpegQuality = quality
                        $0.ppi = 240
                        $0.colorSpace = .displayP3
                    }
                    let tag = "\(metadata)-\(quality)"
                    let hdr = try await library.run([name], settings, to: "HDR-\(tag)")
                    let sdr = try await library.run([name], Self.settings {
                        $0 = settings
                        $0.hdr = false
                    }, to: "SDR-\(tag)")
                    let file = try #require(hdr.writtenInHDR.first), twin = try #require(sdr.written.first)
                    let data = try Data(contentsOf: file), sdrData = try Data(contentsOf: twin)
                    let stripped = try Self.strippedOfGainMap(data)
                    // AC3: compressed picture and profile byte for byte; AC8: the same metadata
                    // fields and values, and the SDR export's JFIF segment byte for byte (RI-E2).
                    try Self.expectSameExport(stripped, of: file, as: twin, metadata: metadata, "\(name) \(tag)",
                                              unreadXMP: Self.unreadXMPWithLibraryFields[metadata] ?? [])
                    // The fixture has what those comparisons need: a Display P3 profile and a JFIF
                    // segment (an sRGB export carries no profile segment).
                    let parts = try ExportParts(stripped), sdrParts = try ExportParts(sdrData)
                    #expect(!sdrParts.profile.isEmpty && parts.profile == sdrParts.profile, "\(name) \(tag): profile")
                    #expect(sdrParts.jfif != nil && parts.jfif == sdrParts.jfif, "\(name) \(tag): JFIF")
                    // AC17: the base's quality tables are the SDR export's at this quality.
                    let hdrTables = try Self.quantizationTables(data), sdrTables = try Self.quantizationTables(sdrData)
                    #expect(!hdrTables.isEmpty && hdrTables == sdrTables, "\(name) \(tag)")
                    tables[quality] = hdrTables
                    // AC8: the same profile and resolution as read back.
                    let read = try Self.properties(file), expected = try Self.properties(twin)
                    #expect(read[kCGImagePropertyDPIWidth as String] as? Int == 240)
                    #expect(read[kCGImagePropertyDPIHeight as String] as? Int == 240)
                    #expect(read[kCGImagePropertyProfileName as String] as? String
                            == expected[kCGImagePropertyProfileName as String] as? String)
                }
            }
            // The two qualities compress differently, so the comparison above can tell.
            #expect(tables[0.9] != tables[0.5])
        }
    }

    /// RI-E3 (owner, 2026-11-28, option (a), accepted and documented) and Q7
    /// (owner, 2026-11-29, extended to seven more fields): the HDR file holds
    /// the SDR export's IPTC (IIM) block, but when the file is a gain-map JPEG
    /// that also has an XMP packet (the export writes one when the photo has a
    /// library field: a title, keyword, creator and the like), ImageIO doesn't
    /// report that block's fields. So the `{IPTC}` fields that reach the export
    /// only through the block, and the four date fields ImageIO derives from
    /// Exif (both originals here have a library field), are reported for the
    /// SDR export and not for the HDR file. Fields the export also writes as
    /// XMP still read. Without a library field ImageIO reads all sixteen back
    /// from the HDR file (see the `iptc` fixture below), so the block is read;
    /// what is left out depends on the XMP packet. Measured on macOS 27.2.1;
    /// pinned per original and level, so the test fails if the set grows or
    /// shrinks.
    static let unreadIPTC: [String: [ExportSettings.Metadata: Set<String>]] = [
        "dated.heic": [
            .all: derivedDates, .noLocation: derivedDates, .copyright: [], .none: [],
        ],
        "iptc.heic": [
            .all: iimOnlyPlaces.union(iimOnlyOthers).union(iimOnlyMore),
            .noLocation: iimOnlyOthers.union(iimOnlyMore), .copyright: [], .none: [],
        ],
    ]

    /// The same in ImageIO's XMP view (`xmpView`): the tags ImageIO makes
    /// from the IPTC fields above, and its marker that it read an IIM block.
    /// The derived dates make no tag of their own there (ImageIO's
    /// `photoshop:DateCreated` comes from Exif and reads from both files).
    static let unreadXMP: [String: [ExportSettings.Metadata: Set<String>]] = [
        "dated.heic": [
            .all: [iimMarker], .noLocation: [iimMarker], .copyright: [], .none: [],
        ],
        "iptc.heic": [
            .all: iimOnlyPlaceTags.union(iimOnlyOtherTags).union(iimOnlyMoreTags).union([iimMarker]),
            .noLocation: iimOnlyOtherTags.union(iimOnlyMoreTags).union([iimMarker]), .copyright: [], .none: [],
        ],
    ]

    /// Derived by ImageIO from Exif's capture date; stored in neither file.
    static let derivedDates: Set<String> = [
        kCGImagePropertyIPTCDateCreated as String, kCGImagePropertyIPTCTimeCreated as String,
        kCGImagePropertyIPTCDigitalCreationDate as String, kCGImagePropertyIPTCDigitalCreationTime as String,
    ]
    static let iimOnlyPlaces: Set<String> = [
        kCGImagePropertyIPTCCity as String, kCGImagePropertyIPTCProvinceState as String,
        kCGImagePropertyIPTCCountryPrimaryLocationName as String,
        kCGImagePropertyIPTCCountryPrimaryLocationCode as String, kCGImagePropertyIPTCSubLocation as String,
    ]
    static let iimOnlyOthers: Set<String> = [
        kCGImagePropertyIPTCHeadline as String, kCGImagePropertyIPTCCredit as String,
        kCGImagePropertyIPTCSource as String, kCGImagePropertyIPTCSpecialInstructions as String,
    ]
    /// Q7's seven.
    static let iimOnlyMore: Set<String> = [
        kCGImagePropertyIPTCCategory as String, kCGImagePropertyIPTCSupplementalCategory as String,
        kCGImagePropertyIPTCUrgency as String, kCGImagePropertyIPTCOriginalTransmissionReference as String,
        kCGImagePropertyIPTCWriterEditor as String, kCGImagePropertyIPTCSubjectReference as String,
        kCGImagePropertyIPTCObjectAttributeReference as String,
    ]

    /// ImageIO's XMP tags for `iimOnlyPlaces` (Sub-location is
    /// `Iptc4xmpCore:Location`), `iimOnlyOthers` (Headline twice) and
    /// `iimOnlyMore`, and its IIM marker.
    static let iimOnlyPlaceTags: Set<String> = [
        "photoshop:City", "photoshop:State", "photoshop:Country", "Iptc4xmpCore:CountryCode", "Iptc4xmpCore:Location",
    ]
    static let iimOnlyOtherTags: Set<String> = [
        "photoshop:Headline", "Iptc4xmpExt:Headline", "photoshop:Credit", "photoshop:Source", "photoshop:Instructions",
    ]
    static let iimOnlyMoreTags: Set<String> = [
        "photoshop:Category", "photoshop:SupplementalCategories", "photoshop:Urgency",
        "photoshop:TransmissionReference", "photoshop:CaptionWriter", "Iptc4xmpCore:SubjectCode",
        "Iptc4xmpCore:IntellectualGenre",
    ]
    static let iimMarker = "iio:hasIIM"

    /// What ImageIO's XMP view lacks for an HDR file of a photo with
    /// library fields and no IPTC of its own (`makeLibrary`'s): only its IIM
    /// marker, at every level that writes an IPTC block (all but None; at
    /// Copyright only the creator and copyright). Measured on macOS 27.2.1.
    static let unreadXMPWithLibraryFields: [ExportSettings.Metadata: Set<String>] = [
        .all: [iimMarker], .noLocation: [iimMarker], .copyright: [iimMarker], .none: [],
    ]

    /// IIM record 2 dataset numbers (IPTC IIM 4.2) of the fields above.
    static let iimDataset: [String: UInt8] = [
        kCGImagePropertyIPTCObjectAttributeReference as String: 4, kCGImagePropertyIPTCUrgency as String: 10,
        kCGImagePropertyIPTCSubjectReference as String: 12, kCGImagePropertyIPTCCategory as String: 15,
        kCGImagePropertyIPTCSupplementalCategory as String: 20,
        kCGImagePropertyIPTCSpecialInstructions as String: 40, kCGImagePropertyIPTCDateCreated as String: 55,
        kCGImagePropertyIPTCTimeCreated as String: 60, kCGImagePropertyIPTCDigitalCreationDate as String: 62,
        kCGImagePropertyIPTCDigitalCreationTime as String: 63, kCGImagePropertyIPTCCity as String: 90,
        kCGImagePropertyIPTCSubLocation as String: 92, kCGImagePropertyIPTCProvinceState as String: 95,
        kCGImagePropertyIPTCCountryPrimaryLocationCode as String: 100,
        kCGImagePropertyIPTCCountryPrimaryLocationName as String: 101,
        kCGImagePropertyIPTCOriginalTransmissionReference as String: 103, kCGImagePropertyIPTCHeadline as String: 105,
        kCGImagePropertyIPTCCredit as String: 110, kCGImagePropertyIPTCSource as String: 115,
        kCGImagePropertyIPTCWriterEditor as String: 122,
    ]

    @Test("AC8, RI-E3, Q7: from originals with a capture date or IPTC-only fields, the HDR file holds the SDR export's IPTC block and ImageIO leaves out exactly the pinned fields and XMP tags",
          arguments: ExportSettings.Metadata.allCases)
    func iptcBlockKeptThoughImageIODoesNotReadIt(_ metadata: ExportSettings.Metadata) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // dated: capture and digitized dates with their offsets, as a camera or phone writes them
            // (and one library keyword, below); no IPTC of its own. ImageIO derives DateCreated and
            // TimeCreated from the first, DigitalCreationDate and DigitalCreationTime from the second.
            try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "dated.heic"), width: 320, height: 240,
                                                    seed: 6, kind: .iso, metadata: [
                                                        kCGImagePropertyExifDictionary as String: [
                                                            kCGImagePropertyExifDateTimeOriginal as String: "2024:05:01 10:15:30",
                                                            kCGImagePropertyExifOffsetTimeOriginal as String: "+02:00",
                                                            kCGImagePropertyExifDateTimeDigitized as String: "2024:05:01 10:15:30",
                                                            kCGImagePropertyExifOffsetTimeDigitized as String: "+02:00",
                                                        ],
                                                    ])
            // iptc: the original's own IPTC fields that reach the export only through its IPTC block
            // (RI-E3's nine and Q7's seven), and Object Name, which the import makes the library's
            // title; no date. That library field is what makes ImageIO leave the sixteen out: the
            // export then writes an XMP packet of the library's fields (checked below), and ImageIO
            // reads them from the SDR export's IPTC block only. Measured on macOS 27.2.1: without
            // Object Name the HDR file reads back all sixteen, its XMP view lacking only `iio:hasIIM`.
            let iptcFields: [String: Any] = [
                kCGImagePropertyIPTCCity as String: "Probetown",
                kCGImagePropertyIPTCProvinceState as String: "Probe State",
                kCGImagePropertyIPTCCountryPrimaryLocationName as String: "Probeland",
                kCGImagePropertyIPTCCountryPrimaryLocationCode as String: "PRB",
                kCGImagePropertyIPTCSubLocation as String: "Old Harbor",
                kCGImagePropertyIPTCHeadline as String: "Probe headline",
                kCGImagePropertyIPTCCredit as String: "Probe Credit",
                kCGImagePropertyIPTCSource as String: "Probe Source",
                kCGImagePropertyIPTCSpecialInstructions as String: "Probe instructions",
                kCGImagePropertyIPTCObjectName as String: "Probe object",
                kCGImagePropertyIPTCCategory as String: "ABC",
                kCGImagePropertyIPTCSupplementalCategory as String: ["SuppOne", "SuppTwo"],
                kCGImagePropertyIPTCUrgency as String: "5",
                kCGImagePropertyIPTCOriginalTransmissionReference as String: "Job42",
                kCGImagePropertyIPTCWriterEditor as String: ["Probe Writer"],
                kCGImagePropertyIPTCSubjectReference as String: ["IPTC:01000000"],
                kCGImagePropertyIPTCObjectAttributeReference as String: ["IPTC:011:Feature"],
            ]
            try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "iptc.heic"), width: 320, height: 240,
                                                    seed: 7, kind: .iso,
                                                    metadata: [kCGImagePropertyIPTCDictionary as String: iptcFields])
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
            let library = Library(root: root, folder: folder, catalog: catalog,
                                  job: ExportJob(catalog: catalog, renderer: ExportRenderer()))
            for name in ["dated.heic", "iptc.heic"] {
                try await catalog.setEditStack(Self.hdrOn, forVersion: try await library.version(name),
                                               historyLabel: "Turn On HDR")
            }
            let dated = try #require(try await catalog.details(forVersion: try await library.version("dated.heic"))?.image.id)
            try await catalog.applySidecarValues(SidecarValues(keywords: ["dog"]), toImage: dated)
            let iptcImage = try #require(try await catalog.details(forVersion: try await library.version("iptc.heic"))?.image)
            #expect(iptcImage.title == "Probe object", "iptc.heic: a library field, the title")

            for name in ["dated.heic", "iptc.heic"] {
                let settings = Self.settings {
                    $0.metadata = metadata
                    $0.colorSpace = .displayP3
                }
                let hdr = try await library.run([name], settings, to: "HDR-\(name)")
                let sdr = try await library.run([name], Self.settings {
                    $0 = settings
                    $0.hdr = false
                }, to: "SDR-\(name)")
                let file = try #require(hdr.writtenInHDR.first, "\(name)"), twin = try #require(sdr.written.first)
                let unread = try #require(Self.unreadIPTC[name]?[metadata])
                let unreadXMP = try #require(Self.unreadXMP[name]?[metadata])
                let stripped = try Self.strippedOfGainMap(Data(contentsOf: file))
                // AC3 and AC8 as `keepsTheSDRExport` checks them, with the IPTC block's records compared
                // in any order (#302), and ImageIO leaving out exactly `unread` from its properties and
                // `unreadXMP` from its XMP view.
                try Self.expectSameExport(stripped, of: file, as: twin, metadata: metadata, "\(name) \(metadata)",
                                          unreadIPTC: unread, unreadXMP: unreadXMP)

                if name == "iptc.heic", metadata == .all || metadata == .noLocation {
                    // The fixture does what Q7 needs: the export writes the library's title as XMP,
                    // and the SDR export reads back the original's values of the fields left out.
                    let sdrXMP = try Self.xmpView(twin)
                    #expect(sdrXMP["dc:title"]?.contains("Probe object") == true, "\(metadata): \(sdrXMP)")
                    let sdrIPTC = try Self.properties(twin)[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
                    for key in unread {
                        // A list's items in any order: the IPTC block's records can be (#302).
                        let value = try #require(iptcFields[key], "\(key)"), read = sdrIPTC?[key]
                        let same = (value as? [String]).map { $0.sorted() == (read as? [String])?.sorted() }
                            ?? ((read as? NSObject)?.isEqual(value) == true)
                        #expect(same, "\(metadata): \(key) \(String(describing: read))")
                    }
                }

                // Where something is left out, the fields are in the HDR file's IPTC block (the SDR
                // export's, compared above), but the derived dates, which are in neither.
                let block = try IIMBlock(Data(contentsOf: file)), sdrBlock = try IIMBlock(Data(contentsOf: twin))
                if !unread.isEmpty {
                    // ImageIO derives or reports these only from a block it reads, so there is one.
                    #expect(block?.records.isEmpty == false, "\(name) \(metadata): IPTC records")
                }
                for key in unread {
                    let dataset = try #require(Self.iimDataset[key], "\(key)")
                    let stored = !Self.derivedDates.contains(key)
                    #expect(block?.has(dataset: dataset) == stored, "\(name) \(metadata): \(key) in the HDR file")
                    #expect(sdrBlock?.has(dataset: dataset) == stored, "\(name) \(metadata): \(key) in the SDR export")
                }
                // The capture date reads the same from both wherever Exif is kept.
                let exif = try Self.properties(file)[kCGImagePropertyExifDictionary as String] as? [String: Any]
                if name == "dated.heic", metadata == .all || metadata == .noLocation {
                    #expect(exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String == "2024:05:01 10:15:30",
                            "\(metadata)")
                }
            }
        }
    }

    @Test("R8, AC19: the appended gain map picture carries no Exif or IPTC at any metadata level, and XMP only to describe the gain map where there is no ISO 21496-1 data, from a master with GPS, Exif and library fields")
    func gainMapPictureHoldsNoMetadata() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let master: [String: Any] = [
                kCGImagePropertyGPSDictionary as String: [
                    kCGImagePropertyGPSLatitude as String: 45.5, kCGImagePropertyGPSLatitudeRef as String: "N",
                    kCGImagePropertyGPSLongitude as String: 122.6, kCGImagePropertyGPSLongitudeRef as String: "W",
                ],
                kCGImagePropertyExifDictionary as String: [
                    kCGImagePropertyExifDateTimeOriginal as String: "2024:05:01 10:00:00",
                    kCGImagePropertyExifLensModel as String: "Probe Lens 23mm",
                ],
                kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFMake as String: "Probe Maker"],
                kCGImagePropertyIPTCDictionary as String: [kCGImagePropertyIPTCCity as String: "Probetown"],
            ]
            try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "gps.heic"), width: 320, height: 240,
                                                    seed: 5, kind: .iso, metadata: master)
            // The master holds what the check looks for, or the check proves nothing.
            let masterProperties = try Self.properties(folder.appending(path: "gps.heic"))
            #expect(masterProperties[kCGImagePropertyGPSDictionary as String] != nil)
            #expect(masterProperties[kCGImagePropertyExifDictionary as String] != nil)
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
            let library = Library(root: root, folder: folder, catalog: catalog,
                                  job: ExportJob(catalog: catalog, renderer: ExportRenderer()))
            let version = try await library.version("gps.heic")
            try await catalog.setEditStack(Self.hdrOn, forVersion: version, historyLabel: "Turn On HDR")
            let image = try #require(try await catalog.details(forVersion: version)?.image.id)
            try await catalog.applySidecarValues(Self.libraryFields, toImage: image)

            for metadata in ExportSettings.Metadata.allCases {
                let summary = try await library.run(["gps.heic"], Self.settings { $0.metadata = metadata },
                                                    to: "Out-\(metadata)")
                let file = try #require(summary.writtenInHDR.first, "\(metadata)")
                let data = try Data(contentsOf: file)
                let parts = try GainMapParts(data)
                let gainMap = parts.gainMap
                #expect(parts.form == GainMapAttachmentTests.macOSForm, "\(metadata): \(Self.explain(file))")
                let segments = try JPEGSegments(gainMap).segments
                // APP13 is IPTC: never in the gain map picture. APP1 is Exif or XMP: none in the ISO
                // form; in the XMP-only form exactly one, the XMP packet, and no other APPn or comment
                // but the color profile.
                #expect(!segments.contains { $0.marker == 0xED }, "\(metadata): \(Self.explain(file))")
                let xmpIdentifier = Data("http://ns.adobe.com/xap/1.0/\u{0}".utf8)
                let iccIdentifier = Data("ICC_PROFILE\u{0}".utf8)
                let app1 = segments.filter { $0.marker == 0xE1 }
                switch parts.form {
                case .iso:
                    #expect(app1.isEmpty, "\(metadata): \(Self.explain(file))")
                case .xmp:
                    let packet = try #require(app1.count == 1 ? app1.first : nil, "\(metadata): \(Self.explain(file))")
                    #expect(packet.starts(with: xmpIdentifier, in: gainMap), "\(metadata): \(Self.explain(file))")
                    let others = segments.filter {
                        ((0xE0...0xEF).contains($0.marker) || $0.marker == 0xFE) && $0.marker != 0xE1
                            && !$0.isAPP2(starting: iccIdentifier, in: gainMap)
                    }
                    #expect(others.isEmpty, "\(metadata): \(Self.explain(file))")
                    // Read by ImageIO's XMP parser, not the product's: only AC19's properties.
                    let xmp = Data(gainMap[(packet.payload.lowerBound + xmpIdentifier.count)..<packet.payload.upperBound])
                    let found = try #require(Self.xmpProperties(xmp), "\(metadata)")
                    #expect(!found.isEmpty && Set(found).isSubset(of: Self.gainMapXMPProperties),
                            "\(metadata): \(found.filter { !Self.gainMapXMPProperties.contains($0) })")
                }
                for text in ["Probe Lens", "Probe Maker", "Probetown", "Pat Doe", "Shore", "beach"] {
                    #expect(gainMap.range(of: Data(text.utf8)) == nil, "\(metadata): \(text)")
                }
                // The primary picture follows the level: no location at No Location or None, nothing at None.
                let read = try Self.properties(file)
                if metadata == .noLocation || metadata == .none {
                    #expect(read[kCGImagePropertyGPSDictionary as String] == nil, "\(metadata)")
                }
                if metadata == .none {
                    #expect(read[kCGImagePropertyIPTCDictionary as String] == nil, "\(metadata)")
                    #expect((read[kCGImagePropertyExifDictionary as String] as? [String: Any])?[
                        kCGImagePropertyExifLensModel as String] == nil, "\(metadata)")
                }
            }
        }
    }

    /// The properties of an XMP packet as ImageIO's parser reads them
    /// (namespace and name), without ImageIO's own marker `iio:hasXMP`,
    /// which is its reading, not a property in the file. Nil when it can't.
    static func xmpProperties(_ packet: Data) -> [String]? {
        guard let tags = CGImageMetadataCreateFromXMPData(packet as CFData) else { return nil }
        var found: [String] = []
        CGImageMetadataEnumerateTagsUsingBlock(tags, nil, nil) { _, tag in
            let namespace = CGImageMetadataTagCopyNamespace(tag) as String? ?? ""
            if namespace != "http://ns.apple.com/ImageIO/1.0/" {
                found.append(namespace + (CGImageMetadataTagCopyName(tag) as String? ?? ""))
            }
            return true
        }
        return found
    }

    /// AC19: the only XMP properties a gain map picture may hold, and only
    /// where the file has no ISO 21496-1 gain map (namespace and name).
    static let gainMapXMPProperties: Set<String> = Set(
        ["Version", "GainMapMin", "GainMapMax", "Gamma", "OffsetSDR", "OffsetHDR", "BaseHeadroom", "AlternateHeadroom",
         "BaseRenditionIsHDR"].map { "http://ns.adobe.com/hdr-gain-map/1.0/" + $0 }
        + ["AuxiliaryImageType", "NativeFormat", "StoredFormat"].map { "http://ns.apple.com/pixeldatainfo/1.0/" + $0 })

    /// Properties ImageIO reports for a file with a gain map and not for one
    /// without: they describe the gain map and its index.
    static let gainMapKeys: Set<String> = [kCGImagePropertyGroups as String, "{MPF}", "Groups"]

    /// What ImageIO may also report for an HDR file in the XMP-only form and
    /// not for its SDR export: a top-level `Headroom`, seen on macOS 26.7.2
    /// (CI run 46308386047) and accepted by the owner under O3 on
    /// 2026-11-29. It describes the gain map, nothing about the photo. Not
    /// allowed in the ISO form, where 27.2.1 reports no such property.
    static let xmpFormKeys: Set<String> = ["Headroom"]

    /// The keys of `added` (properties an HDR file reads back with and its
    /// SDR export doesn't) that AC8 doesn't allow for a file of `form`:
    /// anything but `gainMapKeys`, and in the XMP-only form `Headroom` only
    /// as a headroom (a finite number of at least 1). Sorted.
    static func unexpectedAdditions(_ added: [String: Any], form: GainMapAttachment.Form?) -> [String] {
        added.filter { key, value in
            if gainMapKeys.contains(key) { return false }
            guard form == .xmp, xmpFormKeys.contains(key) else { return true }
            guard let headroom = (value as? NSNumber)?.doubleValue else { return true }
            return !(headroom.isFinite && headroom >= 1)
        }.keys.sorted()
    }

    @Test("AC8, O3: ImageIO's top-level Headroom is allowed only for a file in the XMP-only form, and only as a headroom")
    func headroomOnlyInTheXMPForm() {
        let groups = kCGImagePropertyGroups as String
        #expect(Self.unexpectedAdditions(["Headroom": 2.0, "{MPF}": [:], groups: [:]], form: .xmp).isEmpty)
        #expect(Self.unexpectedAdditions(["Headroom": 1], form: .xmp).isEmpty)
        #expect(Self.unexpectedAdditions(["Headroom": 2.0], form: .iso) == ["Headroom"])
        #expect(Self.unexpectedAdditions(["Headroom": 2.0], form: nil) == ["Headroom"])
        #expect(Self.unexpectedAdditions(["Headroom": "Pat Doe"], form: .xmp) == ["Headroom"])
        #expect(Self.unexpectedAdditions(["Headroom": 0.5], form: .xmp) == ["Headroom"])
        #expect(Self.unexpectedAdditions(["Headroom": Double.infinity], form: .xmp) == ["Headroom"])
        #expect(Self.unexpectedAdditions(["Headroom": 2.0, "{GPS}": [:], "Other": 1], form: .xmp) == ["Other", "{GPS}"])
    }

    // MARK: AC7

    @Test("AC7, RI-3: with TIFF, Adobe RGB or ProPhoto RGB and the setting on, no file gets a gain map and photocli says why",
          arguments: [(ExportSettings.FileFormat.tiff, ExportSettings.ColorSpace.displayP3), (.jpeg, .adobeRGB),
                      (.jpeg, .proPhoto), (.tiff, .proPhoto)])
    func ruledOutWritesSDR(_ format: ExportSettings.FileFormat, _ space: ExportSettings.ColorSpace) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let settings = Self.settings {
                $0.format = format
                $0.colorSpace = space
            }
            let summary = try await library.run(["iso.heic", "apple.jpg", "plain.jpg"], settings)
            #expect(summary.failures.isEmpty && summary.written.count == 3)
            #expect(summary.writtenInHDR.isEmpty)
            for url in summary.written { #expect(Self.gainMap(url) == nil, "\(url.lastPathComponent)") }
            let object = LibraryCommands.hdrJSON(settings: settings, summary: summary)
            #expect(object["written"] == 0 && object["sdrReason"]?.stringValue != nil)
        }
    }

    // MARK: AC9, AC11

    @Test("AC11, R11: HDR made to fail fails those photos with a reason and writes the others; nothing is left behind",
          arguments: [ExportRenderer.HDRFault.hdrFailed, .noUsableGainMap])
    func failedHDRWritesNothing(_ fault: ExportRenderer.HDRFault) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let job = ExportJob(catalog: library.catalog, renderer: ExportRenderer(hdrFault: fault))
            // With Replace over an existing file: it is left as it was (design §9).
            let output = root.appending(path: "Out")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let existing = Data("an older export".utf8)
            try existing.write(to: output.appending(path: "iso.jpg"))
            let summary = try await library.run(["iso.heic", "apple.jpg", "plain.jpg"], Self.settings(), policy: .overwrite,
                                                job: job)
            let reason: ExportSummary.Failure.Reason = fault == .hdrFailed ? .hdrFailed : .noUsableGainMap
            #expect(summary.failures.map(\.fileName).sorted() == ["apple.jpg", "iso.heic"])
            #expect(summary.failures.allSatisfy { $0.reason == reason })
            #expect(summary.written.map(\.lastPathComponent) == ["plain.jpg"] && summary.writtenInHDR.isEmpty)
            #expect(try Data(contentsOf: output.appending(path: "iso.jpg")) == existing)
            #expect(!FileManager.default.fileExists(atPath: output.appending(path: "apple.jpg").path))
            #expect(Self.hiddenFiles(in: output).isEmpty)
            #expect(ExportActivityReport(summary).suggestsSDR)
        }
    }

    /// Gain map sources built for AC19's export-level check, each with the
    /// one thing that must fail it.
    static func ac19Sources() throws -> [(name: String, source: Data)] {
        let base = try GainMapFormTests.base(), pixels = try GainMapFormTests.grayPicture()
        func iso(_ segments: [Data]) throws -> Data {
            try GainMapFormTests.source(primary: base, marker: GainMapFormTests.isoMarker,
                                        gainMap: GainMapFormTests.gainMap(segments, pixels: pixels))
        }
        let exif = GainMapFormTests.segment(0xE1, Data("Exif\u{0}\u{0}".utf8) + Data("MM\u{0}*\u{0}\u{0}\u{0}\u{8}\u{0}\u{0}".utf8))
        let xmpOnly = GainMapFormTests.xmp(GainMapFormTests.macOS26CollapsedPacket)
        let toolkit = #"x:xmptk="XMP Core 6.0.0""#
        let namedToolkit = GainMapFormTests.xmp(GainMapFormTests.packet(replacing: toolkit, with: #"x:xmptk="Pat Doe""#))
        return [
            ("XMP with only AC19's properties beside ISO data", try iso([GainMapFormTests.isoMetadata, xmpOnly, GainMapFormTests.profile])),
            ("Exif beside ISO data", try iso([GainMapFormTests.isoMetadata, exif, GainMapFormTests.profile])),
            ("text in the XMP-only form's toolkit name",
             try GainMapFormTests.source(primary: base, marker: nil,
                                         gainMap: GainMapFormTests.gainMap([namedToolkit, GainMapFormTests.profile], pixels: pixels))),
        ]
    }

    @Test("AC19, R8, R11: a source whose gain map picture holds XMP or Exif beside ISO 21496-1 data, or text in its XMP, fails the photo and writes no file; the same source without it is written")
    func gainMapPictureBreakingAC19Fails() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            for (name, source) in try Self.ac19Sources() {
                let job = ExportJob(catalog: library.catalog, renderer: ExportRenderer(hdrFault: .gainMapSource(source)))
                let output = "Out-\(name)"
                let summary = try await library.run(["iso.heic", "apple.jpg", "plain.jpg"], Self.settings(), to: output, job: job)
                #expect(summary.failures.map(\.fileName).sorted() == ["apple.jpg", "iso.heic"], "\(name)")
                #expect(summary.failures.allSatisfy { $0.reason == .hdrFailed }, "\(name)")
                #expect(summary.written.map(\.lastPathComponent) == ["plain.jpg"] && summary.writtenInHDR.isEmpty, "\(name)")
                let folder = root.appending(path: output)
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["plain.jpg"], "\(name)")
                #expect(Self.hiddenFiles(in: folder).isEmpty, "\(name)")
            }
            // The control: the same kind of source with only the ISO metadata and the profile is written,
            // so the refusals above are for what was added, not for the purpose-built source.
            let accepted = try GainMapFormTests.source(.iso)
            let job = ExportJob(catalog: library.catalog, renderer: ExportRenderer(hdrFault: .gainMapSource(accepted)))
            let summary = try await library.run(["iso.heic", "apple.jpg"], Self.settings(), to: "Out-control", job: job)
            #expect(summary.failures.isEmpty && summary.writtenInHDR.count == 2)
            for url in summary.writtenInHDR {
                #expect(try GainMapParts(Data(contentsOf: url)).gainMap == GainMapParts(accepted).gainMap)
            }
        }
    }

    // MARK: QA Q9, Q10: real sizes

    /// QA Q9: the APPn segments a gain map picture may hold beside its
    /// description and profile: Core Image's restart-marker table.
    static let restartTableIdentifier = Data("AROT".utf8)

    /// A library of gain-map photos of real size with HDR on: `iso.heic`
    /// (12 MP, ISO 21496-1), `odd.jpg` (an odd portrait, 3025 x 4033, Apple's
    /// map only), `tall.jpg` (400 x 8201, both maps: 3.3 MP and 1,026 rows
    /// of blocks, so its gain map's scan has more than 1,024 restart
    /// markers) and, with `large`, `large.heic` (48 MP, 8064 x 6048, ISO).
    static func makeRealSizeLibrary(_ root: URL, large: Bool = false) async throws -> Library {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try HDRTestImages.writeISOGainMapThroughImageIO(to: folder.appending(path: "iso.heic"), width: 4032, height: 3024,
                                                        seed: 11, orientation: 1)
        try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "odd.jpg"), width: 3025, height: 4033, seed: 12,
                                                container: .jpeg, kind: .apple)
        try HDRTestImages.writeBothGainMaps(to: folder.appending(path: "tall.jpg"), width: 400, height: 8201, seed: 13,
                                            container: .jpeg)
        if large {
            try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "large.heic"), width: 8064, height: 6048, seed: 14,
                                                    kind: .iso)
        }
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        let library = Library(root: root, folder: folder, catalog: catalog,
                              job: ExportJob(catalog: catalog, renderer: ExportRenderer()))
        for name in Self.realSizeNames + (large ? ["large.heic"] : []) {
            try await catalog.setEditStack(Self.hdrOn, forVersion: try await library.version(name), historyLabel: "Turn On HDR")
        }
        return library
    }

    static let realSizeNames = ["iso.heic", "odd.jpg", "tall.jpg"]

    /// For a failure's message: `failures`, and for each photo that failed
    /// with `noUsableGainMap` what each step of `GainMap.read` sees on its
    /// original when read again now (`readReport`). CI run 46320101992
    /// (macOS 26.7.2) failed one export of a 12 MP ISO HEIC that way, once,
    /// where the same original exported a moment before in the same test;
    /// unexplained, so the next such failure says which step returned
    /// nothing, and whether a read right after succeeds (a transient
    /// failure) or not.
    static func explain(_ failures: [ExportSummary.Failure], in folder: URL) -> String {
        let reports = failures.filter { $0.reason == .noUsableGainMap }
            .map { "\($0.fileName) read again: " + readReport(folder.appending(path: $0.fileName)) }
        return "\(failures)" + (reports.isEmpty ? "" : "; " + reports.joined(separator: "; "))
    }

    /// Each step `GainMap.read` takes, on `url` as it is now.
    static func readReport(_ url: URL) -> String {
        var steps: [String] = []
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]).map { "\($0)" } ?? "none"
        steps.append("readable \(FileManager.default.isReadableFile(atPath: url.path)), \(size) bytes")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return (steps + ["no image source"]).joined(separator: ", ")
        }
        steps.append("type \(CGImageSourceGetType(source).map { $0 as String } ?? "none"), \(CGImageSourceGetCount(source)) images")
        steps.append("HDR encoding \(PreviewGenerator.hasHDREncoding(source))")
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        steps.append("ISO map info \(iso), Apple map info \(apple)")
        let map = CIImage(contentsOf: url, options: [.auxiliaryHDRGainMap: true])
        steps.append("map image \(map.map { "\($0.extent)" } ?? "nil")")
        let expanded = CIImage(contentsOf: url, options: [.expandToHDR: true])
        steps.append("expanded headroom \(expanded.map { "\($0.contentHeadroom)" } ?? "nil")")
        let read: String
        do {
            read = try GainMap.read(url).map { "headroom \($0.headroom)" } ?? "nil"
        } catch {
            read = "\(error)"
        }
        steps.append("GainMap.read \(read)")
        return steps.joined(separator: ", ")
    }

    /// RI-E4: Core Image's JFIF header, byte for byte, first in the gain map picture.
    static func isCoreImageJFIF(_ segment: JPEGSegments.Segment, in picture: Data) -> Bool {
        segment.range.lowerBound == 2 && Data(picture)[segment.range] == GainMapFormTests.coreImageJFIF
    }

    /// AC19 at a real size: the gain map picture holds its description, its
    /// profile and, where Core Image writes one, its restart-marker table
    /// (or, a few pixels across, its JFIF header first), and no other APPn
    /// or comment; on macOS 27 or later, where the table is written from
    /// 3,000,000 pixels, it is there (so the check of it ran).
    static func expectOnlyItsOwnSegments(_ data: Data, _ comment: String, pixels: Int,
                                         sourceLocation: SourceLocation = #_sourceLocation) throws {
        let parts = try GainMapParts(data)
        let picture = parts.gainMap
        let segments = try JPEGSegments(picture).segments.filter { (0xE0...0xEF).contains($0.marker) || $0.marker == 0xFE }
        let description = parts.form == .iso ? GainMapAttachment.isoIdentifier : Data("http://ns.adobe.com/xap/1.0/\u{0}".utf8)
        let others = segments.filter {
            !$0.starts(with: description, in: picture) && !$0.isAPP2(starting: GainMapAttachment.iccIdentifier, in: picture)
                && !($0.marker == 0xEA && $0.starts(with: restartTableIdentifier, in: picture))
                && !Self.isCoreImageJFIF($0, in: picture)
        }
        #expect(others.isEmpty, "\(comment): \(GainMapAttachmentTests.describe(data))", sourceLocation: sourceLocation)
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27, pixels >= 3_000_000 {
            #expect(segments.contains { $0.marker == 0xEA && $0.starts(with: restartTableIdentifier, in: picture) },
                    "\(comment): \(GainMapAttachmentTests.describe(data))", sourceLocation: sourceLocation)
        }
    }

    @Test("QA Q9, Q10: gain-map photos of real size (12 MP, an odd portrait, a tall one whose gain map has over 1,024 restart markers on macOS 27, checked there) are written in HDR in Display P3 and sRGB at two qualities, each the SDR export with a gain map picture that holds only its own segments")
    func realSizesAreWrittenInHDR() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeRealSizeLibrary(root)
            let pixels = ["iso.jpg": 4032 * 3024, "odd.jpg": 3025 * 4033, "tall.jpg": 400 * 8201]
            for (space, quality) in [(ExportSettings.ColorSpace.displayP3, 0.9), (.sRGB, 0.5)] {
                let settings = Self.settings {
                    $0.colorSpace = space
                    $0.jpegQuality = quality
                    $0.metadata = .none
                }
                let tag = "\(space)-\(quality)"
                let hdr = try await library.run(Self.realSizeNames, settings, to: "HDR-\(tag)")
                let sdr = try await library.run(Self.realSizeNames, Self.settings {
                    $0 = settings
                    $0.hdr = false
                }, to: "SDR-\(tag)")
                #expect(hdr.failures.isEmpty, "\(tag): \(Self.explain(hdr.failures, in: library.folder))")
                #expect(Set(hdr.writtenInHDR.map(\.lastPathComponent)) == Set(pixels.keys), "\(tag)")
                #expect(sdr.failures.isEmpty && sdr.written.count == 3 && sdr.writtenInHDR.isEmpty, "\(tag)")
                for url in hdr.writtenInHDR {
                    let name = url.lastPathComponent, comment = "\(name) \(tag)"
                    #expect(Self.meetsAC2(url), "\(comment): \(Self.explain(url))")
                    let data = try Data(contentsOf: url)
                    // AC3 (metadata None, so no IPTC record order to differ, #302): the SDR export, byte for byte.
                    #expect(try Self.strippedOfGainMap(data) == Data(contentsOf: root.appending(path: "SDR-\(tag)/\(name)")),
                            "\(comment)")
                    try Self.expectOnlyItsOwnSegments(data, comment, pixels: pixels[name] ?? 0)
                    // Code review C13: tall.jpg is the case whose table lists fewer markers than its scan holds.
                    if name == "tall.jpg", ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                        try GainMapAttachmentTests.expectTableListsFewerThanTheScan(try GainMapParts(data).gainMap, comment)
                    }
                }
            }
        }
    }

    @Test("RI-E4, AC2, AC3, AC19: exported into a fit box of 3 pixels, gain-map photos are written in HDR, each the SDR export of the same run byte for byte with a gain map picture that holds only its own segments (Core Image's JFIF header first, where it writes one)")
    func tinyExportIsWrittenInHDR() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let names = ["iso.heic", "apple.jpg"]
            let settings = Self.settings {
                $0.sizing = .fit
                $0.boxWidth = 3
                $0.boxHeight = 3
                $0.metadata = .none
            }
            let hdr = try await library.run(names, settings, to: "HDR")
            let sdr = try await library.run(names, Self.settings { $0 = settings; $0.hdr = false }, to: "SDR")
            #expect(hdr.failures.isEmpty, "\(Self.explain(hdr.failures, in: library.folder))")
            #expect(Set(hdr.writtenInHDR.map(\.lastPathComponent)) == ["iso.jpg", "apple.jpg"])
            #expect(sdr.failures.isEmpty && sdr.written.count == 2 && sdr.writtenInHDR.isEmpty)
            for url in hdr.writtenInHDR {
                let name = url.lastPathComponent
                #expect(Self.meetsAC2(url), "\(name): \(Self.explain(url))")
                let data = try Data(contentsOf: url)
                let twin = root.appending(path: "SDR/\(name)")
                // A picture a few pixels across, as the fit box asks.
                let image = try #require(CGImageSourceCreateWithURL(twin as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
                #expect(max(image.width, image.height) == 3 && min(image.width, image.height) >= 1, "\(name): \(image.width) x \(image.height)")
                // AC3 (metadata None): the SDR export, byte for byte.
                #expect(try Self.strippedOfGainMap(data) == Data(contentsOf: twin), "\(name)")
                try Self.expectOnlyItsOwnSegments(data, name, pixels: image.width * image.height)
                // macOS 27.2.1 writes the JFIF header here, so the check of it ran; another release need not.
                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    let picture = try GainMapParts(data).gainMap
                    #expect(try JPEGSegments(picture).segments.contains { Self.isCoreImageJFIF($0, in: picture) },
                            "\(name): \(GainMapAttachmentTests.describe(data))")
                }
            }
        }
    }

    @Test("QA Q9, Q10: a 48 MP gain-map photo is written in HDR, the SDR export with a gain map picture that holds only its own segments")
    func largePhotoIsWrittenInHDR() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeRealSizeLibrary(root, large: true)
            let settings = Self.settings { $0.metadata = .none }
            let hdr = try await library.run(["large.heic"], settings, to: "HDR")
            let sdr = try await library.run(["large.heic"], Self.settings { $0 = settings; $0.hdr = false }, to: "SDR")
            #expect(hdr.failures.isEmpty, "\(Self.explain(hdr.failures, in: library.folder))")
            let url = try #require(hdr.writtenInHDR.first)
            #expect(Self.meetsAC2(url), "\(Self.explain(url))")
            let data = try Data(contentsOf: url)
            #expect(try Self.strippedOfGainMap(data) == Data(contentsOf: try #require(sdr.written.first)))
            try Self.expectOnlyItsOwnSegments(data, "large.jpg", pixels: 8064 * 6048)
        }
    }

    @Test("QA Q9, Q10, ruling 17: a gain map in the form this Mac doesn't write, from Core Image's file for a 12 MP picture, goes through the job: both forms' checks at a real size on any Mac")
    func otherFormAtRealSizeThroughTheJob() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeRealSizeLibrary(root)
            let (_, source) = try GainMapAttachmentTests.inputs(width: 4032, height: 3024)
            let parts = try GainMapParts(source)
            let other = try GainMapAttachmentTests.otherFormSource(parts)
            for (name, source) in [("this Mac's form", source), ("the other form", other)] {
                let expected = try GainMapParts(source)
                let job = ExportJob(catalog: library.catalog, renderer: ExportRenderer(hdrFault: .gainMapSource(source)))
                let summary = try await library.run(["iso.heic"], Self.settings(), to: "Out-\(name)", job: job)
                #expect(summary.failures.isEmpty, "\(name): \(Self.explain(summary.failures, in: library.folder))")
                let url = try #require(summary.writtenInHDR.first, "\(name)")
                let data = try Data(contentsOf: url)
                let written = try GainMapParts(data)
                #expect(written.form == expected.form && written.gainMap == expected.gainMap, "\(name)")
                #expect(Self.gainMap(url).map { $0.headroom > 1 } == true, "\(name): \(Self.explain(url))")
                try Self.expectOnlyItsOwnSegments(data, name, pixels: 4032 * 3024)
            }
        }
    }

    @Test("R11: an original that lost its gain map since HDR was turned on fails as such, never written in SDR")
    func originalWithoutAGainMapFails() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            // The file changed: the same name, no gain map now.
            let url = library.folder.appending(path: "iso.heic")
            let plain = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 240))
            try CIContext().writeHEIFRepresentation(of: plain, to: url, format: .RGBA8,
                                                    colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)
            let summary = try await library.run(["iso.heic"], Self.settings())
            #expect(summary.failures.map(\.reason) == [.noUsableGainMap])
            #expect(summary.written.isEmpty)
            // With the setting off the same photo exports in SDR.
            let sdr = try await library.run(["iso.heic"], Self.settings { $0.hdr = false }, to: "SDR")
            #expect(sdr.written.count == 1 && sdr.failures.isEmpty)
        }
    }

    @Test("An original gone between the sheet and the export is reported as unreadable, as an SDR export's would be")
    func originalGoneIsUnreadable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let items = try await library.job.items(for: try await library.versions(["iso.heic"]))
            try FileManager.default.removeItem(at: library.folder.appending(path: "iso.heic"))
            let request = ExportRequest(versionIDs: [], settings: Self.settings(), destination: root.appending(path: "Out"))
            let summary = await library.job.run(request, items: items)
            #expect(summary.failures.map(\.reason) == [.unreadable] && summary.written.isEmpty)
            #expect(!ExportActivityReport(summary).suggestsSDR)
        }
    }

    @Test("AC9, R9: with HDR on an export never takes a master's name or writes over one, and a stopped one leaves no partial file")
    func mastersAndStop() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            // Into the masters' own folder with Replace: apple.jpg is a master's name.
            let before = try Data(contentsOf: library.folder.appending(path: "apple.jpg"))
            let request = ExportRequest(versionIDs: try await library.versions(["apple.jpg", "iso.heic"]),
                                        settings: Self.settings(), destination: library.folder, policy: .overwrite)
            let summary = await library.job.run(request)
            #expect(summary.failures.isEmpty && summary.writtenInHDR.count == 2)
            #expect(summary.protectedMasters == 1)
            #expect(Set(summary.written.map(\.lastPathComponent)) == ["apple-2.jpg", "iso.jpg"])
            #expect(try Data(contentsOf: library.folder.appending(path: "apple.jpg")) == before)
            #expect(Self.hiddenFiles(in: library.folder).isEmpty)

            // Stopped before it starts: nothing written, nothing hidden left.
            let job = library.job
            let stopped = ExportRequest(versionIDs: request.versionIDs, settings: Self.settings(),
                                        destination: root.appending(path: "Stopped"))
            let cancelled = await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await job.run(stopped)
            }.value
            #expect(cancelled.cancelled && cancelled.written.isEmpty)
            #expect(Self.hiddenFiles(in: root.appending(path: "Stopped")).isEmpty)
        }
    }

    @Test("AC5, R5: the export takes no display or View setting; two HDR exports of one photo are the same file")
    func sameFileWhateverTheDisplay() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let first = try await library.run(["iso.heic"], Self.settings { $0.metadata = .none }, to: "A")
            let second = try await library.run(["iso.heic"], Self.settings { $0.metadata = .none }, to: "B")
            let a = try #require(first.writtenInHDR.first), b = try #require(second.writtenInHDR.first)
            #expect(try Data(contentsOf: a) == Data(contentsOf: b))
        }
    }

    /// The app's export renders with the library's own `PreviewGenerator`,
    /// the one the loupe renders with (`ExportModel`), and takes no display
    /// headroom or View setting as an input: the only way the screen could
    /// reach an export is through what that shared generator kept from the
    /// loupe's renders. So the loupe's three states are rendered through it
    /// between exports: SDR (an SDR display, or HDR hidden by View ▸ Hide
    /// HDR: the SDR version), and HDR fitted to a display of 2 and of 4
    /// times SDR white.
    @Test("AC5, R5: exports made after the loupe rendered the photo for an SDR display, an HDR display and with HDR hidden, through the same generator, are the same file")
    func sameFileWhateverTheLoupeShowed() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let source = library.folder.appending(path: "apple.jpg")
            let stack = Self.hdrOn
            let generator = PreviewGenerator()
            let renderer = ExportRenderer(generator: generator)
            let settings = Self.settings { $0.metadata = .none }
            func export(_ name: String) throws -> Data {
                let url = root.appending(path: "\(name).jpg")
                try renderer.export(source: source, stack: stack, values: SidecarValues(), settings: settings, to: url,
                                    replacing: false, hdr: true)
                return try Data(contentsOf: url)
            }
            let first = try export("first")
            #expect(Self.meetsAC2(root.appending(path: "first.jpg")), "\(Self.explain(root.appending(path: "first.jpg")))")
            // What the loupe renders for an SDR display or with HDR hidden: the SDR version, rendered
            // through the generator's engine (`cgImage` renders before it returns; `image` alone is a
            // lazy graph that touches no context, code review C5).
            let sdr = try generator.cgImage(source: source, stack: stack)
            #expect(sdr.width > 0 && sdr.height > 0)
            let afterSDR = try export("afterSDR")
            for display: Float in [2, 4] {
                _ = try #require(try generator.gainMapHDRImage(source: source, stack: stack, longEdge: nil,
                                                               displayHeadroom: display))
                #expect(try export("afterHDR\(display)") == first, "after an HDR render for a display of \(display)")
            }
            #expect(afterSDR == first)
        }
    }

    // MARK: AC9 with HDR on

    @Test("AC9, R9: with HDR on, Replace through a link to the masters' folder and over a copy of a master leaves both as they were")
    func mastersByLinkAndByContent() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let names = ["iso.heic", "apple.jpg"]
            func contents(_ folder: URL) throws -> [String: Data] {
                var result: [String: Data] = [:]
                for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
                    result[name] = try Data(contentsOf: folder.appending(path: name))
                }
                return result
            }
            let masters = try contents(library.folder)

            // The masters' folder through a symbolic link: apple.jpg is a master's name there.
            let link = root.appending(path: "Link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: library.folder)
            let throughLink = try await library.run(names, Self.settings(), to: "Link", policy: .overwrite)
            #expect(throughLink.failures.isEmpty && throughLink.protectedMasters == 1, "\(throughLink)")
            #expect(Set(throughLink.writtenInHDR.map(\.lastPathComponent)) == ["iso.jpg", "apple-2.jpg"])
            #expect(try contents(library.folder).filter { masters[$0.key] != nil } == masters)

            // A folder holding apple.jpg's master, renamed iso.jpg: iso.heic's export name.
            let backup = root.appending(path: "Backup")
            try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
            let copy = try #require(masters["apple.jpg"])
            try copy.write(to: backup.appending(path: "iso.jpg"))
            let overCopy = try await library.run(["iso.heic"], Self.settings(), to: "Backup", policy: .overwrite)
            #expect(overCopy.failures.isEmpty && overCopy.protectedMasters == 1, "\(overCopy)")
            #expect(overCopy.writtenInHDR.map(\.lastPathComponent) == ["iso-2.jpg"])
            #expect(try Data(contentsOf: backup.appending(path: "iso.jpg")) == copy)
            for folder in [library.folder, backup] { #expect(Self.hiddenFiles(in: folder).isEmpty) }
        }
    }

    @Test("AC9, R9: an export of HDR photos stopped while it runs leaves only whole files, each with its gain map, and nothing hidden")
    func stoppedMidwayLeavesOnlyWholeFiles() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let names = (1...6).map { "g\($0).heic" }
            for (index, name) in names.enumerated() {
                try HDRTestImages.writePatternedGainMap(to: folder.appending(path: name), width: 640, height: 480,
                                                        seed: UInt64(60 + index), kind: .iso)
            }
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
            let library = Library(root: root, folder: folder, catalog: catalog,
                                  job: ExportJob(catalog: catalog, renderer: ExportRenderer(), maxConcurrentRenders: 2))
            for name in names {
                try await catalog.setEditStack(Self.hdrOn, forVersion: try await library.version(name), historyLabel: "Turn On HDR")
            }
            let request = ExportRequest(versionIDs: try await library.versions(names), settings: Self.settings(),
                                        destination: root.appending(path: "Out"))
            let job = library.job
            // Stop as soon as the first file is done: the other render already started goes on to
            // its end or stops, and nothing more starts. Stop is the run's task being cancelled.
            // `progress` runs on the run's own task, in the group's loop, before `startNext` checks
            // `Task.isCancelled`, so whatever the order of the two renders, 1 or 2 files are written.
            let summary = await Task {
                await job.run(request) { done, _ in
                    if done >= 1 { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }.value
            #expect(summary.cancelled && summary.failures.isEmpty)
            #expect((1...2).contains(summary.written.count), "\(summary.written.count) written")
            #expect(summary.writtenInHDR == summary.written)
            let left = try FileManager.default.contentsOfDirectory(atPath: request.destination.path)
            #expect(Set(left) == Set(summary.written.map(\.lastPathComponent)), "\(left)")
            for url in summary.written {
                // Whole: the gain map picture parses to its end, and ImageIO reads it as one.
                let data = try Data(contentsOf: url)
                #expect(throws: Never.self, "\(url.lastPathComponent)") { _ = try GainMapParts(data) }
                #expect(Self.meetsAC2(url), "\(Self.explain(url))")
            }
        }
    }

    // MARK: Security review L1

    /// Runs `/bin/chmod` with `arguments`; true when it succeeded.
    static func chmod(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Security review L1: an HDR export never reads back a file it wrote in
    /// the destination folder (a symbolic link renamed over it in between
    /// would be followed by that read). Every file made in the folder here
    /// inherits an access control entry that denies reading it, so any read
    /// of the hidden file between its write and its move fails the export,
    /// as the code before the fix did. Writing, an exclusive create, and the
    /// move need no read.
    @Test("Security review L1: an HDR export into a folder whose new files can't be read succeeds, so it never reads back what it wrote")
    func neverReadsBackTheDestination() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await Self.makeLibrary(root)
            let output = root.appending(path: "Out")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try #require(Self.chmod(["+a", "everyone deny read,file_inherit,only_inherit", output.path]))
            // The entry works here: a new file in the folder can't be read.
            let probe = output.appending(path: "probe")
            try Data("probe".utf8).write(to: probe)
            #expect(throws: (any Error).self) { _ = try Data(contentsOf: probe) }
            try FileManager.default.removeItem(at: probe)

            let summary = await library.job.run(ExportRequest(versionIDs: try await library.versions(["iso.heic", "apple.jpg"]),
                                                              settings: Self.settings(), destination: output))
            #expect(summary.failures.isEmpty, "\(summary.failures)")
            #expect(Set(summary.writtenInHDR.map(\.lastPathComponent)) == ["iso.jpg", "apple.jpg"])
            #expect(Self.hiddenFiles(in: output).isEmpty)
            // The files are the exports: readable once the entry is taken off, each with its gain map.
            for url in summary.written {
                #expect(Self.chmod(["-N", url.path]))
                #expect(Self.meetsAC2(url), "\(Self.explain(url))")
            }
        }
    }

    // MARK: AC13

    @Test("AC13, R13: photocli export --settings '{\"hdr\": true}' writes a gain map for a photo with HDR on and counts it")
    func commandLine() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let photos = root.appending(path: "Photos", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
            try HDRTestImages.writePatternedGainMap(to: photos.appending(path: "a.heic"), width: 320, height: 240, seed: 7,
                                                    kind: .iso)
            try SyntheticImages.writeJPEG(to: photos.appending(path: "b.jpg"), width: 320, height: 240, seed: 8)
            let libraryRoot = root.appending(path: "Library", directoryHint: .isDirectory)
            let locations = LibraryLocations.rooted(at: libraryRoot)
            try locations.createDirectories()
            let catalog = try Catalog.open(at: locations.catalogFileURL)
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(photos)
            let items = try await catalog.libraryItems(matching: LibraryFilter(groupsPairs: false))
            let a = try #require(items.first { $0.fileName == "a.heic" }).versionID
            let b = try #require(items.first { $0.fileName == "b.jpg" }).versionID
            let cli = CommandLineInterface(environment: .hermetic(currentDirectory: root))
            let library = ["--library-root", libraryRoot.path]
            let develop = await cli.run(["develop", "--version", String(a), "--set", "hdr.on=true"] + library)
            #expect(develop.exitCode == 0, "\(develop.standardError)")

            let out = root.appending(path: "Out").path
            let result = await cli.run(["export", "--version", String(a), "--version", String(b), "--to", out,
                                        "--settings", #"{"hdr": true}"#] + library)
            #expect(result.exitCode == 0, "\(result.standardError)")
            let json = try JSONValue.parse(result.standardOutput)
            #expect(json["hdr"]?["written"] == 1 && json["hdr"]?["requested"] == true)
            let file = try #require(json["hdr"]?["files"]?.arrayValue?.first?.stringValue)
            #expect((file as NSString).lastPathComponent == "a.jpg")
            #expect(Self.meetsAC2(URL(fileURLWithPath: file)), "\(Self.explain(URL(fileURLWithPath: file)))")
            #expect(json["written"]?.arrayValue?.count == 2)

            // AC7: TIFF writes SDR and says what to choose.
            let tiff = await cli.run(["export", "--version", String(a), "--to", out,
                                      "--settings", #"{"hdr": true, "format": "tiff"}"#] + library)
            let tiffJSON = try JSONValue.parse(tiff.standardOutput)
            #expect(tiffJSON["hdr"]?["written"] == 0 && tiffJSON["hdr"]?["sdrReason"] == "format")
            #expect(tiffJSON["hdr"]?["message"]?.stringValue?.contains("choose JPEG") == true)
        }
    }

    // MARK: AC14

    @Test("AC14, R14: publishing with Include HDR on uploads SDR, recorded with the digests it would have with it off")
    func publishingStaysSDR() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await PublishJobTests.fixture(root, files: ["a.jpg"])
            try HDRTestImages.writePatternedGainMap(to: f.folder.appending(path: "g.heic"), width: 160, height: 120, seed: 9,
                                                    kind: .iso)
            _ = try await Importer(catalog: f.catalog, metadataReader: ImageIOMetadataReader()).importFolder(f.folder)
            let g = try await f.version("g.heic")
            try await f.catalog.setEditStack(Self.hdrOn, forVersion: g, historyLabel: "Turn On HDR")
            var settings = ExportSettings()
            settings.hdr = true
            let run = await f.job(stacking: false).run(try await f.makeRun([g], stacking: false, settings: settings))
            #expect(run.ending == .completed && run.counts.published == 1)
            let upload = try #require(f.server.uploads.first)
            let source = try #require(CGImageSourceCreateWithData(upload.data as CFData, nil))
            #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) == nil)
            #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) == nil)
            #expect(!(try JPEGSegments(upload.data)).segments.contains { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: upload.data) })
            // The record's digests are those of the same settings with it off.
            let record = try #require(try await f.catalog.publications(address: f.address, versionIDs: [g])[g]?.first)
            let item = try #require(try await ExportJob(catalog: f.catalog, renderer: ExportRenderer()).items(for: [g]).first)
            var off = settings
            off.hdr = false
            #expect(record.pictureDigest == PublishJob.pictureDigest(item, settings: off))
        }
    }
}
