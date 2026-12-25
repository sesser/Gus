import PhotoCore
import SwiftUI

/// The Settings window's panes. The window reopens on the one last shown,
/// kept under `defaultsKey`.
enum SettingsPane: String {
    case general, adjust

    static let defaultsKey = "settings.pane"
}

/// The app's Settings window.
struct SettingsView: View {
    let model: LibraryModel
    @AppStorage(SettingsPane.defaultsKey) private var pane = SettingsPane.general

    /// Both panes, so switching changes only the window's height.
    private static let width: CGFloat = 480

    var body: some View {
        TabView(selection: $pane) {
            Tab(String(localized: "General", comment: "Settings window pane"), systemImage: "gearshape",
                value: SettingsPane.general) {
                GeneralSettingsPane(model: model)
                    .frame(width: Self.width)
            }
            Tab(String(localized: "Adjust", comment: "Inspector tab with the photo's adjustments; also the Settings window pane that orders its sections"),
                systemImage: "slider.horizontal.3", value: SettingsPane.adjust) {
                AdjustSettingsPane(order: model.adjustSections)
                    .frame(width: Self.width)
            }
        }
    }
}

private struct GeneralSettingsPane: View {
    @Bindable var model: LibraryModel

    var body: some View {
        @Bindable var sidecarSync = model.sidecarSync
        Form {
            Section("Importing") {
                Toggle("Open the import window when a card is inserted", isOn: $model.opensImportOnCard)
            }
            Section("Metadata") {
                Toggle("Write XMP sidecar files when photos change", isOn: $sidecarSync.writesSidecars)
                Text("Ratings, labels, keywords and copyright go into an .xmp file next to each original, so other apps can read them. Originals are never changed. Sidecars another app changed are listed under Changed on Disk instead of being overwritten.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        // Check boxes, not switches (section 8 of docs/UI_REDESIGN.md, Form
        // conventions; design.md I10).
        .toggleStyle(.checkbox)
        // Its own height in the tab view: no scroll bar and no empty band.
        .fixedSize(horizontal: false, vertical: true)
    }
}
