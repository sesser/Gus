import AVFoundation
import CryptoKit
import Foundation
import os
import PhotoFixtures
import Testing
@testable import PhotoCore

/// A video's sound in the export and the loupe, and the library's copies of
/// added files (issue #370: R3 to R6, R13; AC1, AC4, AC5).
///
/// The source sounds a 1 kHz tone, the added file a 3 kHz one, so each part
/// is measured on its own in the decoded export (`level`). Levels are
/// compared with a reference export of the same part at full level, so the
/// encoder's and the down-mix's own gains cancel out.
@Suite("Video audio export", .timeLimit(.minutes(10)), .videoWork)
struct VideoAudioExportTests {
    static let originalTone = 1_000.0
    static let addedTone = 3_000.0
    /// Gains are linear: the export's level at 50 % is half that at 100 %,
    /// within this (AAC on a pure tone, measured within 1 %).
    static let tolerance = 0.05

    struct Clip {
        let root: URL
        let source: URL
        let store: AudioFileStore

        func added(_ name: String, _ options: SyntheticAudio.Options = .init()) async throws -> VideoAudio.AddedFile {
            let url = root.appending(path: name)
            try SyntheticAudio.write(to: url, options: options)
            return try await store.add(url)
        }

        func export(_ edits: VideoEdits, to name: String,
                    quality: VideoExportSettings.Quality = .high) async throws -> URL {
            let url = root.appending(path: "Out", directoryHint: .isDirectory).appending(path: name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let source = self.source
            let exporter = VideoExporter(audioFiles: store)
            try await Deadline.run("exporting \(name)") {
                try await exporter.export(source: source, edits: edits, values: SidecarValues(),
                                          settings: VideoExportSettings(size: .original, quality: quality),
                                          metadata: .none, to: url, replacing: false)
            }
            return url
        }
    }

    /// A 6 s clip with the 1 kHz tone (stereo at `toneSampleRate`; no sound
    /// with `sound` false), in `root/Shoot`, and a store in `root/Library/Audio`.
    func makeClip(_ root: URL, seconds: Double = 6, bursts: [Double]? = nil, sound: Bool = true,
                  toneSampleRate: Int = 48_000) async throws -> Clip {
        let shoot = root.appending(path: "Shoot", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shoot, withIntermediateDirectories: true)
        let source = shoot.appending(path: "clip.mov")
        try await SyntheticVideo.write(to: source, options: .init(width: 160, height: 120, seconds: seconds,
                                                                  framesPerSecond: 10,
                                                                  toneFrequency: sound ? Self.originalTone : nil,
                                                                  toneBursts: bursts, toneSampleRate: toneSampleRate))
        let store = AudioFileStore(directory: root.appending(path: "Library/Audio", directoryHint: .isDirectory))
        return Clip(root: root, source: source, store: store)
    }

    // MARK: Measuring

    /// `url`'s sound as mono 48 kHz samples, from the start of its timeline;
    /// nil when it has no audio track.
    static func sound(of url: URL) async throws -> [Float]? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        return try await samples(asset, tracks: [track], mix: nil, range: nil)
    }

    /// `sound(of:)`, or nil when it can't be decoded.
    static func soundOrNil(of url: URL) async throws -> [Float]? {
        do {
            return try await sound(of: url)
        } catch let exceeded as Deadline.Exceeded {
            throw exceeded
        } catch {
            return nil
        }
    }

    /// `tracks` of `asset` through `mix` over `range`, as mono 48 kHz samples.
    static func samples(_ asset: AVAsset, tracks: [AVAssetTrack], mix: AVAudioMix?,
                        range: CMTimeRange?) async throws -> [Float] {
        let box = try ReadBox(asset: asset, tracks: tracks, mix: mix, range: range)
        return try await Deadline.blocking("decoding sound") { try box.read() }
    }

    /// The tone's amplitude at `frequency` between `from` and `to` seconds
    /// (Goertzel over whole periods): about the peak level of a sine there.
    static func level(_ samples: [Float], _ frequency: Double, from: Double, to: Double) -> Double {
        let rate = 48_000.0
        let first = max(0, Int(from * rate))
        let last = min(samples.count, Int(to * rate))
        let periods = Int(Double(last - first) * frequency / rate)
        let count = Int(Double(periods) * rate / frequency)
        guard count > 0 else { return 0 }
        let coefficient = 2 * cos(2 * .pi * frequency / rate)
        var previous = 0.0
        var beforePrevious = 0.0
        for index in first..<(first + count) {
            let value = Double(samples[index]) + coefficient * previous - beforePrevious
            beforePrevious = previous
            previous = value
        }
        let power = previous * previous + beforePrevious * beforePrevious - coefficient * previous * beforePrevious
        return 2 * sqrt(max(power, 0)) / Double(count)
    }

