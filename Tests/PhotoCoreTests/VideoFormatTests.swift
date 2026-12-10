import AVFoundation
import CoreMedia
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// The Info tab's Format and HDR rows and the grid's size mark (issue #381;
/// docs/features/video-format-info/design.md). AC numbers are the PRD's.
@Suite("Video format line and size mark")
struct VideoFormatTextTests {
    static let words = VideoFormatText.Words(
        fourK: "4K", noAudio: "no audio", noAudioAlone: "No audio",
        moreTracks: { $0 == 1 ? "+1 audio track" : "+\($0) audio tracks" },
        tracks: { "\($0) audio tracks" })
    static let english = Locale(identifier: "en_US")

    static func line(_ format: VideoFormat, locale: Locale = english) -> String? {
        VideoFormatText.line(format, words: words, locale: locale)
    }

    static func format(_ width: Int? = 3840, _ height: Int? = 2160, rate: Double? = 60, video: String? = "avc1",
                       audio: VideoFormat.Audio = .tracks(count: 1, firstCodec: "aac"), interlaced: Bool = false) -> VideoFormat {
        VideoFormat(width: width, height: height, frameRate: rate, isInterlaced: interlaced, videoCodec: video, audio: audio)
    }

    // MARK: The line (design §3)

    @Test("AC1, AC2: resolution, rate, video and audio codec, nothing else")
    func wholeLines() {
        #expect(Self.line(Self.format(video: "avc1", audio: .tracks(count: 1, firstCodec: "ac-3"))) == "4K/60p H.264/AC-3")
        #expect(Self.line(Self.format(1920, 1080, rate: 120, video: "hvc1", audio: .tracks(count: 1, firstCodec: "aac")))
            == "1080/120p HEVC/AAC")
    }

    @Test("AC9, design §3.4: no audio, and more than one audio track")
    func audioTracks() {
        #expect(Self.line(Self.format(audio: .none)) == "4K/60p H.264, no audio")
        #expect(Self.line(Self.format(video: "hvc1", audio: .tracks(count: 2, firstCodec: "aac")))
            == "4K/60p HEVC/AAC, +1 audio track")
        #expect(Self.line(Self.format(video: "hvc1", audio: .tracks(count: 3, firstCodec: "aac")))
            == "4K/60p HEVC/AAC, +2 audio tracks")
    }

    @Test("AC8, R12, design §3.5: what can't be read is left out with its slash or space")
    func missingParts() {
        #expect(Self.line(Self.format(audio: .tracks(count: 1, firstCodec: nil))) == "4K/60p H.264")
        #expect(Self.line(Self.format(video: nil)) == "4K/60p AAC")
        #expect(Self.line(Self.format(rate: nil)) == "4K H.264/AAC")
        #expect(Self.line(Self.format(nil, nil)) == "60p H.264/AAC")
        #expect(Self.line(Self.format(audio: .tracks(count: 2, firstCodec: nil))) == "4K/60p H.264, 2 audio tracks")
        #expect(Self.line(Self.format(video: nil, audio: .none)) == "4K/60p, no audio")
        #expect(Self.line(Self.format(nil, nil, rate: nil, video: nil, audio: .none)) == "No audio")
        #expect(Self.line(Self.format(nil, nil, rate: nil, video: nil, audio: .tracks(count: 1, firstCodec: nil))) == nil)
        // An unfamiliar code is shown as the file gives it.
        #expect(Self.line(Self.format(video: "xyzw", audio: .tracks(count: 1, firstCodec: "opus"))) == "4K/60p xyzw/opus")
    }

    @Test("AC6, R6: named sizes in either orientation, any other size as shown")
    func resolutions() {
        func text(_ width: Int, _ height: Int) -> String? {
            VideoFormatText.resolution(VideoFormat(width: width, height: height), fourK: "4K")
        }
        #expect(text(3840, 2160) == "4K")
        #expect(text(2160, 3840) == "4K")
        #expect(text(4096, 2160) == "4K")
        #expect(text(1920, 1080) == "1080")
        #expect(text(1080, 1920) == "1080")
        #expect(text(1280, 720) == "720")
        #expect(text(720, 1280) == "720")
        #expect(text(1440, 1080) == "1440×1080")
        #expect(text(2560, 1440) == "2560×1440")
        #expect(text(1440, 1920) == "1440×1920")
        #expect(text(7680, 4320) == "7680×4320")
        #expect(VideoFormatText.resolution(VideoFormat(width: 0, height: 1080), fourK: "4K") == nil)
    }

    @Test("AC7, R7, R8: the four fractional rates keep their decimals; everything else is whole")
    func rates() {
        func text(_ rate: Double, interlaced: Bool = false, locale: Locale = Self.english) -> String? {
            VideoFormatText.rate(VideoFormat(frameRate: rate, isInterlaced: interlaced), locale: locale)
        }
        // As AVFoundation gives them (Float).
        #expect(text(Double(Float(30_000.0 / 1001))) == "29.97p")
        #expect(text(Double(Float(24_000.0 / 1001))) == "23.976p")
        #expect(text(Double(Float(60_000.0 / 1001))) == "59.94p")
        #expect(text(Double(Float(120_000.0 / 1001))) == "119.88p")
        // A true 24 or 30 is never taken for 23.976 or 29.97.
        #expect(text(24) == "24p")
        #expect(text(30) == "30p")
        #expect(text(25) == "25p")
        // A variable-rate clip's average, and slow motion as stored.
        #expect(text(29.6) == "30p")
        #expect(text(Double(Float(37.0 / 1.25))) == "30p")
        #expect(text(240) == "240p")
        #expect(text(120) == "120p")
        #expect(text(239.76) == "240p")
        // The locale's decimal separator; interlaced video has no `p`.
        // Digits 0 to 9 in every locale, with its separator for them (design §11.2).
        #expect(text(30_000.0 / 1001, locale: Locale(identifier: "de_DE")) == "29,97p")
        #expect(text(60, locale: Locale(identifier: "ar_SA")) == "60p")
        #expect(text(60, locale: Locale(identifier: "fa_IR")) == "60p")
        #expect(text(120, locale: Locale(identifier: "ar_SA@numbers=arab")) == "120p")
        let arabic = text(30_000.0 / 1001, locale: Locale(identifier: "ar_SA")) ?? ""
        let persian = text(30_000.0 / 1001, locale: Locale(identifier: "fa_IR")) ?? ""
        for rate in [arabic, persian] {
            #expect(rate.hasPrefix("29") && rate.hasSuffix("97p") && rate.count == 6, "\(rate)")
            let digits = rate.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }
            #expect(digits.count == 4 && digits.allSatisfy(\.isASCII), "\(rate)")
        }
        #expect(Self.line(Self.format(1920, 1080), locale: Locale(identifier: "ar_SA")) == "1080/60p H.264/AAC")
        #expect(text(30_000.0 / 1001, interlaced: true) == "29.97")
        #expect(Self.line(Self.format(1920, 1080, rate: 30_000.0 / 1001, interlaced: true)) == "1080/29.97 H.264/AAC")
        #expect(text(0) == nil)
        #expect(text(.nan) == nil)
        // A crafted file's rate: never converted, never shown (security review S1).
        #expect(text(1e30) == nil)
        #expect(text(Double(Float.greatestFiniteMagnitude)) == nil)
        #expect(text(.infinity) == nil)
        #expect(text(10_000) == "10000p")
        #expect(text(10_001) == nil)
    }

    @Test("R9: usual codec names; the code for any other")
    func codecNames() {
        let expected: [String: String] = [
            "avc1": "H.264", "avc3": "H.264", "hvc1": "HEVC", "hev1": "HEVC", "dvh1": "HEVC", "dvhe": "HEVC",
            "apco": "ProRes", "apcs": "ProRes", "apcn": "ProRes", "apch": "ProRes", "ap4h": "ProRes", "ap4x": "ProRes",
            "dva1": "H.264", "dvav": "H.264", "dav1": "AV1",
            "aprn": "ProRes RAW", "aprh": "ProRes RAW", "av01": "AV1", "vp09": "VP9", "jpeg": "Motion JPEG",
            "mp4v": "MPEG-4", "aac": "AAC", "aach": "AAC", "aacp": "AAC", "aace": "AAC", "ac-3": "AC-3",
            "ec-3": "E-AC-3", ".mp3": "MP3", "lpcm": "PCM", "alac": "Apple Lossless", "opus": "opus", "xyzw": "xyzw",
        ]
        for (code, name) in expected {
            #expect(VideoFormatText.codecName(code) == name, "\(code)")
        }
    }

    @Test("Design §3.3: a code that isn't four printable characters is unreadable")
    func codeText() {
        func code(_ text: String) -> FourCharCode {
            text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
        }
        #expect(VideoFormat.codeText(code("aac ")) == "aac")
        #expect(VideoFormat.codeText(code(".mp3")) == ".mp3")
        #expect(VideoFormat.codeText(code("ac-3")) == "ac-3")
        #expect(VideoFormat.codeText(code("    ")) == nil)
        #expect(VideoFormat.codeText(0x0061_6263) == nil)
        #expect(VideoFormat.codeText(0x6162_63FF) == nil)
        #expect(VideoFormat.codeText(0) == nil)
    }

    // MARK: HDR and interlacing from a format description (design §4)

    static func description(_ codec: String, transfer: CFString? = nil, boxes: [String] = [],
                            fields: Int? = nil) throws -> CMFormatDescription {
        var extensions: [String: Any] = [:]
        if let transfer { extensions[kCMFormatDescriptionExtension_TransferFunction as String] = transfer }
        if !boxes.isEmpty {
            extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] =
                Dictionary(uniqueKeysWithValues: boxes.map { ($0, Data([0, 1, 2, 3])) })
        }
        if let fields { extensions[kCMFormatDescriptionExtension_FieldCount as String] = fields }
        let type = codec.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
        var description: CMFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: type, width: 3840, height: 2160,
                                                    extensions: extensions as CFDictionary,
                                                    formatDescriptionOut: &description)
        #expect(status == noErr)
        return try #require(description)
    }

    @Test("AC3, R3: HLG, HDR10 and Dolby Vision, which wins over a compatible base; SDR has no kind")
    func hdrKinds() throws {
        let hlg = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        let pq = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        #expect(VideoFormat.hdrKind(of: try Self.description("hvc1", transfer: hlg)) == .hlg)
        #expect(VideoFormat.hdrKind(of: try Self.description("hvc1", transfer: pq)) == .hdr10)
        #expect(VideoFormat.hdrKind(of: try Self.description("hvc1", transfer: hlg, boxes: ["hvcC", "dvvC"])) == .dolbyVision)
        #expect(VideoFormat.hdrKind(of: try Self.description("hvc1", transfer: pq, boxes: ["dvcC"])) == .dolbyVision)
        #expect(VideoFormat.hdrKind(of: try Self.description("dvh1")) == .dolbyVision)
        #expect(VideoFormat.hdrKind(of: try Self.description("avc1", transfer: kCMFormatDescriptionTransferFunction_ITU_R_709_2)) == nil)
        #expect(VideoFormat.hdrKind(of: try Self.description("avc1")) == nil)
        #expect(VideoFormat.HDRKind.allCases.map(\.name) == ["HLG", "HDR10", "Dolby Vision"])
        #expect(VideoFormatText.hdr(VideoFormat(hdr: .dolbyVision)) == "Dolby Vision")
        #expect(VideoFormatText.hdr(VideoFormat()) == nil)
    }

    @Test("Interlaced only when the file says two fields")
    func interlacing() throws {
        #expect(VideoFormat.isInterlaced(try Self.description("avc1", fields: 2)))
        #expect(!VideoFormat.isInterlaced(try Self.description("avc1", fields: 1)))
        #expect(!VideoFormat.isInterlaced(try Self.description("avc1")))
        #expect(VideoFormat.codec(of: try Self.description("xyzw")) == "xyzw")
    }

    // MARK: The grid's size mark (design §6.1)

    @Test("AC12, R16: 4K, HD and SD by the longer and shorter sides")
    func sizeClasses() {
        for (width, height) in [(3840, 2160), (4096, 2160), (7680, 4320), (2160, 3840)] {
            #expect(VideoSizeClass(width: width, height: height) == .fourK, "\(width)×\(height)")
        }
        for (width, height) in [(1280, 720), (1920, 1080), (1080, 1920), (2560, 1440), (2704, 1520), (1440, 1080)] {
            #expect(VideoSizeClass(width: width, height: height) == .hd, "\(width)×\(height)")
        }
        for (width, height) in [(640, 480), (960, 540), (720, 480), (1279, 719)] {
            #expect(VideoSizeClass(width: width, height: height) == .sd, "\(width)×\(height)")
        }
    }

    static func item(_ path: String, width: Int, height: Int) -> CatalogItem {
        CatalogItem(versionID: 1, imageID: 1, volumeID: 1, rating: .unrated, flag: .none, colorLabel: .none,
                    contentHash: "h", editStackHash: "e", relativePath: path, pixelWidth: width, pixelHeight: height,
                    orientation: 1)
    }

    @Test("AC12, AC13, R17: photos and videos of unknown size have no mark")
    func noMark() {
        #expect(Self.item("a.mov", width: 3840, height: 2160).videoSizeClass == .fourK)
        #expect(Self.item("a.jpg", width: 6000, height: 4000).videoSizeClass == nil)
        #expect(Self.item("a.dng", width: 640, height: 480).videoSizeClass == nil)
        #expect(Self.item("a.mov", width: 0, height: 0).videoSizeClass == nil)
        #expect(Self.item("a.mp4", width: 1920, height: 0).videoSizeClass == nil)
        #expect(VideoSizeClass(width: -1, height: 720) == nil)
    }

    @Test("AC15, R20: an edited video's mark is its original's size")
    func editedVideoKeepsItsMark() {
        var item = Self.item("a.mov", width: 3840, height: 2160)
        item.setVideoEdits(VideoEdits(trim: VideoTrim(timescale: 600, start: 600, end: 1_200),
                                      audio: VideoAudio(keepsOriginal: false)).editStack)
        #expect(item.videoIsEdited)
        #expect(item.videoSizeClass == .fourK)
    }

    // MARK: What the Info tab shows (design §5)

    static func rows(shown: Int64 = 7, isVideo: Bool = true, focused: Int64? = 7, online: Bool = true,
                     read: VideoFormatRows.Read?) -> VideoFormatRows {
        VideoFormatRows.rows(shownVersionID: shown, shownIsVideo: isVideo, focusedVersionID: focused,
                             focusedIsOnline: online, read: read, words: words, locale: english)
    }

    @Test("AC5, AC11, design §5: photos, offline videos, reading, read and failed")
    func rowStates() {
        let sdr = Self.format(video: "avc1", audio: .tracks(count: 1, firstCodec: "ac-3"))
        var hlg = Self.format(video: "hvc1")
        hlg.hdr = .hlg
        // A photo, and an offline video: neither row.
        #expect(Self.rows(isVideo: false, read: nil) == .hidden)
        #expect(Self.rows(online: false, read: .init(versionID: 7, format: sdr)) == .hidden)
        // From one offline video to another: no Format row while the section
        // still describes the first (design review F1), nor from an online one.
        #expect(Self.rows(shown: 6, focused: 7, online: false, read: nil) == .hidden)
        #expect(Self.rows(shown: 6, focused: 7, online: false, read: .init(versionID: 6, format: sdr)) == .hidden)
        // Online, still reading: the label holds the place.
        #expect(Self.rows(read: nil) == .reading)
        // Another video's result is never shown, even for a moment.
        #expect(Self.rows(read: .init(versionID: 6, format: sdr)) == .reading)
        // The section still describes the previous video while the focus moved.
        #expect(Self.rows(shown: 6, focused: 7, read: .init(versionID: 6, format: sdr)) == .reading)
        #expect(Self.rows(shown: 6, isVideo: false, focused: 7, read: nil) == .hidden)
        // Read: the line, and the HDR row only for HDR.
        #expect(Self.rows(read: .init(versionID: 7, format: sdr)) == .shown(line: "4K/60p H.264/AC-3", hdr: nil))
        #expect(Self.rows(read: .init(versionID: 7, format: hlg)) == .shown(line: "4K/60p HEVC/AAC", hdr: "HLG"))
        // Failed, or nothing found: neither row, and no error.
        #expect(Self.rows(read: .init(versionID: 7, format: nil)) == .hidden)
        let nothing = VideoFormat(audio: .tracks(count: 1, firstCodec: nil))
        #expect(Self.rows(read: .init(versionID: 7, format: nothing)) == .hidden)
    }
}

