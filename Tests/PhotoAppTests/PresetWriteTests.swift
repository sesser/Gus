@testable import PhotoApp
import PhotoCore
import Testing

/// The preset manager's changes go through the window's write chain (issue
/// #401, part 5): in the order they were made, and a failed one is said.
@MainActor
@Suite("Preset changes are saved in order, and a failure is said", .timeLimit(.minutes(2)))
struct PresetWriteTests {
    enum Change: CaseIterable {
        case update, delete, renameCollection, deleteCollection

        @MainActor
        func make(_ presets: PresetLibraryModel, _ preset: AdjustmentPreset) {
            switch self {
            case .update:
                var renamed = preset
                renamed.name = "Renamed"
                presets.update(renamed)
            case .delete: presets.delete(preset)
            case .renameCollection: presets.renameCollection("Pack", to: "Other")
            case .deleteCollection: presets.deleteCollection("Pack")
            }
        }

        /// What the list holds once saved: "collection/name".
        var saved: [String] {
            switch self {
            case .update: ["Pack/Renamed"]
            case .delete, .deleteCollection: []
            case .renameCollection: ["Other/Bright"]
            }
        }
    }

    static func names(_ presets: [AdjustmentPreset]) -> [String] { presets.map { "\($0.collection)/\($0.name)" } }

    /// The library with one preset, "Bright" in "Pack", listed.
    private func withPreset(_ body: (ScratchLibrary, AdjustmentPreset) async throws -> Void) async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            var values = Adjustments()
            values.exposure.ev = 1
            let preset = try await library.catalog.saveAdjustmentPreset(
                AdjustmentPreset(name: "Bright", collection: "Pack", groups: [.light], adjustments: values))
            await library.model.presetLibrary.refresh()
            #expect(Self.names(library.model.presetLibrary.presets) == ["Pack/Bright"])
            try await body(library, preset)
        }
    }

    @Test(arguments: Change.allCases)
    func aChangeWaitsForTheWritesMadeBeforeIt(_ change: Change) async throws {
        try await withPreset { library, preset throws in
            let model = library.model
            let gate = Gate()
            defer { gate.open() }
            model.persist { await gate.wait() }
            change.make(model.presetLibrary, preset)
            // Turns enough for a write beside the chain to get there first.
            for _ in 0..<20 {
                await Task.yield()
                #expect(Self.names(try await library.catalog.adjustmentPresets()) == ["Pack/Bright"])
            }
            gate.open()
            await library.settle()
            #expect(Self.names(try await library.catalog.adjustmentPresets()) == change.saved)
            await waitUntil { Self.names(model.presetLibrary.presets) == change.saved }
        }
    }

    @Test(arguments: Change.allCases)
    func aFailedChangeIsReportedAndTheListShowsWhatIsSaved(_ change: Change) async throws {
        try await withPreset { library, preset throws in
            let model = library.model
            let posts = library.activityPosts
            let failures = library.failWrites(count: 1)
            change.make(model.presetLibrary, preset)
            await library.settle()
            await pollUntil { failures.failedCommits == 1 }
            await waitUntil { library.activityPosts > posts || Task.isCancelled }
            let warning = try #require(model.activity.messages.last)
            #expect(warning.isWarning && warning.title == ActivityTitle.saveChanges)
            #expect(warning.text.hasPrefix(SaveFailureText.notSaved(count: 1) + "\n"))
            await model.presetLibrary.refresh()
            #expect(Self.names(model.presetLibrary.presets) == ["Pack/Bright"])
        }
    }
}
