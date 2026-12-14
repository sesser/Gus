import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// The loupe's editor (`AdjustmentEditor`): a drag renders live and saves
/// once when it ends, as one undo step; undo and redo reach the catalog; the
/// last frame becomes the new edit's preview; and moving to another photo
/// leaves nothing of the one before.
///
/// The editor renders on the GPU through Core Image, as the golden tests do.
@MainActor
@Suite("Adjustment editor", .timeLimit(.minutes(1)))
struct AdjustmentEditorTests {
    private static let exposure = "Exposure"

    /// One drag: three moves, then the release. Nothing is saved or
    /// registered while it moves; the release saves once and registers one
    /// undo step, and the catalog has the released value.
    @Test func aGestureSavesOnceAsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            let queued = model.writes.queuedCount
            let registered = library.undoManager.registrations

            for ev in [0.25, 0.5, 0.75] {
                library.inEvent { editor.change(Self.exposure, phase: .changing) { $0.exposure.ev = ev } }
            }
            #expect(editor.adjustments.exposure.ev == 0.75)
            #expect(editor.savedAdjustments == Adjustments())
            #expect(model.writes.queuedCount == queued)
            #expect(library.undoManager.registrations == registered)
            #expect(!model.undoManager.canUndo)

            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 1 } }
            #expect(model.writes.queuedCount == queued + 1)
            #expect(library.undoManager.registrations == registered + 1)
            #expect(editor.savedAdjustments.exposure.ev == 1)
            #expect(model.undoManager.undoActionName == Self.exposure)
            await library.settle()

            #expect(try await library.savedAdjustments(id).exposure.ev == 1)
            #expect(try await library.catalog.editHistory(forVersion: id).count == 1)
            // The grid's item follows once the write has landed.
            let saved = editor.savedAdjustments.editStack.renderHash
            #expect(try library.item("A.JPG").editStackHash == saved)

            // Exactly one step: one undo empties the stack.
            library.undo()
            #expect(!model.undoManager.canUndo)
        }
    }

    /// Undo puts the previous stack back on screen and in the catalog; redo
    /// brings the edit back to both.
    @Test func undoAndRedoOfAnEditReachTheCatalog() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let id = try await library.open("A.JPG")
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 0.5 } }
            library.inEvent { editor.change("Contrast", phase: .committed) { $0.tone.contrast = 30 } }
            await library.settle()
            var stored = try await library.savedAdjustments(id)
            #expect((stored.exposure.ev, stored.tone.contrast) == (0.5, 30))

            library.undo()
            #expect(editor.adjustments.tone.contrast == 0)
            #expect(editor.adjustments.exposure.ev == 0.5)
            await library.settle()
            stored = try await library.savedAdjustments(id)
            #expect((stored.exposure.ev, stored.tone.contrast) == (0.5, 0))

            library.undo()
            await library.settle()
            #expect(try await library.savedAdjustments(id) == Adjustments())
            #expect(editor.adjustments == Adjustments())
            #expect(try library.item("A.JPG").editStackHash == EditStack.identity.renderHash)

            library.redo()
            library.redo()
            await library.settle()
            stored = try await library.savedAdjustments(id)
            #expect((stored.exposure.ev, stored.tone.contrast) == (0.5, 30))
            #expect(editor.adjustments == stored)
            // Each write, the undos and redos included, is a History entry.
            #expect(try await library.catalog.editHistory(forVersion: id).count == 6)
        }
    }

    /// After a release, the live frame of the saved values becomes the new
    /// edit's preview in the memory cache, and the loupe goes back to its
    /// renditions (`showsLive` off).
    @Test func theLastFrameBecomesTheSavedEditsPreview() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            _ = try await library.open("A.JPG")
            library.inEvent { editor.change(Self.exposure, phase: .changing) { $0.exposure.ev = 0.4 } }
            #expect(editor.showsLive)
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 0.8 } }
            await library.settle()

            await waitUntil { !editor.showsLive }
            let frame = try #require(editor.frame)
            #expect(frame.adjustments == editor.savedAdjustments)
            #expect(editor.histogram != nil)
            let item = try library.item("A.JPG")
            #expect(item.editStackHash == editor.savedAdjustments.editStack.renderHash)
            let request = try #require(model.previewRequest(for: item, tier: .preview))
            #expect(model.previews.memoryCachedImage(for: request) != nil)
        }
    }

    /// Moving to another photo ends the session: the tools, the frame, the
    /// histogram and the values of the photo before are gone before the new
    /// one has loaded, and the new one starts from its own stack.
    @Test func movingToAnotherPhotoLeavesNothingOfTheOneBefore() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            _ = try await library.open("A.JPG")
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 1.5 } }
            await waitUntil { editor.histogram != nil && editor.cameraMatteSurvey != nil }
            editor.isEditingSpots = true
            editor.toggleOriginal()
            #expect(editor.isEditingSpots && editor.showsOriginal && editor.showsLive && editor.frame != nil)

            let b = try library.item("B.JPG")
            editor.follow(b)
            #expect(editor.state == .loading)
            #expect(editor.item?.versionID == b.versionID)
            #expect(editor.adjustments == Adjustments())
            #expect(editor.savedAdjustments == Adjustments())
            #expect(editor.frame == nil)
            #expect(editor.histogram == nil)
            #expect(!editor.showsLive)
            #expect(!editor.showsOriginal)
            #expect(!editor.isEditingSpots)
            #expect(editor.cropSession == nil)
            #expect(editor.cameraMatteSurvey == nil)
            #expect(editor.selectedMaskID == nil)

            await waitUntil { editor.state == .ready }
            #expect(editor.adjustments == Adjustments())
            #expect(editor.sourceURL?.lastPathComponent == "B.JPG")
        }
    }

    /// Undo still reaches a photo the loupe has left: it reverts that
    /// photo's stack in the catalog and leaves the open one alone.
    @Test func undoReachesAPhotoNoLongerOpen() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let a = try await library.open("A.JPG")
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = -1 } }
            let b = try await library.open("B.JPG")
            library.inEvent { editor.change("Contrast", phase: .committed) { $0.tone.contrast = -20 } }
            await library.settle()

            library.undo()
            library.undo()
            await library.settle()
            #expect(try await library.savedAdjustments(a) == Adjustments())
            #expect(try await library.savedAdjustments(b) == Adjustments())
            #expect(editor.item?.versionID == b)
            #expect(editor.adjustments == Adjustments())

            // Redo of A's edit, with B open: A's stack only.
            library.redo()
            await library.settle()
            #expect(try await library.savedAdjustments(a).exposure.ev == -1)
            #expect(try await library.savedAdjustments(b) == Adjustments())
            #expect(editor.adjustments == Adjustments())
        }
    }

    /// Edits are per file: the RAW of a pair is edited, its JPEG keeps its own stack.
    @Test func anEditToAPairsRawLeavesItsJPEGAlone() async throws {
        try await ScratchLibrary.with([.pair("P")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let raw = try await library.open("P.DNG")
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 0.5 } }
            await library.settle()
            let jpeg = try await library.versionID(ofFile: "P.JPG")
            #expect(try await library.savedAdjustments(raw).exposure.ev == 0.5)
            #expect(try await library.savedAdjustments(jpeg) == Adjustments())
        }
    }
}

extension ScratchLibrary {
    /// Shows `fileName` in the editor, as the loupe does, and waits until it
    /// can be edited. Returns its version.
    @discardableResult
    func open(_ fileName: String) async throws -> Int64 {
        try select(fileName)
        let item = try item(fileName)
        model.editor.follow(item)
        await waitUntil { self.model.editor.state != .loading }
        try #require(model.editor.state == .ready, "\(fileName) did not open for editing: \(model.editor.state)")
        return item.versionID
    }

    /// The adjustments the catalog has for a version.
    func savedAdjustments(_ id: Int64) async throws -> Adjustments {
        Adjustments(stack: try await version(id).decodedEditStack())
    }
}
