import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// What leaving a photo does to the editor (issue #404, E0): the saves a
/// visit owes the photo it is on, the preferences and facts that outlive it,
/// and the state that must not reach the next photo. Written against the
/// editor before its state was split into a visit object, and kept as the
/// split's safety net. (Live mode and the render in flight are
/// `EditorLiveModeLeakTests`; a crop and a selected mask are
/// `AdjustmentEditorTests`.)
@MainActor
@Suite("Leaving a photo in the editor", .timeLimit(.minutes(10)))
struct EditorVisitTests {
    /// E-T1. A run of spot nudges still waiting to be saved when the photo
    /// is left is saved to that photo, as one undo step "Move Spot"; the next
    /// photo is unchanged and starts with Edit Spots off.
    @Test func aWaitingSpotNudgeIsSavedToThePhotoLeft() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try await library.open("A.JPG")
            let spot = Spot(center: MaskPoint(x: 0.3, y: 0.3), size: 0.03, source: MaskPoint(x: 0.6, y: 0.6))
            library.inEvent { editor.changeSpots("Add Spot", phase: .committed) { $0.spots.append(spot) } }
            await library.settle()
            editor.setEditingSpots(true)
            #expect(editor.isEditingSpots)
            editor.selectedSpotID = spot.id
            // A nudge shown but not saved yet, as `spot nudge … hold` leaves it.
            library.inEvent {
                editor.changeSpot(spot.id, SpotText.moveSpot, phase: .changing) { $0.center = MaskPoint(x: 0.35, y: 0.3) }
            }
            editor.spotNudge = (SpotText.moveSpot, Task {})
            #expect(try await library.savedAdjustments(a).spots.spots.first?.center == spot.center)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(model.undoManager.undoActionName == SpotText.moveSpot)
            #expect(editor.spotNudge == nil)
            #expect(!editor.isEditingSpots)
            #expect(editor.selectedSpotID == nil)
            #expect(editor.adjustments == Adjustments())
            await library.settle()
            #expect(try await library.savedAdjustments(a).spots.spots.first?.center == MaskPoint(x: 0.35, y: 0.3))
            #expect(try await library.savedAdjustments(b.versionID) == Adjustments())

