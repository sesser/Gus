import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Exports the selected photos (section 8 of docs/UI_REDESIGN.md): a sheet
/// on the library window, which freezes what it acts on. A fixed header, one
/// scrolling form column, then Cancel and Export. The export runs after the
/// sheet closes, with progress in the toolbar's Activity item.
struct ExportSheet: View {
    let model: LibraryModel

    private var export: ExportModel { model.export }

    var body: some View {
        @Bindable var export = export
        VStack(spacing: 0) {
            ExportHeader(model: model)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            ExportForm(model: model)
            Divider()
            buttons
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
        .frame(width: 560)
        .frame(minHeight: 480, idealHeight: 640)
        .presentationSizing(.fitted)
        .alert(conflictTitle, isPresented: Binding(get: { export.conflict != nil },
                                                   set: { if !$0 { export.conflict = nil } })) {
            Button("Keep Both") { resolve(.keepBoth) }
                .keyboardShortcut(.defaultAction)
            Button("Replace", role: .destructive) { resolve(.overwrite) }
            Button("Skip Them") { resolve(.skip) }
            Button("Cancel", role: .cancel) { export.conflict = nil }
        } message: {
            Text(ExportModel.conflictMessage(count: export.conflict?.count ?? 0, masters: export.conflict?.masters ?? 0,
                                             content: export.content))
        }
    }

    private var conflictTitle: String {
        String(localized: "\(export.conflict?.count ?? 0) files already exist in “\(export.destination.lastPathComponent)”")
    }

    private func resolve(_ policy: ExportConflictPolicy) {
        export.resolveConflict(policy)
        model.showsExportSheet = false
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Spacer()
            Button("Cancel", role: .cancel) { model.showsExportSheet = false }
                .keyboardShortcut(.cancelAction)
            Button(ExportSheetText.title(export.content, count: export.versionIDs.count)) {
                Task {
                    if await export.requestExport() { model.showsExportSheet = false }
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(export.versionIDs.isEmpty || export.isExporting)
        }
    }
}

/// The first photo, how many are exported, and from where.
private struct ExportHeader: View {
    let model: LibraryModel

    var body: some View {
        let export = model.export
        HStack(spacing: 12) {
            Group {
                if let image = export.previewImage {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(nsColor: Palette.cell)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(ExportSheetText.title(export.content, count: export.versionIDs.count))
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                // Above any general issue (issue #286, design §5.1): information, or a
                // warning when Include HDR is on and the settings rule it out.
                let notice = export.hdrNotice
                if let text = HDRText.exportNotice(notice) {
                    if notice.isWarning {
                        IssueText(text: text)
                    } else {
                        InfoNotice(text: text)
                    }
                }
                // HDR videos, below the photo line, once their files are read (issue #368, R23).
                if let text = export.hdrVideoNotice {
                    InfoNotice(text: text)
                }
                if let issue = export.issue, issue.place == .general {
                    IssueText(text: issue.text)
                }
            }
            Spacer()
        }
        // Said when the line appears or its words change while the sheet is up,
        // not when it opens (design §12).
        .onChange(of: HDRText.exportNotice(export.hdrNotice)) { _, new in
            if let new { AccessibilityText.announce(new, priority: .medium) }
        }
        // Said once the videos have been read (design §8).
        .onChange(of: export.hdrVideoNotice) { _, new in
            if let new { AccessibilityText.announce(new, priority: .medium) }
        }
    }

    /// "From All Photos", and in a mixed export "From All Photos · 2 photos, 1 video".
    private var subtitle: String {
        let source = String(localized: "From \(model.title(for: model.sidebarSelection))", comment: "Export and Merge to HDR sheets: the sidebar source")
        let export = model.export
        guard export.content == .items else { return source }
        return [source, ExportSheetText.counts(photos: export.photoCount, videos: export.videoCount)]
            .joined(separator: " · ")
    }
}

/// An information line in the header: not a warning, never blocking.
private struct InfoNotice: View {
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle").accessibilityHidden(true)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

/// The sheet's words that follow what is exported (issue #368, design §8).
enum ExportSheetText {
    static func title(_ content: ExportModel.Content, count: Int) -> String {
        switch content {
        case .photos: String(localized: "Export \(count) Photos")
        case .videos: String(localized: "Export \(count) Videos", comment: "Export sheet title and button, videos only")
        case .items: String(localized: "Export \(count) Items", comment: "Export sheet title and button, photos and videos")
        }
    }

    /// "2 photos, 1 video": each count with its own plural.
    static func counts(photos: Int, videos: Int) -> String {
        [String(localized: "\(photos) photos"),
         String(localized: "\(videos) videos", comment: "Export sheet subtitle in a mixed export: how many videos, after how many photos")]
            .joined(separator: ", ")
    }
}

/// An error next to the row it concerns: a warning sign and the text.
struct IssueText: View {
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

/// A caption under the row it explains: 11 pt secondary.
struct Caption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ExportForm: View {
    let model: LibraryModel

    private var export: ExportModel { model.export }

    var body: some View {
        @Bindable var export = export
        Form {
            // Export presets are photo settings: none with videos only (design §8).
            if export.content != .videos {
                ExportPresetRow(presets: export.presets, selectedID: export.presetID, modified: export.modifiedPreset,
                                issue: export.issue?.place == .preset ? export.issue?.text : nil,
                                apply: { export.applyPreset(id: $0) }, save: { export.savePreset(named: $0) },
                                update: { export.updateSelectedPreset() }, delete: { export.deleteSelectedPreset() })
            }
            Section("Destination") {
                LabeledContent("Folder") {
                    HStack {
                        Text(export.destination.path)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .help(export.destination.path)
                        Button("Choose Folder…") { export.chooseDestination(in: NSApp.keyWindow) }
                    }
                }
                Toggle("Show in Finder when done", isOn: $export.revealsInFinder)
                    .toggleStyle(.checkbox)
                if let issue = export.issue, issue.place == .destination { IssueText(text: issue.text) }
            }
            ExportSettingsSections(editor: export.editor, offersHDR: true,
                                   watermarkIssue: export.issue?.place == .watermark ? export.issue?.text : nil,
                                   content: export.content, video: $export.video)
        }
        .formStyle(.grouped)
    }
}

enum ExportText {
    static func anchorName(_ anchor: Watermark.Anchor) -> String {
        switch anchor {
        case .topLeft: String(localized: "Top left")
        case .top: String(localized: "Top")
        case .topRight: String(localized: "Top right")
        case .left: String(localized: "Left")
        case .center: String(localized: "Center")
        case .right: String(localized: "Right")
        case .bottomLeft: String(localized: "Bottom left")
        case .bottom: String(localized: "Bottom")
        case .bottomRight: String(localized: "Bottom right")
        }
    }
}
