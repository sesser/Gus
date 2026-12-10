import AVFoundation
import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// A video's look (issue #369: R7 to R11, R13 to R15; AC6, AC7, AC13 to AC15).
@Suite("Video looks")
struct VideoLookTests {
    static let warm = BuiltInLookTables.all[0]

    /// A preset of every group with the values the tests use.
    static func preset(_ name: String = "P", groups: Set<Adjustments.Group>? = nil,
                       _ change: (inout Adjustments) -> Void) -> AdjustmentPreset {
        var values = Adjustments()
        change(&values)
        return AdjustmentPreset(name: name, groups: groups ?? Set(Adjustments.Group.presetGroups), adjustments: values)
    }

    static func lookTable(intensity: Double = 100) -> LookTable {
        LookTable(identifier: warm.identifier, name: "Warm", intensity: intensity)
    }

    // MARK: Presets (R8, R9; AC6)

    /// AC6: Exposure and a LUT reach the video; grain and sharpening are
    /// named as skipped.
    @Test func aPresetGivesOnlyItsColorAndToneParts() throws {
        let preset = Self.preset {
            $0.exposure.ev = 1
            $0.lookTable = Self.lookTable()
            $0.grain.strength = 40
            $0.sharpen.amount = 60
        }
        let result = VideoLook.from(preset)
        let look = try #require(result.look)
        var expected = Adjustments()
        expected.exposure.ev = 1
        expected.lookTable = Self.lookTable()
        #expect(look.adjustments == expected)
        #expect(look.source == VideoLook.Source.preset && look.name == "P")
        #expect(result.skipped == [VideoLook.SkippedPart.sharpening, .grain])
    }

    /// AC6, R9: a preset of grain alone gives no look, and says grain was skipped.
    @Test func aPresetWithNothingForVideoGivesNoLook() {
        let result = VideoLook.from(Self.preset { $0.grain.strength = 40 })
        #expect(result.look == nil)
        #expect(result.skipped == [VideoLook.SkippedPart.grain])
    }

