import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Export's File Names, File Type, Size, Metadata and Watermark sections,
/// over an `ExportSettingsEditor`: the Export sheet's form and the Publish
/// sheet's File Settings page are this one form (issue #28, design §3.6).
struct ExportSettingsSections: View {
    @Bindable var editor: ExportSettingsEditor
    /// Whether the host offers Include HDR (issue #286, design §3): Export
    /// does, the Publish sheet's File Settings page doesn't (§8). Required,
    /// so a later host has to decide.
    let offersHDR: Bool
    /// A watermark problem the host reports (Export: the missing image).
    var watermarkIssue: String?
    /// What is exported (issue #368, design §8): photos (Publish, always),
    /// videos, or both. Videos show the Video section and none of the photo
    /// sections; both prefix the photo-only headings with "Photo".
    var content: ExportModel.Content = .photos
    /// The Video section's settings; required unless `content` is photos.
    var video: Binding<VideoExportSettings>?

    var body: some View {
        let settings = $editor.settings
        namingSection(settings)
        switch content {
        case .photos:
            formatSection(settings)
            sizeSection(settings)
            metadataSection(settings)
            watermarkSection(settings)
        case .videos:
            if let video { VideoExportSection(settings: video) }
            metadataSection(settings)
        case .items:
            formatSection(settings)
            sizeSection(settings)
            metadataSection(settings)
            watermarkSection(settings)
            if let video { VideoExportSection(settings: video) }
        }
    }

    /// A photo-only heading, with "Photo" in a mixed export.
    private func photoHeading(_ plain: String, _ mixed: String) -> String {
        content == .items ? mixed : plain
    }

    private func metadataSection(_ settings: Binding<ExportSettings>) -> some View {
        Section("Metadata") {
            Picker("Include", selection: settings.metadata) {
                Text("All metadata").tag(ExportSettings.Metadata.all)
                Text("All except location").tag(ExportSettings.Metadata.noLocation)
                Text("Copyright and contact only").tag(ExportSettings.Metadata.copyright)
                Text("None").tag(ExportSettings.Metadata.none)
            }
            .pickerStyle(.radioGroup)
            Caption(text: String(localized: "Keywords and descriptions come from the library. Ratings and labels are never included."))
            // Only while it applies: MP4 at the levels that keep those fields (design §17.1).
            if content != .photos, let video, video.wrappedValue.losesMetadata(at: settings.wrappedValue.metadata) {
                Caption(text: String(localized: "MP4 files keep no keywords or camera model, and some apps may date them by the export.",
                                     comment: "Export sheet, Metadata section, with videos while Format is MP4: what an MP4 loses"))
            }
        }
    }

    private func namingSection(_ settings: Binding<ExportSettings>) -> some View {
        Section("File Names") {
            Picker("Name", selection: settings.naming) {
                Text("Original Name").tag(ExportSettings.Naming.original)
                Text("Template").tag(ExportSettings.Naming.template)
            }
            .pickerStyle(.segmented)
            if editor.settings.naming == .template {
                TemplateField(title: String(localized: "Template"), text: settings.fileNameTemplate,
                              tokens: .exportFiles, sample: editor.exampleContext, example: editor.example)
            } else if let example = editor.example {
                TemplateExample(text: example)
            }
        }
    }

    private func formatSection(_ settings: Binding<ExportSettings>) -> some View {
        Section(photoHeading(String(localized: "File Type"), String(localized: "Photo File Type"))) {
            Picker("Format", selection: settings.format) {
                Text("JPEG").tag(ExportSettings.FileFormat.jpeg)
                Text("TIFF").tag(ExportSettings.FileFormat.tiff)
            }
            .pickerStyle(.segmented)
            switch editor.settings.format {
            case .jpeg:
                LabeledContent("Quality") {
                    ValueSlider(value: settings.jpegQuality, range: 0.1...1, step: 0.01,
                                text: editor.settings.jpegQuality.formatted(.percent.precision(.fractionLength(0))))
                }
            case .tiff:
                Picker("Bit depth", selection: settings.tiffBitDepth) {
                    Text("8 Bits per Channel").tag(8)
                    Text("16 Bits per Channel").tag(16)
                }
                Picker("Compression", selection: settings.tiffCompression) {
                    Text("None").tag(ExportSettings.TIFFCompression.none)
                    Text("LZW").tag(ExportSettings.TIFFCompression.lzw)
                    Text("ZIP").tag(ExportSettings.TIFFCompression.zip)
                }
            }
            Picker("Color space", selection: settings.colorSpace) {
                Text("sRGB").tag(ExportSettings.ColorSpace.sRGB)
                Text("Display P3").tag(ExportSettings.ColorSpace.displayP3)
                Text("Adobe RGB (1998)").tag(ExportSettings.ColorSpace.adobeRGB)
                Text("ProPhoto RGB").tag(ExportSettings.ColorSpace.proPhoto)
            }
            if editor.settings.colorSpace.prefersHighBitDepth, editor.settings.bitsPerComponent == 8 {
                IssueText(text: String(localized: "ProPhoto RGB is so wide that 8 bits per channel can show banding. 16-bit TIFF avoids it."))
            }
            includeHDR(settings)
        }
    }