/// The same, read from generated files (AVFoundation), one at a time with
/// the other video suites. Each write and read runs under `Deadline`.
@Suite("Video format read from files", .timeLimit(.minutes(10)), .videoWork)
struct VideoFormatFileTests {
    static func line(_ format: VideoFormat) -> String? {
        VideoFormatText.line(format, words: VideoFormatTextTests.words, locale: VideoFormatTextTests.english)
    }

    static func write(_ url: URL, _ options: SyntheticVideo.Options) async throws {
        try await Deadline.run("writing \(url.lastPathComponent)") {
            try await SyntheticVideo.write(to: url, options: options)
        }
    }

    static func read(_ url: URL) async throws -> VideoFormat? {
        try await Deadline.run("reading \(url.lastPathComponent)") { await VideoFormat.read(url) }
    }

    /// Writes a clip with `options` and reads its format.
    static func format(_ options: SyntheticVideo.Options, name: String = "clip.mov") async throws -> VideoFormat {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: name)
            try await write(url, options)
            let format = try await read(url)
            return try #require(format)
        }
    }

    @Test("AC1: 3840×2160, 60 fps H.264 with AC-3")
    func fourKWithAC3() async throws {
        let format = try await Self.format(.init(width: 3840, height: 2160, seconds: 0.25, framesPerSecond: 60,
                                                 indexedFrames: true, passthroughAudio: [kAudioFormatAC3]))
        #expect(Self.line(format) == "4K/60p H.264/AC-3")
        #expect(format.hdr == nil)
    }

    @Test("AC2: 1920×1080, 120 fps HEVC with AAC")
    func hdWithAAC() async throws {
        let format = try await Self.format(.init(width: 1920, height: 1080, seconds: 0.25, framesPerSecond: 120,
                                                 indexedFrames: true, toneFrequency: 440, codec: .hevc), name: "clip.mp4")
        #expect(Self.line(format) == "1080/120p HEVC/AAC")
    }

    @Test("AC3: HLG, HDR10 and Dolby Vision on an HLG base; SDR has no mark")
    func hdrKinds() async throws {
        let hlg = try await Self.format(.init(seconds: 0.5, hdr: true, dolbyVision: false))
        let pq = try await Self.format(.init(seconds: 0.5, hdr: true, pq: true, dolbyVision: false))
        let dolbyVision = try await Self.format(.init(seconds: 0.5, hdr: true, dolbyVision: true))
        let sdr = try await Self.format(.init(seconds: 0.5))
        #expect(hlg.hdr == .hlg)
        #expect(pq.hdr == .hdr10)
        #expect(dolbyVision.hdr == .dolbyVision)
        #expect(dolbyVision.videoCodec == "hvc1")
        #expect(sdr.hdr == nil)
    }

    @Test("AC6: a portrait clip is read as shown")
    func portrait() async throws {
        let format = try await Self.format(.init(width: 320, height: 240, seconds: 0.5, rotated: true))
        #expect(format.width == 240 && format.height == 320)
        #expect(Self.line(format) == "240×320/10p H.264, no audio")
    }

    @Test("AC7: 29.97, a variable rate averaging 29.6, and 240 as stored")
    func frameRates() async throws {
        let ntsc = try await Self.format(.init(seconds: 2, frameDuration: CMTime(value: 1001, timescale: 30_000)))
        #expect(VideoFormatText.rate(ntsc, locale: VideoFormatTextTests.english) == "29.97p")
        // 37 frames in 1.25 s: 27 of 20/600 s and 10 of 21/600 s, the last two equal.
        var times: [Double] = []
        var tick = 0
        for index in 0..<37 {
            times.append(Double(tick) / 600)
            tick += index < 10 ? 21 : 20
        }
        let variable = try await Self.format(.init(frameTimes: times))
        let average = try #require(variable.frameRate)
        #expect(abs(average - 29.6) < 0.01)
        #expect(VideoFormatText.rate(variable, locale: VideoFormatTextTests.english) == "30p")
        let slow = try await Self.format(.init(seconds: 0.25, frameDuration: CMTime(value: 125, timescale: 30_000)))
        #expect(VideoFormatText.rate(slow, locale: VideoFormatTextTests.english) == "240p")
    }

    @Test("AC8: an unfamiliar audio codec shows its code")
    func unfamiliarAudio() async throws {
        let format = try await Self.format(.init(seconds: 0.5, passthroughAudio: [kAudioFormatOpus]))
        #expect(Self.line(format) == "320×240/10p H.264/opus")
    }

    @Test("AC9: no audio track, and two audio tracks")
    func audioTracks() async throws {
        let silent = try await Self.format(.init(seconds: 0.5))
        #expect(silent.audio == .none)
        #expect(Self.line(silent) == "320×240/10p H.264, no audio")
        let two = try await Self.format(.init(seconds: 0.5, toneFrequency: 440, passthroughAudio: [kAudioFormatAC3]))
        #expect(two.audio == .tracks(count: 2, firstCodec: "aac"))
        #expect(Self.line(two) == "320×240/10p H.264/AAC, +1 audio track")
    }

    @Test("AC5: a missing file reads as nothing, without an error")
    func missingFile() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            #expect(try await Self.read(root.appending(path: "gone.mov")) == nil)
            let text = root.appending(path: "not-a-movie.mov")
            try Data("not a movie".utf8).write(to: text)
            #expect(try await Self.read(text) == nil)
        }
    }

    @Test("R14: a read the focus left gives nothing")
    func cancelledRead() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "clip.mov")
            try await Self.write(url, .init(seconds: 0.5))
            // The read starts only once the task is cancelled (the sleep ends
            // only then), so the result doesn't depend on timing.
            let task = Task { () -> VideoFormat? in
                try? await Task.sleep(for: .seconds(3600))
                return await VideoFormat.read(url)
            }
            task.cancel()
            #expect(await task.value == nil)
        }
    }

    @Test("AC4, AC10, AC14: read from the original whatever its edits; the mark from the catalog, offline too")
    func catalogedVideo() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await Self.write(folder.appending(path: "clip.mov"),
                                 .init(width: 1280, height: 720, seconds: 1, indexedFrames: true, toneFrequency: 440))
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: MediaMetadataReader(photos: ImageIOMetadataReader()))
                .importFolder(folder)
            let video = try #require(try await catalog.libraryItems(matching: LibraryFilter()).first)
            let volumes = try await catalog.volumes()
            // Outside `#require`: a closure in it, inside this closure, trips Swift 6.2.4 (CI).
            let match = volumes.first { $0.id == video.volumeID }
            let volume = try #require(match)
            let original = volume.url(forRelativePath: video.relativePath)
            let before = try #require(try await Self.read(original))
            #expect(Self.line(before) == "720/10p H.264/AAC")
            #expect(video.videoSizeClass == .hd)

            // Trimmed, with its sound removed: the same line and mark (R13, R20).
            let edits = VideoEdits(trim: VideoTrim(timescale: 600, start: 120, end: 480),
                                   audio: VideoAudio(keepsOriginal: false))
            try await catalog.setEditStack(edits.editStack, forVersion: video.versionID, historyLabel: "Trim")
            let edited = try #require(try await catalog.libraryItems(versionIDs: [video.versionID]).first)
            #expect(edited.videoIsEdited)
            #expect(volume.url(forRelativePath: edited.relativePath) == original)
            #expect(try await Self.read(original) == before)
            #expect(edited.videoSizeClass == .hd)

            // The file gone: no line, and the mark still comes from the catalog.
            try FileManager.default.removeItem(at: original)
            #expect(try await Self.read(original) == nil)
            let offline = try #require(try await catalog.libraryItems(versionIDs: [video.versionID]).first)
            #expect(offline.videoSizeClass == .hd)
        }
    }
}