    /// R8: every part that does not reach a video is named once, Lens for
    /// any of its four groups; everything else in R8's list is kept.
    @Test func everyPartIsAppliedOrNamed() throws {
        let preset = Self.preset {
            $0.whiteBalance = WhiteBalance(preset: .custom, relativeTemperature: 20, relativeTint: -10)
            $0.exposure.ev = 0.5
            $0.tone.contrast = 10
            $0.tone.shadows = 20
            $0.presence.clarity = 30
            $0.presence.dehaze = 15
            $0.presence.vibrance = 10
            $0.toneCurve.rgb = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.6), CurvePoint(x: 1, y: 1)]
            $0.colorMixer[.red] = ColorMixer.Shift(hue: 10, saturation: 0, luminance: 0)
            $0.blackAndWhite.isOn = true
            $0.colorGrade.shadows.amount = 20
            $0.lookTable = Self.lookTable(intensity: 60)
            $0.vignette.amount = -30
            $0.noiseReduction.luminance = 20
            $0.sharpen.amount = 50
            $0.grain.strength = 10
            $0.lensVignetting.isOn = true
        }
        let result = VideoLook.from(preset)
        let look = try #require(result.look).adjustments
        #expect(look.whiteBalance.relativeTemperature == 20 && look.whiteBalance.relativeTint == -10)
        #expect(look.exposure.ev == 0.5 && look.tone.contrast == 10 && look.tone.shadows == 20)
        #expect(look.presence == preset.adjustments.presence, "Presence, Clarity and Dehaze included")
        #expect(look.toneCurve == preset.adjustments.toneCurve)
        #expect(look.colorMixer == preset.adjustments.colorMixer)
        #expect(look.blackAndWhite == preset.adjustments.blackAndWhite)
        #expect(look.colorGrade == preset.adjustments.colorGrade)
        #expect(look.lookTable.intensity == 60, "at the strength the preset saved (R7)")
        #expect(look.vignette.isIdentity && look.noiseReduction == NoiseReduction() && look.sharpen == Sharpen()
            && look.grain.isIdentity && !look.lensVignetting.isOn)
        #expect(result.skipped == [VideoLook.SkippedPart.sharpening, .noiseReduction, .lens, .vignette, .grain])
    }

    /// R8: white balance as on a JPEG. Kelvin values and named lights are
    /// skipped and the relative values kept; Auto is skipped whole.
    @Test func whiteBalanceIsTheRelativeKind() throws {
        let kelvin = VideoLook.from(Self.preset {
            $0.whiteBalance = WhiteBalance(preset: .custom, temperature: 4_000, tint: 5, relativeTemperature: 15)
        })
        #expect(kelvin.skipped == [VideoLook.SkippedPart.whiteBalanceKelvin])
        #expect(try #require(kelvin.look).adjustments.whiteBalance == WhiteBalance(preset: .custom, relativeTemperature: 15))

        let named = VideoLook.from(Self.preset { $0.whiteBalance = .raw(.tungsten) })
        #expect(named.look == nil && named.skipped == [VideoLook.SkippedPart.whiteBalanceKelvin])

        let auto = VideoLook.from(Self.preset {
            $0.whiteBalance = WhiteBalance(preset: .auto, relativeTemperature: 12, relativeTint: 3)
            $0.exposure.ev = 0.2
        })
        #expect(auto.skipped == [VideoLook.SkippedPart.whiteBalanceAuto])
        #expect(try #require(auto.look).adjustments.whiteBalance == WhiteBalance())
    }

    /// Groups the preset leaves out, or carries turned off, neither apply nor
    /// are reported.
    @Test func groupsThePresetDoesNotSetAreLeftOut() {
        let partial = Self.preset(groups: [.light]) {
            $0.exposure.ev = 1
            $0.grain.strength = 40
        }
        let result = VideoLook.from(partial)
        #expect(result.skipped.isEmpty)
        #expect(result.look?.adjustments.grain.isIdentity == true)

        var values = Adjustments()
        values.sharpen.amount = 50
        values.exposure.ev = 1
        values.setEnabled(.sharpening, false)
        let off = VideoLook.from(AdjustmentPreset(name: "Off", adjustments: values))
        #expect(off.skipped.isEmpty)
        #expect(off.look?.adjustments.exposure.ev == 1)
    }

    /// R7: a table chosen from the library applies at full strength.
    @Test func aTableAppliesAtFullStrength() {
        let look = VideoLook.lookTable(Self.lookTable(intensity: 40))
        #expect(look.source == VideoLook.Source.lookTable && look.name == "Warm")
        #expect(look.adjustments.lookTable.intensity == 100)
        #expect(look.adjustments.lookTable.identifier == Self.warm.identifier)
    }

    // MARK: Storage (R1, R10; AC15)

    /// A look and a trim survive the catalog's JSON and read back the same.
    @Test func aLookRoundTripsThroughTheStoredStack() throws {
        let look = try #require(VideoLook.from(Self.preset {
            $0.exposure.ev = 0.7
            $0.toneCurve.red = [CurvePoint(x: 0, y: 0.1), CurvePoint(x: 1, y: 1)]
            $0.lookTable = Self.lookTable(intensity: 75)
        }).look)
        let edits = VideoEdits(trim: VideoTrim(timescale: 600, start: 60), look: look)
        let stored = try EditStack.decode(from: try edits.editStack.jsonString())
        #expect(VideoEdits.read(stored) == edits)
        #expect(stored.operations.first?.kind == VideoTrim.kind)
        #expect(stored.operations.dropFirst().first?.kind == VideoLook.kind)
        #expect(VideoEdits(look: nil).editStack == .identity)
    }

    /// AC15: preset B over preset A's look leaves nothing of A, including
    /// parts B does not set; a table then leaves only the table. The trim stays.
    @Test func aLookReplacesTheWholeLook() throws {
        let a = try #require(VideoLook.from(Self.preset("A") {
            $0.exposure.ev = 1
            $0.toneCurve.rgb = [CurvePoint(x: 0, y: 0.1), CurvePoint(x: 1, y: 1)]
            $0.colorGrade.shadows.amount = 30
        }).look)
        let b = try #require(VideoLook.from(Self.preset("B", groups: [.presence]) { $0.presence.saturation = -20 }).look)
        let trim = VideoTrim(timescale: 600, start: 60, end: 600)
        let withA = VideoEdits(trim: trim, look: a).editStack

        let withB = try #require(VideoLook.replacing(in: withA, with: b))
        let readB = try #require(VideoEdits.read(withB))
        #expect(readB.look == b)
        #expect(readB.look?.adjustments.exposure.ev == 0 && readB.look?.adjustments.toneCurve.isIdentity == true
            && readB.look?.adjustments.colorGrade.isIdentity == true)
        #expect(readB.trim == trim)

        let table = VideoLook.lookTable(Self.lookTable())
        let withTable = try #require(VideoLook.replacing(in: withB, with: table))
        var onlyTable = Adjustments()
        onlyTable.lookTable = Self.lookTable()
        #expect(VideoEdits.read(withTable)?.look?.adjustments == onlyTable)

        let removed = try #require(VideoLook.replacing(in: withTable, with: nil))
        #expect(VideoEdits.read(removed) == VideoEdits(trim: trim))
        #expect(VideoLook.replacing(in: VideoEdits(look: a).editStack, with: nil) == .identity)
    }

    /// A stack this build can't read for videos is left alone, never replaced.
    @Test func aStackThisBuildCannotReadKeepsItsLook() {
        let later = EditStack(operations: [EditOperation(kind: "videoLater", parameters: ["volume": .number(0.5)])])
        #expect(VideoLook.replacing(in: later, with: VideoLook.lookTable(Self.lookTable())) == nil)
    }

    /// Looks that don't read make the stack unreadable for videos (never
    /// written over); one that does not decode makes it unreadable for all.
    @Test func storedLooksThatDoNotReadAreRefused() throws {
        let header = EditOperation(kind: VideoLook.kind, parameters: ["source": .string("preset"), "name": .string("A")])
        let exposure = EditOperation(kind: Exposure.kind, parameters: ["ev": .number(1)])
        #expect(throws: VideoEdits.ReadFailure.invalid) { try VideoEdits(stack: EditStack(operations: [header])) }
        #expect(throws: VideoEdits.ReadFailure.invalid) { try VideoEdits(stack: EditStack(operations: [exposure])) }
        #expect(throws: VideoEdits.ReadFailure.unsupported(Sharpen.kind.rawValue)) {
            try VideoEdits(stack: EditStack(operations: [header, exposure,
                                                         EditOperation(kind: Sharpen.kind, parameters: ["amount": .number(40)])]))
        }
        #expect(throws: VideoEdits.ReadFailure.unsupported(VideoLook.kind.rawValue)) {
            try VideoEdits(stack: EditStack(operations: [header, header, exposure]))
        }
        let newer = EditOperation(kind: VideoLook.kind, kindVersion: 2, parameters: [:])
        #expect(VideoEdits.read(EditStack(operations: [newer, exposure])) == nil)
        #expect(throws: Never.self) { try EditStack.decode(from: try EditStack(operations: [newer]).jsonString()) }
        let damaged = EditOperation(kind: VideoLook.kind, parameters: ["source": .string("somewhere"), "name": .string("A")])
        #expect(throws: (any Error).self) { try EditStack.decode(from: try EditStack(operations: [damaged]).jsonString()) }
        #expect(throws: Never.self) { try VideoEdits(stack: EditStack(operations: [header, exposure])) }
    }

    /// R14: the grid's item knows a look; the edited mark shows for it.
    @Test func theItemKnowsItsLook() throws {
        var item = CatalogItem.videoForTests()
        let look = VideoLook.lookTable(Self.lookTable())
        item.setVideoEdits(VideoEdits(look: look).editStack)
        #expect(item.videoHasLook && item.videoIsEdited && item.videoTrim == nil)
        item.setVideoEdits(EditStack.identity)
        #expect(!item.videoHasLook && !item.videoIsEdited && !item.videoEditsAreUnreadable)
    }

    /// QA Q1: a video whose stack holds a later build's operation, or
    /// doesn't decode, is known as one whose edits can't be changed; it
    /// reads again once its stack does.
    @Test func theItemKnowsItsEditsCannotBeChanged() {
        var item = CatalogItem.videoForTests()
        let later = EditOperation(kind: EditOperationKind(rawValue: "videoLater"), kindVersion: 1, parameters: [:])
        item.setVideoEdits(EditStack(operations: [later]))
        #expect(item.videoEditsAreUnreadable && item.videoIsEdited)
        item.setVideoEdits(fromStackJSON: "{ not a stack")
        #expect(item.videoEditsAreUnreadable)
        item.setVideoEdits(VideoEdits(trim: VideoTrim(timescale: 600, start: 120)).editStack)
        #expect(!item.videoEditsAreUnreadable)
    }

    // MARK: A selection (R11; AC13)

    /// AC13: a preset on two videos and a photo changes all three in one
    /// write, so one undo step puts all three back. The photo merges as
    /// before; each video's look is replaced and its trim kept.
    @Test(.videoWork) func aPresetReachesPhotosAndVideosAsOneChange() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Shoot")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, name) in ["a.mov", "b.mov"].enumerated() {
                try await SyntheticVideo.write(to: folder.appending(path: name),
                                               options: .init(width: 160, height: 120, seconds: 1, seed: UInt64(index + 1)))
            }
            try SyntheticImages.writeJPEG(to: folder.appending(path: "c.jpg"), width: 120, height: 80, seed: 3)
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: MediaMetadataReader(photos: ImageIOMetadataReader()))
                .importFolder(folder)
            let items = try await catalog.libraryItems(matching: LibraryFilter())
            func id(_ name: String) throws -> Int64 { try #require(items.first { $0.fileName == name }).versionID }
            let (a, b, c) = (try id("a.mov"), try id("b.mov"), try id("c.jpg"))
            let trim = VideoTrim(timescale: 600, start: 120)
            // Not written inside `#require(…)`: a closure in a macro's argument
            // within a closure can share its mangled name with a later closure
            // of the same type, and one body then runs for both (status.md).
            let oldPreset = Self.preset("Old") { $0.toneCurve.rgb = [CurvePoint(x: 0, y: 0.2), CurvePoint(x: 1, y: 1)] }
            let old = try #require(VideoLook.from(oldPreset).look)
            try await catalog.setEditStack(VideoEdits(trim: trim, look: old).editStack, forVersion: a, historyLabel: "Before")
            var photoBefore = Adjustments()
            photoBefore.tone.contrast = 30
            try await catalog.setEditStack(photoBefore.editStack, forVersion: c, historyLabel: "Before")

            let preset = Self.preset("New") {
                $0.exposure.ev = 1
                $0.sharpen.amount = 40
            }
            let look = try #require(VideoLook.from(preset).look)
            #expect(look.adjustments != old.adjustments)
            let change = try await catalog.changeEditStacks(
                ofVersions: [a, b, c], historyLabel: "Apply Preset New",
                stacks: BatchEdit.stackChange(videos: [a, b], video: { VideoLook.replacing(in: $0, with: look) },
                                              photo: { _, values in preset.applied(onto: values) }))
            #expect(Set(change.after.keys) == [a, b, c])
            func stack(_ id: Int64) async throws -> EditStack {
                try #require(try await catalog.version(id: id)).decodedEditStack()
            }
            #expect(VideoEdits.read(try await stack(a)) == VideoEdits(trim: trim, look: look))
            #expect(VideoEdits.read(try await stack(b)) == VideoEdits(look: look))
            let photo = Adjustments(stack: try await stack(c))
            #expect(photo.exposure.ev == 1 && photo.sharpen.amount == 40 && photo.tone.contrast == 0,
                    "a photo takes the whole preset, as before")
            for version in [a, b, c] {
                #expect(try await catalog.editHistory(forVersion: version).first?.label == "Apply Preset New")
            }

            // The undo step: the stacks from before, in one write.
            try await catalog.setEditStacks(change.before, historyLabel: "Undo Apply Preset New")
            #expect(VideoEdits.read(try await stack(a)) == VideoEdits(trim: trim, look: old))
            #expect(try await stack(b).hasSameContent(as: .identity))
            #expect(Adjustments(stack: try await stack(c)) == photoBefore)
        }
    }

    /// R9: a video whose stack this build can't read is left out of the write.
    @Test func aBatchLeavesUnreadableVideosAlone() async throws {
        let change = BatchEdit.stackChange(videos: [1], video: { VideoLook.replacing(in: $0, with: nil) },
                                           photo: { _, values in values })
        let later = EditStack(operations: [EditOperation(kind: "videoLater", parameters: [:])])
        #expect(change(1, later) == nil)
        #expect(change(2, later) != nil, "a photo keeps operations it does not know, as before")
    }

    @Test func videosAreKeptApartOnlyWhenTheCommandTakesThem() {
        let candidates = [BatchEdit.Candidate(versionID: 1, isVideo: false), BatchEdit.Candidate(versionID: 2, isVideo: true),
                          BatchEdit.Candidate(versionID: 3, isVideo: true, needsMaster: true, isOnline: false)]
        let skipping = BatchEdit.select(candidates)
        #expect(skipping.versionIDs == [1] && skipping.videoIDs.isEmpty && skipping.skippedVideos == 2)
        let taking = BatchEdit.select(candidates, videos: .include)
        #expect(taking.versionIDs == [1] && taking.videoIDs == [2, 3] && taking.skipped == 0)
    }
}

