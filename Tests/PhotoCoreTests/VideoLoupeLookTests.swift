import AVFoundation
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// What the app layer of video looks reads from PhotoCore (issue #369): the
/// note after a preset (R9, design §10.3), Remove Look (§10.2), Show
/// Original and the loupe's picture (R15, §10.4), and the grid's words for
/// what is edited (R14, §17.11).
@Suite("Video looks in the loupe and grid")
struct VideoLoupeLookTests {
    private let frames = VideoFrameTimes(timescale: 600, starts: [0, 60, 120], end: 180)
    private let look = VideoLook.lookTable(VideoLookTests.lookTable())
    private let trim = VideoTrim(timescale: 600, start: 60)

    // MARK: The note after a preset (R9; AC6)

    /// AC6: the note names what was skipped; a preset of grain alone says
    /// nothing applies; a preset that reaches the video whole says nothing.
    @Test func aPresetSaysWhatItLeftOut() {
        let partly = VideoLook.from(VideoLookTests.preset {
            $0.exposure.ev = 1
            $0.sharpen.amount = 60
            $0.grain.strength = 30
        })
        #expect(partly.note == VideoLook.Note.skipped([.sharpening, .grain]))
        let grain = VideoLook.from(VideoLookTests.preset("Film", groups: [.grain]) { $0.grain.strength = 30 })
        #expect(grain.note == VideoLook.Note.nothingApplies(presetName: "Film"))
        let color = VideoLook.from(VideoLookTests.preset(groups: [.light]) { $0.exposure.ev = 1 })
        #expect(color.note == nil)
    }

    // MARK: Remove Look (design §10.2)

    @Test func removingALookKeepsTheTrimAndLeavesOthersAlone() throws {
        let both = VideoEdits(trim: trim, look: look).editStack
        let removed = try #require(VideoLook.removing(from: both))
        #expect(VideoEdits.read(removed) == VideoEdits(trim: trim))
        #expect(VideoLook.removing(from: VideoEdits(trim: trim).editStack) == nil, "no look: not written")
        #expect(VideoLook.removing(from: .identity) == nil)
        let later = EditStack(operations: [EditOperation(kind: "videoLater", parameters: [:])])
        #expect(VideoLook.removing(from: later) == nil, "a stack this build can't read is left alone")
    }

    // MARK: Show Original and the picture (R13, R15; design §10.4)

    @Test func thePictureFollowsTheLookAndShowOriginal() {
        #expect(VideoLoupePicture.of(look: nil, showsOriginal: false) == .source)
        #expect(VideoLoupePicture.of(look: nil, showsOriginal: true) == .source)
        #expect(VideoLoupePicture.of(look: look, showsOriginal: false) == .look(look.adjustments))
        #expect(VideoLoupePicture.of(look: look, showsOriginal: true) == .original)
    }

