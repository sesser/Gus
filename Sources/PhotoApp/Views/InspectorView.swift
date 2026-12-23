import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Right-hand panel: the focused photo's histogram, then Info (keywords and
/// details) or Adjust (the loupe's photo).
struct InspectorView: View {
    /// The Info tab's Keywords heading; Suggest Keywords expands it
    /// (`LibraryModel.suggestKeywordsForTargets`).
    static let keywordsKey = "info.section.keywords"

    @Bindable var model: LibraryModel
    @State private var columnHeight: CGFloat = 600

    /// Pinned at the top, not scrolling: the tabs, full width; the histogram;
    /// in the loupe's Adjust tab, Original and the ⋯ menu.
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Picker("Panel", selection: $model.inspectorTab) {
                    Text("Info").tag(InspectorTab.info)
                    Text("Adjust").tag(InspectorTab.adjust)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                if let item = model.focusedItem, !item.isVideo {
                    InfoHistogram(model: model)
                }
                if model.inspectorTab == .adjust, model.mode == .loupe, model.editor.state == .ready {
                    AdjustHeader(model: model)
                }
            }
            .padding(InspectorMetrics.padding)
            Divider()
            if model.focusedItem == nil {
                ContentUnavailableView("No Selection", systemImage: "photo",
                                       description: Text("Select a photo to see its details.", comment: "Inspector with nothing selected"))
                    .frame(maxHeight: .infinity)
            } else {
                switch model.inspectorTab {
                case .info: InfoInspector(model: model)
                case .adjust: AdjustView(model: model)
                }
            }
            // The loupe's History, below whichever tab shows (edit-history design §2).
            HistoryPanel(model: model, columnHeight: columnHeight)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { columnHeight = $0 }
    }
}

/// Details of the focused photo, then keywords and metadata of the selection.
private struct InfoInspector: View {
    let model: LibraryModel
    @State private var usage: [KeywordUsage] = []
    @State private var targetCount = 0
    @State private var details: VersionDetails?
    @State private var suggestions = SuggestionSummary()
    @State private var diskChanges: [DiskChange] = []
    @State private var descriptive = DescriptiveSummary()
    /// The photos `descriptive` describes.
    @State private var descriptiveIDs: [Int64] = []
    /// The last read of a video's format, tagged with its version (issue #381).
    @State private var formatRead: VideoFormatRows.Read?
    @InspectorExpanded(InspectorView.keywordsKey, family: .info, default: true) private var keywordsExpanded

