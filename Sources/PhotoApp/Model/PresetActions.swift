import AppKit
import PhotoCore
import PhotoUI
import UniformTypeIdentifiers

/// What a preset import did, shown in an alert.
struct PresetImportSummary: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

extension LibraryModel {
    // MARK: Listing

    func refreshAdjustmentPresets() async {
        adjustmentPresets = (try? await catalog.adjustmentPresets()) ?? []
    }

    /// Presets in no collection first, then each collection.
    var adjustmentPresetCollections: [AdjustmentPresetCollection] {
        AdjustmentPresetCollection.grouping(adjustmentPresets)
    }

    /// Names of the collections presets are in.
    var adjustmentPresetCollectionNames: [String] {
        adjustmentPresetCollections.map(\.name).filter { !$0.isEmpty }
    }

    // MARK: Applying

    /// Gives the selection (grid) or the photo on screen (loupe) the preset's groups.
    func applyAdjustmentPreset(_ preset: AdjustmentPreset) {
        // Asks first when it moves the frame of photos with masks or spots (lens-corrections design §6).
        guard preset.groups.contains(.distortion) else {
            // It ends an older paste's or preset's pending read too (owner ruling, code review C13),
            // unless the frame question is up, when a preset does nothing.
            guard !editor.isAskingLensFrame else { return }
            endPendingLensRead()
            return applyingAdjustmentPreset(preset)
        }
        // A long name fitted to the toolbar for the read's Activity row (design DQ-5, review F6).
        let toolbarTitle = ToolbarMetrics.statusLine(name: preset.name) {
            String(localized: "Apply Preset \($0)", comment: "Undo action name")
        }
        confirmingLensFrameChange(actionName: String(localized: "Apply Preset \(preset.name)", comment: "Undo action name"),
                                  toolbarTitle: toolbarTitle, { preset.applied(onto: $0) }) { [self] targets in
            applyingAdjustmentPreset(preset, targets: targets)
        }
    }

    /// Photos merge the preset's groups; videos take its color and tone parts
    /// as their whole look (issue #369: R8 to R11), in the same write, so one
    /// undo step. What videos can't take is said in Activity and the Look
    /// section (design §10.3); a preset with nothing for video leaves them
    /// unchanged with no step of their own.
    ///
    /// - Parameter targets: The command's photos when it asked first (code review C11).
    private func applyingAdjustmentPreset(_ preset: AdjustmentPreset, targets: [CatalogItem]? = nil) {
        let actionName = String(localized: "Apply Preset \(preset.name)", comment: "Undo action name")
        let selection = batchSelection(action: actionName, targets: targets, videos: .include)
        let videos = presetLook(preset, videoIDs: selection.videoIDs)
        if let videos, videos.change == nil, selection.versionIDs.isEmpty {
            // Only videos, and nothing for them: no write to wait for (R9).
            reportVideoNote(videos, written: [], action: actionName)
            return
        }
        let noteLoupeVideo: @MainActor (Set<Int64>) -> Void = { [weak self] written in
            // After the write only: a Stop during measuring writes and says nothing (code review C4).
            self?.reportVideoNote(videos, written: written, action: actionName)
        }
        if preset.groups.contains(.colorAlignment), preset.adjustments.needsAlignmentMeasurement {
            // Measured on each photo it reaches (chromatic-aberration R16).
            let toolbarTitle = ToolbarMetrics.statusLine(name: preset.name) {
                String(localized: "Apply Preset \($0)", comment: "Undo action name")
            }
            changeAdjustmentsMeasuringAlignment(actionName: actionName, toolbarTitle: toolbarTitle, targets: targets,
                                                videos: videos?.change, then: noteLoupeVideo) { _, values in
                preset.applied(onto: values)
            }
            return
        }
        changeAdjustments(ofVersions: selection.versionIDs, actionName: actionName, videos: videos?.change,
                          then: noteLoupeVideo) { _, values in
            preset.applied(onto: values)
        }
    }

