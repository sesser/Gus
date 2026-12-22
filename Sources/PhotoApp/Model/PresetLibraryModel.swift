import AppKit
import Observation
import OSLog
import PhotoCore
import PhotoUI
import UniformTypeIdentifiers

/// The library's adjustment presets (issue #404, L2), beside
/// `LookTableLibraryModel`: the list, saving the focused photo's
/// adjustments, the preset manager's edits, importing (with the manager's
/// Import Report page) and exporting. It reaches the catalog, the look-up
/// table store, Activity and the window's sheets through `library`.
/// Applying a preset stays on `LibraryModel`: it is a batch edit, with the
/// lens frame question, the editor and undo. So does `presetSheetWaits`,
/// which belongs to the window's one-sheet-at-a-time rules (`LibraryModal`),
/// and the import alert (`presetImportSummary`), one of those sheets.
@MainActor
@Observable
final class PresetLibraryModel {
    @ObservationIgnored weak var library: LibraryModel?
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "library")

    /// Every preset, by collection and name (`Catalog.adjustmentPresets`).
    var presets: [AdjustmentPreset] = []
    /// What the last import with a preset pack did, read on the preset
    /// manager's Import Report page; replaced by the next, never stored.
    var importReport: PresetImport.Result?
    /// The preset manager's page: its presets, or the import report.
    var managerPage = PresetManagerPage.list
    /// Preset imports started and not finished; they run one after another.
    var pendingImports = 0
    /// The newest preset import, which the next one waits for.
    var importChain: Task<Void, Never>?

    // MARK: Listing

    /// Lists the presets as saved once no write is left, so a change still on
    /// its way is never followed by a list from before it. A list that can't
    /// be read leaves the one shown.
    func refresh() async {
        guard let library else { return }
        let catalog = library.catalog
        do {
            try await library.writes.read { try await catalog.adjustmentPresets() } apply: { presets = $0 }
        } catch is CancellationError {
        } catch {
            Self.log.error("Loading presets failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Presets in no collection first, then each collection.
    var collections: [AdjustmentPresetCollection] {
        AdjustmentPresetCollection.grouping(presets)
    }

    /// Names of the collections presets are in.
    var collectionNames: [String] {
        collections.map(\.name).filter { !$0.isEmpty }
    }

    // MARK: Saving

    /// Saves the focused photo's adjustments under `name` in `collection`
    /// (replacing a preset of that name there), with `groups` or the photo's
    /// modified ones.
    func save(named name: String, collection: String = "", groups: Set<Adjustments.Group>? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let collection = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library else { return }
        let catalog = library.catalog
        Task {
            guard let values = await library.focusedAdjustments() else { return }
            let preset = AdjustmentPreset(name: name, collection: collection, groups: groups ?? values.modifiedGroups,
                                          adjustments: values)
            // After the changes made before it: a deletion still waiting would
            // take the new preset along with the row it replaces.
            await library.writes.settled()
            do {
                _ = try await catalog.saveAdjustmentPreset(preset)
            } catch {
                library.report(String(localized: "Could not save the preset: \(error.localizedDescription)"), action: ActivityTitle.saveAsPreset,
                       warning: true)
            }
            await refresh()
        }
    }

    /// Asks for a name, a collection and the groups to include, then saves a preset.
    func promptToSave() {
        guard let library else { return }
        Task {
            guard let values = await library.focusedAdjustments() else { return }
            let dialog = PresetSaveDialog(collections: collectionNames, modified: values.modifiedGroups)
            guard let answer = await dialog.run() else { return }
            save(named: answer.name, collection: answer.collection, groups: answer.groups)
        }
    }

    // MARK: Managing

    /// Shows a change to the presets at once and saves it in its turn among
    /// the window's writes, then lists them as saved. A failure is said as
    /// every failed save is (`LibraryModel.persist`, issue #399), and the list
    /// then shows what is saved.
    ///
    /// The write states only what changed, never a row copied from the list:
    /// the list can be older than writes still on their way.
    private func change(_ show: (inout [AdjustmentPreset]) -> Void,
                        saving write: @escaping @Sendable (Catalog) async throws -> Void) {
        guard let library else { return }
        let catalog = library.catalog
        show(&presets)
        library.persist { try await write(catalog) }
        Task { await refresh() }
    }

    /// Changes a preset's name, collection or one of its groups. A group
    /// turned on is listed only once saved: a listed preset holds no values
    /// for a group that was off, and would apply and export its defaults.
    func change(_ preset: AdjustmentPreset, _ change: AdjustmentPresetChange) {
        guard let id = preset.id else { return }
        if case .name(let name) = change, name.trimmingCharacters(in: .whitespaces).isEmpty { return }
        self.change { presets in
            if case .includes(_, true) = change { return }
            for index in presets.indices where presets[index].id == id { change.apply(to: &presets[index]) }
        } saving: { try await $0.changeAdjustmentPreset(id: id, change) }
    }

    func delete(_ preset: AdjustmentPreset) {
        guard let id = preset.id else { return }
        change { $0.removeAll { $0.id == id } } saving: { try await $0.deleteAdjustmentPreset(id: id) }
    }

    func renameCollection(_ collection: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != collection else { return }
        change { presets in
            for index in presets.indices where presets[index].collection == collection { presets[index].collection = name }
        } saving: { try await $0.renameAdjustmentPresetCollection(collection, to: name) }
    }

    func deleteCollection(_ collection: String) {
        change { $0.removeAll { $0.collection == collection } } saving: { try await $0.deleteAdjustmentPresets(inCollection: collection) }
    }

    // MARK: Importing

    static var fileTypes: [UTType] {
        PresetImport.fileExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    /// True while a preset import runs (or waits for one that does).
    var isImporting: Bool { pendingImports > 0 }

    /// Asks for preset files or folders, then imports them.
    func chooseImport() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Self.fileTypes
        panel.prompt = String(localized: "Import")
        panel.message = String(localized: "Choose presets (.\(PresetFile.fileExtension), .lrtemplate, .xmp, .dng or .lnpc), or folders of them.")
        Task {
            guard await WindowModal.run(panel), !panel.urls.isEmpty else { return }
            await importPresets(panel.urls)
        }
    }

    /// Reads and saves the presets in `urls`, then shows what was imported:
    /// the preset manager's Import Report page when a preset pack was among
    /// the files (the sheet opens on it if it is not up), otherwise an alert.
    /// Imports run one after another.
    @discardableResult
    func importPresets(_ urls: [URL], showsSummary: Bool = true) async -> PresetImport.Result? {
        let previous = importChain
        pendingImports += 1
        let task = Task { @MainActor () -> PresetImport.Result? in
            await previous?.value
            defer { self.pendingImports -= 1 }
            return await self.runImport(urls, showsSummary: showsSummary)
        }
        importChain = Task { _ = await task.value }
        return await task.value
    }

    private func runImport(_ urls: [URL], showsSummary: Bool) async -> PresetImport.Result? {
        guard let library else { return nil }
        let language = PresetImport.systemLanguage
        let scan = await Task.detached(priority: .userInitiated) { PresetImport.scan(urls, language: language) }.value
        // As in `save`: a collection removed before the import goes first.
        await library.writes.settled()
        let result: PresetImport.Result
        do {
            result = try await PresetImport.run(scan, catalog: library.catalog, store: library.lookTables)
        } catch {
            library.report(String(localized: "Could not import the presets: \(error.localizedDescription)"), action: ActivityTitle.importPresets,
                   warning: true)
            return nil
        }
        await refresh()
        if result.addedTables > 0 { await library.lookTableLibrary.reload() }
        library.lookTablesArrived(result.installedTables)
        if result.includesPacks {
            importReport = result
            if showsSummary {
                managerPage = .report
                library.openPresetSheetWhenFree()
                AccessibilityText.announce(PresetReportText.summary(of: result), priority: .medium)
            }
        } else if showsSummary {
            library.presetImportSummary = Self.summary(of: result)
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
    func exportPresets(_ presets: [AdjustmentPreset], suggestedName: String) {
        guard !presets.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = UTType(filenameExtension: PresetFile.fileExtension).map { [$0] } ?? []
        panel.nameFieldStringValue = "\(suggestedName).\(PresetFile.fileExtension)"
        panel.message = String(localized: "Look-up tables the presets use are saved in the file.")
        Task {
            guard await WindowModal.run(panel), let url = panel.url else { return }
            do {
                try write(presets, to: url)
            } catch PresetFile.Failure.tooLarge {
                library?.report(String(localized: "Could not export the presets: their look-up tables make the file too large. Export fewer presets at a time.",
                                       comment: "Activity message"), action: ActivityTitle.exportPresets, warning: true)
            } catch {
                library?.report(String(localized: "Could not export the presets: \(error.localizedDescription)"), action: ActivityTitle.exportPresets,
                       warning: true)
            }
        }
    }

    func write(_ presets: [AdjustmentPreset], to url: URL) throws {
        guard let library else { throw CocoaError(.fileWriteUnknown) }
        try PresetFile(presets: presets, store: library.lookTables).data().write(to: url, options: .atomic)
    }
}
