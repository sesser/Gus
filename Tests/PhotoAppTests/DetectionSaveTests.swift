import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// A detection's results reach the catalog in the transaction of the stack
/// that names them (issue #399, code review C1): never a stack naming a
/// result with no `maskRaster` row, whichever write fails and whatever write
/// comes between the landing and the stack's.
///
/// Detections run with the debug script's disc detector, so a synthetic
/// photo gives a result with one instance; the results are real
/// `MaskRaster`s and go through the editor's own landing.
@MainActor
@Suite("A detection's results are saved with the stack that names them", .timeLimit(.minutes(10)))
struct DetectionSaveTests {
    /// The landing's write fails: neither the result nor a stack naming it
    /// is stored, and the editor goes back to the saved stack. The result is
    /// kept for a later write that names it, not dropped when the landing
    /// returns. A detection whose write succeeds stores its result, and the
    /// result is then no longer waiting.
    @Test func aFailedLandingStoresNeitherTheResultNorAStackNamingIt() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            editor.maskDetector = DebugMaskDetector(mode: .disc)

            library.failWrites(count: 1)
            editor.addDetectionMask(.subject)
            await library.restored(1)
            #expect(editor.pendingDetection == nil)
            #expect(editor.adjustments.local.masks.isEmpty)
            #expect(try await library.savedAdjustments(id).local.masks.isEmpty)
            #expect(try await library.catalog.maskRasterDigests().isEmpty)
            // Not dropped when the landing returned: only a write that stored it ends its wait.
            #expect(editor.unsavedRasters.count == 1)

            editor.addDetectionMask(.subject)
            await waitUntil { editor.pendingDetection == nil }
            await library.settle()
            let named = try await library.savedAdjustments(id).local.maskRasterDigests
            #expect(named.count == 1)
            #expect(try await library.catalog.maskRasterDigests() == named)
            #expect(editor.unsavedRasters.isEmpty)
            #expect(model.failedSaveRestores == 1)
        }
    }

    /// A run of spot nudges is still waiting to be saved when a detection
    /// lands: the nudges are saved first, as their own step, and that write
    /// fails. Its stack doesn't name the result, so it doesn't carry it; the
    /// detection's stack, saved next, does. The catalog ends with a stack
    /// whose every named result is stored.
    @Test func aWaitingSpotNudgeDoesNotCarryOffTheResult() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            editor.maskDetector = DebugMaskDetector(mode: .disc)
            let spot = Spot(center: MaskPoint(x: 0.3, y: 0.3), size: 0.03, source: MaskPoint(x: 0.6, y: 0.6))
            library.inEvent { editor.changeSpots("Add Spot", phase: .committed) { $0.spots.append(spot) } }
            await library.settle()

            // A nudge shown but not saved yet, as `spot nudge … hold` leaves it
            // (no pause timer: the landing is what saves it).
            editor.selectedSpotID = spot.id
            library.inEvent {
                editor.changeSpot(spot.id, SpotText.moveSpot, phase: .changing) { $0.center = MaskPoint(x: 0.35, y: 0.3) }
            }
            editor.spotNudge = (SpotText.moveSpot, Task {})

            let failures = library.failWrites(count: 1)
            editor.addDetectionMask(.subject)
            await library.restored(1)
            #expect(failures.failedCommits == 1)

            let saved = try await library.savedAdjustments(id)
            let named = saved.local.maskRasterDigests
            #expect(named.count == 1)
            #expect(named.isSubset(of: try await library.catalog.maskRasterDigests()))
            // The window is the catalog's: the detection's stack, nudge included.
            #expect(editor.adjustments == saved)
            #expect(saved.spots.spots.first?.center == MaskPoint(x: 0.35, y: 0.3))
            #expect(editor.unsavedRasters.isEmpty)
        }
    }
}