    /// What a preset does to `videoIDs`: the change to write (nil: nothing
    /// reaches them, R9) and what they can't take.
    private func presetLook(_ preset: AdjustmentPreset,
                            videoIDs: [Int64]) -> (change: VideoStackChange?, note: VideoLook.Note?, ids: [Int64])? {
        guard !videoIDs.isEmpty else { return nil }
        let result = VideoLook.from(preset)
        guard let look = result.look else { return (nil, result.note, videoIDs) }
        let change = VideoStackChange(ids: videoIDs) { VideoLook.replacing(in: $0, with: look) }
        return (change, result.note, videoIDs)
    }

    /// Says what a preset left out of the videos (design §10.3): in
    /// Activity, to VoiceOver (nothing on screen may change), and in the
    /// loupe's video's Look section, once its write (if any) has landed;
    /// only when it concerns a video the preset changed or could have
    /// (`VideoLook.Note.isSaid`, QA Q1). Videos whose edits can't be changed
    /// are counted as left unchanged when no write took them (a preset with
    /// nothing for video). `written`: the versions the write changed.
    private func reportVideoNote(_ videos: (change: VideoStackChange?, note: VideoLook.Note?, ids: [Int64])?,
                                 written: Set<Int64>, action actionName: String) {
        guard let videos else { return }
        let unchangeable = unchangeableVideos(videos.ids)
        if videos.change == nil, !unchangeable.isEmpty {
            // No write took the videos, so none counted these: said as a write leaving them out says it (QA Q1).
            report(VideoText.unreadableLeftAlone(unchangeable.count), action: actionName, warning: true)
        }
        guard let note = videos.note, note.isSaid(videos: videos.ids, written: written, unchangeable: unchangeable)
        else { return }
        report(VideoText.note(note), action: actionName)
        AccessibilityText.announce(VideoText.note(note), priority: .medium)
        guard mode == .loupe, let id = video.versionID, videos.ids.contains(id) else { return }
        video.noted(note, forVersion: id)
    }

    /// The videos among `ids` whose edits this build can't read: every
    /// command leaves them as they are and only counts them.
    private func unchangeableVideos(_ ids: [Int64]) -> Set<Int64> {
        Set(ids.filter { item(versionID: $0)?.videoEditsAreUnreadable ?? false })
    }

    /// Shows the photo in the loupe with the preset, without saving it.
    func previewAdjustmentPreset(_ preset: AdjustmentPreset) {
        editor.previewMeasuringAlignment { $0 = preset.applied(onto: $0) }
    }

    // MARK: Saving

    /// The focused photo's adjustments, from the editor when it has them loaded.
    private func focusedAdjustments() async -> Adjustments? {
        guard let item = focusedItem else { return nil }
        if editor.item?.versionID == item.versionID, editor.state == .ready { return editor.adjustments }
        do {
            // After pending saves: right after a paste or preset, the catalog still has the values from before it.
            return try await writes.savedAdjustments(ofVersion: item.versionID, in: catalog)
        } catch is CancellationError {
            return nil
        } catch {
            report(AdjustText.unreadableMessage(EditStack.ReadFailure(error)), action: ActivityTitle.saveAsPreset, warning: true)
            return nil
        }
    }

    /// Save Adjustments as Preset… can act: the focused item is a photo whose
    /// adjustments can be read (in the loupe, the editor has them; design.md I13).
    var canSaveAdjustmentPreset: Bool {
        guard let item = focusedItem, !item.isVideo else { return false }
        return mode == .grid || editor.state == .ready
    }