    var body: some View {
        AppKitScrollView {
            // Changed on Disk, the summary, keywords, metadata and contact (section 4).
            VStack(alignment: .leading, spacing: 0) {
                if !diskChanges.isEmpty {
                    DiskChangeSection(model: model, changes: diskChanges)
                    InspectorSeparator()
                }
                if let details {
                    InfoSection(details: details, item: model.focusedItem, format: formatRows(details))
                    InspectorSeparator()
                }
                keywordsSection
                if targetCount > 0, keywordsExpanded {
                    suggestionsSection
                }
                InspectorSeparator()
                MetadataSection(model: model, summary: descriptive, versionIDs: descriptiveIDs)
            }
            .padding(InspectorMetrics.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: Reload(selection: model.selectionRevision, keywords: model.keywordRevision,
                         suggestions: model.keywordSuggestions.revision, disk: model.sidecarSync.diskChangeRevision,
                         descriptions: model.descriptionRevision, focus: model.focusedItem?.versionID)) {
            // Coalesces bursts of selection changes (shift-arrowing through a shoot).
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let ids = model.actionTargetVersionIDs
            let loaded = (try? await model.catalog.keywordUsage(forVersions: ids)) ?? []
            let loadedDetails = try? await model.catalog.details(forVersion: model.focusedItem?.versionID ?? -1)
            let loadedSuggestions = (try? await model.catalog.suggestionSummary(forVersions: ids)) ?? SuggestionSummary()
            let loadedChanges = model.sidecarSync.diskChangeCount > 0 ? ((try? await model.catalog.diskChanges(forVersions: ids)) ?? []) : []
            let loadedDescriptive = (try? await model.catalog.descriptiveSummary(forVersions: ids)) ?? DescriptiveSummary()
            guard !Task.isCancelled else { return }
            descriptive = loadedDescriptive
            descriptiveIDs = ids
            diskChanges = loadedChanges
            usage = loaded
            suggestions = loadedSuggestions
            targetCount = ids.count
            details = loadedDetails
        }
        // The focused video's format, read from its original in a task of its
        // own: the other rows never wait for it, and a new focus cancels it
        // (video-format-info design §5).
        .task(id: FormatRequest(versionID: model.focusedItem?.versionID, url: formatURL)) {
            formatRead = nil
            guard let versionID = model.focusedItem?.versionID, let url = formatURL else { return }
            // Coalesces arrowing, as the reload above, so a slow drive isn't
            // asked for every clip passed over.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let format = await VideoFormat.read(url)
            guard !Task.isCancelled else { return }
            formatRead = VideoFormatRows.Read(versionID: versionID, format: format)
        }
    }

    /// The focused video's original, while its volume is connected.
    private var formatURL: URL? {
        guard let item = model.focusedItem, item.isVideo else { return nil }
        return model.sourceURL(for: item)
    }

    private struct FormatRequest: Equatable {
        var versionID: Int64?
        var url: URL?
    }

    /// The Format and HDR rows for the version `details` describes.
    private func formatRows(_ details: VersionDetails) -> VideoFormatRows {
        let focused = model.focusedItem
        return VideoFormatRows.rows(
            shownVersionID: details.version.id ?? -1,
            shownIsVideo: FileKind(pathExtension: (details.image.relativePath as NSString).pathExtension) == .video,
            focusedVersionID: focused?.versionID, focusedIsOnline: focused.map { !model.isOffline($0) } ?? false,
            read: formatRead, words: VideoText.formatWords)
    }

    private struct Reload: Equatable {
        var selection: Int
        var keywords: Int
        var suggestions: Int
        var disk: Int
        var descriptions: Int
        var focus: Int64?
    }

    /// Chips for keywords the on-device analysis suggests; clicking one adds it.
    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                ControlGroupLabel(text: String(localized: "Suggested"))
                Spacer()
                if let progress = model.keywordSuggestions.progress {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .frame(width: 60)
                        .help("Looking at photos for keyword suggestions")
                }
            }
            if suggestions.suggestions.isEmpty, suggestions.unanalyzedCount == 0 {
                Text("No suggestions")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            FlowLayout(spacing: 6) {
                ForEach(suggestions.suggestions) { suggestion in
                    SuggestionChip(suggestion: suggestion, total: targetCount, model: model)
                }
            }
            if suggestions.unanalyzedCount > 0, model.keywordSuggestions.progress == nil {
                AppKitButton(title: String(localized: "Suggest Keywords for \(suggestions.unanalyzedCount) Photos")) {
                    model.keywordSuggestions.suggest(for: model.actionTargetVersionIDs)
                }
            }
        }
    }

    private var keywordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: String(localized: "Keywords"), isExpanded: $keywordsExpanded, family: .info,
                          trailingWidth: nil) {
                // Which photos the keywords are for, when more than one.
                if targetCount > 1 {
                    Text("\(targetCount) photos")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if !keywordsExpanded {
                EmptyView()
            } else if targetCount == 0 {
                Text("Select photos to see and change their keywords.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                if usage.isEmpty {
                    Text("No keywords")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(usage) { entry in
                    KeywordRow(entry: entry, total: targetCount, model: model)
                }
                KeywordField(placeholder: String(localized: "Add keywords"), names: model.keywordNames,
                             onCommit: { model.addKeywords($0) })
            }
        }
    }
}

