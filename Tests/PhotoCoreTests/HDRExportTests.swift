import CoreImage
import CryptoKit
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #286: when an export writes HDR, what the sheet and `photocli` say,
/// and how presets and publishing carry the setting. Pure rules; no file is
/// written.
@Suite("HDR export: rules (issue #286)")
struct HDRExportRuleTests {
    static func settings(_ format: ExportSettings.FileFormat = .jpeg, _ space: ExportSettings.ColorSpace = .sRGB,
                         hdr: Bool = true) -> ExportSettings {
        var settings = ExportSettings()
        settings.format = format
        settings.colorSpace = space
        settings.hdr = hdr
        return settings
    }

    @Test("R7: JPEG in sRGB or Display P3 allows HDR; TIFF, Adobe RGB and ProPhoto RGB say what to choose")
    func availability() {
        #expect(HDRExportRule.availability(Self.settings(.jpeg, .sRGB), offered: true) == .available)
        #expect(HDRExportRule.availability(Self.settings(.jpeg, .displayP3), offered: true) == .available)
        #expect(HDRExportRule.availability(Self.settings(.tiff, .displayP3), offered: true) == .unavailable(.format))
        #expect(HDRExportRule.availability(Self.settings(.jpeg, .adobeRGB), offered: true) == .unavailable(.colorSpace))
        #expect(HDRExportRule.availability(Self.settings(.jpeg, .proPhoto), offered: true) == .unavailable(.colorSpace))
        #expect(HDRExportRule.availability(Self.settings(.tiff, .proPhoto), offered: true)
                == .unavailable(.formatAndColorSpace))
        // Availability doesn't depend on the setting; writing does.
        #expect(HDRExportRule.availability(Self.settings(hdr: false), offered: true) == .available)
        #expect(HDRExportRule.writesHDR(Self.settings(), offered: true))
        #expect(!HDRExportRule.writesHDR(Self.settings(hdr: false), offered: true))
        #expect(!HDRExportRule.writesHDR(Self.settings(.tiff), offered: true))
        #expect(HDRExportRule.sdrReason(Self.settings(.tiff), offered: true) == "format")
        #expect(HDRExportRule.sdrReason(Self.settings(.jpeg, .adobeRGB), offered: true) == "colorSpace")
        #expect(HDRExportRule.sdrReason(Self.settings(.tiff, .adobeRGB), offered: true) == "formatAndColorSpace")
        #expect(HDRExportRule.sdrReason(Self.settings(), offered: true) == nil)
        #expect(HDRExportRule.sdrReason(Self.settings(.tiff, hdr: false), offered: true) == nil)
    }

    @Test("R1, design §6: before macOS 26 a stored on counts as off; the sheet shows the Off line")
    func beforeMacOS26() {
        let on = Self.settings()
        #expect(HDRExportRule.availability(on, offered: false) == .notOffered)
        #expect(!HDRExportRule.writesHDR(on, offered: false))
        #expect(HDRExportRule.sdrReason(on, offered: false) == "system")
        #expect(HDRExportNotice(settings: on, photos: 5, hdrPhotos: 2, offered: false) == .exportIsSDR(hdrPhotos: 2))
        #expect(HDRExportNotice(settings: on, photos: 5, hdrPhotos: 0, offered: false) == .none)
        #expect(HDRExportRule.isOffered == HDRExportFidelityTests.isAvailable)
    }

    @Test("AC10, design §5.1: the header's line for each setting, availability and count")
    func notice() {
        func notice(_ settings: ExportSettings, _ photos: Int, _ hdr: Int) -> HDRExportNotice {
            HDRExportNotice(settings: settings, photos: photos, hdrPhotos: hdr, offered: true)
        }
        let on = Self.settings(), off = Self.settings(hdr: false)
        // Two photos with HDR on and three others.
        #expect(notice(on, 5, 2) == .willWrite(hdr: 2, sdr: 3))
        #expect(notice(off, 5, 2) == .exportIsSDR(hdrPhotos: 2))
        // Only HDR photos, and none.
        #expect(notice(on, 2, 2) == .willWrite(hdr: 2, sdr: 0))
        #expect(notice(on, 3, 0) == .noneHasHDR(sdr: 3))
        #expect(notice(off, 3, 0) == .none)
        // The setting on and ruled out: a warning naming what to choose, only when a photo has HDR on.
        #expect(notice(Self.settings(.tiff), 5, 2) == .unavailable(hdrPhotos: 2, .format))
        #expect(notice(Self.settings(.jpeg, .proPhoto), 5, 2) == .unavailable(hdrPhotos: 2, .colorSpace))
        #expect(notice(Self.settings(.tiff, .adobeRGB), 1, 1) == .unavailable(hdrPhotos: 1, .formatAndColorSpace))
        #expect(notice(Self.settings(.tiff), 5, 0) == .none)
        #expect(notice(Self.settings(.tiff, hdr: false), 5, 2) == .exportIsSDR(hdrPhotos: 2))
        #expect(notice(Self.settings(.tiff), 5, 2).isWarning && !notice(on, 5, 2).isWarning)
        // Nothing to export: no line.
        #expect(notice(on, 0, 0) == .none)
    }

    /// The JSON `develop` (before this feature) writes for the default
    /// settings, which presets and publishing's picture digest are made of.
    static let defaultJSON = #"{"boxHeight":2048,"boxWidth":2048,"colorSpace":"sRGB","edgeLength":2048,"fileNameTemplate":"{name}","format":"jpeg","jpegQuality":0.9,"metadata":"all","naming":"original","percent":50,"ppi":300,"sharpening":"off","sharpeningTarget":"screen","sizing":"full","tiffBitDepth":16,"tiffCompression":"zip","watermarkEnabled":false}"#

    @Test("AC12: the setting is saved and restored; a preset of the previous build loads with it off and encodes as before")
    func presets() async throws {
        #expect(try ExportSettings().jsonString() == Self.defaultJSON)
        let old = try ExportSettings.decode(from: Self.defaultJSON)
        #expect(!old.hdr && old == ExportSettings())
        var on = ExportSettings()
        on.hdr = true
        #expect(try on.jsonString().contains(#""hdr":true"#))
        #expect(try ExportSettings.decode(from: on.jsonString()) == on)

        let catalog = try Catalog.makeInMemory()
        _ = try await catalog.saveExportPreset(ExportPreset(name: "HDR", settings: on))
        _ = try await catalog.saveExportPreset(ExportPreset(name: "Plain", settings: ExportSettings()))
        let presets = try await catalog.exportPresets()
        #expect(presets.first { $0.name == "HDR" }?.settings.hdr == true)
        #expect(presets.first { $0.name == "Plain" }?.settings.hdr == false)
        // A preset written by the previous build, straight into the table.
        _ = try await catalog.database.write { db in
            try db.execute(sql: "INSERT INTO exportPreset (uuid, name, settings, createdAt) VALUES (?, ?, ?, ?)",
                           arguments: [UUID().uuidString, "Old", Self.defaultJSON, Date()])
        }
        #expect(try await catalog.exportPresets().first { $0.name == "Old" }?.settings == ExportSettings())
    }

    @Test("AC14: Include HDR is left out of publishing's picture digest; a server never published to starts with it off")
    func publishing() async throws {
        let item = try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "a.jpg"), width: 64, height: 48, seed: 1)
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
            let id = try #require(try await catalog.libraryItems(matching: LibraryFilter()).first?.versionID)
            return try #require(try await ExportJob(catalog: catalog, renderer: ExportRenderer()).items(for: [id]).first)
        }
        var on = ExportSettings()
        on.hdr = true
        let digest = PublishJob.pictureDigest(item, settings: ExportSettings())
        #expect(PublishJob.pictureDigest(item, settings: on) == digest)
        // As the previous build computed it: the default settings' JSON, names and metadata aside.
        var render = ExportSettings()
        render.fileNameTemplate = ""
        let json = Self.defaultJSON.replacingOccurrences(of: #""fileNameTemplate":"{name}""#, with: #""fileNameTemplate":"""#)
        #expect(try render.jsonString() == json)
        let previous = PublishJob.sha256("\(item.details.image.contentHash)|\(item.details.version.editStackHash)|\(json)|\(PreviewCacheKey.currentPipelineVersion)")
        #expect(digest == previous)
        #expect(PublishJob.metadataDigest(values: SidecarValues(), settings: on, fields: .sample)
                == PublishJob.metadataDigest(values: SidecarValues(), settings: ExportSettings(), fields: .sample))

        #expect(!PublishChoices.firstRun(exportSettings: on).settings.hdr)
        var expected = on
        expected.hdr = false
        #expect(PublishChoices.firstRun(exportSettings: on).settings == expected)
    }

    @Test("AC7, R13: photocli's hdr object counts files and says why the settings rule HDR out")
    func commandLineObject() {
        var summary = ExportSummary(destination: URL(fileURLWithPath: "/out"))
        summary.writtenInHDR = [URL(fileURLWithPath: "/out/a.jpg")]
        let written = LibraryCommands.hdrJSON(settings: Self.settings(), summary: summary, offered: true)
        #expect(written["requested"] == true && written["written"] == 1)
        #expect(written.objectValue?.keys.contains("sdrReason") == false)
        let none = ExportSummary(destination: URL(fileURLWithPath: "/out"))
        for (settings, reason, words) in [(Self.settings(.tiff), "format", "choose JPEG."),
                                          (Self.settings(.jpeg, .adobeRGB), "colorSpace", "choose sRGB or Display P3."),
                                          (Self.settings(.tiff, .proPhoto), "formatAndColorSpace", "choose JPEG and sRGB or Display P3.")] {
            let object = LibraryCommands.hdrJSON(settings: settings, summary: none, offered: true)
            #expect(object["written"] == 0 && object["sdrReason"] == .string(reason))
            #expect(object["message"]?.stringValue?.hasSuffix(words) == true)
            // What to choose; never that a color space can't (design §11).
            #expect(object["message"]?.stringValue?.contains("can't") == false)
        }
        #expect(LibraryCommands.hdrJSON(settings: Self.settings(), summary: none, offered: false)["sdrReason"] == "system")
        #expect(LibraryCommands.hdrJSON(settings: Self.settings(hdr: false), summary: none, offered: true)["requested"] == false)
    }

    @Test("Design §9: a failure in HDR, listed or not, makes the row end with the SDR advice once")
    func activityReport() {
        var summary = ExportSummary(destination: URL(fileURLWithPath: "/out"))
        summary.failures = (0..<11).map { .init(fileName: "f\($0).jpg", reason: .unreadable) }
        #expect(!ExportActivityReport(summary).suggestsSDR)
        // The eleventh failure is not listed but still counts.
        summary.failures.append(.init(fileName: "late.heic", reason: .noUsableGainMap))
        let report = ExportActivityReport(summary)
        #expect(report.suggestsSDR && report.unlistedFailureCount == 2)
        #expect(ExportSummary.Failure.Reason.hdrFailed.isHDR && !ExportSummary.Failure.Reason.missingWatermark.isHDR)
    }
}

extension PublishUploadBody.Fields {
    static let sample = PublishUploadBody.Fields(createdAt: Date(timeIntervalSince1970: 0), fileName: "a.jpg",
                                                 visibility: .timeline)
}