    @Test func showOriginalNeedsALookAndEndsWhenItChanges() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(.identity, frames: frames, isHDR: true)
        #expect(state.isHDR)
        state.setShowsOriginal(true)
        #expect(!state.showsOriginal, "nothing to compare without a look")
        state.adopt(VideoEdits(look: look).editStack)
        #expect(state.canShowOriginal)
        state.setShowsOriginal(true)
        #expect(state.showsOriginal && state.picture == .original)
        state.adopt(VideoEdits(trim: trim, look: look).editStack)
        #expect(state.showsOriginal, "a trim keeps it (design §10.4)")
        let other = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[1].identifier, name: "Cool"))
        state.adopt(VideoEdits(trim: trim, look: other).editStack)
        #expect(!state.showsOriginal && state.picture == .look(other.adjustments), "a new look is shown")
        state.setShowsOriginal(true)
        state.adopt(VideoEdits(trim: trim).editStack)
        #expect(!state.showsOriginal && state.picture == .source)
    }

    @Test func leavingTheVideoEndsShowOriginalAndTheNote() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(VideoEdits(look: look).editStack, frames: frames)
        state.setShowsOriginal(true)
        state.noted(.skipped([.grain]))
        #expect(state.showsOriginal && state.note == .skipped([.grain]))
        state.open(trim: nil, reading: true)
        #expect(!state.showsOriginal && state.note == nil && !state.isHDR)
        state.loaded(VideoEdits(look: look).editStack, frames: frames)
        state.setShowsOriginal(true)
        state.close()
        #expect(!state.showsOriginal)
    }

    /// Design §10.3: the caption stays until the look changes; a trim does
    /// not change it.
    @Test func aNoteLastsUntilTheLookChanges() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(VideoEdits(look: look).editStack, frames: frames)
        state.noted(.nothingApplies(presetName: "Film"))
        state.adopt(VideoEdits(trim: trim, look: look).editStack)
        #expect(state.note == .nothingApplies(presetName: "Film"))
        state.adopt(VideoEdits(trim: trim).editStack)
        #expect(state.note == nil)
        var loading = VideoEditState()
        loading.open(trim: nil, reading: true)
        loading.noted(.nothingApplies(presetName: "Film"))
        #expect(loading.note == nil, "only for a video that is read")
    }

    /// QA Q1: what videos skipped is said only when the write reached one
    /// of the preset's videos; a video whose edits can't be changed (left
    /// out of the write) only counts as left unchanged. That nothing
    /// applies is said, with or without a write (R9, code review C4), when
    /// one of the videos could have been changed.
    @Test func aNoteIsSaidOnlyForVideosThePresetCouldChange() {
        let skipped = VideoLook.Note.skipped([.sharpening, .grain])
        // The owner's case: the loupe's one video can't be changed, so the write left it out.
        #expect(!skipped.isSaid(videos: [7], written: [], unchangeable: [7]))
        // A grid selection: a photo written, the only video left out.
        #expect(!skipped.isSaid(videos: [7], written: [3], unchangeable: [7]))
        // One video of two reached.
        #expect(skipped.isSaid(videos: [7, 8], written: [3, 8], unchangeable: [7]))
        #expect(skipped.isSaid(videos: [8], written: [8], unchangeable: []))

        let nothing = VideoLook.Note.nothingApplies(presetName: "Film")
        // Only videos, nothing for them, no write: said while one could have been changed.
        #expect(nothing.isSaid(videos: [8], written: [], unchangeable: []))
        #expect(nothing.isSaid(videos: [7, 8], written: [3], unchangeable: [7]))
        #expect(!nothing.isSaid(videos: [7], written: [], unchangeable: [7]))
    }

    /// Code review C3: while the stack is read, a clip the catalog says has
    /// a look is not played (its look isn't known yet); one without is.
    @Test func aClipWithALookWaitsForItsRead() {
        var state = VideoEditState()
        state.open(trim: trim, reading: true)
        #expect(!state.playsNow(itemHasLook: true))
        #expect(state.playsNow(itemHasLook: false))
        state.loaded(VideoEdits(trim: trim, look: look).editStack, frames: frames)
        #expect(state.playsNow(itemHasLook: true) && state.picture == .look(look.adjustments))
        var offline = VideoEditState()
        offline.open(trim: nil, reading: false)
        #expect(offline.playsNow(itemHasLook: true), "an offline clip shows at once")
    }

    /// Code review C2, design review I1: starting trim mode ends Show
    /// Original, so trim mode shows the look; the look itself stays.
    @Test func startingTrimModeEndsShowOriginal() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(VideoEdits(trim: trim, look: look).editStack, frames: frames)
        state.setShowsOriginal(true)
        #expect(state.picture == .original)
        state.trimmingBegins()
        #expect(!state.showsOriginal && state.picture == .look(look.adjustments) && state.look == look)
    }

    /// Design §4 and §10.4: only a trim changed underneath (or edits that
    /// can't be read) ends trim mode; a look applied during it does not.
    @Test func aLookDoesNotEndTrimMode() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(VideoEdits(trim: trim).editStack, frames: frames)
        let applied = state.adoptEndsTrimming(VideoEdits(trim: trim, look: look).editStack)
        #expect(!applied && state.look == look)
        let removed = state.adoptEndsTrimming(VideoEdits(trim: trim).editStack)
        #expect(!removed, "removing it neither")
        let retrimmed = state.adoptEndsTrimming(VideoEdits(trim: nil, look: look).editStack)
        #expect(retrimmed, "a trim changed underneath")
        let later = state.adoptEndsTrimming(EditStack(operations: [EditOperation(kind: "videoLater", parameters: [:])]))
        #expect(later)
    }

    // MARK: The grid's words (R14; design §6, §17.4, §17.11)

    @Test func theGridNamesWhatIsEdited() {
        var item = CatalogItem.videoForTests()
        #expect(item.videoEditParts.isEmpty)
        item.setVideoEdits(VideoEdits(trim: trim).editStack)
        #expect(item.videoEditParts == [.trimmed])
        item.setVideoEdits(VideoEdits(look: look).editStack)
        #expect(item.videoEditParts == [.look])
        item.setVideoEdits(VideoEdits(trim: trim, look: look).editStack)
        #expect(item.videoEditParts == [.trimmed, .look])
        item.setVideoEdits(EditStack(operations: [EditOperation(kind: "videoLater", parameters: [:]),
                                                  EditOperation(kind: VideoTrim.kind, parameters: trim.parameters)]))
        #expect(item.videoEditParts == [.unreadable], "a stack this build can't read is only Edited")
        item.setVideoEdits(nil)
        #expect(item.videoEditParts == [.unreadable])
        var photo = CatalogItem(versionID: 2, imageID: 2, volumeID: 1, rating: .unrated, flag: .none, colorLabel: .none,
                                contentHash: "x", editStackHash: "y", relativePath: "photo.jpg", pixelWidth: 1,
                                pixelHeight: 1, orientation: 1)
        photo.setVideoEdits(VideoEdits(trim: trim).editStack)
        #expect(photo.videoEditParts.isEmpty)
    }
}