    static func seconds(_ samples: [Float]) -> Double { Double(samples.count) / 48_000 }

    /// The sample rate of `url`'s first audio track.
    static func sampleRate(of url: URL) async throws -> Double? {
        guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first,
              let description = try await track.load(.formatDescriptions).first
        else { return nil }
        return CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee.mSampleRate
    }

    // MARK: AC4

    /// AC4 (R3, R4): kept, removed, replaced and mixed exports hold the
    /// expected sound at the chosen levels, the original over a trim.
    @Test func keptRemovedReplacedAndMixedSoundsAreAsChosen() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root)
            let file = try await clip.added("music.wav", .init(seconds: 8))
            let trim = VideoTrim(timescale: 600, start: 600, end: 3_000)
            let window = (from: 0.5, to: 3.5)

            let kept = try #require(try await Self.sound(of: clip.export(VideoEdits(trim: trim), to: "kept.mov")))
            let original = Self.level(kept, Self.originalTone, from: window.from, to: window.to)
            #expect(original > 0.05, "the original tone is there: \(original)")
            #expect(Self.level(kept, Self.addedTone, from: window.from, to: window.to) < original * 0.02)
            #expect(abs(Self.seconds(kept) - 4) < 0.05)

            let half = VideoEdits(trim: trim, audio: VideoAudio(originalVolume: 50))
            let quieter = try #require(try await Self.sound(of: clip.export(half, to: "half.mov")))
            let halfLevel = Self.level(quieter, Self.originalTone, from: window.from, to: window.to)
            #expect(abs(halfLevel / original - 0.5) < Self.tolerance, "50 %: \(halfLevel / original)")

            let removed = VideoEdits(trim: trim, audio: VideoAudio(keepsOriginal: false))
            #expect(try await Self.sound(of: clip.export(removed, to: "removed.mov")) == nil,
                    "removed: no audio track at all")

            let replacing = VideoEdits(trim: trim, audio: VideoAudio(keepsOriginal: false, added: file))
            let replaced = try #require(try await Self.sound(of: clip.export(replacing, to: "replaced.mov")))
            let added = Self.level(replaced, Self.addedTone, from: window.from, to: window.to)
            #expect(added > 0.05, "the added tone is there: \(added)")
            #expect(Self.level(replaced, Self.originalTone, from: window.from, to: window.to) < added * 0.02,
                    "replaced: no original sound")

            // The mixed export is stereo, as the source; the replaced one mono, as the
            // file: the added part's reference is a stereo export at full level.
            let alone = VideoEdits(trim: trim, audio: VideoAudio(originalVolume: 0, added: file))
            let addedAlone = try #require(try await Self.sound(of: clip.export(alone, to: "alone.mov")))
            let addedStereo = Self.level(addedAlone, Self.addedTone, from: window.from, to: window.to)
            #expect(Self.level(addedAlone, Self.originalTone, from: window.from, to: window.to) < addedStereo * 0.02,
                    "the original at 0 %")
            var quiet = file
            quiet.volume = 25
            let mixing = VideoEdits(trim: trim, audio: VideoAudio(originalVolume: 80, added: quiet))
            let mixed = try #require(try await Self.sound(of: clip.export(mixing, to: "mixed.mp4")))
            let mixedOriginal = Self.level(mixed, Self.originalTone, from: window.from, to: window.to)
            let mixedAdded = Self.level(mixed, Self.addedTone, from: window.from, to: window.to)
            #expect(abs(mixedOriginal / original - 0.8) < Self.tolerance, "original at 80 %: \(mixedOriginal / original)")
            #expect(abs(mixedAdded / addedStereo - 0.25) < Self.tolerance, "added at 25 %: \(mixedAdded / addedStereo)")
        }
    }

    /// AC4 (R5): the added file starts at the in point; a short one ends in
    /// silence (replace) or the original only (mix); a long one stops at the
    /// out point.
    @Test func theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root)
            let trim = VideoTrim(timescale: 600, start: 1_200, end: 3_000)   // 2.0 … 5.0 s
            // A burst 0.5 s into the file is heard 0.5 s into the export.
            let burst = try await clip.added("burst.wav", .init(seconds: 2, bursts: [0.5]))
            let onsets = try await VideoExportTests.soundOnsets(
                clip.export(VideoEdits(trim: trim, audio: VideoAudio(keepsOriginal: false, added: burst)), to: "burst.mov"))
            #expect(onsets.count == 1 && abs((onsets.first ?? 0) - 0.5) < 1.0 / 60, "onsets \(onsets)")

            let short = try await clip.added("short.wav", .init(seconds: 1))
            // Replaced by a shorter file: its sound, then none (the sound track
            // ends with the file; the picture goes on).
            let shortExport = try await clip.export(
                VideoEdits(trim: trim, audio: VideoAudio(keepsOriginal: false, added: short)), to: "short.mov")
            let replaced = try #require(try await Self.sound(of: shortExport))
            #expect(abs(Self.seconds(replaced) - 1) < 0.05, "the file's length: \(Self.seconds(replaced))")
            #expect(Self.level(replaced, Self.addedTone, from: 0.1, to: 0.9) > 0.05)
            let shortDuration = try await AVURLAsset(url: shortExport).load(.duration).seconds
            #expect(abs(shortDuration - 3) < 0.11, "the file is the trim's length: \(shortDuration)")

            let mixed = try #require(try await Self.sound(of: clip.export(
                VideoEdits(trim: trim, audio: VideoAudio(added: short)), to: "short-mixed.mov")))
            let original = Self.level(mixed, Self.originalTone, from: 1.1, to: 2.9)
            #expect(original > 0.05, "then the original only")
            #expect(Self.level(mixed, Self.addedTone, from: 1.1, to: 2.9) < original * 0.02)

            let long = try await clip.added("long.wav", .init(seconds: 20))
            let longExport = try await clip.export(VideoEdits(trim: trim, audio: VideoAudio(keepsOriginal: false, added: long)),
                                                   to: "long.mov")
            let longSound = try #require(try await Self.sound(of: longExport))
            #expect(abs(Self.seconds(longSound) - 3) < 0.05, "stops at the out point: \(Self.seconds(longSound))")
            #expect(Self.level(longSound, Self.addedTone, from: 2.5, to: 2.95) > 0.05, "heard to the end")
            let duration = try await AVURLAsset(url: longExport).load(.duration).seconds
            #expect(abs(duration - 3) < 0.11, "the file is the trim's length: \(duration)")
        }
    }

    /// QA Q1: sound that starts from a file or a clip below 44.1 kHz is
    /// written at 48 kHz, at the qualities whose AAC bit rates the encoder
    /// refuses at the file's own rate ("Cannot Encode Media" before the fix):
    /// a 22.05 or 16 kHz file replacing the sound, a 16 kHz file on a video
    /// without sound, and a clip whose own (stereo) sound is 16 or 22.05 kHz.
    @Test func soundBelow44kHzIsExported() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root, seconds: 3)
            let replacing: [(Double, VideoExportSettings.Quality)] = [
                (22_050, .high), (22_050, .medium), (16_000, .high), (16_000, .small),
            ]
            for (rate, quality) in replacing {
                let name = "\(Int(rate))-\(quality)"
                let file = try await clip.added("voice-\(Int(rate)).wav", .init(seconds: 3, sampleRate: rate))
                let url = try await clip.export(VideoEdits(audio: VideoAudio(keepsOriginal: false, added: file)),
                                                to: "replaced-\(name).mov", quality: quality)
                let sound = try #require(try await Self.sound(of: url), "\(name): a sound track")
                #expect(Self.level(sound, Self.addedTone, from: 0.2, to: 2.8) > 0.05, "\(name): the file is heard")
                #expect(abs(Self.seconds(sound) - 3) < 0.05, "\(name): \(Self.seconds(sound)) s")
                #expect(try await Self.sampleRate(of: url) == 48_000, "\(name): written at 48 kHz")
            }

            let silent = try await makeClip(root.appending(path: "Silent", directoryHint: .isDirectory), seconds: 3,
                                            sound: false)
            let voice = try await silent.added("voice.wav", .init(seconds: 3, sampleRate: 16_000))
            let onSilent = try await silent.export(VideoEdits(audio: VideoAudio(added: voice)), to: "silent.mov")
            let added = try #require(try await Self.sound(of: onSilent), "silent video: a sound track")
            #expect(Self.level(added, Self.addedTone, from: 0.2, to: 2.8) > 0.05)

            for rate in [16_000, 22_050] {
                let low = try await makeClip(root.appending(path: "Low\(rate)", directoryHint: .isDirectory),
                                             seconds: 3, toneSampleRate: rate)
                let url = try await low.export(VideoEdits(), to: "own-\(rate).mov")
                let own = try #require(try await Self.sound(of: url), "own sound at \(rate) Hz: a sound track")
                #expect(Self.level(own, Self.originalTone, from: 0.2, to: 2.8) > 0.05, "own sound at \(rate) Hz")
                #expect(try await Self.sampleRate(of: url) == 48_000)
            }
        }
    }

    /// R13: the loupe plays what the export writes. The loupe's range (at
    /// zero) and the export's sound (at the source's times) give the same
    /// samples through the same mix, for a mix over a trim and for a
    /// replace with no trim. R5 for the loupe (QA Q3): a file longer than
    /// the range is cut at its end, with or without a trim and the original.
    @Test func theLoupePlaysTheSoundTheExportWrites() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root)
            let file = try await clip.added("music.m4a", .init(seconds: 3))
            let long = try await clip.added("song.wav", .init(seconds: 20))
            let asset = AVURLAsset(url: clip.source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let trim = VideoTrim(timescale: 600, start: 900, end: 3_300)   // 1.5 … 5.5 s
            // The trim, the sound, and the loupe's length in seconds.
            let cases: [(VideoTrim?, VideoAudio, Double)] = [
                (trim, VideoAudio(originalVolume: 60, added: file), 4),
                (nil, VideoAudio(keepsOriginal: false, added: VideoAudio.AddedFile(identifier: file.identifier,
                                                                                   name: file.name, volume: 70)), 3),
                (trim, VideoAudio(keepsOriginal: false, added: long), 4),
                (nil, VideoAudio(keepsOriginal: false, added: long), 6),
                (nil, VideoAudio(originalVolume: 50, added: long), 6),
            ]
            for (trim, audio, seconds) in cases {
                let added = try #require(try VideoSound.addedAsset(for: audio, in: clip.store))
                let range = try await VideoLoupeAsset.range(of: asset, trim: trim, audio: audio, added: added)
                let composition = try #require(range.asset as? AVComposition)
                let ids = try #require(range.sound?.tracks)
                let loupeTracks = ids.all.compactMap { composition.track(withTrackID: $0) }
                let loupe = try await Self.samples(composition, tracks: loupeTracks, mix: range.audioMix(for: audio),
                                                   range: nil)
                let duration = try await asset.load(.duration)
                let exportRange = trim?.range(in: duration) ?? CMTimeRange(start: .zero, duration: duration)
                let export = try #require(try await VideoSound.export(of: asset, range: exportRange, audio: audio,
                                                                      store: clip.store))
                let written = try await Self.samples(export.asset, tracks: export.tracks, mix: export.mix,
                                                     range: exportRange)
                #expect(abs(loupe.count - written.count) <= 48, "lengths \(loupe.count) and \(written.count)")
                #expect(abs(Self.seconds(loupe) - seconds) < 0.05, "the loupe's sound lasts \(Self.seconds(loupe)) s")
                let lasts = try await composition.load(.duration).seconds
                #expect(abs(lasts - exportRange.duration.seconds) < 0.05, "the loupe's composition lasts \(lasts) s")
                let largest = zip(loupe, written).map { abs($0 - $1) }.max() ?? 1
                #expect(largest < 1e-4, "\(audio.result) \(seconds) s: largest difference \(largest)")
                #expect(Self.level(loupe, Self.addedTone, from: 0.2, to: 1.8) > 0.03)
            }
        }
    }

    // MARK: AC5, AC1

    /// AC5 (R6): the added file moved, renamed or on an ejected drive changes
    /// nothing: the library's copy plays and exports.
    @Test func theAddedFileCanGoAway() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root)
            let original = root.appending(path: "Music/song.wav")
            try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
            try SyntheticAudio.write(to: original, options: .init(seconds: 3))
            let file = try await clip.store.add(original)
            let edits = VideoEdits(audio: VideoAudio(keepsOriginal: false, added: file))
            let before = try #require(try await Self.sound(of: clip.export(edits, to: "before.mov")))
            try FileManager.default.removeItem(at: original.deletingLastPathComponent())

            let after = try #require(try await Self.sound(of: clip.export(edits, to: "after.mov")))
            #expect(abs(Self.level(after, Self.addedTone, from: 0.2, to: 2.8)
                        - Self.level(before, Self.addedTone, from: 0.2, to: 2.8)) < 0.002)
            let asset = AVURLAsset(url: clip.source)
            let added = try VideoSound.addedAsset(for: edits.audio, in: clip.store)
            let range = try await VideoLoupeAsset.range(of: asset, trim: nil, audio: edits.audio, added: added)
            #expect(range.sound?.tracks.added.count == 1, "the loupe plays the copy")
        }
    }

    /// A copy missing from the library fails the export rather than write
    /// it without its sound, and the export job names the reason.
    @Test func aMissingCopyFailsTheVideo() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root, seconds: 1)
            let file = try await clip.added("gone.wav", .init(seconds: 1))
            let copy = try #require(clip.store.url(for: file.identifier))
            try FileManager.default.removeItem(at: copy)
            var failure: VideoExporter.Failure?
            do {
                _ = try await clip.export(VideoEdits(audio: VideoAudio(added: file)), to: "missing.mov")
            } catch let error as VideoExporter.Failure {
                failure = error
            }
            #expect(failure == .missingAudioFile)
            let written = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Out").path)
            #expect(written.isEmpty, "nothing written: \(written)")
        }
    }

    /// AC1 (R1): after a trim, a look, a sound and an export the master's
    /// bytes and modification date are unchanged and nothing was created
    /// beside it; the added file's copy is in the library's folder.
    @Test func theMasterIsNeverWritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let clip = try await makeClip(root, seconds: 2)
            let shoot = clip.source.deletingLastPathComponent()
            let hash = SHA256.hash(data: try Data(contentsOf: clip.source))
            let modified = try clip.source.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let listing = try FileManager.default.contentsOfDirectory(atPath: shoot.path)

            let file = try await clip.added("music.wav", .init(seconds: 2))
            let look = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[0].identifier, name: "Look"))
            let edits = VideoEdits(trim: VideoTrim(timescale: 600, start: 300, end: 900), look: look,
                                   audio: VideoAudio(originalVolume: 40, added: file))
            let output = try await clip.export(edits, to: "edited.mov")

            #expect(SHA256.hash(data: try Data(contentsOf: clip.source)) == hash)
            #expect(try clip.source.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == modified)
            #expect(try FileManager.default.contentsOfDirectory(atPath: shoot.path) == listing)
            #expect(output.deletingLastPathComponent().lastPathComponent == "Out")
            let copy = try #require(clip.store.url(for: file.identifier))
            #expect(copy.deletingLastPathComponent().path == clip.store.directory.path)
            #expect(!copy.path.hasPrefix(shoot.path))
        }
    }

    /// File ▸ Export… reads the library's copy (`ExportJob.audioFiles`);
    /// a video whose copy is gone fails with that reason and the rest of the
    /// batch is written (R16).
    @Test func theExportJobReadsTheLibrarysCopies() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await VideoExportJobTests().makeLibrary(root)
            let store = AudioFileStore(directory: root.appending(path: "Library/Audio", directoryHint: .isDirectory))
            let music = root.appending(path: "music.wav")
            try SyntheticAudio.write(to: music, options: .init(seconds: 1))
            let file = try await store.add(music)
            let clip = try await library.item("a.mov")
            let stack = VideoEdits(audio: VideoAudio(keepsOriginal: false, added: file)).editStack
            try await library.catalog.setEditStack(stack, forVersion: clip.versionID, historyLabel: "Add Audio")
            var job = library.job
            job.audioFiles = store
            let request = VideoExportJobTests.request([clip.versionID], to: library.output)
            let summary = await job.run(request)
            let written = try #require(summary.written.first)
            let sound = try #require(try await Self.sound(of: written))
            #expect(Self.level(sound, Self.addedTone, from: 0.1, to: 0.9) > 0.05, "the added file is in the export")

            try FileManager.default.removeItem(at: try #require(store.url(for: file.identifier)))
            let ids = ExportTargets.resolveIncludingVideos(try await library.items()).versionIDs
            let again = await job.run(VideoExportJobTests.request(ids, to: root.appending(path: "Again")))
            #expect(again.failures.map(\.reason) == [.missingAudioFile])
            #expect(again.failures.map(\.fileName) == ["a.mov"])
            #expect(again.written.count == 3)
        }
    }

    // MARK: The library's copies (R6)

    /// R6: a file is copied into the store under its content's hash, once,
    /// whatever its name; nothing else is left in the store.
    @Test func aFileIsCopiedOnceUnderItsContent() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory))
            let first = root.appending(path: "Song One.wav")
            try SyntheticAudio.write(to: first, options: .init(seconds: 1))
            let second = root.appending(path: "copy.WAV")
            try FileManager.default.copyItem(at: first, to: second)
            let added = try await store.add(first)
            let again = try await store.add(second)
            let digest = SHA256.hash(data: try Data(contentsOf: first)).map { String(format: "%02x", $0) }.joined()
            #expect(added.identifier == "\(digest).wav")
            #expect(added.name == "Song One.wav" && added.volume == 100)
            #expect(again.identifier == added.identifier && again.name == "copy.WAV")
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path) == [added.identifier])
            #expect(try Data(contentsOf: try #require(store.url(for: added.identifier))) == Data(contentsOf: first))
        }
    }

    /// Security review S1: a reference movie named `.m4a` holds no sound of
    /// its own but points at another file's samples. Followed, it would put
    /// that file's sound in an export, and play only while that file is
    /// there (R6). The fixture is followed (even with every reference
    /// forbidden: observed on macOS 27.2), so the store refuses it by where
    /// its samples are; the store's assets still forbid references.
    @Test func referenceMoviesAreRefused() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let elsewhere = root.appending(path: "Elsewhere/private.m4a")
            try FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try SyntheticAudio.write(to: elsewhere, options: .init(seconds: 2))
            let reference = root.appending(path: "song.m4a")
            try await SyntheticAudio.writeReferenceMovie(to: reference, referencing: elsewhere)
            #expect(try FileManager.default.attributesOfItem(atPath: reference.path)[.size] as? Int ?? 0 < 10_000,
                    "the fixture holds no samples of its own")
            let followed = try #require(try await Self.sound(of: reference))
            #expect(Self.level(followed, Self.addedTone, from: 0.2, to: 1.8) > 0.05,
                    "a player that allows references plays the other file")
            try FileManager.default.moveItem(at: elsewhere, to: elsewhere.appendingPathExtension("away"))
            #expect(try await Self.soundOrNil(of: reference) == nil, "without the other file it plays nothing")
            try FileManager.default.moveItem(at: elsewhere.appendingPathExtension("away"), to: elsewhere)

            let clip = try await makeClip(root, seconds: 2)
            var failure: AudioFileStore.AddFailure?
            do {
                _ = try await clip.store.add(reference)
            } catch let error as AudioFileStore.AddFailure {
                failure = error
            }
            #expect(failure == .refersToOtherFiles)
            #expect(try FileManager.default.contentsOfDirectory(atPath: clip.store.directory.path).isEmpty)

            // AVFoundation is asked not to follow references (`assetOptions`);
            // a copy planted in the store gives the loupe and the export
            // nothing it can play only through the other file.
            let data = try Data(contentsOf: reference)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let planted = VideoAudio.AddedFile(identifier: "\(digest).m4a", name: "song.m4a")
            try FileManager.default.createDirectory(at: clip.store.directory, withIntermediateDirectories: true)
            try data.write(to: clip.store.fileURL(for: planted.identifier))
            let asset = try #require(try VideoSound.addedAsset(for: VideoAudio(added: planted), in: clip.store))
            #expect(asset.referenceRestrictions == .forbidAll)
        }
    }

    /// Code review C3: a reference movie whose edit list cuts out its own
    /// samples and plays only the other file's. Decode order starts with its
    /// own samples, so a walk that stops at the heard length in decode order
    /// sees none of the other file; every chunk is walked instead.
    @Test func referenceMoviesBehindAnEditListAreRefused() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let elsewhere = root.appending(path: "Elsewhere/private.m4a")
            try FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try SyntheticAudio.write(to: elsewhere, options: .init(seconds: 4))
            let local = root.appending(path: "local.m4a")
            try SyntheticAudio.write(to: local, options: .init(seconds: 6, frequency: Self.originalTone))
            let song = root.appending(path: "song.m4a")
            try await SyntheticAudio.writeEditedReferenceMovie(to: song, local: local, referencing: elsewhere)
            let played = try #require(try await Self.sound(of: song))
            #expect(Self.level(played, Self.addedTone, from: 0.2, to: 1.8) > 0.05, "it plays the other file")
            #expect(Self.level(played, Self.originalTone, from: 0.2, to: 1.8) < 0.01, "and none of its own samples")

            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory))
            for checked in [nil, 2.0] as [Double?] {
                var failure: AudioFileStore.AddFailure?
                do {
                    _ = try await store.add(song, checkedSeconds: checked)
                } catch let error as AudioFileStore.AddFailure {
                    failure = error
                }
                #expect(failure == .refersToOtherFiles, "checked \(String(describing: checked))")
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).isEmpty)
        }
    }

    /// Security review S2: temporary copies an add left behind (a crash, a
    /// force quit) are removed by a later add once they are an hour old;
    /// a fresh one, maybe an add in progress, stays.
    @Test func abandonedTemporaryCopiesAreRemoved() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory))
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            let stale = store.directory.appending(path: ".incoming-OLD.wav")
            let fresh = store.directory.appending(path: ".incoming-NEW.wav")
            let other = store.directory.appending(path: ".something-else")
            for url in [stale, fresh, other] { try Data("x".utf8).write(to: url) }
            let old = Date.now.addingTimeInterval(-2 * 60 * 60)
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: stale.path)
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: other.path)

            let music = root.appending(path: "music.wav")
            try SyntheticAudio.write(to: music, options: .init(seconds: 1))
            let file = try await store.add(music)
            let left = Set(try FileManager.default.contentsOfDirectory(atPath: store.directory.path))
            #expect(left == [file.identifier, ".incoming-NEW.wav", ".something-else"])
        }
    }

    /// Code review C2: a file that can't be opened is refused with the
    /// system's reason, not as "not audio".
    @Test func aFileThatCanNotBeOpenedGivesTheSystemsReason() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory))
            let locked = root.appending(path: "locked.wav")
            try SyntheticAudio.write(to: locked, options: .init(seconds: 1))
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }
            // Root reads it anyway: nothing to check then.
            guard !FileManager.default.isReadableFile(atPath: locked.path) else { return }
            var failure: AudioFileStore.AddFailure?
            do {
                _ = try await store.add(locked)
            } catch let error as AudioFileStore.AddFailure {
                failure = error
            }
            guard case .readFailed(let reason) = failure else {
                Issue.record("expected readFailed, got \(String(describing: failure))")
                return
            }
            #expect(!reason.isEmpty)
        }
    }

    /// AC5 (R6), QA Q2: the library's limit is 2 GB as Finder counts it
    /// (design review F4), and a file one byte over it (sparse, so the test
    /// writes nothing) is refused before anything is copied.
    @Test func theLimitIsTwoGigabytes() async throws {
        #expect(AudioFileStore.standardMaximumBytes == 2_000_000_000)
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory))
            #expect(store.maximumBytes == 2_000_000_000)
            let huge = root.appending(path: "huge.wav")
            #expect(FileManager.default.createFile(atPath: huge.path, contents: nil))
            let handle = try FileHandle(forWritingTo: huge)
            try handle.truncate(atOffset: 2_000_000_001)
            try handle.close()
            var failure: AudioFileStore.AddFailure?
            do {
                _ = try await store.add(huge)
            } catch let error as AudioFileStore.AddFailure {
                failure = error
            }
            #expect(failure == .tooLarge(limit: 2_000_000_000))
            #expect(!FileManager.default.fileExists(atPath: store.directory.path), "nothing copied")
        }
    }

    /// R6: files that can't be read are refused with the reason, and
    /// nothing is left in the store.
    @Test func filesThatCanNotBeReadAreRefused() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = AudioFileStore(directory: root.appending(path: "Audio", directoryHint: .isDirectory),
                                       maximumBytes: 400_000)
            func refusal(_ url: URL, checkedSeconds: Double? = nil) async -> AudioFileStore.AddFailure? {
                do {
                    _ = try await store.add(url, checkedSeconds: checkedSeconds)
                    return nil
                } catch {
                    return error
                }
            }
            let text = root.appending(path: "notes.mp3")
            try Data("not a sound".utf8).write(to: text)
            #expect(await refusal(text) == .unreadable)

            let folder = root.appending(path: "Folder.wav", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(await refusal(folder) == .notAFile)
            #expect(await refusal(root.appending(path: "gone.wav")) == .notAFile)

            let empty = root.appending(path: "empty.wav")
            try Data().write(to: empty)
            #expect(await refusal(empty) == .unreadable)

            let silentVideo = root.appending(path: "silent.mov")
            try await SyntheticVideo.write(to: silentVideo, options: .init(width: 64, height: 48, seconds: 1))
            #expect(await refusal(silentVideo) == .noSound)

            let large = root.appending(path: "large.wav")
            try SyntheticAudio.write(to: large, options: .init(seconds: 6))   // 44.1 kHz 16-bit mono: 529 kB
            #expect(await refusal(large) == .tooLarge(limit: 400_000))

            // AAC cut off halfway: its index is gone or its frames stop early.
            let whole = root.appending(path: "whole.m4a")
            try SyntheticAudio.write(to: whole, options: .init(seconds: 3))
            let cut = root.appending(path: "cut.m4a")
            let data = try Data(contentsOf: whole)
            try data.prefix(data.count / 2).write(to: cut)
            let cutFailure = await refusal(cut)
            #expect(cutFailure == .unreadable || cutFailure == .damaged, "\(String(describing: cutFailure))")

            // A WAV cut short is read as the shorter file it now is (AVFoundation
            // takes its length from the data there), so it is added, and plays as long as it lasts.
            let wav = root.appending(path: "short.wav")
            try SyntheticAudio.write(to: wav, options: .init(seconds: 3))
            let truncated = root.appending(path: "truncated.wav")
            let wavData = try Data(contentsOf: wav)
            try wavData.prefix(wavData.count / 3).write(to: truncated)
            #expect(await refusal(truncated) == nil)

            let left = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
            #expect(left.count == 1, "only the copy of the file that was added: \(left)")
            let kept = try #require(left.first.flatMap { store.url(for: $0) })
            let length = try await AVURLAsset(url: kept).load(.duration).seconds
            #expect(abs(length - 1) < 0.05, "the cut WAV lasts what it holds: \(length)")
        }
    }

    /// Issue #376 (QA Q2): an add stopped while its file is checked ends
    /// `.cancelled` and keeps nothing. The check's reader is stopped by its
    /// own reading thread (`ReaderBox`), never by the cancelling one, which
    /// AVFoundation forbids while a read runs.
    ///
    /// What this pins, and what it does not. Nothing outside the store says
    /// when the check starts decoding, so the stop is timed: half a second
    /// after the copy is complete, during the check of two hours of 8 kHz
    /// sound (the decode takes about 1.4 s on an idle 14-core Mac). Where it
    /// lands depends on load. Idle, it landed inside the decode loop in every
    /// measured run; with every core busy, as the decode began; with 28 busy
    /// processes, mostly before the decode started (4 of 5, code review C5),
    /// where the chunk walk or `ReaderBox`'s first check stops it. Every one
    /// of those ends `.cancelled` with nothing kept, which is what is
    /// expected here. The test does not pin that the decode loop stops
    /// promptly: a loop that ignored the stop would read to its end and still
    /// pass, only slower.
    @Test func anAddStoppedDuringItsCheckKeepsNothing() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "long.wav")
            try SyntheticAudio.write(to: url, options: .init(seconds: 7_200, frequency: 440, sampleRate: 8_000))
            let size = try #require(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let store = AudioFileStore(directory: root.appending(path: "Store", directoryHint: .isDirectory))
            let folder = store.directory
            let result = try await Deadline.run("stopping the add of long.wav") { () -> AudioFileStore.AddFailure? in
                let ended = OSAllocatedUnfairLock(initialState: false)
                let add = Task { () -> AudioFileStore.AddFailure? in
                    defer { ended.withLock { $0 = true } }
                    do throws(AudioFileStore.AddFailure) {
                        _ = try await store.add(url)
                        return nil
                    } catch {
                        return error
                    }
                }
                // The copy is complete once the incoming file has the source's
                // size. An add that ends before that is not stopped: its own
                // result fails the expectation below at once (code review C6).
                func copied() -> Bool {
                    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains {
                        $0.hasPrefix(AudioFileStore.incomingPrefix)
                            && (try? folder.appending(path: $0).resourceValues(forKeys: [.fileSizeKey]).fileSize) == size
                    }
                }
                while !copied() {
                    if ended.withLock({ $0 }) { return await add.value }
                    try await Task.sleep(for: .milliseconds(2))
                }
                try await Task.sleep(for: .milliseconds(500))
                add.cancel()
                return await add.value
            }
            #expect(result == .cancelled)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        }
    }
}

/// An `AVAssetReader` and its audio output, read on one Dispatch thread.
private final class ReadBox: @unchecked Sendable {
    let reader: AVAssetReader
    let output: AVAssetReaderAudioMixOutput

    init(asset: AVAsset, tracks: [AVAssetTrack], mix: AVAudioMix?, range: CMTimeRange?) throws {
        reader = try AVAssetReader(asset: asset)
        if let range { reader.timeRange = range }
        output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
        ])
        output.audioMix = mix
        reader.add(output)
    }

    func read() throws -> [Float] {
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { bytes in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: bytes.baseAddress!)
            }
            samples += chunk
        }
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        return samples
    }
}