private struct SuggestionChip: View {
    let suggestion: SuggestionUsage
    let total: Int
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 4) {
            AppKitButton(title: suggestion.name, detail: total > 1 ? suggestion.count.formatted() : nil,
                         symbol: "plus", symbolWeight: .bold, style: .borderless,
                         help: String(localized: "Add this keyword to the selected photos it was suggested for")) {
                model.keywordSuggestions.accept(suggestion.name)
            }
            AppKitButton(symbol: "xmark", symbolWeight: .bold, style: .borderless,
                         font: .preferredFont(forTextStyle: .caption2), tint: .secondaryLabelColor,
                         help: String(localized: "Don't suggest this keyword for these photos again")) {
                model.keywordSuggestions.dismiss(suggestion.name)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
    }
}

/// Lays out children left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

private struct KeywordRow: View {
    let entry: KeywordUsage
    let total: Int
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 6) {
            Text(entry.keyword.name)
                .lineLimit(1)
                .truncationMode(.middle)
            if total > 1 {
                Text("\(entry.count) of \(total)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if entry.count < total {
                AppKitButton(symbol: "plus.circle", style: .borderless, tint: .controlAccentColor,
                             help: String(localized: "Add to all selected photos")) {
                    model.addKeywords([entry.keyword.name])
                }
            }
            AppKitButton(symbol: "xmark.circle.fill", style: .borderless, tint: .secondaryLabelColor,
                         help: String(localized: "Remove from the selected photos")) {
                if let id = entry.keyword.id { model.removeKeyword(id) }
            }
        }
        .font(.callout)
    }
}

/// Histogram of the focused photo: live while the loupe edits it, otherwise
/// counted from its cached thumbnail (which shows its saved adjustments).
private struct InfoHistogram: View {
    let model: LibraryModel
    @State private var loaded: Histogram?

    var body: some View {
        Group {
            // The whole HDR version's, while the loupe shows a gain-map photo's HDR version (issue #282, §7);
            // its frame with no curve while the counts are made, never SDR counts (§19.2).
            if model.showsHDRHistogram {
                HDRHistogramView(histogram: model.hdrHistogramCounts)
            } else {
                HistogramView(histogram: liveHistogram ?? loaded)
            }
        }
            .frame(height: 88)
            .task(id: Key(versionID: model.focusedItem?.versionID, editStackHash: model.focusedItem?.editStackHash)) {
                loaded = nil
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, let item = model.focusedItem,
                      let request = model.previewRequest(for: item, tier: .thumbnail),
                      let image = try? await model.previews.image(for: request)
                else { return }
                let decoded = DecodedImage(cgImage: image)
                let counted = await Task.detached(priority: .utility) { Histogram(image: decoded.cgImage) }.value
                guard !Task.isCancelled else { return }
                loaded = counted
            }
    }

    private struct Key: Equatable {
        var versionID: Int64?
        var editStackHash: String?
    }


    private var liveHistogram: Histogram? {
        let editor = model.editor
        guard editor.state == .ready, editor.item?.versionID == model.focusedItem?.versionID else { return nil }
        return editor.histogram
    }
}

/// Red, green and blue counts drawn over each other; where they overlap the
/// colors add up to white.
struct HistogramView: View {
    let histogram: Histogram?

    var body: some View {
        Canvas { context, size in
            guard let histogram else { return }
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
            // Clipped ends would flatten everything else; scale to the tallest inner bin.
            let channels: [([UInt32], Color)] = [(histogram.red, .red), (histogram.green, .green), (histogram.blue, .blue)]
            let peak = max(Double(channels.compactMap { $0.0.dropFirst().dropLast().max() }.max() ?? 1), 1)
            context.blendMode = .plusLighter
            for (bins, color) in channels {
                var path = Path()
                path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                for (index, count) in bins.enumerated() {
                    let x = plot.minX + CGFloat(index) / CGFloat(bins.count - 1) * plot.width
                    let height = min(Double(count) / peak, 1) * plot.height
                    path.addLine(to: CGPoint(x: x, y: plot.maxY - height))
                }
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(0.55)))
            }
        }
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(Text("Histogram"))
    }
}