    /// Saves the focused photo's adjustments under `name` in `collection`
    /// (replacing a preset of that name there), with `groups` or the photo's
    /// modified ones.
    func saveAdjustmentPreset(named name: String, collection: String = "", groups: Set<Adjustments.Group>? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let collection = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            guard let values = await focusedAdjustments() else { return }
            let preset = AdjustmentPreset(name: name, collection: collection, groups: groups ?? values.modifiedGroups,
                                          adjustments: values)
            do {
                _ = try await catalog.saveAdjustmentPreset(preset)
            } catch {
                report(String(localized: "Could not save the preset: \(error.localizedDescription)"), action: ActivityTitle.saveAsPreset,
                       warning: true)
            }
            await refreshAdjustmentPresets()
        }
    }

    /// Asks for a name, a collection and the groups to include, then saves a preset.
    func promptForAdjustmentPreset() {
        Task {
            guard let values = await focusedAdjustments() else { return }
            let dialog = PresetSaveDialog(collections: adjustmentPresetCollectionNames, modified: values.modifiedGroups)
            guard let answer = await dialog.run() else { return }
            saveAdjustmentPreset(named: answer.name, collection: answer.collection, groups: answer.groups)
        }
    }

    // MARK: Managing

    /// Writes a changed preset (name, collection or groups) in place.
    func updateAdjustmentPreset(_ preset: AdjustmentPreset) {
        guard preset.id != nil, !preset.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            _ = try? await catalog.saveAdjustmentPresets([preset])
            await refreshAdjustmentPresets()
        }
    }

    func deleteAdjustmentPreset(_ preset: AdjustmentPreset) {
        guard let id = preset.id else { return }
        Task {
            try? await catalog.deleteAdjustmentPreset(id: id)
            await refreshAdjustmentPresets()
        }
    }

    func renameAdjustmentPresetCollection(_ collection: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != collection else { return }
        Task {
            try? await catalog.renameAdjustmentPresetCollection(collection, to: name)
            await refreshAdjustmentPresets()
        }
    }

    func deleteAdjustmentPresetCollection(_ collection: String) {
        Task {
            try? await catalog.deleteAdjustmentPresets(inCollection: collection)
            await refreshAdjustmentPresets()
        }
    }

    // MARK: Importing

    static var presetFileTypes: [UTType] {
        PresetImport.fileExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    /// True while a preset import runs (or waits for one that does).
    var isImportingPresets: Bool { pendingPresetImports > 0 }

    /// Asks for preset files or folders, then imports them.
    func chooseAdjustmentPresetImport() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Self.presetFileTypes
        panel.prompt = String(localized: "Import")
        panel.message = String(localized: "Choose presets (.\(PresetFile.fileExtension), .lrtemplate, .xmp, .dng or .lnpc), or folders of them.")
        Task {
            guard await WindowModal.run(panel), !panel.urls.isEmpty else { return }
            await importAdjustmentPresets(panel.urls)
        }
    }

    /// Reads and saves the presets in `urls`, then shows what was imported:
    /// the preset manager's Import Report page when a preset pack was among
    /// the files (the sheet opens on it if it is not up), otherwise an alert.
    /// Imports run one after another.
    @discardableResult
    func importAdjustmentPresets(_ urls: [URL], showsSummary: Bool = true) async -> PresetImport.Result? {
        let previous = presetImportChain
        pendingPresetImports += 1
        let task = Task { @MainActor () -> PresetImport.Result? in
            await previous?.value
            defer { self.pendingPresetImports -= 1 }
            return await self.runPresetImport(urls, showsSummary: showsSummary)
        }
        presetImportChain = Task { _ = await task.value }
        return await task.value
    }

    private func runPresetImport(_ urls: [URL], showsSummary: Bool) async -> PresetImport.Result? {
        let language = PresetImport.systemLanguage
        let scan = await Task.detached(priority: .userInitiated) { PresetImport.scan(urls, language: language) }.value
        let result: PresetImport.Result
        do {
            result = try await PresetImport.run(scan, catalog: catalog, store: lookTables)
        } catch {
            report(String(localized: "Could not import the presets: \(error.localizedDescription)"), action: ActivityTitle.importPresets,
                   warning: true)
            return nil
        }
        await refreshAdjustmentPresets()
        if result.addedTables > 0 { await lookTableLibrary.reload() }
        if result.includesPacks {
            presetImportReport = result
            if showsSummary {
                presetManagerPage = .report
                openPresetSheetWhenFree()
                AccessibilityText.announce(PresetReportText.summary(of: result), priority: .medium)
            }
        } else if showsSummary {
            presetImportSummary = Self.summary(of: result)
        }
        return result
    }

    static func summary(of result: PresetImport.Result) -> PresetImportSummary {
        var lines: [String] = []
        let collections = Array(Set(result.imported.map(\.collection).filter { !$0.isEmpty })).sorted()
        if !collections.isEmpty {
            lines.append(String(localized: "Collections: \(collections.formatted(.list(type: .and)))"))
        }
        if !result.unsupported.isEmpty {
            let features = CameraRawFeature.allCases.compactMap { feature in
                result.unsupported[feature].map { String(localized: "\(PresetText.title(feature)) (\($0))") }
            }
            lines.append(String(localized: "Some settings have no equivalent here and were left out or approximated (number of presets): \(features.formatted(.list(type: .and)))."))
        }
        if result.addedTables > 0 {
            lines.append(String(localized: "Look-up tables added to the library: \(result.addedTables)"))
        }
        if !result.failures.isEmpty {
            let files = result.failures.prefix(8).map { "\($0.url.lastPathComponent) (\($0.reason))" }
            lines.append(String(localized: "Files that could not be read: \(files.formatted(.list(type: .and)))"))
        }
        let title = result.imported.isEmpty ? String(localized: "No Presets Imported")
            : String(localized: "Presets imported: \(result.imported.count)")
        return PresetImportSummary(title: title, message: lines.joined(separator: "\n\n"))
    }

    // MARK: Exporting

    /// Asks where to save `presets` as one preset file.
    func exportAdjustmentPresets(_ presets: [AdjustmentPreset], suggestedName: String) {
        guard !presets.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = UTType(filenameExtension: PresetFile.fileExtension).map { [$0] } ?? []
        panel.nameFieldStringValue = "\(suggestedName).\(PresetFile.fileExtension)"
        panel.message = String(localized: "Look-up tables the presets use are saved in the file.")
        Task {
            guard await WindowModal.run(panel), let url = panel.url else { return }
            do {
                try writeAdjustmentPresets(presets, to: url)
            } catch {
                report(String(localized: "Could not export the presets: \(error.localizedDescription)"), action: ActivityTitle.exportPresets,
                       warning: true)
            }
        }
    }

    func writeAdjustmentPresets(_ presets: [AdjustmentPreset], to url: URL) throws {
        try PresetFile(presets: presets, store: lookTables).data().write(to: url, options: .atomic)
    }
}

