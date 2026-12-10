import Foundation
import Testing
@testable import PhotoCore

/// The loupe video editor's view of its stored edits (issue #368, code review C1).
@Suite("Video edit state")
struct VideoEditStateTests {
    private let frames = VideoFrameTimes(timescale: 600, starts: (0..<300).map { Int64($0) * 20 }, end: 6_000)
    private let trimmed = VideoTrim(timescale: 600, start: 1_200)
    /// One instance: each operation made carries an identifier of its own.
    private let trimmedStack = VideoEdits(trim: VideoTrim(timescale: 600, start: 1_200)).editStack

    /// C1: an Undo written while the video's read runs is newer than the
    /// stack the read took when it began, so the read must not bring the
    /// old trim back.
    @Test func aWriteWhileLoadingOutlivesTheRead() {
        var state = VideoEditState()
        state.open(trim: trimmed, reading: true)
        let changed1 = state.adopt(.identity)
        #expect(changed1)
        #expect(state.trim == nil)
        state.loaded(trimmedStack, frames: frames)
        #expect(state.phase == .ready)
        #expect(state.trim == nil)
        #expect(state.stack == .identity)
        #expect(state.frames == frames)
    }

    @Test func aReadWithNothingWrittenMeanwhileIsTaken() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        #expect(state.phase == .loading)
        state.loaded(trimmedStack, frames: frames)
        #expect(state.phase == .ready)
        #expect(state.trim == trimmed)
        #expect(state.stack == trimmedStack)
    }

    @Test func adoptingSaysWhetherTheTrimChanged() {
        var state = VideoEditState()
        state.open(trim: nil, reading: true)
        state.loaded(.identity, frames: frames)
        let changed2 = state.adopt(trimmedStack)
        #expect(changed2)
        let changed3 = state.adopt(trimmedStack)
        #expect(!changed3)
        let changed4 = state.adopt(.identity)
        #expect(changed4)
        #expect(state.trim == nil)
    }

    @Test func aStackThisBuildCanNotReadTurnsEditingOff() {
        var state = VideoEditState()
        state.open(trim: trimmed, reading: true)
        state.loaded(trimmedStack, frames: frames)
        let later = EditStack(operations: [EditOperation(kind: "videoAudio", parameters: [:])])
        let changed5 = state.adopt(later)
        #expect(changed5)
        #expect(state.phase == .unreadable(.newerVersion(EditStack.currentSchemaVersion)))
        #expect(state.trim == nil)
        // Nothing more is adopted once unreadable.
        let changed6 = state.adopt(trimmedStack)
        #expect(!changed6)
    }

    @Test func nothingIsAdoptedWithoutAVideoOrOffline() {
        var state = VideoEditState()
        let changed7 = state.adopt(trimmedStack)
        #expect(!changed7)
        #expect(state.stack == nil)
        state.open(trim: nil, reading: false)
        #expect(state.phase == .offline)
        let changed8 = state.adopt(trimmedStack)
        #expect(!changed8)
        // A read that ends after the video closed changes nothing.
        state.open(trim: nil, reading: true)
        state.close()
        state.loaded(trimmedStack, frames: frames)
        #expect(state.phase == .idle)
        #expect(state.trim == nil)
    }

    @Test func failedReadsEndLoading() {
        var state = VideoEditState()
        state.open(trim: trimmed, reading: true)
        state.loaded(unreadable: .damaged)
        #expect(state.phase == .unreadable(.damaged))
        #expect(state.trim == nil)
        state.open(trim: nil, reading: true)
        state.loadFailed()
        #expect(state.phase == .offline)
    }
}
