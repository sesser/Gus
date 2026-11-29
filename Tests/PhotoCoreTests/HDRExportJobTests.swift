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

    /// Whether the file reads back with an ISO 21496-1 gain map, and the headroom it states.
    static func gainMap(_ url: URL) -> (iso: Bool, headroom: Float)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        guard iso || apple else { return nil }
        let headroom = CIImage(contentsOf: url, options: [.expandToHDR: true])?.contentHeadroom ?? 0
        return (iso, headroom)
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

    /// AC1 and AC8: `file` reads back with `twin`'s metadata fields and
    /// values (ImageIO's dictionaries, so the order of records inside a
    /// block is not compared), profile name and resolution. An HDR file may
    /// add only what describes its gain map, and ImageIO may leave out its
    /// `{JFIF}` entry (RI-E2, ruled 2026-11-28): the segment itself is
    /// compared byte for byte in `ExportParts`.
    static func expectSameMetadata(_ file: URL, as twin: URL, _ comment: String,
                                   sourceLocation: SourceLocation = #_sourceLocation) throws {
        var read = try properties(file)
        var expected = try properties(twin)
        let added = Set(read.keys).subtracting(expected.keys)
        #expect(added.isSubset(of: gainMapKeys), "\(comment): added \(added)", sourceLocation: sourceLocation)
        for key in added { read[key] = nil }
        if read["{JFIF}"] == nil { expected["{JFIF}"] = nil }
        #expect(NSDictionary(dictionary: read).isEqual(to: expected), "\(comment)", sourceLocation: sourceLocation)
    }

    /// AC1 (two SDR exports) and AC3 with AC8 (an HDR export with its gain
    /// map taken out against the SDR export): at metadata None the whole
    /// files are byte for byte equal (no IPTC block is written there, so
    /// nothing can be reordered); at every other level the picture, the
    /// profile and the JFIF segment are byte for byte equal, the same
    /// metadata blocks are there at the same sizes, and the metadata reads
    /// back with the same fields and values.
    static func expectSameExport(_ data: Data, of file: URL, as twin: URL, metadata: ExportSettings.Metadata,
                                 _ comment: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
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
        try expectSameMetadata(file, as: twin, comment, sourceLocation: sourceLocation)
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
                        let read = try #require(Self.gainMap(url), "\(name)")
                        let original = try #require(try GainMap.read(library.folder.appending(path: name == "iso.jpg" ? "iso.heic" : "apple.jpg")))
                        #expect(read.iso && read.headroom > 1, "\(name)")
                        #expect(abs(read.headroom / original.headroom - 1) <= 0.01, "\(name): \(read.headroom)")
                        // AC3, AC8: with its gain map taken out, the base is the SDR export of the same run.
                        try Self.expectSameExport(Self.strippedOfGainMap(Data(contentsOf: url)), of: url, as: twin,
                                                  metadata: metadata, "\(name), \(metadata)")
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
                    try Self.expectSameExport(stripped, of: file, as: twin, metadata: metadata, "\(name) \(tag)")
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

    @Test("R8: the appended gain map picture carries no Exif, XMP or IPTC at any metadata level, from a master with GPS, Exif and library fields")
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
                let gainMap = try GainMapParts(data).gainMap
                let markers = try JPEGSegments(gainMap).segments.map(\.marker)
                // APP1 is Exif or XMP, APP13 IPTC: neither is in the gain map picture.
                #expect(!markers.contains(0xE1) && !markers.contains(0xED), "\(metadata): \(markers)")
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

    /// Properties ImageIO reports for a file with a gain map and not for one
    /// without: they describe the gain map and its index.
    static let gainMapKeys: Set<String> = [kCGImagePropertyGroups as String, "{MPF}", "Groups"]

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
            #expect(Self.gainMap(root.appending(path: "first.jpg"))?.iso == true)
            // What the loupe renders for an SDR display or with HDR hidden: the SDR version.
            _ = try generator.image(source: source, stack: stack, longEdge: nil)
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
            let summary = await Task {
                await job.run(request) { done, _ in
                    if done >= 1 { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }.value
            #expect(summary.cancelled && summary.failures.isEmpty)
            #expect((1..<names.count).contains(summary.written.count), "\(summary.written.count) written")
            #expect(summary.writtenInHDR == summary.written)
            let left = try FileManager.default.contentsOfDirectory(atPath: request.destination.path)
            #expect(Set(left) == Set(summary.written.map(\.lastPathComponent)), "\(left)")
            for url in summary.written {
                // Whole: the gain map picture parses to its end, and ImageIO reads it as one.
                let data = try Data(contentsOf: url)
                #expect(throws: Never.self, "\(url.lastPathComponent)") { _ = try GainMapParts(data) }
                #expect(Self.gainMap(url)?.iso == true, "\(url.lastPathComponent)")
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
                #expect(Self.gainMap(url)?.iso == true, "\(url.lastPathComponent)")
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
            let read = try #require(Self.gainMap(URL(fileURLWithPath: file)))
            #expect(read.iso && read.headroom > 1)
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