/// The preset manager's pages (preset-pack import design §2).
enum PresetManagerPage {
    case list
    /// What the last import with a preset pack did.
    case report
}

/// Names for what preset imports report.
enum PresetText {
    static func title(_ feature: CameraRawFeature) -> String {
        switch feature {
        case .autoSettings: String(localized: "Auto white balance and auto tone")
        case .profile: String(localized: "Profiles and creative looks")
        case .texture: String(localized: "Texture", comment: "Imported preset setting")
        case .calibration: String(localized: "Calibration", comment: "Imported preset setting")
        case .globalColorGrade: String(localized: "Global color grading")
        case .pointColor: String(localized: "Point color")
        case .blackAndWhite: String(localized: "Black and white (approximated)")
        case .localAdjustments: String(localized: "Masks and local adjustments")
        case .retouching: String(localized: "Retouching")
        case .crop: String(localized: "Crop", comment: "Imported preset setting")
        case .lensCorrections: String(localized: "Lens corrections")
        case .transform: String(localized: "Perspective corrections")
        case .defringe: String(localized: "Defringe", comment: "Imported preset setting")
        case .vignetteStyle: String(localized: "Vignette feather and style")
        case .legacyProcess: String(localized: "Older process versions (approximated)")
        }
    }

    /// The translator comment of every tool name.
    static let toolComment: StaticString = "Name of a tool in an imported preset pack. A proper name: leave it as is if there is no usual translation."