    /// Include HDR, last in File Type (issue #286, design §3, §4): dimmed
    /// with its stored value and a caption saying what to choose when the
    /// format or color space rules HDR out; absent where it isn't offered.
    @ViewBuilder
    private func includeHDR(_ settings: Binding<ExportSettings>) -> some View {
        let control = HDRText.includeHDRControl(editor.settings, offersHDR: offersHDR)
        if control.isShown {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(HDRText.includeHDR, isOn: settings.hdr)
                    .toggleStyle(.checkbox)
                    .disabled(!control.isEnabled)
                    .accessibilityHint(Text(control.caption))
                Caption(text: control.caption)
                    .accessibilityHidden(true)
            }
        }
    }

    private func sizeSection(_ settings: Binding<ExportSettings>) -> some View {
        Section(photoHeading(String(localized: "Size"), String(localized: "Photo Size"))) {
            Picker("Size", selection: settings.sizing) {
                Text("Full Size").tag(ExportSettings.Sizing.full)
                Text("Fit Within").tag(ExportSettings.Sizing.fit)
                Text("Long Edge").tag(ExportSettings.Sizing.longEdge)
                Text("Short Edge").tag(ExportSettings.Sizing.shortEdge)
                Text("Percentage").tag(ExportSettings.Sizing.percent)
            }
            switch editor.settings.sizing {
            case .full:
                EmptyView()
            case .fit:
                LabeledContent("Box") {
                    HStack(spacing: 6) {
                        NumberField(title: "Width", value: settings.boxWidth, unit: "")
                        Text(verbatim: "×").foregroundStyle(.secondary)
                        NumberField(title: "Height", value: settings.boxHeight, unit: String(localized: "pixels"))
                    }
                }
            case .longEdge, .shortEdge:
                LabeledContent("Length") {
                    NumberField(title: "Length", value: settings.edgeLength, unit: String(localized: "pixels"))
                }
            case .percent:
                LabeledContent("Scale") {
                    ValueSlider(value: settings.percent, range: 1...100, step: 1,
                                text: (editor.settings.percent / 100).formatted(.percent.precision(.fractionLength(0))))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Resolution") {
                    NumberField(title: "Resolution", value: settings.ppi, unit: String(localized: "pixels per inch"))
                }
                Caption(text: String(localized: "Photos are never enlarged."))
            }
            if editor.settings.sizing != .full {
                Picker("Output sharpening", selection: settings.sharpening) {
                    Text("Off").tag(ExportSettings.SharpeningAmount.off)
                    Text("Light").tag(ExportSettings.SharpeningAmount.light)
                    Text("Standard").tag(ExportSettings.SharpeningAmount.standard)
                    Text("Strong").tag(ExportSettings.SharpeningAmount.strong)
                }
                if editor.settings.sharpening != .off {
                    Picker("Sharpen for", selection: settings.sharpeningTarget) {
                        Text("Screen").tag(ExportSettings.SharpeningTarget.screen)
                        Text("Print").tag(ExportSettings.SharpeningTarget.print)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private func watermarkSection(_ settings: Binding<ExportSettings>) -> some View {
        Section(photoHeading(String(localized: "Watermark"), String(localized: "Photo Watermark"))) {
            Toggle("Add a watermark", isOn: settings.watermarkEnabled)
                .toggleStyle(.checkbox)
                .disabled(editor.settings.watermark == nil)
            LabeledContent("Image") {
                HStack {
                    if let watermark = editor.settings.watermark {
                        Text(watermark.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Button("Choose Image…") { editor.chooseWatermark(in: NSApp.keyWindow) }
                }
            }
            if let issue = watermarkIssue ?? editor.watermarkIssue { IssueText(text: issue) }
            if editor.settings.watermark != nil, editor.settings.watermarkEnabled {
                LabeledContent("Position") {
                    AnchorGrid(anchor: Binding(get: { editor.settings.watermark?.anchor ?? .bottomRight },
                                               set: { editor.settings.watermark?.anchor = $0 }))
                }
                watermarkSlider("Size", \.size, Watermark.sizeRange, step: 0.5)
                watermarkSlider("Margin", \.margin, Watermark.marginRange, step: 0.5)
                LabeledContent("Opacity") {
                    ValueSlider(value: Binding(get: { editor.settings.watermark?.opacity ?? 1 },
                                               set: { editor.settings.watermark?.opacity = $0 }),
                                range: 0.05...1, step: 0.01,
                                text: (editor.settings.watermark?.opacity ?? 1).formatted(.percent.precision(.fractionLength(0))))
                }
                // The first photo with the watermark, only while there is one.
                WatermarkPreview(editor: editor)
                    .frame(maxWidth: 520, minHeight: 220, maxHeight: 220)
            }
        }
    }

    /// A slider for a percentage of the image's long edge.
    private func watermarkSlider(_ title: LocalizedStringKey, _ path: WritableKeyPath<Watermark, Double>,
                                 _ range: ClosedRange<Double>, step: Double) -> some View {
        LabeledContent(title) {
            ValueSlider(value: Binding(get: { editor.settings.watermark?[keyPath: path] ?? range.lowerBound },
                                       set: { editor.settings.watermark?[keyPath: path] = $0 }),
                        range: range, step: step,
                        text: ((editor.settings.watermark?[keyPath: path] ?? 0) / 100)
                            .formatted(.percent.precision(.fractionLength(0...1))))
        }
    }
}

/// Export's Video section (issue #368, design §8): four pop-ups, no
/// bitrates or frame rates. Captions say what a codec means and that sizes
/// are the shorter side.
struct VideoExportSection: View {
    @Binding var settings: VideoExportSettings

    var body: some View {
        Section(String(localized: "Video", comment: "Export sheet: the section of video settings")) {
            // MOV first, the first-time value (design §17.1, review F8).
            Picker("Format", selection: $settings.format) {
                Text(verbatim: "MOV").tag(VideoExportSettings.Format.mov)
                Text(verbatim: "MP4").tag(VideoExportSettings.Format.mp4)
            }
            captioned(codecCaption) {
                Picker("Codec", selection: $settings.codec) {
                    Text(verbatim: "H.264").tag(VideoExportSettings.Codec.h264)
                    Text("H.265 (HEVC)").tag(VideoExportSettings.Codec.hevc)
                }
            }
            captioned(settings.size == .original ? nil
                      : String(localized: "The number is the shorter side. Videos are never enlarged.")) {
                Picker("Size", selection: $settings.size) {
                    Text("Original", comment: "Export sheet, video size: the original's size").tag(VideoExportSettings.Size.original)
                    Text("4K (2160p)").tag(VideoExportSettings.Size.uhd2160)
                    Text(verbatim: "1080p").tag(VideoExportSettings.Size.hd1080)
                    Text(verbatim: "720p").tag(VideoExportSettings.Size.hd720)
                }
            }
            Picker("Quality", selection: $settings.quality) {
                Text("High", comment: "Export sheet, video quality").tag(VideoExportSettings.Quality.high)
                Text("Medium", comment: "Export sheet, video quality").tag(VideoExportSettings.Quality.medium)
                Text("Small", comment: "Export sheet, video quality: small files").tag(VideoExportSettings.Quality.small)
            }
        }
    }

    private var codecCaption: String {
        switch settings.codec {
        case .h264: String(localized: "Plays almost everywhere.")
        case .hevc: String(localized: "Smaller files. Some older devices can't play it.")
        }
    }

    /// A control with its caption under it; VoiceOver hears the caption as the hint.
    @ViewBuilder
    private func captioned(_ caption: String?, @ViewBuilder control: () -> some View) -> some View {
        if let caption {
            VStack(alignment: .leading, spacing: 4) {
                control().accessibilityHint(Text(caption))
                Caption(text: caption).accessibilityHidden(true)
            }
        } else {
            control()
        }
    }
}

/// The export preset pop-up: None, the presets, then Save as Preset…, Update
/// and Delete. The Export sheet's and the Publish sheet's (publishing design
/// §3.6): the same stored presets.
struct ExportPresetRow: View {
    let presets: [ExportPreset]
    let selectedID: Int64?
    let modified: ExportPreset?
    var issue: String?
    let apply: (Int64?) -> Void
    let save: (String) -> Void
    let update: () -> Void
    let delete: () -> Void
    @State private var savingPreset = false
    @State private var presetName = ""
    @State private var deletingPreset = false

    private var selected: ExportPreset? { presets.first { $0.id == selectedID } }

    var body: some View {
        LabeledContent("Preset") {
            Menu(selected?.name ?? String(localized: "None")) {
                Button("None") { apply(nil) }
                ForEach(presets) { preset in
                    Button(preset.name) { apply(preset.id) }
                }
                Divider()
                Button("Save as Preset…") {
                    presetName = selected?.name ?? ""
                    savingPreset = true
                }
                if let modified {
                    Button("Update “\(modified.name)”") { update() }
                }
                if let preset = selected {
                    Button("Delete “\(preset.name)”…") { deletingPreset = true }
                }
            }
            .fixedSize()
        }
        .overlay(alignment: .bottomLeading) {
            if let issue { IssueText(text: issue).offset(y: 18) }
        }
        .alert("Save Export Preset", isPresented: $savingPreset) {
            TextField("Name", text: $presetName)
            Button("Save") { save(presetName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(String(localized: "Delete the export preset “\(selected?.name ?? "")”?"), isPresented: $deletingPreset) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Exports already made are not affected.", comment: "Delete export preset alert")
        }
    }
}

/// A number in a bezeled 72 pt field, right-aligned, its unit after it.
private struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let unit: String

    var body: some View {
        HStack(spacing: 6) {
            TextField(title, value: $value, format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .frame(width: 72)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

/// A continuous slider (no ticks) with its value in 44 pt of monospaced digits.
private struct ValueSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// What the binding keeps: the slider moves freely, the value rounds.
    let step: Double
    let text: String

    var body: some View {
        HStack {
            Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range)
                .labelsHidden()
            Text(verbatim: text)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
    }
}

/// Nine buttons, one per anchor.
private struct AnchorGrid: View {
    @Binding var anchor: Watermark.Anchor

    private let rows: [[Watermark.Anchor]] = [
        [.topLeft, .top, .topRight], [.left, .center, .right], [.bottomLeft, .bottom, .bottomRight],
    ]

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { candidate in
                        Button {
                            anchor = candidate
                        } label: {
                            Image(systemName: candidate == anchor ? "circle.inset.filled" : "circle")
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(ExportText.anchorName(candidate))
                        .accessibilityAddTraits(candidate == anchor ? .isSelected : [])
                    }
                }
            }
        }
    }
}

/// The first photo with the watermark drawn where the export puts it.
private struct WatermarkPreview: View {
    let editor: ExportSettingsEditor

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                if let image = editor.previewImage {
                    let size = fitted(CGSize(width: image.width, height: image.height), in: geometry.size)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: size.width, height: size.height)
                        if let watermark = editor.settings.activeWatermark, let mark = editor.watermarkImage {
                            let rect = WatermarkLayout.rect(imageSize: size,
                                                            watermarkSize: CGSize(width: mark.width, height: mark.height),
                                                            watermark: watermark, flipped: true)
                            Image(decorative: mark, scale: 1)
                                .resizable()
                                .frame(width: rect.width, height: rect.height)
                                .opacity(watermark.opacity)
                                .offset(x: rect.minX, y: rect.minY)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                } else {
                    ProgressView()
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
            }
        }
        .accessibilityLabel(Text("Preview of the first photo"))
    }

    private func fitted(_ size: CGSize, in bounds: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}
