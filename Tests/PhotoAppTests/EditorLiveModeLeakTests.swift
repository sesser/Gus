import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// Leaving a photo leaves the editor out of live mode (issue #409): the
/// tools `finishSession()` resets (the selected mask, the armed fringe
/// eyedropper) ask for a live render in their `didSet`s, and that request
/// must not outlive the reset of the render state.
@MainActor
@Suite("Leaving a photo leaves live mode", .timeLimit(.minutes(10)))
struct EditorLiveModeLeakTests {
    /// With the mask overlay on and a mask selected, moving to the next photo
    /// leaves no live mode and no render queued for the photo left, on
    /// arrival and once the next photo is ready. The overlay itself stays on
    /// (it is a preference).
    @Test func aSelectedMaskUnderTheOverlayDoesNotLeaveLiveModeOnTheNextPhoto() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            // A frame first: a new mask is placed in what the loupe shows.
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            #expect(editor.selectedMaskID != nil)
            editor.showsMaskOverlay = true
            #expect(editor.showsLive)
            await pollUntil { editor.isRenderSettled }

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            // On arrival.
            #expect(editor.state == .loading)
            #expect(editor.selectedMaskID == nil)
            #expect(editor.showsMaskOverlay)
            #expect(!editor.showsLive)
            #expect(!editor.debugHasPendingRender)

            // Once the next photo is ready, and once its first frame is in.
            await waitUntil { editor.state == .ready }
            #expect(!editor.showsLive)
            await pollUntil { editor.isRenderSettled }
            #expect(!editor.showsLive)
            #expect(editor.item?.versionID == b.versionID)
        }
    }

    /// With a filled Color Fringes slot's eyedropper armed, moving to the next
    /// photo leaves no live mode, no render queued, and no pixels held.
    @Test func anArmedFilledFringeSlotDoesNotLeaveLiveModeOnTheNextPhoto() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.fillFringe(1, with: .purple) }
            editor.armFringePicker(1)
            #expect(editor.pickingFringeSlot == 1)
            #expect(editor.showsLive)
            await pollUntil { editor.isRenderSettled }

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            // On arrival.
            #expect(editor.state == .loading)
            #expect(editor.pickingFringeSlot == nil)
            #expect(editor.samplePixelsByteCount == 0)
            #expect(!editor.showsLive)
            #expect(!editor.debugHasPendingRender)

            // Once the next photo is ready, and once its first frame is in.
            await waitUntil { editor.state == .ready }
            #expect(!editor.showsLive)
            await pollUntil { editor.isRenderSettled }
            #expect(!editor.showsLive)
            #expect(editor.item?.versionID == b.versionID)
        }
    }

    /// A render in flight for the photo left is cancelled, not left to run to
    /// its end: the token the render checks (`refinement`, the one the tool's
    /// own request made) is cancelled once the photo is left. Checked on the
    /// token right after the request, with no render awaited, so no timing is
    /// involved.
    @Test func leavingCancelsTheRenderAskedForByTheMaskOverlay() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            editor.showsMaskOverlay = true
            let inFlight = try #require(editor.debugRefinement)
            #expect(!inFlight.isCancelled)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(inFlight.isCancelled)
        }
    }

    /// The same for a filled fringe slot's eyedropper being armed.
    @Test func leavingCancelsTheRenderAskedForByAnArmedFringeSlot() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.fillFringe(1, with: .purple) }
            editor.armFringePicker(1)
            let inFlight = try #require(editor.debugRefinement)
            #expect(!inFlight.isCancelled)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(inFlight.isCancelled)
        }
    }
}
