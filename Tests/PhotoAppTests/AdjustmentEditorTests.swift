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
@Suite("Adjustment editor", .timeLimit(.minutes(10)))
struct AdjustmentEditorTests {
    private static let exposure = "Exposure"
    private static let contrast = "Contrast"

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

    /// Two edits, two undos and two redos, queued with no wait: the editor
    /// shows each step at once, and the catalog ends on both edits. Every
    /// write is a History entry with a label of its own, so the History list
    /// in that order shows the writes ran in the order they were made: any
    /// other order of the chain fails here.
    @Test func undoAndRedoOfAnEditReachTheCatalogInOrder() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let id = try await library.open("A.JPG")
            library.inEvent { editor.change(Self.exposure, phase: .committed) { $0.exposure.ev = 0.5 } }
            library.inEvent { editor.change(Self.contrast, phase: .committed) { $0.tone.contrast = 30 } }

            library.undo()
            #expect((editor.adjustments.exposure.ev, editor.adjustments.tone.contrast) == (0.5, 0))
            library.undo()
            #expect(editor.adjustments == Adjustments())
            library.redo()
            #expect((editor.adjustments.exposure.ev, editor.adjustments.tone.contrast) == (0.5, 0))
            library.redo()
            #expect((editor.adjustments.exposure.ev, editor.adjustments.tone.contrast) == (0.5, 30))

            await library.settle()
            let stored = try await library.savedAdjustments(id)
            #expect((stored.exposure.ev, stored.tone.contrast) == (0.5, 30))
            #expect(editor.adjustments == stored)
            #expect(try library.item("A.JPG").editStackHash == stored.editStack.renderHash)
            // Newest first in the catalog; oldest first here.
            let labels = try await library.catalog.editHistory(forVersion: id).map(\.label).reversed()
            #expect(Array(labels) == [Self.exposure, Self.contrast, "Undo \(Self.contrast)", "Undo \(Self.exposure)",
                                      "Redo \(Self.exposure)", "Redo \(Self.contrast)"])
        }
    }

    /// A photo a later build edited, with a parameter this build does not
    /// know (issue #396): an edit, a reset, their undo and redo, and a revert
    /// to a History entry all write it back.
    @Test func aLaterBuildsParameterSurvivesEveryEdit() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let later: [String: EditParameter] = ["laterAmount": .number(35)]
            let opened = EditStack(operations: [
                EditOperation(kind: "tone", parameters: later.merging(["contrast": .number(20)]) { $1 }),
            ])
            let version = try await library.versionID(ofFile: "A.JPG")
            try await library.catalog.setEditStack(opened, forVersion: version, historyLabel: "Later build")
            await library.reload()
            let id = try await library.open("A.JPG")
            // Opened, the photo is as saved: the same hash, so the same previews.
            #expect(editor.savedAdjustments.editStack.renderHash == opened.renderHash)

            func expectStored(_ contrast: Double?, _ step: Comment) async throws {
                await library.settle()
                let stack = try await library.version(id).decodedEditStack()
                let known = contrast.map { ["contrast": EditParameter.number($0)] } ?? [:]
                #expect(stack.operations.map(\.parameters) == [later.merging(known) { $1 }], step)
            }
            library.inEvent { editor.change(Self.contrast, phase: .committed) { $0.tone.contrast = 50 } }
            try await expectStored(50, "edit")
            library.inEvent { editor.reset(.develop) }
            try await expectStored(nil, "reset")
            library.undo()
            try await expectStored(50, "undo")
            library.redo()
            try await expectStored(nil, "redo")

            let oldest = try #require(try await library.catalog.editHistory(forVersion: id).last)
            editor.revert(toHistoryEntry: oldest, ofVersion: id)
            await waitUntil { editor.adjustments.tone.contrast == 20 }
            try await expectStored(20, "revert")
            library.inEvent { editor.resetAll() }
            try await expectStored(nil, "reset all")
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
    /// one has loaded, and the new one starts from its own stack. (Edit Spots
    /// here; a crop and a selected mask, which Edit Spots turns off, in the
    /// next test.)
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
            library.inEvent { editor.follow(b) }
            #expect(editor.state == .loading)
            #expect(editor.item?.versionID == b.versionID)
            #expect(editor.adjustments == Adjustments())
            #expect(editor.savedAdjustments == Adjustments())
            #expect(editor.frame == nil)
            #expect(editor.histogram == nil)
            #expect(!editor.showsLive)
            #expect(!editor.showsOriginal)
            #expect(!editor.isEditingSpots)
            #expect(editor.cameraMatteSurvey == nil)

            await waitUntil { editor.state == .ready }
            #expect(editor.adjustments == Adjustments())
            #expect(editor.sourceURL?.lastPathComponent == "B.JPG")
        }
    }

    /// A crop being edited and a selected mask: moving to another photo saves
    /// the crop to the photo it was made on, as one undo step, and leaves no
    /// crop session and no selected mask for the next photo.
    @Test func movingToAnotherPhotoSavesItsCropAndDropsTheMask() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let a = try await library.open("A.JPG")
            // A frame first: a new mask is placed in what the loupe shows.
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            let mask = try #require(editor.selectedMaskID)
            editor.beginCrop()
            await waitUntil { editor.cropSession != nil }
            let rect = CropRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6)
            editor.setCropRect(rect)
            #expect(editor.selectedMaskID == mask && editor.cropImage != nil)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(editor.cropSession == nil)
            #expect(editor.cropImage == nil)
            #expect(editor.selectedMaskID == nil)
            #expect(editor.adjustments == Adjustments())
            #expect(library.model.undoManager.undoActionName == "Crop")
            await library.settle()
            let saved = try await library.savedAdjustments(a)
            #expect(saved.crop.rect == rect)
            #expect(saved.local.masks.map(\.id) == [mask])
            #expect(try await library.savedAdjustments(b.versionID) == Adjustments())

            // The crop was one step of its own: its undo leaves the mask.
            library.undo()
            await library.settle()
            let undone = try await library.savedAdjustments(a)
            #expect(undone.crop.rect == nil)
            #expect(undone.local.masks.map(\.id) == [mask])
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
            library.inEvent { editor.change(Self.contrast, phase: .committed) { $0.tone.contrast = -20 } }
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
