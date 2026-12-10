import AVFoundation
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// A video's sound (issue #370, video-editing-export PRD R3 to R6): how it is
/// stored and read, and what the loupe and the grid know of it. Nothing here
/// decodes or encodes media; `VideoAudioExportTests` does.
@Suite("Video audio")
struct VideoAudioTests {
    static let identifier = String(repeating: "ab", count: 32) + ".wav"
    static let file = VideoAudio.AddedFile(identifier: identifier, name: "Song.wav", volume: 40)

    /// R1: the sound is stored in the stack beside the trim and the look and
    /// reads back as written; no audio edit writes no operation.
    @Test func aSoundRoundTripsThroughTheStoredStack() throws {
        let look = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[0].identifier, name: "Warm"))
        let edits = VideoEdits(trim: VideoTrim(timescale: 600, start: 60, end: 600), look: look,
                               audio: VideoAudio(keepsOriginal: false, originalVolume: 70, added: Self.file))
        let decoded = try EditStack.decode(from: try edits.editStack.jsonString())
        #expect(try VideoEdits(stack: decoded) == edits)
        #expect(decoded.operations.filter { $0.kind == VideoAudio.kind }.count == 1)

        #expect(VideoEdits(audio: .original).editStack == .identity)
        let trimOnly = VideoEdits(trim: VideoTrim(timescale: 600, start: 60))
        #expect(!trimOnly.editStack.operations.contains { $0.kind == VideoAudio.kind })
        #expect(VideoEdits(audio: VideoAudio(originalVolume: 99)).isEmpty == false)
        #expect(VideoEdits.none.isEmpty)
    }

    /// A stored sound that does not read makes the whole stack unreadable,
    /// so it is never written over (as a bad trim or look).
    @Test(arguments: [
        ["original": EditParameter.bool(true), "originalVolume": .number(150)],
        ["original": .bool(true), "originalVolume": .number(50.5)],
        ["originalVolume": .number(50)],
        ["original": .number(1)],
        ["original": .bool(true), "file": .string(identifier)],
        ["original": .bool(true), "file": .string("../../masters/a.wav"), "fileName": .string("a.wav")],
        ["original": .bool(true), "file": .string(identifier), "fileName": .string("a"), "fileVolume": .number(-1)],
        ["original": .bool(true), "fileVolume": .number(50)],
        ["original": .bool(false), "loops": .bool(true)],
    ])
    func storedSoundsThatDoNotReadMakeTheStackUnreadable(_ parameters: [String: EditParameter]) throws {
        let stack = EditStack(operations: [EditOperation(kind: VideoAudio.kind, parameters: parameters)])
        #expect(throws: EditStack.DecodingFailure.self) { try EditStack.decode(from: try stack.jsonString()) }
        #expect(throws: VideoEdits.ReadFailure.invalid) { try VideoEdits(stack: stack) }
    }

    /// An older build never damages a stack with a sound; this build does the
    /// same for a later one's: a sound of a newer kind version, or two
    /// sounds, are refused as a whole, and a look applied to such a video
    /// leaves it alone.
    @Test func aSoundThisBuildCanNotReadIsRefusedNotDropped() throws {
        let newer = EditStack(operations: [
            EditOperation(kind: VideoTrim.kind, parameters: ["timescale": .number(600), "start": .number(60)]),
            EditOperation(kind: VideoAudio.kind, kindVersion: 2, parameters: ["fade": .number(1)]),
        ])
        #expect(throws: VideoEdits.ReadFailure.unsupported(VideoAudio.kind.rawValue)) { try VideoEdits(stack: newer) }
        #expect(throws: Never.self) { try EditStack.decode(from: try newer.jsonString()) }
        let look = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[0].identifier, name: "Warm"))
        #expect(VideoLook.replacing(in: newer, with: look) == nil)

        let sound = VideoAudio(keepsOriginal: false).operation
        #expect(throws: VideoEdits.ReadFailure.unsupported(VideoAudio.kind.rawValue)) {
            try VideoEdits(stack: EditStack(operations: [sound, sound]))
        }
    }

    /// A look applied or removed keeps the sound, as it keeps the trim (R10).
    @Test func aLookKeepsTheSound() throws {
        let audio = VideoAudio(keepsOriginal: false, added: Self.file)
        let stack = VideoEdits(audio: audio).editStack
        let look = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[0].identifier, name: "Warm"))
        let withLook = try #require(VideoLook.replacing(in: stack, with: look))
        #expect(VideoEdits.read(withLook)?.audio == audio)
        let removed = try #require(VideoLook.removing(from: withLook))
        #expect(VideoEdits.read(removed) == VideoEdits(audio: audio))
    }

    /// Design §11: two controls give keep, remove, replace and mix. A file
    /// added or replaced starts at full level and leaves Original Sound as
    /// the person left it (design review R10): the default mixes at 100/100,
    /// the original off at 30 stays off at 30.
    @Test func theTwoControlsGiveKeepRemoveReplaceMix() {
        #expect(VideoAudio().result == .keep)
        #expect(VideoAudio(keepsOriginal: false).result == .remove)
        #expect(VideoAudio(keepsOriginal: false, added: Self.file).result == .replace)
        #expect(VideoAudio(added: Self.file).result == .mix)

        let full = VideoAudio.AddedFile(identifier: Self.identifier, name: "Song.wav")
        let addedToDefault = VideoAudio().adding(Self.file)
        #expect(addedToDefault == VideoAudio(keepsOriginal: true, originalVolume: 100, added: full))
        #expect(addedToDefault.result == .mix)

        let removed = VideoAudio(keepsOriginal: false, originalVolume: 30)
        let added = removed.adding(Self.file)
        #expect(added == VideoAudio(keepsOriginal: false, originalVolume: 30, added: full))
        #expect(added.result == .replace)
        var quiet = full
        quiet.volume = 40
        let replaced = VideoAudio(originalVolume: 60, added: quiet).adding(Self.file)
        #expect(replaced == VideoAudio(keepsOriginal: true, originalVolume: 60, added: full))
        #expect(VideoAudio(originalVolume: 140).originalVolume == 100)
        #expect(VideoAudio.AddedFile(identifier: Self.identifier, name: "a", volume: -5).volume == 0)
    }

    /// QA Q1, code review C5: the export writes AAC at 44.1 kHz for a first
    /// track at 44.1 kHz and at 48 kHz otherwise: never at a rate where the
    /// encoder refuses the quality's bit rate, nor one AAC has no rate for.
    @Test func theExportWritesSoundAt44To48kHz() {
        #expect(VideoExporter.writtenRate(for: 44_100) == 44_100)
        #expect(VideoExporter.writtenRate(for: 48_000) == 48_000)
        for rate: Double? in [nil, 0, 8_000, 11_025, 16_000, 22_050, 32_000, 44_099, 44_101, 46_000, 47_952,
                              88_200, 96_000] {
            #expect(VideoExporter.writtenRate(for: rate) == 48_000, "\(String(describing: rate))")
        }
    }

    /// R14: the grid knows the sound is changed, after the trim and the look.
    @Test func theItemKnowsItsSound() throws {
        var item = CatalogItem.videoForTests()
        let look = VideoLook.lookTable(LookTable(identifier: BuiltInLookTables.all[0].identifier, name: "Warm"))
        item.setVideoEdits(VideoEdits(trim: VideoTrim(timescale: 600, start: 60), look: look,
                                      audio: VideoAudio(keepsOriginal: false)).editStack)
        #expect(item.videoHasAudioEdit)
        #expect(item.videoEditParts == [.trimmed, .look, .audio])
        item.setVideoEdits(VideoEdits(audio: VideoAudio(originalVolume: 50)).editStack)
        #expect(item.videoEditParts == [.audio])
        item.setVideoEdits(EditStack.identity)
        #expect(!item.videoHasAudioEdit && item.videoEditParts.isEmpty)
        item.setVideoEdits(EditStack(operations: [EditOperation(kind: VideoAudio.kind, kindVersion: 2, parameters: [:])]))
        #expect(!item.videoHasAudioEdit && item.videoEditParts == [.unreadable])
    }

    /// The loupe follows the stored sound, and a clip whose item has an
    /// audio edit waits for its read before it plays (R13).
    @Test func theEditorFollowsTheSound() throws {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        #expect(!state.playsNow(itemHasLook: false, itemHasAudioEdit: true))
        #expect(state.playsNow(itemHasLook: false, itemHasAudioEdit: false))
        let frames = VideoFrameTimes(timescale: 600, starts: [0, 60, 120], end: 180)
        state.loaded(.identity, frames: frames, hasSound: true)
        #expect(state.hasSound && state.audio == .original)
        let removed = VideoEdits(audio: VideoAudio(keepsOriginal: false)).editStack
        let changed = state.adopt(removed)
        #expect(changed)
        #expect(state.audio.result == .remove)
        let again = state.adopt(removed)
        #expect(!again, "the same sound changes nothing")
        let endsTrimming = state.adoptEndsTrimming(VideoEdits(audio: VideoAudio(keepsOriginal: false,
                                                                                originalVolume: 5)).editStack)
        #expect(!endsTrimming, "a sound changed in trim mode does not end it")
        state.close()
        #expect(state.audio == .original && !state.hasSound)
    }

    /// The loupe rebuilds its item only when other tracks are heard; a level
    /// is a new mix on the same item.
    @Test func onlyALevelKeepsThePlayersTracks() {
        let trim = VideoTrim(timescale: 600, start: 60)
        let file = Self.file
        let other = VideoAudio.AddedFile(identifier: String(repeating: "cd", count: 32) + ".m4a", name: "b.m4a")
        let same = VideoLoupeAsset.playsSameTracks
        #expect(same(VideoAudio(originalVolume: 20), VideoAudio(originalVolume: 90), trim))
        #expect(same(VideoAudio(originalVolume: 20), VideoAudio(), trim))
        #expect(!same(VideoAudio(originalVolume: 20), VideoAudio(), nil), "the clip itself has no mix")
        #expect(same(VideoAudio(), VideoAudio(), nil))
        #expect(!same(VideoAudio(keepsOriginal: false), VideoAudio(), trim))
        #expect(same(VideoAudio(added: file), VideoAudio(added: VideoAudio.AddedFile(identifier: file.identifier,
                                                                                    name: "x", volume: 3)), nil))
        #expect(!same(VideoAudio(added: file), VideoAudio(added: other), trim))
    }

    /// Store names stay inside the store.
    @Test func onlyStoreNamesAreRead() throws {
        #expect(AudioFileStore.isValid(Self.identifier))
        #expect(!AudioFileStore.isValid(String(repeating: "ab", count: 32)))
        #expect(!AudioFileStore.isValid(String(repeating: "AB", count: 32) + ".wav"))
        #expect(!AudioFileStore.isValid(String(repeating: "ab", count: 32) + ".w/av"))
        #expect(!AudioFileStore.isValid(String(repeating: "ab", count: 32) + "..wav"))
        #expect(!AudioFileStore.isValid("../" + Self.identifier))
        let store = AudioFileStore(directory: URL(filePath: "/nonexistent-store"))
        #expect(store.url(for: "../../etc/passwd") == nil)
        #expect(store.url(for: Self.identifier) == nil, "missing")
    }
}