    /// A tool of a preset pack the mapping knows, by our name for it: the
    /// name table's display names (PRD #203 R11), one keyed catalog entry
    /// each (`presetPackTool.<case>`), so they never share an entry with the
    /// app's own control names.
    static func title(_ tool: LuminarTool) -> String {
        switch tool {
        case .develop: String(localized: "presetPackTool.develop", defaultValue: "Develop", comment: toolComment)
        case .rawDevelop: String(localized: "presetPackTool.rawDevelop", defaultValue: "Develop (Raw)", comment: toolComment)
        case .lookUpTable: String(localized: "presetPackTool.lookUpTable", defaultValue: "LUT Mapping", comment: toolComment)
        case .color: String(localized: "presetPackTool.color", defaultValue: "Color", comment: toolComment)
        case .colorToning: String(localized: "presetPackTool.colorToning", defaultValue: "Color Toning", comment: toolComment)
        case .grain: String(localized: "presetPackTool.grain", defaultValue: "Grain", comment: toolComment)
        case .vignette: String(localized: "presetPackTool.vignette", defaultValue: "Vignette", comment: toolComment)
        case .sharpening: String(localized: "presetPackTool.sharpening", defaultValue: "Sharpening", comment: toolComment)
        case .dehaze: String(localized: "presetPackTool.dehaze", defaultValue: "Dehaze", comment: toolComment)
        case .supercontrast: String(localized: "presetPackTool.supercontrast", defaultValue: "Supercontrast", comment: toolComment)
        case .matte: String(localized: "presetPackTool.matte", defaultValue: "Matte Look", comment: toolComment)
        case .colorBalance: String(localized: "presetPackTool.colorBalance", defaultValue: "Color Balance", comment: toolComment)
        case .warmth: String(localized: "presetPackTool.warmth", defaultValue: "Warmth", comment: toolComment)
        case .vividness: String(localized: "presetPackTool.vividness", defaultValue: "Vividness", comment: toolComment)
        case .warmAndCoolColors: String(localized: "presetPackTool.warmAndCoolColors", defaultValue: "Warm and Cool Colors", comment: toolComment)
        case .structure: String(localized: "presetPackTool.structure", defaultValue: "Structure", comment: toolComment)
        case .detailsEnhancer: String(localized: "presetPackTool.detailsEnhancer", defaultValue: "Details Enhancer", comment: toolComment)
        case .dramatic: String(localized: "presetPackTool.dramatic", defaultValue: "Dramatic", comment: toolComment)
        case .blackAndWhite: String(localized: "presetPackTool.blackAndWhite", defaultValue: "Black and White", comment: toolComment)
        case .layers: String(localized: "presetPackTool.layers", defaultValue: "Layers", comment: toolComment)
        case .accentAI: String(localized: "presetPackTool.accentAI", defaultValue: "Accent AI", comment: toolComment)
        case .skyEnhancer: String(localized: "presetPackTool.skyEnhancer", defaultValue: "Sky Enhancer", comment: toolComment)
        case .atmosphere: String(localized: "presetPackTool.atmosphere", defaultValue: "Atmosphere", comment: toolComment)
        case .glow: String(localized: "presetPackTool.glow", defaultValue: "Glow", comment: toolComment)
        case .highKey: String(localized: "presetPackTool.highKey", defaultValue: "High Key", comment: toolComment)
        case .goldenHour: String(localized: "presetPackTool.goldenHour", defaultValue: "Golden Hour", comment: toolComment)
        case .foliage: String(localized: "presetPackTool.foliage", defaultValue: "Foliage Enhancer", comment: toolComment)
        case .colorContrast: String(localized: "presetPackTool.colorContrast", defaultValue: "Color Contrast", comment: toolComment)
        case .removeColorCast: String(localized: "presetPackTool.removeColorCast", defaultValue: "Remove Color Cast", comment: toolComment)
        case .hueShift: String(localized: "presetPackTool.hueShift", defaultValue: "Hue Shift", comment: toolComment)
        case .masks: String(localized: "presetPackTool.masks", defaultValue: "Masks", comment: toolComment)
        case .smartTone: String(localized: "presetPackTool.smartTone", defaultValue: "Smart Tone", comment: toolComment)
        case .texture: String(localized: "presetPackTool.texture", defaultValue: "Texture", comment: toolComment)
        case .noiseReduction: String(localized: "presetPackTool.noiseReduction", defaultValue: "Noise Reduction", comment: toolComment)
        case .aiNoiseReduction: String(localized: "presetPackTool.aiNoiseReduction", defaultValue: "AI Noise Reduction", comment: toolComment)
        case .lensCorrection: String(localized: "presetPackTool.lensCorrection", defaultValue: "Lens Correction", comment: toolComment)
        }
    }