extension CatalogItem {
    /// A video item with nothing else set.
    static func videoForTests() -> CatalogItem {
        var item = CatalogItem(versionID: 1, imageID: 1, volumeID: 1, rating: .unrated, flag: .none, colorLabel: .none,
                               contentHash: "x", editStackHash: "y", relativePath: "clip.mov", pixelWidth: 1,
                               pixelHeight: 1, orientation: 1)
        item.duration = 10
        return item
    }
}

/// Rendering a look: the loupe's frames, the export and the poster agree
/// (issue #369: R13, R14, R22's built-in half; AC7, AC14). Every export,
/// frame and poster runs under a deadline (`Deadline`), and the suite under
/// a time limit, so a hang fails here by name (PR #377's CI).
@Suite("Video look rendering", .timeLimit(.minutes(10)), .videoWork)
struct VideoLookRenderingTests {
    /// A look that moves every channel of a gray a long way: warmer, brighter,
    /// more saturated, through the warm table.
    static var look: VideoLook {
        var values = Adjustments()
        values.exposure.ev = 1.5
        values.whiteBalance = WhiteBalance(preset: .custom, relativeTemperature: 40)
        values.presence.saturation = 30
        values.lookTable = VideoLookTests.lookTable()
        return VideoLook(source: .preset, name: "Warm Up", adjustments: values)
    }

