import Foundation

/// The sections of the photo Adjust tab (issue #436), declared in the default
/// order. The raw values are what a chosen order is saved as, so a case is
/// never renamed.
public enum AdjustTabSection: String, CaseIterable, Identifiable, Sendable {
    case presets, crop, spots, develop, tone, colorMixer, blackAndWhite, colorGrading, details, lens, masks, effects

    public var id: Self { self }
}

/// The order the person gave the Adjust tab's sections: layout only, never the
/// order edits render in. It holds every section exactly once, whatever was
/// saved.
public struct AdjustSectionOrder: Equatable, Sendable {
    /// Where the order is kept in user defaults; nothing there is the default order.
    public static let defaultsKey = "adjust.sectionOrder"

    public static let standard = AdjustSectionOrder(saved: [])

    public private(set) var sections: [AdjustTabSection]

    /// The order a saved list of identifiers gives (PRD R7): an identifier this
    /// build doesn't have is ignored, a repeated one counts once, and a section
    /// the list lacks goes right after the one before it in the default order,
    /// or first when none is before it.
    public init(saved identifiers: [String]) {
        var seen = Set<AdjustTabSection>()
        var sections = identifiers.compactMap(AdjustTabSection.init(rawValue:)).filter { seen.insert($0).inserted }
        var previous: AdjustTabSection?
        // In default order, so the one before is in the list by now.
        for section in AdjustTabSection.allCases {
            if !seen.contains(section) {
                let place = previous.flatMap { sections.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                sections.insert(section, at: place)
            }
            previous = section
        }
        self.sections = sections
    }

    /// The order from what user defaults hold: the default order for nothing,
    /// or for a value that is not a list of strings.
    public init(stored: Any?) {
        self.init(saved: stored as? [String] ?? [])
    }

    /// What is saved.
    public var identifiers: [String] { sections.map(\.rawValue) }

    public var isStandard: Bool { self == .standard }

    /// Whether `section` has a place `offset` further down (up, when negative).
    public func canMove(_ section: AdjustTabSection, by offset: Int) -> Bool {
        guard let index = sections.firstIndex(of: section) else { return false }
        return sections.indices.contains(index + offset)
    }

    /// Moves `section` `offset` places down (up, when negative); nothing when
    /// there is no such place.
    public mutating func move(_ section: AdjustTabSection, by offset: Int) {
        guard canMove(section, by: offset), let index = sections.firstIndex(of: section) else { return }
        sections.remove(at: index)
        sections.insert(section, at: index + offset)
    }

    /// A list's drag, as SwiftUI's `onMove` reports it: the rows at `source`
    /// go before the row that was at `destination`.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moved = source.map { sections[$0] }
        let removedBefore = source.count(in: 0..<destination)
        for index in source.reversed() { sections.remove(at: index) }
        sections.insert(contentsOf: moved, at: destination - removedBefore)
    }
}
