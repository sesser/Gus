import Foundation
import GRDB
@testable import PhotoApp
import PhotoCore
import Testing

// What the History panel, the preset library and the loupe's display state
// do for the library window (issue #404, part 2, L-T1 to L-T3). Written
// against `LibraryModel` before that state moved into models of its own,
// and kept as the move's safety net.

/// L-T1. The History panel: a write's entry reaches the list, View ▸ Show
/// History, and a revert from the list as one undo step.
@MainActor
@Suite("The History panel", .timeLimit(.minutes(10)))
struct HistoryPanelTests {
    @Test func anEditIsListedAndARevertIsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let a = try await library.open("A.JPG")
            model.mode = .loupe

            let first = model.history.revision
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.3 } }
            await library.settle()
            #expect(model.history.revision > first)
            library.inEvent { editor.change("Contrast", phase: .committed) { $0.tone.contrast = 20 } }
            await library.settle()
            await model.history.load(forVersion: a)
            #expect(model.history.list.versionID == a)
            #expect(!model.history.list.failed)
            #expect(model.history.list.entries.prefix(2).map(\.label) == ["Contrast", "Exposure"])
            #expect(model.history.state == .entries(model.history.list.entries.count))

            // Back to the state the Exposure entry recorded: one step, one new entry.
            let entry = try #require(model.history.list.entries.dropFirst().first)
            let registered = library.undoManager.registrations
            let second = model.history.revision
            model.revertHistory(to: entry)
            await pollUntil { library.undoManager.registrations > registered }
            await library.settle()
            #expect(library.undoManager.registrations == registered + 1)
            #expect(model.undoManager.undoActionName == HistoryText.revert(toLabel: "Exposure"))
            #expect(model.history.revision > second)
            let reverted = try await library.savedAdjustments(a)
            #expect(reverted.exposure.ev == 0.3 && reverted.tone.contrast == 0)
            await model.history.load(forVersion: a)
            #expect(model.history.list.entries.first?.label == HistoryText.revert(toLabel: "Exposure"))

            library.undo()
            await library.settle()
            #expect(try await library.savedAdjustments(a).tone.contrast == 20)
        }
    }

    /// Show expands the panel, brings the inspector back and asks for the
    /// keyboard; Hide collapses it and gives the keyboard back. Only in the
    /// loupe.
    @Test func showAndHideHistory() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let a = try await library.open("A.JPG")
            library.inEvent { model.editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.3 } }
            await library.settle()
            await model.history.load(forVersion: a)
            model.showsInspector = false
            model.history.isExpanded = false

            #expect(!model.history.canShow)
            model.history.toggle()
            #expect(!model.history.isExpanded && !model.showsInspector)

            model.mode = .loupe
            #expect(model.history.canShow)
            model.history.toggle()
            #expect(model.history.isExpanded && model.showsInspector && model.history.isOpen)
            #expect(model.history.wantsKeyboard == model.history.state.canTakeKeyboard)
            #expect(model.history.wantsKeyboard)

            model.history.toggle()
            #expect(!model.history.isExpanded && !model.history.isOpen)
            #expect(model.showsInspector)
            #expect(!model.history.wantsKeyboard)
        }
    }

    /// Issue #415: the list follows edits, undo and a move to another photo
    /// on its own, with no panel on screen. Nothing here shows a window or
    /// asks for a read, so only the model reloading by itself passes: before
    /// the fix, the panel's view did, and in a hidden inspector it missed
    /// edits; the unfixed model fails at the suite's ten-minute limit. A
    /// one-minute limit of its own ran out on CI (run 50332201131) while
    /// photo B was still opening; this suite's other tests took 121 to 125 s
    /// there, and about 0.1 s here (issue #410).
    @Test func theListFollowsEditsWithNoPanelOnScreen() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            model.showsInspector = false
            let a = try await library.open("A.JPG")
            model.mode = .loupe
            @MainActor func labels(_ version: Int64) -> [String]? {
                model.history.list.versionID == version ? model.history.list.entries.map(\.label) : nil
            }

            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.3 } }
            await library.settle()
            library.inEvent { editor.change("Contrast", phase: .committed) { $0.tone.contrast = 20 } }
            await library.settle()
            await waitUntil { labels(a)?.prefix(2) == ["Contrast", "Exposure"] }
            #expect(model.history.state == .entries(model.history.list.entries.count))

            library.undo()
            await library.settle()
            await waitUntil { labels(a)?.first == HistoryText.undone("Contrast") }

            // Another photo: its own list, then its edits. The read for A is
            // cancelled, so it can't land after B's and leave A's list (code review C1).
            let readForA = try #require(model.history.reading)
            let b = try await library.open("B.JPG")
            await waitUntil { labels(b) != nil }
            #expect(readForA.isCancelled)
            #expect(labels(b)?.contains("Exposure") == false)
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = -0.5 } }
            await library.settle()
            library.inEvent { editor.change("Saturation", phase: .committed) { $0.presence.saturation = 10 } }
            await library.settle()
            await waitUntil { labels(b)?.prefix(2) == ["Saturation", "Exposure"] }

            // Out of the loupe the panel is gone; a change made in the grid is
            // listed once back in the loupe (code review C2).
            model.mode = .grid
            #expect(model.history.state == .absent)
            library.inEvent {
                model.changeAdjustments(ofVersions: [b], actionName: "Vibrance") { values in
                    var values = values
                    values.presence.vibrance = 15
                    return values
                }
            }
            await library.settle()
            model.mode = .loupe
            await waitUntil { labels(b)?.prefix(3) == ["Vibrance", "Saturation", "Exposure"] }
            #expect(model.history.state == .entries(model.history.list.entries.count))
        }
    }

    /// A list belongs to the photo it was read for. A failed read leaves the
    /// list empty and marked failed, and the panel says so; a later read
    /// replaces it. The read fails for real: the scratch catalog's history
    /// table is renamed away, so SQLite answers "no such table".
    @Test func aListIsKeptForThePhotoItWasReadFor() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let a = try await library.open("A.JPG")
            model.mode = .loupe
            library.inEvent { model.editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.3 } }
            await library.settle()
            let b = try library.item("B.JPG").versionID
            await model.history.load(forVersion: a)
            #expect(model.history.list.versionID == a && model.history.list.entries.count == 1)
            #expect(!model.history.list.failed)
            #expect(model.history.state == .entries(1))

            try library.catalog.database.write { try $0.execute(sql: "ALTER TABLE editHistory RENAME TO editHistoryAway") }
            await model.history.load(forVersion: a)
            #expect(model.history.list.versionID == a && model.history.list.entries.isEmpty)
            #expect(model.history.list.failed)
            #expect(model.history.state == .unavailable(.failed))

            try library.catalog.database.write { try $0.execute(sql: "ALTER TABLE editHistoryAway RENAME TO editHistory") }
            await model.history.load(forVersion: a)
            #expect(model.history.list.entries.count == 1 && !model.history.list.failed)
            await model.history.load(forVersion: b)
            #expect(model.history.list.versionID == b && model.history.list.entries.isEmpty)
            #expect(!model.history.list.failed)
        }
    }
}