    /// 8-bit RGBA of `image`, drawn in Rec. 709.
    static func pixels(_ image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.itur_709)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }

    /// RGB at (`x`, `y`) as fractions of the frame (from the top left).
    static func rgb(_ image: CGImage, x: Double, y: Double) -> [Int] {
        let data = pixels(image)
        let index = (Int(Double(image.height) * y) * image.width + Int(Double(image.width) * x)) * 4
        return (0..<3).map { Int(data[index + $0]) }
    }

    static func largestDifference(_ a: [Int], _ b: [Int]) -> Int {
        zip(a, b).map { abs($0 - $1) }.max() ?? .max
    }

    /// The frame of `url` at `seconds`, as decoded.
    static func decoded(_ url: URL, at seconds: Double) async throws -> CGImage {
        try await frame(url, at: seconds, through: nil)
    }

    /// The frame of `url` at `seconds` through `composition` (the loupe's
    /// paused frame), under a deadline.
    static func frame(_ url: URL, at seconds: Double, through composition: AVVideoComposition?,
                      longEdge: Int? = nil) async throws -> CGImage {
        try await Deadline.run("the frame at \(seconds) s of \(url.lastPathComponent)") {
            try await VideoLookRenderer.frame(of: AVURLAsset(url: url), at: CMTime(seconds: seconds, preferredTimescale: 600),
                                              composition: composition, longEdge: longEdge)
        }
    }

    /// `source` with `edits` written by `exporter` to `output`, original size,
    /// under a deadline.
    static func export(_ exporter: VideoExporter, _ source: URL, edits: VideoEdits, to output: URL) async throws {
        try await Deadline.run("exporting \(source.lastPathComponent) to \(output.lastPathComponent)") {
            try await exporter.export(source: source, edits: edits, values: SidecarValues(),
                                      settings: .init(size: .original), metadata: .none, to: output, replacing: false)
        }
    }

    /// `VideoFrames.poster` with `look`, under a deadline.
    static func poster(_ url: URL, longEdge: Int?, look: VideoLook, store: LookTableStore) async throws -> CGImage {
        try await Deadline.run("the poster of \(url.lastPathComponent) at \(longEdge.map(String.init) ?? "full size")") {
            try await VideoFrames.poster(of: url, longEdge: longEdge, through: VideoLookRenderer(lookTables: store),
                                         look: look.adjustments)
        }
    }

    /// AC7 (SDR source): a frame of the export matches the same moment in
    /// the loupe, which plays through the same composition.
    ///
    /// Tolerance, from the formats: the loupe's frame is the composition's
    /// output rounded to 8 bits (½ level); the export adds a 4:2:0 8-bit
    /// Y′CbCr round trip (½ level each way, and chroma that is flat over each
    /// half of these frames) and H.264 at High quality, which keeps a flat
    /// area within a level. 3 levels holds all of it (measured: 1); the look
    /// itself moves these grays by tens of levels.
    @Test func theExportMatchesTheLoupe() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let source = root.appending(path: "clip.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 240, seconds: 2,
                                                                      framesPerSecond: 10, indexedFrames: true))
            let exporter = VideoExporter(lookTables: store)
            let output = root.appending(path: "out.mov")
            try await Self.export(exporter, source, edits: VideoEdits(look: Self.look), to: output)
            let plain = root.appending(path: "plain.mov")
            try await Self.export(exporter, source, edits: .none, to: plain)

            let asset = AVURLAsset(url: source)
            let composition: AVVideoComposition = try await exporter.looks.composition(for: asset, look: Self.look.adjustments)
            for seconds in [0.05, 1.25] {
                let loupe = try await Self.frame(source, at: seconds, through: composition)
                let exported = try await Self.decoded(output, at: seconds)
                let unlooked = try await Self.decoded(plain, at: seconds)
                #expect(exported.width == 320 && exported.height == 240)
                for x in [0.25, 0.75] {
                    let shown = Self.rgb(loupe, x: x, y: 0.5)
                    let written = Self.rgb(exported, x: x, y: 0.5)
                    #expect(Self.largestDifference(shown, written) <= 3, "at \(seconds) s, x \(x): \(shown) \(written)")
                    #expect(Self.largestDifference(written, Self.rgb(unlooked, x: x, y: 0.5)) >= 15,
                            "the look shows in the export")
                }
            }
        }
    }

    /// AC7 for an HDR source with a look: the loupe and the export both show
    /// it in SDR (design §1), converted once by `VideoFrameCompositor` and
    /// then given the look, and agree along an HLG ramp: the export's 8-bit
    /// 4:2:0 round trip and H.264 on the ramp's smooth slope, 4 levels. Before
    /// the compositor, AVFoundation converted the export's later frames about
    /// 25 levels darker than a single frame (status.md, "HDR to SDR is not
    /// one conversion"). The export's first frame and a later one are both
    /// checked, so a jump at the start of the read would show too.
    @Test func anHDRClipWithALookExportsAsTheLoupeShowsIt() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 180, seconds: 1, hdr: true))
            let exporter = VideoExporter(lookTables: store)
            let output = root.appending(path: "out.mov")
            try await Self.export(exporter, source, edits: VideoEdits(look: Self.look), to: output)
            let plain = root.appending(path: "plain.mov")
            try await Self.export(exporter, source, edits: .none, to: plain)
            let probe = try await VideoExportTests.Probe.read(output)
            #expect(probe.transfer == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
            let asset = AVURLAsset(url: source)
            let composition: AVVideoComposition = try await exporter.looks.composition(for: asset, look: Self.look.adjustments)
            #expect(composition.customVideoCompositorClass != nil && composition.colorTransferFunction == nil,
                    "the HDR source is converted by the app's compositor, not AVFoundation")
            for seconds in [0.0, 0.5] {
                let shown = VideoExportTests.greenRow(try await Self.frame(source, at: seconds, through: composition))
                let written = VideoExportTests.greenRow(try await Self.decoded(output, at: seconds))
                #expect(shown.count == written.count && !shown.isEmpty)
                let worst = zip(shown, written).map { abs($0 - $1) }.max() ?? .max
                #expect(worst <= 4, "at \(seconds) s: largest difference \(worst)")
                // The look shows: the middle of the ramp moves a long way.
                let unlooked = VideoExportTests.greenRow(try await Self.decoded(plain, at: seconds))
                let middle = written.count / 2
                #expect(unlooked.count == written.count && abs(written[middle] - unlooked[middle]) >= 15,
                        "at \(seconds) s: \(unlooked[middle]) to \(written[middle])")
            }
        }
    }

    /// Show Original's picture (no look) of an HDR clip is the SDR picture a
    /// look-less export writes (design §10.4: the look is the only difference).
    @Test func theOriginalOfAnHDRClipIsItsSDRExport() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 180, seconds: 1, hdr: true))
            let asset = AVURLAsset(url: source)
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            let time = CMTime(seconds: 0.5, preferredTimescale: 600)
            let original = try await Self.frame(
                source, at: time.seconds,
                through: try await VideoLookRenderer(lookTables: nil).composition(for: asset, look: nil) as AVVideoComposition)
            let exported = try await Self.frame(
                source, at: time.seconds,
                through: try await VideoExporter.composition(for: asset, track: track) as AVVideoComposition)
            let worst = zip(VideoExportTests.greenRow(original), VideoExportTests.greenRow(exported)).map { abs($0 - $1) }.max()
            #expect(worst.map { $0 <= 1 } == true, "8-bit rounding only: \(String(describing: worst))")
        }
    }

    /// A look keeps a variable frame rate's own times, and a rotated clip upright.
    @Test func aLookKeepsFrameTimesAndOrientation() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let exporter = VideoExporter(lookTables: store)
            let variable = root.appending(path: "vfr.mov")
            let times = [0, 0.1, 0.15, 0.35, 0.4, 0.7, 0.75, 1.0, 1.4, 1.5]
            try await SyntheticVideo.write(to: variable, options: .init(frameTimes: times, indexedFrames: true))
            let output = root.appending(path: "vfr-out.mov")
            try await Self.export(exporter, variable, edits: VideoEdits(trim: VideoTrim(timescale: 600, start: 210, end: 900),
                                                                        look: Self.look), to: output)
            let probe = try await VideoExportTests.Probe.read(output)
            let expected = [0.35, 0.4, 0.7, 0.75, 1.0, 1.4].map { $0 - 0.35 }
            #expect(probe.frameTimes.count == expected.count)
            for (actual, wanted) in zip(probe.frameTimes, expected) { #expect(abs(actual - wanted) < 0.002) }

            let rotated = root.appending(path: "rotated.mov")
            try await SyntheticVideo.write(to: rotated, options: .init(width: 320, height: 180, seconds: 1, rotated: true))
            let upright = root.appending(path: "upright.mov")
            try await Self.export(exporter, rotated, edits: VideoEdits(look: Self.look), to: upright)
            #expect(try await VideoExportTests.Probe.read(upright).size == CGSize(width: 180, height: 320))
        }
    }

    /// AC14: the poster (grid thumbnail and loupe preview) shows the look,
    /// as the loupe plays that frame.
    @Test func thePosterShowsTheLook() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let source = root.appending(path: "still.mov")
            // One frame, so the poster and the loupe's frame are the same one.
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 240, frameTimes: [0],
                                                                      indexedFrames: true))
            let generator = PreviewGenerator(renderer: AdjustmentRenderer(lookTables: store))
            let stack = VideoEdits(look: Self.look).editStack
            let poster = try await Deadline.run("the poster of still.mov with a look") {
                try await PreviewService.videoPoster(source, stack: stack, longEdge: nil, generator: generator)
            }
            let plain = try await Deadline.run("the poster of still.mov") {
                try await PreviewService.videoPoster(source, stack: .identity, longEdge: nil, generator: generator)
            }
            let asset = AVURLAsset(url: source)
            let loupe = try await Self.frame(
                source, at: 0, through: try await VideoLookRenderer(lookTables: store)
                    .composition(for: asset, look: Self.look.adjustments) as AVVideoComposition)
            for x in [0.25, 0.75] {
                let shown = Self.rgb(poster, x: x, y: 0.5)
                #expect(Self.largestDifference(shown, Self.rgb(loupe, x: x, y: 0.5)) <= 1, "\(shown)")
                #expect(Self.largestDifference(shown, Self.rgb(plain, x: x, y: 0.5)) >= 15)
            }
            // Encoded for the cache with no second pass of the look.
            let tiers = try generator.jpegData(decoded: poster, stack: .identity, tiers: [.thumbnail])
            #expect(tiers[.thumbnail] != nil)
        }
    }

    /// A look reaches every frame, those of an empty edit too: a clip whose
    /// video starts after one (#373's code review C2) shows black there, and
    /// with a look the export shows the look's black, as a frame the loupe
    /// paused on would. Before the fix the compositor skipped the look on
    /// those frames, so an HDR export kept plain black. The look lifts
    /// black (Blacks +100). The expected value is the look rendered on
    /// black by the same renderer and context, drawn as the compositor
    /// draws; the export adds the 8-bit 4:2:0 Y′CbCr round trip and H.264 on
    /// a flat area, 3 levels as in `theExportMatchesTheLoupe`.
    @Test(arguments: [false, true])
    func aLookReachesTheFramesOfAnEmptyEdit(hdr: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try await HDRVideoTests.clipAfterAnEmptyEdit(in: root, hdr: hdr)
            var values = Adjustments()
            values.tone.blacks = 100
            let look = VideoLook(source: .preset, name: "Lifted", adjustments: values)
            let output = root.appending(path: "out.mov")
            try await Self.export(VideoExporter(), source, edits: VideoEdits(look: look), to: output)

            let rect = CGRect(x: 0, y: 0, width: 8, height: 8)
            let lifted = AdjustmentRenderer(lookTables: nil)
                .render(values, to: CIImage(color: .black).cropped(to: rect), context: RenderContext())
            let reference = try #require(VideoFrameCompositor.context.createCGImage(
                lifted.cropped(to: rect), from: rect, format: .RGBA8, colorSpace: VideoFrameCompositor.rec709))
            let expected = try #require(HDRVideoTests.Frame(reference)).green(4, 4)
            #expect(expected >= 15, "the look lifts black: \(expected)")

            let frames = try await HDRVideoTests.frames(of: output)
            let first = try #require(frames.first), last = try #require(frames.last)
            let label = hdr ? "HDR" : "SDR"
            for x in [8, 128, 248] {
                #expect(abs(first.green(x, 32) - expected) <= 3,
                        "\(label), in the empty edit at x \(x): \(first.green(x, 32)), the look's black \(expected)")
            }
            #expect(last.green(200, 32) > 100, "\(label): then the ramp")
        }
    }

    /// A small poster of a clip with a look is the full-size poster made
    /// smaller: the look is rendered on the full-size frame, then the frame
    /// is shrunk (`VideoFrames.limit`: in the compositor for HDR, after the
    /// image generator for SDR). Clarity, Dehaze, Shadows and Highlights
    /// measure the frame they are given, so a look rendered on an
    /// already-shrunk frame comes out differently: before the fix, the
    /// compositor finished the shrunk HDR frame and the image generator
    /// handed the SDR look's handler a shrunk frame.
    ///
    /// The reference is the full poster made smaller with the same filter
    /// (`VideoFrames.smaller`), so only where the look ran can differ. Bound,
    /// 2 levels: SDR takes the same path as the reference (0 measured); HDR
    /// rounds to 8 bits after the filter where the reference rounds before
    /// it (one level), and both are drawn into the compared space (one more).
    @Test(arguments: [false, true])
    func aSmallPosterShowsTheLookOfTheFullOne(hdr: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let source = root.appending(path: "clip.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 1, hdr: hdr,
                                                                      marked: true))
            var look = Self.look
            look.adjustments.presence.clarity = 100
            look.adjustments.presence.dehaze = 60
            look.adjustments.tone.shadows = 80
            look.adjustments.tone.highlights = -80
            let full = try await Self.poster(source, longEdge: nil, look: look, store: store)
            #expect((full.width, full.height) == (640, 360))
            for longEdge in [96, 160, 256] {
                let poster = try await Self.poster(source, longEdge: longEdge, look: look, store: store)
                let scale = Double(longEdge) / 640
                #expect((poster.width, poster.height) == (longEdge, Int((360 * scale).rounded())), "long edge \(longEdge)")
                let small = try #require(HDRVideoTests.Frame(poster))
                let reference = try #require(HDRVideoTests.Frame(try VideoFrames.smaller(full, longEdge: longEdge)))
                let difference = small.difference(reference)
                #expect(difference.max <= 2, "\(hdr ? "HDR" : "SDR"), long edge \(longEdge): \(difference)")
            }
        }
    }

    /// The loupe's read state follows a look written for its video (an
    /// apply, its undo, a History entry).
    @Test func theEditorFollowsALook() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        let times = VideoFrameTimes(timescale: 600, starts: [0, 60], end: 120)
        state.loaded(.identity, frames: times)
        let stack = VideoEdits(look: Self.look).editStack
        let changed = state.adopt(stack)
        #expect(changed)
        #expect(state.look == Self.look && state.trim == nil)
        let again = state.adopt(VideoEdits(look: Self.look).editStack)
        #expect(!again, "the same look is no change")
        let removed = state.adopt(.identity)
        #expect(removed)
        #expect(state.look == nil)
    }
}
