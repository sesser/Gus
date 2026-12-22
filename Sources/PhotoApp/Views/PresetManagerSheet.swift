import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Lists presets by collection: rename, move, choose what they apply, export
/// and remove them; import more. A sheet on the library window; edits apply
/// at once, so it ends with Done (section 8, "Other sheets").
struct PresetManagerSheet: View {
    let model: LibraryModel
    @State private var pendingRemoval: String?
    /// A preset waiting for its deletion to be confirmed (design.md I11).
    @State private var pendingDeletion: AdjustmentPreset?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if model.presetLibrary.managerPage == .report, let report = model.presetLibrary.importReport {
                PresetImportReportPage(model: model, result: report)
            } else {
                presets
            }
        }
        .frame(width: 560, height: 480)
        // The sheet opens on its presets next time, unless an import asks for the report.
        .onDisappear { model.presetLibrary.managerPage = .list }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.presetLibrary.presets.isEmpty {
                ContentUnavailableView("No Presets", systemImage: "slider.horizontal.3",
                                       description: Text("Save a photo's adjustments as a preset, or import presets (.\(PresetFile.fileExtension), .lrtemplate, .xmp, .dng or .lnpc)."))
            } else {
                List {
                    ForEach(model.presetLibrary.collections) { collection in
                        Section {
                            ForEach(collection.presets) { preset in
                                PresetRow(model: model, preset: preset) { pendingDeletion = preset }
                            }
                        } header: {
                            PresetCollectionHeader(model: model, collection: collection) {
                                pendingRemoval = collection.name
                            }
                        }
                    }
                }
            }
            Text("Applying a preset replaces only the settings it includes.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Import…") { model.presetLibrary.chooseImport() }
                    .disabled(model.presetLibrary.isImporting)
                Button("Export All…") {
                    model.presetLibrary.exportPresets(model.presetLibrary.presets, suggestedName: String(localized: "Presets"))
                }
                .disabled(model.presetLibrary.presets.isEmpty)
                // The last pack import's report, again (design §2.5); dimmed until there is one.
                Button("Import Report") { model.presetLibrary.managerPage = .report }
                    .disabled(model.presetLibrary.importReport == nil)
                if model.presetLibrary.isImporting {
                    ProgressView()
                        .controlSize(.small)
                    Text("Importing…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .alert(String(localized: "Remove the collection \(pendingRemoval ?? "")?"),
               isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Remove", role: .destructive) {
                if let pendingRemoval { model.presetLibrary.deleteCollection(pendingRemoval) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("Its presets are removed. Photos keep the adjustments they were given.")
        }
        .alert(String(localized: "Delete the preset “\(pendingDeletion?.name ?? "")”?",
                      comment: "Alert before deleting an adjustment or metadata preset; its name"),
               isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })) {
            Button("Delete", role: .destructive) {
                if let pendingDeletion { model.presetLibrary.delete(pendingDeletion) }
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Photos it was applied to keep their adjustments.", comment: "Delete adjustment preset alert")
        }
    }
}

/// A collection's name (editable), with Export and Remove.
private struct PresetCollectionHeader: View {
    let model: LibraryModel
    let collection: AdjustmentPresetCollection
    let remove: () -> Void
    @State private var name = ""

    var body: some View {
        HStack {
            if collection.name.isEmpty {
                Text("No Collection")
                    .font(.headline)
            } else {
                TextField("Collection name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .onSubmit { model.presetLibrary.renameCollection(collection.name, to: name) }
            }
            Spacer()
            Button {
                model.presetLibrary.exportPresets(collection.presets, suggestedName: collection.name.isEmpty
                                              ? String(localized: "Presets") : collection.name)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
            .help("Export this collection as one preset file")
            if !collection.name.isEmpty {
                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove this collection and its presets")
            }
        }
        .onAppear { name = collection.name }
        .onChange(of: collection.name) { name = collection.name }
        // A rename that couldn't be saved: the saved name again.
        .onChange(of: model.failedSaveRestores) { name = collection.name }
    }
}

/// A preset's name (editable) and what it applies, with a menu of changes.
private struct PresetRow: View {
    let model: LibraryModel
    let preset: AdjustmentPreset
    /// Asks before deleting (the sheet's alert).
    let onDelete: () -> Void
    @State private var name = ""

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Preset name", text: $name)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        var renamed = preset
                        renamed.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        model.presetLibrary.update(renamed)
                    }
                Text(PresetText.groups(preset))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Menu {
                Menu("Include") {
                    ForEach(Adjustments.Group.presetGroups, id: \.self) { group in
                        Toggle(AdjustText.title(group), isOn: Binding(
                            get: { preset.groups.contains(group) },
                            set: { isOn in
                                var changed = preset
                                if isOn { changed.groups.insert(group) } else { changed.groups.remove(group) }
                                model.presetLibrary.update(changed)
                            }))
                    }
                }
                Menu("Move To") {
                    Button("No Collection") { move(to: "") }
                        .disabled(preset.collection.isEmpty)
                    ForEach(model.presetLibrary.collectionNames, id: \.self) { collection in
                        Button(collection) { move(to: collection) }
                            .disabled(collection == preset.collection)
                    }
                    Divider()
                    Button("New Collection…") {
                        Task { if let collection = await Self.askForCollectionName() { move(to: collection) } }
                    }
                }
                Divider()
                Button("Export…") { model.presetLibrary.exportPresets([preset], suggestedName: preset.name) }
                Button("Delete…", role: .destructive) { onDelete() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change, export or delete this preset")
        }
        .onAppear { name = preset.name }
        .onChange(of: preset.name) { name = preset.name }
        // A rename that couldn't be saved: the saved name again.
        .onChange(of: model.failedSaveRestores) { name = preset.name }
    }

    private func move(to collection: String) {
        var moved = preset
        moved.collection = collection
        model.presetLibrary.update(moved)
    }

    @MainActor
    static func askForCollectionName() async -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "New Collection")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = String(localized: "Collection name")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Move"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        guard await WindowModal.run(alert) == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
