import Foundation
@testable import PhotoApp
import PhotoCore
import SwiftUI
import Testing

/// The Adjust tab's section order in the app (issue #436): what is saved and
/// read at the next launch, Restore Defaults, the headings' names, and that a
/// move leaves the editor and Undo alone.
@MainActor
@Suite("Adjust section order model", .timeLimit(.minutes(10)))
struct AdjustSectionOrderModelTests {
    private let key = AdjustSectionOrder.defaultsKey

    private func saved(in defaults: UserDefaults) -> [String]? {
        defaults.object(forKey: key) as? [String]
    }

    /// The names PRD "Sections and default order" lists, which the tab's
    /// headings and Settings ▸ Adjust both draw.
    @Test func theSectionsAreNamedAsTheirHeadings() {
        #expect(AdjustSectionOrder.standard.sections.map(AdjustText.heading) == [
            "Presets", "Crop & Straighten", "Spots", "Light", "Tone Curve", "Color Mixer", "Black & White",
            "Color Grading", "Details", "Lens", "Masks", "Effects",
        ])
    }

    @Test func aMoveIsSavedAndReadAtTheNextLaunch() {
        let defaults = MemoryDefaults()
        let order = AdjustSectionOrderModel(defaults: defaults)
        #expect(order.sections == AdjustTabSection.allCases)
        #expect(saved(in: defaults) == nil)

        order.move(fromOffsets: [11], toOffset: 0)
        order.move(.presets, by: 1)
        #expect(saved(in: defaults) == order.order.identifiers)
        // A later launch, whatever library it opens: the preference is the app's.
        #expect(AdjustSectionOrderModel(defaults: defaults).order == order.order)
    }

    @Test func aMoveThatChangesNothingSavesNothing() {
        let defaults = MemoryDefaults()
        let order = AdjustSectionOrderModel(defaults: defaults)
        order.move(.presets, by: -1)
        order.move(fromOffsets: [3], toOffset: 4)
        order.set(.standard)
        #expect(saved(in: defaults) == nil)
    }

    /// Settings builds its list anew only when the order is replaced as a whole.
    @Test func onlyAReplacedOrderCountsAsReplaced() {
        let order = AdjustSectionOrderModel(defaults: MemoryDefaults())
        order.move(fromOffsets: [11], toOffset: 0)
        order.move(.presets, by: 1)
        #expect(order.replacements == 0)
        order.restoreDefaults()
        #expect(order.replacements == 1)
        order.restoreDefaults()
        order.set(.standard)
        #expect(order.replacements == 1)
        order.set(AdjustSectionOrder(saved: ["effects", "presets"]))
        #expect(order.replacements == 2)
    }

    @Test func restoreDefaultsRemovesTheSavedOrderAndNothingElse() {
        let defaults = MemoryDefaults()
        defaults.set("adjust", forKey: SettingsPane.defaultsKey)
        defaults.set(true, forKey: CropSection.key)
        let order = AdjustSectionOrderModel(defaults: defaults)
        order.move(fromOffsets: [11], toOffset: 0)

        order.restoreDefaults()
        #expect(order.order == .standard)
        #expect(defaults.object(forKey: key) == nil)
        #expect(AdjustSectionOrderModel(defaults: defaults).order == .standard)
        #expect(defaults.string(forKey: SettingsPane.defaultsKey) == "adjust")
        #expect(defaults.bool(forKey: CropSection.key))
    }

    @Test func anUnreadableSavedValueGivesTheDefaultOrder() {
        let defaults = MemoryDefaults()
        defaults.set("effects", forKey: key)
        #expect(AdjustSectionOrderModel(defaults: defaults).order == .standard)
    }

    @Test func nothingSelectedCannotMove() {
        let order = AdjustSectionOrderModel(defaults: MemoryDefaults())
        #expect(!order.canMove(nil, by: -1))
        #expect(!order.canMove(nil, by: 1))
        #expect(order.canMove(.crop, by: -1))
    }

    /// PhotoCore's move, which has no SwiftUI, against the list's own for every
    /// single row and place.
    @Test func aDragMovesAsSwiftUIMovesAnArray() {
        let count = AdjustTabSection.allCases.count
        for source in 0..<count {
            for destination in 0...count {
                var expected = AdjustTabSection.allCases
                expected.move(fromOffsets: [source], toOffset: destination)
                var order = AdjustSectionOrder.standard
                order.move(fromOffsets: [source], toOffset: destination)
                #expect(order.sections == expected, "row \(source) to \(destination)")
            }
        }
    }

    /// PRD AC3: the order is layout. With an adjusted photo and a crop in use,
    /// a move changes no value, registers no undo step, writes nothing to the
    /// catalog and leaves the crop session as it was.
    @Test func aMoveLeavesTheEditTheUndoHistoryAndTheCropAlone() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            _ = try await library.open("A.JPG")
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.5 } }
            await library.settle()
            editor.beginCrop()
            await waitUntil { editor.cropSession != nil }
            let session = editor.cropSession
            let adjustments = editor.adjustments
            let registrations = library.undoManager.registrations
            let queued = model.writes.queuedCount

            model.adjustSections.move(fromOffsets: [11], toOffset: 0)
            model.adjustSections.move(.presets, by: 1)
            model.adjustSections.restoreDefaults()
            model.adjustSections.move(.crop, by: 1)

            #expect(editor.cropSession == session)
            #expect(editor.adjustments == adjustments)
            #expect(model.undoManager.undoActionName == "Exposure")
            #expect(!model.undoManager.canRedo)
            #expect(library.undoManager.registrations == registrations)
            #expect(model.writes.queuedCount == queued)
        }
    }
}
