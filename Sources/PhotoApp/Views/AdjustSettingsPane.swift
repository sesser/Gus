import PhotoCore
import SwiftUI

/// Settings ▸ Adjust (issue #436): the sections of the photo Adjust tab in
/// their order, moved by dragging or with Move Up and Move Down.
struct AdjustSettingsPane: View {
    let order: AdjustSectionOrderModel
    @State private var selection: AdjustTabSection?

    /// A list has no height of its own: this one fits every row.
    private static let rowHeight: CGFloat = 24
    /// The bordered list's edges and insets around its rows.
    private static let listInsets: CGFloat = 12
    private static let listHeight = CGFloat(AdjustTabSection.allCases.count) * rowHeight + listInsets

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Drag to set the order of the sections in the Adjust tab for photos. The order does not change how photos look.",
                 comment: "Settings ▸ Adjust, above the list of sections")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            list
                .padding(.top, 12)
            buttons
                .padding(.top, 8)
        }
        .padding(20)
        // Nothing is selected when the pane opens again.
        .onDisappear { selection = nil }
    }

    /// A row's identity. Replacing the order as a whole gives every row a new
    /// one, so the table removes and inserts them: moving many rows in one
    /// update makes AppKit log a reentrant table delegate call (to become an
    /// assert). The table itself stays, and with it the keyboard focus.
    private struct Row: Hashable {
        let section: AdjustTabSection
        let generation: Int
    }

    private var rows: [Row] {
        order.sections.map { Row(section: $0, generation: order.replacements) }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(rows, id: \.self) { row in
                Text(AdjustText.heading(row.section))
                    // The selection is the section, so it outlasts the row.
                    .tag(row.section)
            }
            .onMove { source, destination in
                // The moved row stays selected.
                selection = source.first.map { order.sections[$0] }
                order.move(fromOffsets: source, toOffset: destination)
            }
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds(.disabled)
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.defaultMinListRowHeight, Self.rowHeight)
        .frame(height: Self.listHeight)
        .accessibilityLabel(Text("Adjust tab sections", comment: "VoiceOver: the list in Settings ▸ Adjust"))
    }

    // AppKit buttons, which the debug script can click and list.
    private var buttons: some View {
        HStack(spacing: 8) {
            moveButton(String(localized: "Move Up", comment: "Mask row context menu: applied earlier; also the Settings ▸ Adjust button that moves a section up"), by: -1)
            moveButton(String(localized: "Move Down", comment: "Mask row context menu: applied later; also the Settings ▸ Adjust button that moves a section down"), by: 1)
            Spacer()
            AppKitButton(title: String(localized: "Restore Defaults", comment: "Settings ▸ Adjust button: the sections' original order"),
                         style: .regularPush, isEnabled: !order.order.isStandard) {
                order.restoreDefaults()
            }
            // SwiftUI also applies its own enabled state to the control.
            .disabled(order.order.isStandard)
        }
    }

    private func moveButton(_ title: String, by offset: Int) -> some View {
        let isEnabled = order.canMove(selection, by: offset)
        return AppKitButton(title: title, style: .regularPush, isEnabled: isEnabled) {
            if let selection { order.move(selection, by: offset) }
        }
        .disabled(!isEnabled)
    }
}