/// L-T2. The preset library: saving, importing (an alert for preset files,
/// the manager's report for packs, waiting for another sheet), the manager's
/// edits, and applying a preset as one undo step.
@MainActor
@Suite("The preset library", .timeLimit(.minutes(10)))
struct PresetLibraryTests {
    /// A preset file: its presets are listed and an alert says what came in.
    @Test func importingAPresetFileListsItAndShowsTheSummary() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let url = library.root.appending(path: "Warm.\(PresetFile.fileExtension)")
            try model.presetLibrary.write([Self.preset("Warm", in: "Mine")], to: url)

            let result = await model.presetLibrary.importPresets([url])
            #expect(result?.imported.map(\.name) == ["Warm"])
            #expect(model.presetLibrary.presets.map(\.name) == ["Warm"])
            #expect(model.presetLibrary.collectionNames == ["Mine"])
            #expect(model.presetImportSummary?.title == PresetLibraryTests.summaryTitle(count: 1))
            #expect(model.presetLibrary.importReport == nil)
            #expect(model.presetLibrary.managerPage == .list)
            #expect(!model.showsPresetSheet)
            #expect(!model.presetLibrary.isImporting)
        }
    }

    /// A pack (here one that can't be read): the manager opens on its
    /// Import Report page.
    @Test func importingAPackOpensTheReport() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let url = library.root.appending(path: "Broken.lnpc")
            try Data("just text".utf8).write(to: url)

            let result = await model.presetLibrary.importPresets([url])
            #expect(result?.includesPacks == true)
            #expect(model.presetLibrary.importReport?.includesPacks == true)
            #expect(model.presetLibrary.managerPage == .report)
            #expect(model.showsPresetSheet)
            #expect(!model.presetSheetWaits)
            #expect(model.presetImportSummary == nil)
        }
    }

    /// With the Export sheet up the report waits instead of opening. (Its
    /// opening once the sheet has closed, `modalDidClose`, is not run here:
    /// it reads `NSApp`, which a test process without an application lacks.)
    @Test func aPackReportWaitsForTheExportSheet() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let url = library.root.appending(path: "Broken.lnpc")
            try Data("just text".utf8).write(to: url)
            model.showsExportSheet = true

            await model.presetLibrary.importPresets([url])
            #expect(model.presetSheetWaits)
            #expect(!model.showsPresetSheet)
            #expect(model.presetLibrary.importReport?.includesPacks == true)
            #expect(model.presetLibrary.managerPage == .report)
        }
    }

    /// Imports without a summary (the debug script's, the Finder's second
    /// file) neither open the manager nor show an alert.
    @Test func anImportWithoutSummaryShowsNothing() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let pack = library.root.appending(path: "Broken.lnpc")
            try Data("just text".utf8).write(to: pack)
            await model.presetLibrary.importPresets([pack], showsSummary: false)
            #expect(model.presetLibrary.importReport?.includesPacks == true)
            #expect(model.presetLibrary.managerPage == .list)
            #expect(!model.showsPresetSheet && !model.presetSheetWaits)
            #expect(model.presetImportSummary == nil)
        }
    }

    /// Save Adjustments as Preset from the grid, then the manager's edits:
    /// rename a preset, rename and delete a collection, delete a preset.
    @Test func savingAndManagingPresets() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let a = try await library.open("A.JPG")
            library.inEvent { model.editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.4 } }
            await library.settle()
            model.editor.follow(nil)
            #expect(model.canSaveAdjustmentPreset)

            model.presetLibrary.save(named: "  Bright ", collection: "Mine")
            await waitUntil { !model.presetLibrary.presets.isEmpty }
            let saved = try #require(model.presetLibrary.presets.first)
            #expect(saved.name == "Bright" && saved.collection == "Mine")
            #expect(saved.adjustments.exposure.ev == 0.4)
            #expect(saved.groups == (try await library.savedAdjustments(a)).modifiedGroups)

            var renamed = saved
            renamed.name = "Brighter"
            model.presetLibrary.update(renamed)
            await waitUntil { model.presetLibrary.presets.first?.name == "Brighter" }

            model.presetLibrary.renameCollection("Mine", to: " Ours ")
            await waitUntil { model.presetLibrary.presets.first?.collection == "Ours" }
            #expect(model.presetLibrary.collectionNames == ["Ours"])

            model.presetLibrary.save(named: "Other", collection: "")
            await waitUntil { model.presetLibrary.presets.count == 2 }
            model.presetLibrary.deleteCollection("Ours")
            await waitUntil { model.presetLibrary.presets.count == 1 }
            #expect(model.presetLibrary.presets.map(\.name) == ["Other"])

            model.presetLibrary.delete(try #require(model.presetLibrary.presets.first))
            await waitUntil { model.presetLibrary.presets.isEmpty }
        }
    }

    /// Applying a preset to the selection is one undo step named for it.
    @Test func applyingAPresetIsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let a = try library.item("A.JPG").versionID
            let preset = Self.preset("Warm", in: "")
            library.inEvent { model.applyAdjustmentPreset(preset) }
            await library.settle()
            #expect(try await library.savedAdjustments(a).exposure.ev == 0.5)
            #expect(model.undoManager.undoActionName == "Apply Preset Warm")
            library.undo()
            await library.settle()
            #expect(try await library.savedAdjustments(a) == Adjustments())
        }
    }

    static func preset(_ name: String, in collection: String) -> AdjustmentPreset {
        var values = Adjustments()
        values.exposure.ev = 0.5
        return AdjustmentPreset(name: name, collection: collection, groups: values.modifiedGroups, adjustments: values)
    }

    static func summaryTitle(count: Int) -> String {
        PresetLibraryModel.summary(of: PresetImport.Result(imported: Array(repeating: preset("x", in: ""), count: count),
                                                     unsupported: [:], failures: [], addedTables: 0)).title
    }
}