extension LibraryModel {
    /// The inspector's histogram is the HDR one while the version on screen
    /// is HDR (issue #282, design §7.2): the single loupe's photo, or the
    /// active comparison pane's.
    var showsHDRHistogram: Bool {
        if isComparing {
            guard let side = comparison?.active, case .hdr = loupeDisplay.comparisonHDRStatus[side] else { return false }
            return true
        }
        return mode == .loupe && loupeDisplay.histogramIsHDR
    }

    /// That photo's HDR counts, nil until they are made: the inspector then
    /// draws the HDR frame with no curve, never SDR counts (design §19.2).
    var hdrHistogramCounts: HDRHistogram? {
        if isComparing { return loupeDisplay.comparisonHDRHistogram }
        guard editor.state == .ready, editor.item?.versionID == focusedItem?.versionID else { return nil }
        return editor.hdrHistogram
    }
}

/// The histogram of a gain-map photo's whole HDR version (issue #282,
/// design §7.1): 0 to SDR white on today's scale in the left three fifths,
/// up to 3 stops above it, linear in stops, in the right two fifths; a line
/// at SDR white, a faint fill and dashed lines at +1 and +2 over the HDR
/// part, and "HDR" in the corner. The axis never moves.
struct HDRHistogramView: View {
    /// Nil while the counts are made: the frame with no curve (design §19.2).
    let histogram: HDRHistogram?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, size in
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
            let white = plot.minX + plot.width * 3 / 5
            // The HDR part's fill and its +1 and +2 lines.
            context.fill(Path(CGRect(x: white, y: plot.minY, width: plot.maxX - white, height: plot.height)),
                         with: .color(.white.opacity(0.06)))
            for stop in 1...2 {
                let x = white + (plot.maxX - white) * CGFloat(stop) / CGFloat(HDRHistogram.stops)
                var line = Path()
                line.move(to: CGPoint(x: x, y: plot.minY))
                line.addLine(to: CGPoint(x: x, y: plot.maxY))
                context.stroke(line, with: .color(.white.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            // Same colors and peak rule as the SDR histogram: the first and last bins don't set the scale.
            let channels: [([UInt32], Color)] = histogram.map {
                [($0.red, .red), ($0.green, .green), ($0.blue, .blue)]
            } ?? []
            let peak = max(Double(channels.compactMap { $0.0.dropFirst().dropLast().max() }.max() ?? 1), 1)
            var layer = context
            layer.blendMode = .plusLighter
            for (bins, color) in channels {
                var path = Path()
                path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                for (index, count) in bins.enumerated() {
                    let x = Self.x(bin: index, plot: plot, white: white)
                    let height = min(Double(count) / peak, 1) * plot.height
                    path.addLine(to: CGPoint(x: x, y: plot.maxY - height))
                }
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                path.closeSubpath()
                layer.fill(path, with: .color(color.opacity(0.55)))
            }
            // SDR white.
            var line = Path()
            line.move(to: CGPoint(x: white, y: plot.minY))
            line.addLine(to: CGPoint(x: white, y: plot.maxY))
            context.stroke(line, with: .color(.white.opacity(contrast == .increased ? 0.8 : 0.45)), lineWidth: 1)
            context.draw(Text(HistogramText.hdrMark).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)),
                         at: CGPoint(x: plot.maxX - 2, y: plot.minY + 1), anchor: .topTrailing)
        }
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8))
        .help(HistogramText.hdrHelp)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HistogramText.hdrLabel)
        .accessibilityValue(histogram.map { HistogramText.hdrValue($0.shareAboveWhite) } ?? "")
    }

    /// Each part's bins spread over its own width, the SDR part's last bin ending at the line.
    private static func x(bin: Int, plot: CGRect, white: CGFloat) -> CGFloat {
        if bin < HDRHistogram.sdrBins {
            return plot.minX + CGFloat(bin) / CGFloat(HDRHistogram.sdrBins - 1) * (white - plot.minX)
        }
        let index = bin - HDRHistogram.sdrBins
        return white + CGFloat(index + 1) / CGFloat(HDRHistogram.hdrBins) * (plot.maxX - white)
    }
}

