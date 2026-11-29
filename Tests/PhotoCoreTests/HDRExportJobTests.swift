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
        try HDRTestImages.writePatternedGainMap(to: folder.appending(path: "iso.heic"), width: 320, height: 240, seed: 1,
                                                orientation: 6, kind: .iso)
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
        let plain = try await library.version("plain.jpg")
        let image = try #require(try await catalog.details(forVersion: plain)?.image.id)
        try await catalog.applySidecarValues(SidecarValues(keywords: ["dog"], creator: "Pat Doe", rights: "© Pat Doe"),
                                             toImage: image)
        return library
    }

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
                    if hdr.writtenInHDR.contains(url) {
                        let read = try #require(Self.gainMap(url), "\(name)")
                        let original = try #require(try GainMap.read(library.folder.appending(path: name == "iso.jpg" ? "iso.heic" : "apple.jpg")))
                        #expect(read.iso && read.headroom > 1, "\(name)")
                        #expect(abs(read.headroom / original.headroom - 1) <= 0.01, "\(name): \(read.headroom)")
                        // AC3: the base is the SDR export of the same run, byte for byte.
                        #expect(try Self.strippedOfGainMap(Data(contentsOf: url)) == Data(contentsOf: twin), "\(name), \(metadata)")
                    } else {
                        // R3, AC1 within one run: a photo without HDR on is the same file either way.
                        #expect(Self.gainMap(url) == nil, "\(name)")
                        #expect(try Data(contentsOf: url) == Data(contentsOf: twin), "\(name), \(metadata)")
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
                    // AC3: compressed picture, profile and every metadata block, byte for byte.
                    #expect(try Self.strippedOfGainMap(data) == sdrData, "\(name) \(tag)")
                    // AC17: the base's quality tables are the SDR export's at this quality.
                    let hdrTables = try Self.quantizationTables(data), sdrTables = try Self.quantizationTables(sdrData)
                    #expect(!hdrTables.isEmpty && hdrTables == sdrTables, "\(name) \(tag)")
                    tables[quality] = hdrTables
                    // AC8: the same fields and values as read back, the same profile and resolution;
                    // the only additions describe the gain map.
                    var read = try Self.properties(file)
                    var expected = try Self.properties(twin)
                    let added = Set(read.keys).subtracting(expected.keys)
                    #expect(added.isSubset(of: Self.gainMapKeys), "\(name) \(tag): added \(added)")
                    for key in added { read[key] = nil }
                    // ImageIO lists no JFIF dictionary for a file it reads as having a gain map
                    // (Core Image's own files have none to list), though the file keeps the
                    // segment: AC3 above holds it byte for byte, and its density is the
                    // resolution, compared below. Measured on macOS 27.2.1 (status.md, AC8).
                    #expect(read["{JFIF}"] == nil)
                    #expect(try JPEGSegments(data).segments.first?.marker == 0xE0)
                    expected["{JFIF}"] = nil
                    #expect(NSDictionary(dictionary: read).isEqual(to: expected), "\(name) \(tag)")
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