    /// The control an approximated tool went into, as the Adjust tab names it.
    static func title(_ control: PresetControl) -> String {
        switch control {
        case .toneCurve: AdjustText.title(Adjustments.Group.toneCurve)
        case .contrast: String(localized: "Contrast")
        case .clarity: String(localized: "Clarity")
        case .saturation: String(localized: "Saturation")
        case .vibrance: String(localized: "Vibrance")
        case .colorMixer: AdjustText.title(Adjustments.Group.colorMixer)
        case .colorGrading: AdjustText.title(.colorGrade)
        }
    }

    /// "All settings", or the groups a preset applies.
    static func groups(_ preset: AdjustmentPreset) -> String {
        if preset.includesEveryGroup { return String(localized: "All settings") }
        if preset.groups.isEmpty { return String(localized: "No settings") }
        return Adjustments.Group.presetGroups.filter(preset.groups.contains).map(AdjustText.title).joined(separator: ", ")
    }

    /// The groups of `preset` a video takes (issue #369, R8), as `groups`
    /// names them: "No settings" when none.
    static func videoGroups(_ preset: AdjustmentPreset) -> String {
        let taken = Adjustments.Group.presetGroups.filter { preset.groups.contains($0) && VideoLook.groups.contains($0) }
        if taken.isEmpty { return String(localized: "No settings") }
        return taken.map(AdjustText.title).joined(separator: ", ")
    }
}

/// The Save Preset dialog: name, collection and the groups to include.
@MainActor
struct PresetSaveDialog {
    struct Answer {
        var name: String
        var collection: String
        var groups: Set<Adjustments.Group>
    }

    let collections: [String]
    /// Checked at first.
    let modified: Set<Adjustments.Group>

    func run() async -> Answer? {
        let alert = NSAlert()
        alert.messageText = String(localized: "Save Preset")
        alert.informativeText = String(localized: "Applying the preset replaces the checked groups and leaves the others as they are. A preset with the same name in the collection is replaced.")
        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        nameField.placeholderString = String(localized: "Preset name")
        let collectionField = NSComboBox(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        collectionField.placeholderString = String(localized: "No collection")
        collectionField.addItems(withObjectValues: collections)
        collectionField.completes = true

        let groups = Adjustments.Group.presetGroups
        let boxes = groups.map { group in
            let box = NSButton(checkboxWithTitle: AdjustText.title(group), target: nil, action: nil)
            box.state = modified.contains(group) ? .on : .off
            return box
        }
        let rows = stride(from: 0, to: boxes.count, by: 2).map { index -> [NSView] in
            [boxes[index], index + 1 < boxes.count ? boxes[index + 1] : NSGridCell.emptyContentView]
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 4
        grid.columnSpacing = 16

        let caption = NSTextField(labelWithString: String(localized: "Include"))
        caption.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        caption.textColor = .secondaryLabelColor
        let collectionLabel = NSTextField(labelWithString: String(localized: "Collection"))
        collectionLabel.font = caption.font
        collectionLabel.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [nameField, collectionLabel, collectionField, caption, grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(12, after: nameField)
        stack.setCustomSpacing(12, after: collectionField)
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        nameField.widthAnchor.constraint(equalToConstant: 300).isActive = true
        collectionField.widthAnchor.constraint(equalToConstant: 300).isActive = true
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = nameField
        guard await WindowModal.run(alert) == .alertFirstButtonReturn else { return nil }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let checked = zip(groups, boxes).filter { $0.1.state == .on }.map(\.0)
        return Answer(name: name, collection: collectionField.stringValue, groups: Set(checked))
    }
}