extension VideoLookRenderingTests {
    /// R13 with a trim, AC7: the loupe plays a trimmed clip from a
    /// composition of the source's tracks over the range
    /// (`VideoLoupeAsset`), with the look composition built on that asset.
    /// A frame there matches the same source frame through the untrimmed
    /// composition (the same render: 1 level), and the trimmed export's
    /// frame at the same time (the export's tolerances, as in
    /// `theExportMatchesTheLoupe` and `anHDRClipWithALookExportsAsTheLoupeShowsIt`).
    @Test(arguments: [false, true])
    func aTrimmedClipPlaysItsLookAsItExports(hdr: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let source = root.appending(path: hdr ? "hdr.mov" : "clip.mov")
            try await SyntheticVideo.write(to: source, options: hdr
                ? .init(width: 320, height: 180, seconds: 2, hdr: true)
                : .init(width: 320, height: 240, seconds: 2, framesPerSecond: 10, indexedFrames: true))
            let trim = VideoTrim(timescale: 600, start: 300, end: 1_080)
            let exporter = VideoExporter(lookTables: store)
            let output = root.appending(path: "out.mov")
            try await Self.export(exporter, source, edits: VideoEdits(trim: trim, look: Self.look), to: output)

            let range = try await VideoLoupeAsset.range(of: AVURLAsset(url: source), trim: trim)
            #expect(range.start == CMTime(value: 300, timescale: 600))
            #expect(abs(range.duration.seconds - 1.3) < 0.001)
            let isCustom = try await Deadline.run("the trimmed clip's composition") {
                let range = try await VideoLoupeAsset.range(of: AVURLAsset(url: source), trim: trim)
                let playing = try await exporter.looks.composition(for: range, picture: .look(Self.look.adjustments))
                // AVFoundation converts only when the composition has color properties.
                return playing?.colorTransferFunction == nil
            }
            #expect(isCustom == hdr, "HDR converts in the app's compositor, SDR is read as it is")
            let whole = try await exporter.looks.composition(for: AVURLAsset(url: source), look: Self.look.adjustments)
            for seconds in [0.05, 0.85] {
                let time = CMTime(seconds: seconds, preferredTimescale: 600)
                // As the loupe builds it: the trimmed range, then its composition, then the frame.
                let loupe = try await Deadline.run("the trimmed frame at \(seconds) s") {
                    let range = try await VideoLoupeAsset.range(of: AVURLAsset(url: source), trim: trim)
                    let playing = try await exporter.looks.composition(for: range,
                                                                 picture: .look(Self.look.adjustments))
                    return try await VideoLookRenderer.frame(of: range.asset, at: time, composition: playing)
                }
                let untrimmed = try await Self.frame(source, at: seconds + 0.5, through: whole)
                let exported = try await Self.decoded(output, at: seconds)
                let shown = VideoExportTests.greenRow(loupe)
                #expect(shown.count == 320)
                let same = zip(shown, VideoExportTests.greenRow(untrimmed)).map { abs($0 - $1) }.max() ?? .max
                #expect(same <= 1, "\(hdr ? "HDR" : "SDR") at \(seconds) s: the source frame at the in point plus \(seconds) s, \(same)")
                let written = zip(shown, VideoExportTests.greenRow(exported)).map { abs($0 - $1) }.max() ?? .max
                #expect(written <= (hdr ? 4 : 3), "\(hdr ? "HDR" : "SDR") at \(seconds) s against the export: \(written)")
            }
        }
    }

    /// R13's exception: a clip with no look plays as decoded, with no
    /// composition, HDR included; Show Original's picture is the look-less
    /// export's composition.
    @Test func aClipWithoutALookPlaysAsDecoded() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 180, seconds: 1, hdr: true))
            let renderer = VideoLookRenderer(lookTables: nil)
            let asset = AVURLAsset(url: source)
            #expect(try await renderer.composition(for: asset, picture: .source) == nil)
            let original = try #require(try await renderer.composition(for: asset, picture: .original))
            #expect(original.customVideoCompositorClass != nil && original.colorTransferFunction == nil,
                    "Show Original on an HDR clip is SDR, converted as the export converts it")
        }
    }
}
