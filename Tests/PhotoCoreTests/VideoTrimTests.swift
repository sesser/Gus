import AVFoundation
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Trim storage, frame boundaries and the trimmed poster (issue #368).
@Suite("Video trims", .videoWork)
struct VideoTrimTests {
    // MARK: Storage

    @Test func aTrimRoundTripsThroughTheStoredStack() throws {
        let trim = VideoTrim(timescale: 600, start: 1_800, end: 4_200)
        let stack = VideoEdits(trim: trim).editStack
        let decoded = try EditStack.decode(from: try stack.jsonString())
        #expect(VideoEdits.read(decoded)?.trim == trim)
        #expect(decoded.schemaVersion == 1)
        // The poster's cache key follows the trim.
        #expect(decoded.renderHash != EditStack.identity.renderHash)
        #expect(VideoEdits(trim: VideoTrim(timescale: 600, start: 1_800)).editStack.renderHash != decoded.renderHash)
    }

    @Test func noTrimIsTheIdentityStack() {
        #expect(VideoEdits.none.editStack == .identity)
        #expect(VideoEdits(trim: VideoTrim(timescale: 600)).editStack == .identity)
        #expect(VideoEdits.read(.identity) == VideoEdits.none)
    }

    @Test func storedTrimsThatDoNotReadMakeTheStackUnreadable() {
        func stack(_ parameters: [String: EditParameter]) -> String {
            let operation = EditOperation(kind: VideoTrim.kind, parameters: parameters)
            return (try? EditStack(operations: [operation]).jsonString()) ?? ""
        }
        let bad: [[String: EditParameter]] = [
            ["start": .number(10)],
            ["timescale": .number(600)],
            ["timescale": .number(600), "start": .number(600), "end": .number(600)],
            ["timescale": .number(600), "start": .number(1.5)],
            ["timescale": .number(600), "start": .number(-1)],
            ["timescale": .number(600), "start": .number(1), "speed": .number(2)],
        ]
        for parameters in bad {
            #expect(throws: EditStack.DecodingFailure.self) { try EditStack.decode(from: stack(parameters)) }
        }
        #expect(throws: Never.self) {
            try EditStack.decode(from: stack(["timescale": .number(600), "end": .number(600)]))
        }
    }

    /// A later build's video edits (a look, a newer trim) are never dropped:
    /// this build refuses the stack for videos as a whole (design §2).
    @Test func unknownVideoOperationsAreRefusedNotDropped() {
        let later = EditStack(operations: [
            EditOperation(kind: VideoTrim.kind, parameters: ["timescale": .number(600), "start": .number(60)]),
            EditOperation(kind: "videoLater", parameters: ["volume": .number(0.5)]),
        ])
        #expect(throws: VideoEdits.ReadFailure.unsupported("videoLater")) { try VideoEdits(stack: later) }
        let newerTrim = EditStack(operations: [EditOperation(kind: VideoTrim.kind, kindVersion: 2, parameters: [:])])
        #expect(VideoEdits.read(newerTrim) == nil)
        #expect(throws: Never.self) { try EditStack.decode(from: try newerTrim.jsonString()) }
    }

    /// Presets, paste and the photo Reset go through `Adjustments`, which keeps
    /// the trim as it is (owner ruling 2026-12-08: Reset All leaves video edits alone).
    @Test func adjustmentsKeepTheTrimUntouched() {
        let trim = VideoTrim(timescale: 600, start: 60, end: 600)
        let stack = VideoEdits(trim: trim).editStack
        var adjustments = Adjustments(stack: stack)
        adjustments.exposure.ev = 1
        #expect(VideoEdits.read(Adjustments(stack: adjustments.editStack).editStack.filtering(VideoTrim.kind))?.trim == trim)
        #expect(Adjustments(stack: stack).replacing(Set(Adjustments.Group.presetGroups), from: .none)
            .editStack.operations.map(\.kind) == [VideoTrim.kind])
    }

    @Test func theItemShowsTheTrimmedLength() {
        var item = CatalogItem(versionID: 1, imageID: 1, volumeID: 1, rating: .unrated, flag: .none, colorLabel: .none,
                               contentHash: "x", editStackHash: "y", relativePath: "clip.mov", pixelWidth: 1,
                               pixelHeight: 1, orientation: 1)
        item.duration = 10
        item.setVideoEdits(VideoEdits(trim: VideoTrim(timescale: 600, start: 1_800, end: 4_200)).editStack)
        #expect(item.shownDuration == 4)
        #expect(item.videoIsEdited)
        item.setVideoEdits(.identity)
        #expect(item.shownDuration == 10 && !item.videoIsEdited)
        item.setVideoEdits(nil)
        #expect(item.shownDuration == 10 && item.videoIsEdited)
        #expect(VideoTrim(timescale: 600, start: 600).duration(ofClipLasting: 10) == 9)
    }

    @Test func theCatalogReadsAVideosTrimWithItsItem() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await SyntheticVideo.write(to: folder.appending(path: "clip.mov"), options: .init(seconds: 2))
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: MediaMetadataReader(photos: ImageIOMetadataReader()))
                .importFolder(folder)
            let video = try #require(try await catalog.libraryItems(matching: LibraryFilter()).first)
            #expect(video.videoTrim == nil && !video.videoIsEdited)
            let trim = VideoTrim(timescale: 600, start: 300)
            try await catalog.setEditStack(VideoEdits(trim: trim).editStack, forVersion: video.versionID,
                                           historyLabel: "Set In Point")
            let read = try #require(try await catalog.libraryItems(matching: LibraryFilter()).first)
            #expect(read.videoTrim == trim && read.videoIsEdited)
            #expect(abs((read.shownDuration ?? 0) - 1.5) < 0.01)
            #expect(try await catalog.libraryItems(versionIDs: [video.versionID]).first?.videoTrim == trim)
            #expect(try await catalog.editHistory(forVersion: video.versionID).map(\.label) == ["Set In Point"])
        }
    }

    // MARK: Frame boundaries

    @Test func frameTimesFollowTheSource() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "cfr.mov")
            try await SyntheticVideo.write(to: url, options: .init(seconds: 2, framesPerSecond: 10))
            let times = try await VideoFrameTimes.load(url)
            #expect(times.frameCount == 20)
            #expect(times.time(times.starts[3]).seconds == 0.3)
            #expect(abs(times.time(times.end).seconds - 2) < 0.001)
        }
    }

    /// Variable frame rate, as a phone records in low light (AC3).
    @Test func variableFrameRatesKeepTheirOwnBoundaries() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "vfr.mov")
            let frameTimes = [0, 0.1, 0.15, 0.35, 0.4, 0.7, 0.75, 1.0]
            try await SyntheticVideo.write(to: url, options: .init(frameTimes: frameTimes))
            let times = try await VideoFrameTimes.load(url)
            #expect(times.starts.map { times.time($0).seconds } == frameTimes)

            // I: the start of the frame on screen; O: the end of it.
            let inPoint = try #require(times.settingIn(at: CMTime(seconds: 0.5, preferredTimescale: 600), of: nil))
            #expect(inPoint.startTime?.seconds == 0.4 && inPoint.end == nil)
            let both = try #require(times.settingOut(at: CMTime(seconds: 0.72, preferredTimescale: 600), of: inPoint))
            #expect(both.startTime?.seconds == 0.4 && both.endTime?.seconds == 0.75)
            // Never crossing: an in point after the out point stops at the last kept frame.
            let late = try #require(times.settingIn(at: CMTime(seconds: 0.9, preferredTimescale: 600), of: both))
            #expect(late.startTime?.seconds == 0.7 && late.endTime?.seconds == 0.75)
            // Out on the first frame keeps one frame.
            let early = try #require(times.settingOut(at: .zero, of: nil))
            #expect(early.start == nil && early.endTime?.seconds == 0.1)
        }
    }

    @Test func avKitHandlesSnapToWholeFrames() {
        let times = VideoFrameTimes(timescale: 600, starts: stride(from: 0, to: 6_000, by: 60).map(Int64.init), end: 6_000)
        func seconds(_ value: Double) -> CMTime { CMTime(seconds: value, preferredTimescale: 1_000_000) }
        // Inside a frame: the in point keeps it from its start, the out point to its end.
        let trim = times.trim(reverse: seconds(3.04), forward: seconds(6.97))
        #expect(trim == VideoTrim(timescale: 600, start: 1_800, end: 4_200))
        // On a boundary: the frame after it is not kept.
        #expect(times.trim(reverse: seconds(3), forward: seconds(7))?.endTime?.seconds == 7)
        // Both handles at the ends clear the trim.
        #expect(times.trim(reverse: .zero, forward: seconds(10)) == nil)
        #expect(times.trim(reverse: .invalid, forward: .invalid) == nil)
        // Handles together keep one frame.
        #expect(times.trim(reverse: seconds(5), forward: seconds(5)).map { times.frameRange(of: $0).count } == 1)
    }

    @Test func thePosterComesFromInsideTheTrim() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let url = root.appending(path: "indexed.mov")
            try await SyntheticVideo.write(to: url, options: .init(seconds: 4, framesPerSecond: 10, indexedFrames: true))
            let whole = try await VideoFrames.poster(of: url, longEdge: nil)
            #expect(SyntheticVideo.frameIndex(of: whole).map { (0...20).contains($0) } == true)
            let trim = VideoTrim(timescale: 600, start: 1_500, end: 1_800)
            let poster = try await VideoFrames.poster(of: url, longEdge: nil, trim: trim)
            #expect(SyntheticVideo.frameIndex(of: poster).map { (25..<30).contains($0) } == true)
        }
    }
}

extension EditStack {
    /// Only the operations of `kind`.
    func filtering(_ kind: EditOperationKind) -> EditStack {
        EditStack(operations: operations.filter { $0.kind == kind })
    }
}
