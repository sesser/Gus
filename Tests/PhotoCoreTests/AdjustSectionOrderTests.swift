import Foundation
import PhotoCore
import Testing

/// The Adjust tab's section order (issue #436): the default order, the names
/// it is saved as, how a saved order is read (PRD R7, AC7) and how one moves.
@Suite("Adjust section order")
struct AdjustSectionOrderTests {
    private typealias Section = AdjustTabSection

    private static let standard = ["presets", "crop", "spots", "develop", "tone", "colorMixer", "blackAndWhite",
                                   "colorGrading", "details", "lens", "masks", "effects"]

    /// The default order without the named sections.
    private static func standard(without names: Set<String>) -> [String] {
        standard.filter { !names.contains($0) }
    }

    /// Saved names are never renamed: a saved order would lose its place.
    @Test func theDefaultOrderAndItsSavedNames() {
        #expect(AdjustSectionOrder.standard.identifiers == Self.standard)
        #expect(AdjustSectionOrder.standard.isStandard)
        #expect(AdjustSectionOrder(saved: []).isStandard)
        #expect(AdjustSectionOrder.defaultsKey == "adjust.sectionOrder")
    }

    @Test func aSavedOrderIsKept() {
        let saved = Array(Self.standard.reversed())
        let order = AdjustSectionOrder(saved: saved)
        #expect(order.identifiers == saved)
        #expect(!order.isStandard)
        #expect(AdjustSectionOrder(stored: order.identifiers) == order)
    }

    @Test func aMissingSectionGoesAfterTheOneBeforeItInTheDefaultOrder() {
        // Color Mixer is missing from an order with Effects first and Tone Curve last.
        var saved = Self.standard(without: ["colorMixer", "tone", "effects"])
        saved.insert("effects", at: 0)
        saved.append("tone")
        let order = AdjustSectionOrder(saved: saved)
        #expect(order.identifiers == saved + ["colorMixer"])
    }

    @Test func aMissingSectionInTheMiddle() {
        let order = AdjustSectionOrder(saved: ["effects"] + Self.standard(without: ["effects", "details"]))
        #expect(order.identifiers == ["effects", "presets", "crop", "spots", "develop", "tone", "colorMixer",
                                      "blackAndWhite", "colorGrading", "details", "lens", "masks"])
    }

    @Test func aMissingFirstSectionGoesFirst() {
        let saved = ["effects"] + Self.standard(without: ["effects", "presets"])
        #expect(AdjustSectionOrder(saved: saved).identifiers == ["presets"] + saved)
    }

    /// Each follows the one before it, which was itself just placed: Presets
    /// first, Crop after it, and the rest after Spots, which was saved.
    @Test func severalMissingSectionsInARowKeepTheirOrder() {
        let order = AdjustSectionOrder(saved: ["effects", "spots"])
        #expect(order.identifiers == ["presets", "crop", "effects", "spots", "develop", "tone", "colorMixer",
                                      "blackAndWhite", "colorGrading", "details", "lens", "masks"])
    }

    @Test func anUnknownEntryIsIgnored() {
        let saved = ["effects", "curvesFromALaterBuild", ""] + Self.standard(without: ["effects"])
        #expect(AdjustSectionOrder(saved: saved).identifiers == ["effects"] + Self.standard(without: ["effects"]))
    }

    @Test func aRepeatedEntryCountsOnceAtItsFirstPlace() {
        let saved = ["masks"] + Self.standard + ["presets", "masks"]
        #expect(AdjustSectionOrder(saved: saved).identifiers == ["masks"] + Self.standard(without: ["masks"]))
    }

    @Test func anUnreadableValueGivesTheDefaultOrder() {
        let values: [Any?] = [nil, "effects,presets", 7, true, Data([1, 2, 3]), ["effects": 1], [1, 2],
                              ["effects", 1] as [Any]]
        for value in values {
            #expect(AdjustSectionOrder(stored: value) == .standard, "\(String(describing: value))")
        }
    }

    @Test(arguments: [[String](), ["effects"], ["lens", "lens", "no such section"], ["masks", "crop"]])
    func whateverWasSavedEverySectionIsThereOnce(saved: [String]) {
        let sections = AdjustSectionOrder(saved: saved).sections
        #expect(sections.count == Section.allCases.count)
        #expect(Set(sections) == Set(Section.allCases))
    }

    @Test func aSectionMovesOnePlace() {
        var order = AdjustSectionOrder.standard
        #expect(!order.canMove(.presets, by: -1))
        #expect(order.canMove(.presets, by: 1))
        #expect(order.canMove(.effects, by: -1))
        #expect(!order.canMove(.effects, by: 1))

        order.move(.presets, by: 1)
        #expect(Array(order.identifiers.prefix(3)) == ["crop", "presets", "spots"])
        order.move(.presets, by: -1)
        #expect(order == .standard)
        order.move(.presets, by: -1)
        order.move(.effects, by: 1)
        #expect(order == .standard)
    }

    @Test func aDragMovesRowsBeforeTheDestination() {
        var order = AdjustSectionOrder.standard
        // The last row to the top (AC2).
        order.move(fromOffsets: [11], toOffset: 0)
        #expect(order.identifiers == ["effects"] + Self.standard(without: ["effects"]))
        // The second row, Presets, to the end.
        order.move(fromOffsets: [1], toOffset: 12)
        #expect(order.identifiers == ["effects"] + Self.standard(without: ["effects", "presets"]) + ["presets"])
        // Two rows that are apart, to before the fourth.
        order = .standard
        order.move(fromOffsets: [0, 5], toOffset: 3)
        #expect(Array(order.identifiers.prefix(6)) == ["crop", "spots", "presets", "colorMixer", "develop", "tone"])
    }
}