            // One step of its own: its undo puts the spot back where it was saved.
            library.undo()
            await library.settle()
            #expect(try await library.savedAdjustments(a).spots.spots.first?.center == spot.center)
        }
    }

    /// E-T2. Leaving during a drag (moved, not released) saves nothing and
    /// registers nothing; the next photo starts from its own stack.
    @Test func leavingDuringADragSavesNothing() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try await library.open("A.JPG")
            let queued = model.writes.queuedCount
            let registered = library.undoManager.registrations
            library.inEvent { editor.change("Exposure", phase: .changing) { $0.exposure.ev = 0.7 } }
            #expect(editor.adjustments.exposure.ev == 0.7)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(model.writes.queuedCount == queued)
            #expect(library.undoManager.registrations == registered)
            #expect(editor.adjustments == Adjustments())
            #expect(editor.savedAdjustments == Adjustments())
            await library.settle()
            #expect(try await library.savedAdjustments(a) == Adjustments())
            await waitUntil { editor.state == .ready }
            #expect(editor.adjustments == Adjustments())
            #expect(!model.undoManager.canUndo)
        }
    }

    /// E-T3. The sharpening map shown over the mask overlay: leaving ends the
    /// map and brings the overlay back (its preference), with no live mode
    /// or render left for the next photo.
    @Test func leavingWithTheMapShownBringsTheOverlayBack() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            editor.showsMaskOverlay = true
            editor.showSharpeningMap()
            #expect(editor.showsSharpeningMap)
            #expect(!editor.showsMaskOverlay)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(!editor.showsSharpeningMap)
            #expect(editor.shownSharpeningMap == nil)
            #expect(editor.showsMaskOverlay)
            #expect(!editor.showsLive)
            #expect(!editor.debugHasPendingRender)
            #expect(!editor.holdsFullResolutionMap)
        }
    }

    /// E-T4. Leaving during the overlay's flash (a detection just landed on a
    /// mask with the overlay off) ends the flash: the overlay is off on the
    /// next photo.
    @Test func leavingDuringAnOverlayFlashLeavesTheOverlayOff() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            let mask = try #require(editor.selectedMaskID)
            #expect(!editor.showsMaskOverlay)
            editor.flashOverlay(on: mask)
            #expect(editor.isFlashingOverlay && editor.showsMaskOverlay)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(!editor.isFlashingOverlay)
            #expect(!editor.showsMaskOverlay)
            #expect(!editor.showsLive)
            #expect(!editor.debugHasPendingRender)
        }
    }

    /// E-T7. Leaving while Auto Tone measures: the measuring state goes at
    /// once, and nothing is applied to either photo afterwards. (The task is
    /// cancelled and checks the photo; this guards the visible result, it
    /// does not prove the timing.)
    @Test func leavingWhileAutoToneMeasuresAppliesNothing() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try await library.open("A.JPG")
            library.inEvent { editor.autoTone() }
            #expect(editor.isMeasuring)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(!editor.isMeasuring)
            await waitUntil { editor.state == .ready }
            await pollUntil { editor.isRenderSettled }
            await library.settle()
            #expect(try await library.savedAdjustments(a) == Adjustments())
            #expect(try await library.savedAdjustments(b.versionID) == Adjustments())
            #expect(editor.adjustments == Adjustments())
            #expect(!model.undoManager.canUndo)
        }
    }

    /// E-T8. Leaving while a detection runs stops it: nothing is added to the
    /// photo left, no result is stored or kept waiting.
    @Test func leavingWhileADetectionRunsAddsNothing() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            let a = try await library.open("A.JPG")
            editor.maskDetector = DebugMaskDetector(mode: .hang)
            editor.addDetectionMask(.subject)
            #expect(editor.pendingDetection != nil)
            let detection = try #require(editor.detectionTask)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            // Stopped, not only forgotten: the detector never lands by itself.
            #expect(detection.isCancelled)
            #expect(editor.pendingDetection == nil)
            #expect(editor.unsavedRasters.isEmpty)
            #expect(editor.failedUpdates.isEmpty)
            await library.settle()
            #expect(try await library.savedAdjustments(a).local.masks.isEmpty)
            #expect(try await library.catalog.maskRasterDigests().isEmpty)
        }
    }

    /// E-T9. What outlives a photo: the Mac's unavailable requests, the next
    /// spot's and stroke's settings, the spot overlay's state, the debug
    /// script's matte states, the loupe's own settings and the detector; the
    /// frame counter never goes back (the loupe compares it with the last
    /// frame it showed).
    @Test func preferencesAndCountersOutliveThePhoto() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            editor.unavailableRequests = [.person]
            editor.brushTemplate.size = 0.07
            editor.showsSpotOverlay = false
            editor.cameraMatteOverride = [.skin: .absent]
            editor.allowsDrafts = false
            editor.loupeIsZoomed = true
            editor.spotNudgeStep = CGSize(width: 0.002, height: 0.003)
            editor.debugFailsSamplePixels = true
            editor.maskDetector = DebugMaskDetector(mode: .empty)
            let spotTemplate = editor.spotTemplate
            let revision = editor.frameRevision
            #expect(revision > 0)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(editor.unavailableRequests == [.person])
            #expect(editor.brushTemplate.size == 0.07)
            #expect(!editor.showsSpotOverlay)
            #expect(editor.cameraMatteOverride == [.skin: .absent])
            #expect(!editor.allowsDrafts)
            #expect(editor.loupeIsZoomed)
            #expect(editor.spotNudgeStep == CGSize(width: 0.002, height: 0.003))
            #expect(editor.debugFailsSamplePixels)
            #expect((editor.maskDetector as? DebugMaskDetector)?.mode == .empty)
            #expect(editor.spotTemplate == spotTemplate)
            #expect(editor.frameRevision >= revision)

            await waitUntil { editor.state == .ready }
            await waitUntil { editor.frameRevision > revision }
            #expect(editor.unavailableRequests == [.person])
        }
    }

    /// E-T10. The same photo again (its item updated, as after a save) keeps
    /// the visit: the frame, the values and the selected mask stay.
    @Test func followingTheSamePhotoKeepsTheVisit() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await library.open("A.JPG")
            await waitUntil { editor.histogram != nil }
            library.inEvent { editor.addMask(.radial) }
            let mask = try #require(editor.selectedMaskID)
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.4 } }
            await library.settle()
            await pollUntil { editor.frame?.adjustments == editor.savedAdjustments }
            let values = editor.adjustments

            let again = try library.item("A.JPG")
            library.inEvent { editor.follow(again) }
            #expect(editor.state == .ready)
            #expect(editor.selectedMaskID == mask)
            #expect(editor.adjustments == values)
            #expect(editor.savedAdjustments == values)
            #expect(editor.frame != nil)
            #expect(editor.histogram != nil)
        }
    }

    /// E-T11. A photo left with its save still queued and opened again
    /// before the save lands loads the saved value: the load reads through
    /// the write chain.
    @Test func aPhotoOpenedAgainBeforeItsSaveLandsShowsTheSave() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try library.item("A.JPG")
            try await library.open("A.JPG")
            // Holds the chain: the edit's write queues behind it.
            let gate = Gate()
            defer { gate.open() }
            model.persist { await gate.wait() }
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 1.2 } }

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            library.inEvent { editor.follow(a) }
            #expect(editor.state == .loading)
            gate.open()
            await waitUntil { editor.state != .loading }
            #expect(editor.state == .ready)
            #expect(editor.adjustments.exposure.ev == 1.2)
            #expect(editor.savedAdjustments.exposure.ev == 1.2)
            await library.settle()
            #expect(try await library.savedAdjustments(a.versionID).exposure.ev == 1.2)
        }
    }

    /// E-T12. A stack the build can't read turns editing off after a failed
    /// save (`restoreSaved`, issue #399); the next photo opens and edits
    /// normally, and the unreadable one is still refused when opened again.
    @Test func afterAnUnreadableStackTheNextPhotoEditsNormally() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try await library.open("A.JPG")
            try await library.storeStack(FailedSaveTests.newerJSON, forVersion: a)
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 1 } }
            await library.restored(1)
            #expect(editor.state == .unreadable(.newerVersion(99)))
            #expect(editor.frame == nil)
            #expect(!editor.showsLive)
            #expect(editor.adjustments == Adjustments())

            let b = try await library.open("B.JPG")
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.3 } }
            await library.settle()
            #expect(try await library.savedAdjustments(b).exposure.ev == 0.3)

            try library.select("A.JPG")
            editor.follow(try library.item("A.JPG"))
            await waitUntil { editor.state != .loading }
            #expect(editor.state == .unreadable(.newerVersion(99)))
            #expect(try await library.version(a).editStack == FailedSaveTests.newerJSON)
        }
    }

    /// E-T14. Leaving a photo deletes the cached renditions of the edits made
    /// on it in between, and keeps the saved edit's and the unedited ones.
    @Test func leavingDeletesTheRenditionsOfIntermediateEdits() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            try await library.open("A.JPG")

            @MainActor func renderSaved() async throws -> PreviewCacheKey {
                await library.settle()
                let item = try library.item("A.JPG")
                let request = try #require(model.previewRequest(for: item, tier: .preview))
                // On disk: the memory cache may already hold the editor's frame of it.
                try await model.previews.prepare(request, priority: .visible)
                #expect(model.previews.cache.contains(request.key))
                return request.key
            }
            let unedited = try await renderSaved()
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.5 } }
            let intermediate = try await renderSaved()
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 1 } }
            let last = try await renderSaved()
            #expect(Set([unedited, intermediate, last]).count == 3)

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(!model.previews.cache.contains(intermediate))
            #expect(model.previews.cache.contains(last))
            #expect(model.previews.cache.contains(unedited))
        }
    }

    /// E-T13. Every stored property of the editor itself outlives a visit and
    /// is placed there on purpose: what belongs to the photo open now goes in
    /// `PhotoVisit`, which leaving the photo replaces whole. A property added
    /// to the editor fails this until it is added to the list below, with the
    /// reason it outlives the photo.
    @Test func theEditorHoldsOnlyWhatOutlivesAVisit() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let outlives: Set<String> = [
                // Dependencies, and the visit itself.
                "library", "maskDetector", "samplePixelsEngine", "visit",
                // Which photo, and how far it has loaded.
                "state", "item", "loads",
                // Counters a stale task or the loupe compares against: never go back.
                "frameRevision", "mapRefineGeneration", "lensKernelsRevision",
                // The loupe's own settings, set by the loupe.
                "loupeViewport", "loupeIsZoomed", "allowsDrafts", "hdrDisplayHeadroom",
                // The caption spinner's clock.
                "lastInputDate",
                // Preferences and the next tool's settings.
                "showsMaskOverlay", "showsSpotOverlay", "spotTemplate", "brushTemplate", "spotNudgeStep",
                // What this Mac can't detect, and detection results by content hash.
                "unavailableRequests", "detectionResults", "detectionResultLoads",
                // A crop asked for from the grid, before its photo is ready (F5).
                "cropsWhenReady",
                // The lens frame question, which blocks every change while it is up.
                "isAskingLensFrame",
                // The debug script's settings and counters.
                "cameraMatteOverride", "debugFailsSamplePixels", "debugKeptMapFrames", "debugRenderRequests",
                "debugRefinementStarts", "debugFullRenditionWaits", "frameTrace",
            ]
            let stored = Set(Mirror(reflecting: library.model.editor).children.compactMap { child -> String? in
                guard let label = child.label, label != "_$observationRegistrar" else { return nil }
                // Observed properties are stored as `_name`, lazy ones under a prefix.
                if label.hasPrefix("$__lazy_storage_$_") { return String(label.dropFirst("$__lazy_storage_$_".count)) }
                return label.hasPrefix("_") ? String(label.dropFirst()) : label
            })
            #expect(stored.subtracting(outlives).sorted() == [], "per-photo state belongs in PhotoVisit")
            #expect(outlives.subtracting(stored).sorted() == [], "no longer stored on the editor: drop it from the list")
        }
    }

    /// E-T15. `cancelAll` stops every task and render token the visit holds
    /// (R5, F2, F3). The visit's own properties are read back by reflection,
    /// and any whose type names a `Task` or a `RenderCancellation` (alone, in
    /// an optional, a tuple or a collection) must be one this test handles:
    /// a task or token added to `PhotoVisit` fails this until the test sets
    /// it and `cancelAll` cancels it. Not seen: one held inside another type
    /// whose name doesn't say so (a struct or class with a task field).
    @Test func endingAVisitCancelsEveryTaskAndToken() async throws {
        let visit = PhotoVisit()
        // Run until cancelled; a cancelled sleep ends at once.
        func task() -> Task<Void, Never> { Task { try? await Task.sleep(for: .seconds(3600)) } }
        visit.loadTask = task()
        visit.renderTask = task()
        visit.refineTask = task()
        visit.prefillTask = task()
        visit.regionPrepareTask = task()
        visit.sharpWaitTask = task()
        visit.hoverAlignmentTask = task()
        visit.cropImageTask = task()
        visit.detectionTask = task()
        visit.overlayFlashTask = task()
        visit.cameraMatteTask = task()
        visit.spotPlacementTask = task()
        visit.spotSourceTask = task()
        visit.mapRefineTask = task()
        visit.fringePickTask = task()
        visit.swatchTask = task()
        visit.alignmentTask = task()
        visit.autoMeasureTask = task()
        visit.machineLearningSpinnerTask = task()
        visit.samplePixelsTask = Task { try? await Task.sleep(for: .seconds(3600)); return nil }
        let nudge = task()
        visit.spotNudge = (SpotText.moveSpot, nudge)
        let pending = RenderCancellation()
        visit.pendingRender = (Adjustments(), false, pending)
        visit.refinement = RenderCancellation()
        visit.prefill = RenderCancellation()
        visit.regionPrepareCancellation = RenderCancellation()
        visit.mapRefinement = RenderCancellation()

        visit.cancelAll()

        var checked: Set<String> = []
        for child in Mirror(reflecting: visit).children {
            // Observed properties are stored as `_name`.
            let name = child.label.map { $0.hasPrefix("_") ? String($0.dropFirst()) : $0 } ?? "?"
            let type = type(of: child.value)
            if type == Optional<Task<Void, Never>>.self {
                let task = child.value as? Task<Void, Never>
                #expect(task != nil, "\(name): a task this test does not set")
                #expect(task?.isCancelled == true, "\(name) is not cancelled")
            } else if type == Optional<Task<FringeSamplePixels?, Never>>.self {
                let task = child.value as? Task<FringeSamplePixels?, Never>
                #expect(task != nil, "\(name): a task this test does not set")
                #expect(task?.isCancelled == true, "\(name) is not cancelled")
            } else if type == Optional<RenderCancellation>.self {
                let token = child.value as? RenderCancellation
                #expect(token != nil, "\(name): a token this test does not set")
                #expect(token?.isCancelled == true, "\(name) is not cancelled")
            } else if name == "spotNudge" {
                let task = visit.spotNudge?.task
                #expect(task == nudge, "spotNudge: a task this test does not set")
                #expect(task?.isCancelled == true, "spotNudge's task is not cancelled")
            } else if name == "pendingRender" {
                let token = visit.pendingRender?.cancellation
                #expect(token === pending, "pendingRender: a token this test does not set")
                #expect(token?.isCancelled == true, "pendingRender's token is not cancelled")
            } else {
                // Any other shape holding a task or token must be handled above, on purpose.
                let typeName = String(describing: type)
                if typeName.contains("Task<") || typeName.contains("RenderCancellation") {
                    Issue.record("\(name): \(typeName) holds a task or token this test does not handle")
                }
                continue
            }
            checked.insert(name)
        }
        #expect(checked.count == 26)
    }

    /// E-T16. A save still queued when its photo is left (here a landed
    /// detection's, behind a held chain) clears the waiting results of the
    /// visit it was made in, not the next photo's, and does not keep that
    /// visit (its render session, frames) alive while it waits.
    @Test func aQueuedSaveClearsItsOwnVisitAndDoesNotKeepIt() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            try await library.open("A.JPG")
            editor.maskDetector = DebugMaskDetector(mode: .disc)
            let gate = Gate()
            defer { gate.open() }
            model.persist { await gate.wait() }
            editor.addDetectionMask(.subject)
            await waitUntil { editor.pendingDetection == nil }
            let (digest, raster) = try #require(editor.unsavedRasters.first)
            weak let left = editor.visit

            let b = try library.item("B.JPG")
            library.inEvent { editor.follow(b) }
            #expect(left == nil, "the queued save keeps the visit it left")
            // The next photo waits for the same result (same content, same digest).
            editor.unsavedRasters[digest] = raster

            gate.open()
            await library.settle()
            #expect(try await library.catalog.maskRasterDigests() == [digest])
            #expect(editor.unsavedRasters[digest] != nil)
        }
    }
}
