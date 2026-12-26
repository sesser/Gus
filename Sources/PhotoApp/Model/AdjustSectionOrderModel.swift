import Foundation
import Observation
import PhotoCore

/// The Adjust tab's section order as the app shows it (issue #436): the one
/// copy that the loupe's tab and Settings ▸ Adjust both read. It is an app
/// preference, saved when it changes, not an edit: it registers no undo step.
@MainActor
@Observable
final class AdjustSectionOrderModel {
    private(set) var order: AdjustSectionOrder
    /// Counts the times the order was replaced as a whole, not moved: Settings
    /// gives its rows new identities then.
    private(set) var replacements = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        order = AdjustSectionOrder(stored: defaults.object(forKey: AdjustSectionOrder.defaultsKey))
    }

    var sections: [AdjustTabSection] { order.sections }

    /// Whether there is a selected section that can go `offset` places.
    func canMove(_ section: AdjustTabSection?, by offset: Int) -> Bool {
        section.map { order.canMove($0, by: offset) } ?? false
    }

    func move(_ section: AdjustTabSection, by offset: Int) {
        change { $0.move(section, by: offset) }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        change { $0.move(fromOffsets: source, toOffset: destination) }
    }

    func set(_ order: AdjustSectionOrder) {
        guard order != self.order else { return }
        change { $0 = order }
        replacements += 1
    }

    /// Removes the saved order rather than saving today's default, so a later
    /// build's default reaches someone who restored.
    func restoreDefaults() {
        defaults.removeObject(forKey: AdjustSectionOrder.defaultsKey)
        guard !order.isStandard else { return }
        order = .standard
        replacements += 1
    }

    private func change(_ body: (inout AdjustSectionOrder) -> Void) {
        var changed = order
        body(&changed)
        // A move that changes nothing saves nothing.
        guard changed != order else { return }
        order = changed
        defaults.set(changed.identifiers, forKey: AdjustSectionOrder.defaultsKey)
    }
}