/// Camera, exposure, capture date and file of the focused photo.
private struct InfoSection: View {
    let details: VersionDetails
    let item: CatalogItem?
    /// A video's Format and HDR rows, under Size (issue #381, design §2).
    let format: VideoFormatRows

    var body: some View {
        let image = details.image
        VStack(alignment: .leading, spacing: 14) {
            if let camera = CameraSummary.displayName(make: image.cameraMake, model: image.cameraModel) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(camera)
                        .font(.system(size: 13, weight: .semibold))
                        .textSelection(.enabled)
                    if let lens = image.lensModel {
                        Text(lens)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            if hasExposure {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ExposureTile(label: String(localized: "Shutter"), value: shutter)
                        ExposureTile(label: String(localized: "Aperture"), value: aperture)
                        ExposureTile(label: String(localized: "ISO"), value: image.iso.map { "\($0)" })
                    }
                    if hasSecondRow {
                        HStack(spacing: 6) {
                            ExposureTile(label: String(localized: "Exp. Comp", comment: "Info tab: exposure compensation tile, in EV"),
                                         value: image.exposureCompensation.map(Self.signed),
                                         isDimmed: (image.exposureCompensation ?? 0) == 0,
                                         help: String(localized: "Exposure compensation, in stops (EV)"))
                            focalTile
                            ExposureTile(label: String(localized: "Flash"),
                                         detail: image.flashCompensation.map(Self.compensationText),
                                         value: image.flashFired.map { $0 ? String(localized: "On") : String(localized: "Off") },
                                         isDimmed: image.flashFired != true,
                                         help: String(localized: "Whether the flash fired, and its compensation"))
                        }
                    }
                }
            }
            // On the 80 pt label column.
            VStack(alignment: .leading, spacing: 4) {
                if let size = sizeLine {
                    InfoRow(label: String(localized: "Size", comment: "Info tab: megapixels and pixel dimensions")) { Text(size) }
                }
                formatRows
                if let date = CaptureDateText.text(image) {
                    InfoRow(label: String(localized: "Captured")) { Text(date) }
                }
                InfoRow(label: String(localized: "File", comment: "Info tab: the file name row")) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(image.fileName)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        if let partner = item?.partnerKind, let kind = item?.fileKind {
                            Text(verbatim: "\(FileKindText.badge(kind)) + \(FileKindText.badge(partner))")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                                .help("Shown as one photo with its partner file")
                        }
                    }
                }
                InfoRow(label: String(localized: "Folder", comment: "Info tab: the folder row")) {
                    Text(folder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(folder)
                }
                InfoRow(label: String(localized: "Volume", comment: "Info tab: the disk a photo's file is on")) {
                    Text(details.volume.name)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// While reading, the Format label holds the row's place with no value,
    /// so the rows below don't jump while arrowing through videos (design §5).
    @ViewBuilder private var formatRows: some View {
        switch format {
        case .hidden:
            EmptyView()
        case .reading:
            InfoRow(label: VideoText.formatRow) { Text(verbatim: "") }
        case .shown(let line, let hdr):
            if let line {
                InfoRow(label: VideoText.formatRow) { Text(verbatim: line) }
            }
            if let hdr {
                InfoRow(label: VideoText.hdrRow) { Text(verbatim: hdr) }
            }
        }
    }

    private var hasExposure: Bool {
        let image = details.image
        return image.exposureTime != nil || image.fNumber != nil || image.iso != nil || hasSecondRow
    }

    private var hasSecondRow: Bool {
        let image = details.image
        return image.exposureCompensation != nil || image.flashFired != nil || image.focalLength != nil
            || image.focalLength35mm != nil
    }

    /// The 35 mm equivalent focal length, or the lens's when the file has no equivalent.
    @ViewBuilder private var focalTile: some View {
        let image = details.image
        if let equivalent = image.focalLength35mm, equivalent > 0 {
            ExposureTile(label: String(localized: "35 mm Eq.", comment: "Info tab: 35 mm equivalent focal length tile"),
                         value: Self.millimetres(equivalent),
                         help: image.focalLength.map {
                             String(localized: "Focal length in 35 mm terms; the lens was at \(Self.millimetres($0))")
                         })
        } else {
            ExposureTile(label: String(localized: "Focal Length"), value: image.focalLength.map(Self.millimetres))
        }
    }

    static func millimetres(_ value: Double) -> String {
        String(localized: "\(Int(value.rounded())) mm", comment: "Focal length")
    }

    /// "+0.7", "−1.3", "0".
    static func signed(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        let magnitude = abs(rounded).formatted(.number.precision(.fractionLength(0...1)))
        return rounded > 0 ? "+" + magnitude : rounded < 0 ? "−" + magnitude : magnitude
    }

    /// "+0.7 EV", "−1.3 EV", "0 EV".
    static func compensationText(_ value: Double) -> String {
        String(localized: "\(signed(value)) EV", comment: "Exposure compensation; the argument is a signed number")
    }

    /// "1/400 s", as the loupe wrote it.
    private var shutter: String? {
        guard let time = details.image.exposureTime, time > 0 else { return nil }
        let duration = time < 1 ? "1/\(Int((1 / time).rounded()))" : time.formatted(.number.precision(.fractionLength(0...1)))
        return String(localized: "\(duration) s", comment: "Exposure time in seconds")
    }

    /// "ƒ/2.8".
    private var aperture: String? {
        details.image.fNumber.map { String(localized: "ƒ/\($0.formatted(.number.precision(.fractionLength(0...1))))") }
    }

    /// "24 MP · 6,048 × 4,024"
    private var sizeLine: String? {
        let image = details.image
        guard let width = image.pixelWidth, let height = image.pixelHeight, width > 0, height > 0 else { return nil }
        let megapixels = (Double(width * height) / 1_000_000).rounded()
        return String(localized: "\(Int(megapixels).formatted()) MP · \(width.formatted()) × \(height.formatted())",
                      comment: "Info tab Size row: megapixels, then width × height in pixels")
    }

    /// The folder on its volume, as "Users/name/Pictures/".
    private var folder: String {
        let directory = (details.image.relativePath as NSString).deletingLastPathComponent
        return directory.isEmpty ? "/" : directory + "/"
    }
}

private struct ExposureTile: View {
    let label: String
    /// Small text after the label.
    var detail: String?
    let value: String?
    /// Shown fainter when the setting had no effect (0 EV, flash off).
    var isDimmed = false
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(label)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Text(value ?? "–")
                .font(.system(size: 13).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isDimmed || value == nil ? .tertiary : .primary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .help(help ?? "")
    }
}

/// A summary row: an 80 pt label column, then the value (selectable).
private struct InfoRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: InspectorMetrics.gap) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: InspectorMetrics.labelWidth, alignment: .leading)
            value
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11))
    }
}

/// A capture date in the photo's own time.
enum CaptureDateText {
    static func text(_ image: ImageRecord) -> String? {
        guard let date = image.captureDate else { return nil }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        // Times without an offset are floating local times stored as UTC.
        formatter.timeZone = image.captureOffsetSeconds.flatMap(TimeZone.init(secondsFromGMT:)) ?? TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }
}