/// L-T3. The loupe's display state: what is known of files' gain maps, and
/// the comparison panes' HDR state, which ends with the comparison.
@MainActor
@Suite("The loupe's display state", .timeLimit(.minutes(10)))
struct LoupeDisplayTests {
    /// Unknown until noted (the editor notes each file it opens), then as
    /// noted; `knowsGainMap` only for a known one.
    @Test func gainMapsAreKnownOnceNoted() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let b = try library.item("B.JPG")
            #expect(model.loupeDisplay.gainMapKnown(b) == nil)
            #expect(!model.loupeDisplay.knowsGainMap(b))
            model.loupeDisplay.noteGainMap(true, for: b)
            #expect(model.loupeDisplay.gainMapKnown(b) == true)
            #expect(model.loupeDisplay.knowsGainMap(b))
            model.loupeDisplay.noteGainMap(false, for: b)
            #expect(model.loupeDisplay.gainMapKnown(b) == false)
            #expect(!model.loupeDisplay.knowsGainMap(b))

            // Opening a photo notes its file: a plain JPEG has none.
            let a = try library.item("A.JPG")
            #expect(model.loupeDisplay.gainMapKnown(a) == nil)
            try await library.open("A.JPG")
            #expect(model.loupeDisplay.gainMapKnown(a) == false)
        }
    }

    /// Stop Comparing, the loupe closing, entering a comparison and a new
    /// photo in the active pane clear the panes' HDR headroom, badge and
    /// spinner (the histogram is left for the next frame to replace).
    @Test func theComparisonsHDRStateEndsWithIt() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")], loadsVolumes: true) { library throws in
            let model = library.model
            @MainActor func enterAB() throws {
                model.gridSelectionChanged(IndexSet([try library.index("A.JPG"), try library.index("B.JPG")]),
                                           focus: try library.index("A.JPG"))
                model.mode = .grid
                model.enterComparison()
                try #require(model.isComparing)
            }
            @MainActor func fillBothPanes() {
                for side in ComparisonSide.allCases {
                    model.loupeDisplay.comparisonHDRHeadroom[side] = 2
                    model.loupeDisplay.comparisonHDRStatus[side] = .hdr(fileHeadroom: 4, allowedNow: 2)
                    model.loupeDisplay.comparisonHDRSpinner.insert(side)
                }
                model.loupeDisplay.comparisonHDRHistogram = HDRHistogram(red: [], green: [], blue: [], luminance: [], shareAboveWhite: 0.25)
            }
            @MainActor func compareAB() throws {
                try enterAB()
                fillBothPanes()
            }
            @MainActor func expectCleared() {
                #expect(model.loupeDisplay.comparisonHDRHeadroom.isEmpty)
                #expect(model.loupeDisplay.comparisonHDRStatus.isEmpty)
                #expect(model.loupeDisplay.comparisonHDRSpinner.isEmpty)
            }

            try compareAB()
            model.stopComparing()
            expectCleared()
            #expect(model.loupeDisplay.comparisonHDRHistogram != nil)

            try compareAB()
            model.endComparison()
            expectCleared()

            // Entering clears what an earlier comparison left: checked right
            // after entering, before anything is written for the new panes.
            fillBothPanes()
            try enterAB()
            expectCleared()
            fillBothPanes()

            // A new photo in the active pane: that pane's state goes, the other's stays.
            let active = try #require(model.comparison?.active)
            _ = model.walkComparison(.next, announces: false)
            if model.comparison?.active == active, model.loupeDisplay.comparisonHDRHeadroom[active] == nil {
                #expect(model.loupeDisplay.comparisonHDRStatus[active] == nil)
                #expect(!model.loupeDisplay.comparisonHDRSpinner.contains(active))
                #expect(model.loupeDisplay.comparisonHDRHeadroom[active == .left ? .right : .left] == 2)
            } else {
                Issue.record("the active pane did not take a new photo")
            }
        }
    }
}
