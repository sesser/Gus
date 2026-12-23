import AppKit
import Observation
import PhotoCore
import os

/// A place to import from by copying: a card (or camera mounted as a disk) or
/// any folder.
public struct ImportSource: Hashable, Identifiable {
    public var url: URL
    public var name: String
    /// Has a DCIM folder.
    public var isCard: Bool
    public var isEjectable: Bool

    public var id: URL { url }

    /// Cards are scanned from their DCIM folder.
    public var scanRoot: URL {
        isCard ? url.appending(path: "DCIM", directoryHint: .isDirectory) : url
    }

    public static func describe(_ url: URL) -> ImportSource {
        let values = try? url.resourceValues(forKeys: [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeLocalizedNameKey,
                                                       .isVolumeKey])
        let isVolume = values?.isVolume == true
        let isEjectable = isVolume && (values?.volumeIsEjectable == true || values?.volumeIsRemovable == true)
        return ImportSource(url: url, name: (isVolume ? values?.volumeLocalizedName : nil) ?? url.lastPathComponent,
                            isCard: hasDCIM(url), isEjectable: isEjectable)
    }

    public static func hasDCIM(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.appending(path: "DCIM").path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// Mounted volumes that look like cards or removable disks.
    public static func mountedCards() -> [ImportSource] {
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeLocalizedNameKey, .isVolumeKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return volumes.map(describe).filter { $0.isCard || $0.isEjectable }.sorted { $0.name < $1.name }
    }
}

/// The library a copying import adds to. The standalone importer has none and
/// only copies.
@MainActor
public protocol CardImportLibrary: AnyObject {
    var catalog: Catalog { get }
    var sidecars: SidecarSync { get }
    var projects: [ProjectSummary] { get }
    func refreshProjects() async
    func didFinishCopyImport(_ result: CopyImportResult) async
    /// Posts a message to the library window's Activity item.
    func report(_ text: String, action: String, warning: Bool)
    /// Where server keys are kept (issue #271, R1): the Keychain, or memory in
    /// a scripted launch.
    var remoteKeyStore: any RemoteKeyStore { get }
    /// The server a publish runs to (issue #28, design §4: its Edit Server…
    /// and Remove Server… are dimmed meanwhile), by its connection's uuid.
    var publishingServerUUID: String? { get }
    /// A server was added, edited or removed here: publishing reads its
    /// servers again (publishing review F4).
    func remoteServersChanged()
}

/// State of the import window.
@MainActor
@Observable
public final class CardImportModel {
    /// Nil in the standalone importer: copies are not catalogued, nothing is
    /// marked as already in the library, and there is no project to choose.
    @ObservationIgnored public weak var library: (any CardImportLibrary)?
    @ObservationIgnored let metadataReader: any MetadataReader
    @ObservationIgnored private let presetStore: any MetadataPresetStore
    @ObservationIgnored private var volumeObservers: [any NSObjectProtocol] = []

    public var copiesOnly: Bool { library == nil }

    // MARK: Source

    public private(set) var sources: [ImportSource] = []
    /// A card or folder; nil while a server is the source (`browse`).
    public var source: ImportSource? {
        didSet { if oldValue != source { rescan(keepingPicks: false) } }
    }
    /// What the grid shows: a card's or folder's shots, or a server's photos
    /// as one-file shots (`ServerBrowse`).
    public internal(set) var shots: [SourceShot] = []

    // MARK: Servers (issue #271)

    /// Saved server connections, by name (library app only).
    public internal(set) var servers: [RemoteServiceRecord] = []
    /// The server being browsed, when a server is the source.
    public internal(set) var browse: ServerBrowse?
    /// The Server sheet, while it is shown.
    public var serverSheet: ServerSheetModel?
    /// The server Remove Server… asks about.
    public var removingServer: RemoteServiceRecord?
    /// An alert with a title and a message: a server import's (design §6.2,
    /// §6.3), or what of a card or folder can't be read (issue #401).
    public var serverAlert: ServerAlert?
    @ObservationIgnored var serverImportName = ""
    /// Remove Server… pressed in the sheet: asked when the sheet is gone (S3).
    @ObservationIgnored var removalAfterSheet: RemoteServiceRecord?
    /// After Add or Save the grid takes the keyboard when it appears (S4).
    @ObservationIgnored var focusesGridWhenShown = false

    /// A card, a folder or a server is chosen.
    public var hasSource: Bool { source != nil || browse != nil }
    /// The source's name, for the window and the quit question.
    public var sourceName: String? { browse?.service.name ?? source?.name }
    /// The newest photo's camera, for the window's subtitle.
    public private(set) var camera: CameraSummary?
    public private(set) var isScanning = false
    /// Why the source could not be read; the grid says so with Rescan.
    public private(set) var readError: String?
    public internal(set) var selection: Set<URL> = []
    var showsDuplicates = false
    /// The options inspector (View ▸ Show / Hide Options).
    public var showsOptions = true
    /// Shots the person left out of this source, kept across its scans
    /// (`ImportSelection`). Cleared when the source changes.
    @ObservationIgnored private var leftOut: Set<URL> = []
    /// Paths of this source already said to be unreadable (`reportUnreadable`).
    @ObservationIgnored private var reportedUnreadable: Set<String> = []
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored var lastClicked: URL?

    /// A server's marked photos stay visible (design §4.5, D8).
    var visibleShots: [SourceShot] {
        showsDuplicates || browse != nil ? shots : shots.filter { !$0.isDuplicate }
    }

    public var duplicateCount: Int { shots.filter(\.isDuplicate).count }

    public var selectedShots: [SourceShot] {
        shots.filter { selection.contains($0.id) && !$0.isDuplicate }
    }

    // MARK: Options (remembered)

    public var destination: URL {
        didSet { defaults.set(destination.path, forKey: Keys.destination) }
    }
    var folderTemplate: String {
        didSet { defaults.set(folderTemplate, forKey: Keys.folderTemplate) }
    }
    var fileTemplate: String {
        didSet { defaults.set(fileTemplate, forKey: Keys.fileTemplate) }
    }
    var projectNameTemplate: String {
        didSet { defaults.set(projectNameTemplate, forKey: Keys.projectName) }
    }
    /// nil: a new project.
    var existingProjectID: Int64?
    public var jobCode = ""
    var recentJobCodes: [String] {
        didSet { defaults.set(recentJobCodes, forKey: Keys.jobCodes) }
    }
    var presets: [MetadataPreset] = []
    var presetID: Int64? {
        didSet { defaults.set(presetID.map { Int($0) } ?? 0, forKey: Keys.preset) }
    }
    public var ejectsWhenDone: Bool {
        didSet { defaults.set(ejectsWhenDone, forKey: Keys.eject) }
    }
    var includesVideos: Bool {
        didSet {
            defaults.set(includesVideos, forKey: Keys.videos)
            if oldValue != includesVideos { rescan(keepingPicks: true) }
        }
    }
    /// Not remembered: deleting from the card is decided each time.
    public var deletesOriginals = false
    var counter: Int {
        didSet { defaults.set(counter, forKey: Keys.counter) }
    }

    var template: ImportTemplate { ImportTemplate(folder: folderTemplate, fileName: fileTemplate) }

    // MARK: Running

    public internal(set) var progress: CopyImportProgress? {
        didSet { if (oldValue == nil) != (progress == nil) { progressStarted = progress == nil ? nil : Date() } }
    }
    /// When the running copy started (File ▸ Stop names the newest job).
    public private(set) var progressStarted: Date?
    /// The deletion question. It keeps its own source: the card can be pulled,
    /// and another chosen, while it is up or before the window opens to show it.
    struct PendingDeletion {
        var files: [VerifiedSource]
        var source: ImportSource
        var volume: SourceVolume?
        var result: CopyImportResult
    }
    /// Lets a test make reads fail as they do when a card is pulled.
    @ObservationIgnored var makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
    /// Stands in for mounts a test can't make.
    @ObservationIgnored var volumeOf: (URL) -> SourceVolume? = SourceVolume.of
    /// Verified files waiting for the person to confirm their deletion.
    private(set) var pendingDeletion: PendingDeletion?
    /// "Imported 412 files": the subtitle after an import, until the
    /// selection or the source changes.
    public internal(set) var doneText: String?
    /// Cancellation, failures, eject failure: a window-modal alert.
    public var alertText: String?
    @ObservationIgnored var importTask: Task<Void, Never>?

    public var isImporting: Bool { importTask != nil }

    private let defaults: UserDefaults
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "card-import")

    private enum Keys {
        static let destination = "import.destination"
        static let folderTemplate = "import.folderTemplate"
        static let fileTemplate = "import.fileTemplate"
        static let projectName = "import.projectNameTemplate"
        static let jobCodes = "import.recentJobCodes"
        static let preset = "import.metadataPreset"
        static let eject = "import.ejectWhenDone"
        static let counter = "import.counter"
        static let videos = "import.includeVideos"
    }

    /// `presets`: the catalog in the library app, preferences in the
    /// standalone importer. `defaults` holds the remembered options.
    public init(metadataReader: any MetadataReader, presets: any MetadataPresetStore, defaults: UserDefaults = .standard) {
        self.metadataReader = metadataReader
        presetStore = presets
        self.defaults = defaults
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Pictures")
        destination = defaults.string(forKey: Keys.destination).map { URL(fileURLWithPath: $0) } ?? pictures
        folderTemplate = defaults.string(forKey: Keys.folderTemplate) ?? ImportTemplate().folder
        fileTemplate = defaults.string(forKey: Keys.fileTemplate) ?? ImportTemplate().fileName
        projectNameTemplate = defaults.string(forKey: Keys.projectName) ?? "{capture:yyyy-MM-dd} {job}"
        recentJobCodes = defaults.stringArray(forKey: Keys.jobCodes) ?? []
        let preset = defaults.integer(forKey: Keys.preset)
        presetID = preset == 0 ? nil : Int64(preset)
        ejectsWhenDone = defaults.bool(forKey: Keys.eject)
        counter = max(1, defaults.integer(forKey: Keys.counter))
        includesVideos = defaults.object(forKey: Keys.videos) as? Bool ?? true
    }

    // MARK: Sources

    /// Lists mounted cards; picks `preferred` (a card that just mounted) or keeps
    /// the current source.
    public func refreshSources(preferring preferred: URL? = nil) {
        var found = ImportSource.mountedCards()
        if let current = source, !current.isEjectable, !found.contains(current) { found.append(current) }
        sources = found
        if let preferred {
            source = found.first { $0.url.standardizedFileURL == preferred.standardizedFileURL } ?? ImportSource.describe(preferred)
            if let source, !sources.contains(source) { sources.append(source) }
        } else if browse == nil, source == nil || !(found.contains { $0 == source }) {
            source = found.first { $0.isCard } ?? found.first
        }
        Task {
            await loadPresets()
            await loadServers()
        }
    }

    /// Follows cards as they come and go, switching to a card when it mounts.
    /// The standalone importer uses this; the library app opens the window
    /// itself when a card mounts.
    public func followCards() {
        guard volumeObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            volumeObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let mounted = name == NSWorkspace.didMountNotification
                    ? notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL : nil
                Task { @MainActor in
                    guard let self, !self.isImporting else { return }
                    if let mounted, ImportSource.hasDCIM(mounted) {
                        self.refreshSources(preferring: mounted)
                    } else {
                        self.refreshSources()
                    }
                }
            })
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choose Folder", comment: "Open panel prompt")
        panel.message = copiesOnly
            ? String(localized: "Choose a folder to import from. Its photos are copied to the destination folder.")
            : String(localized: "Choose a folder to import from. Its photos are copied into the library's folders.")
        Self.run(panel, in: window) { [weak self] url in
            guard let self else { return }
            let chosen = ImportSource.describe(url)
            if !self.sources.contains(chosen) { self.sources.append(chosen) }
            self.choose(chosen)
        }
    }

    /// The import window, for window-modal panels (set by the window).
    @ObservationIgnored public weak var window: NSWindow?

    /// Attached to the import window as a sheet; app-modal only without one.
    private static func run(_ panel: NSOpenPanel, in window: NSWindow?, then pick: @escaping @MainActor (URL) -> Void) {
        guard let window else {
            if panel.runModal() == .OK, let url = panel.url { pick(url) }
            return
        }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { pick(url) }
        }
    }

    func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = destination
        panel.prompt = String(localized: "Choose Folder", comment: "Open panel prompt")
        panel.message = String(localized: "Choose where imported photos are copied to.")
        Self.run(panel, in: window) { [weak self] url in self?.destination = url }
    }

    /// The person picked a source: what the last import said is done with.
    func choose(_ source: ImportSource) {
        doneText = nil
        closeServer()
        self.source = source
    }

    /// Scans the source again. `keepingPicks`: the same source, so shots the
    /// person left out stay out (`ImportSelection`); false for a new source,
    /// which starts with every shot not already in the library.
    public func rescan(keepingPicks: Bool) {
        // While a scan is still running no shots are shown, so the shots
        // remembered as left out carry over unchanged.
        if !keepingPicks { reportedUnreadable = [] }
        leftOut = keepingPicks ? ImportSelection.leftOut(remembered: leftOut, shown: shots, selection: selection) : []
        let keptOut = leftOut
        scanTask?.cancel()
        shots = []
        camera = nil
        readError = nil
        selection = []
        guard let source else { return }
        let reader = metadataReader
        let catalog = library?.catalog
        let videos = includesVideos
        isScanning = true
        scanTask = Task {
            do {
                let scan = try await SourceScanner.scanSource(source.scanRoot, reader: reader, includingVideos: videos)
                let found = scan.shots
                let marked = if let catalog { try await SourceScanner.markDuplicates(in: found, catalog: catalog) } else { found }
                guard !Task.isCancelled else { return }
                shots = marked
                camera = CameraSummary(newestOf: marked)
                selection = ImportSelection.selection(for: marked, leftOut: keptOut)
                reportUnreadable(scan.unreadable, of: source)
            } catch is CancellationError {
            } catch {
                readError = error.localizedDescription
                report(String(localized: "Could not read \(source.name): \(error.localizedDescription)"), source: source,
                       warning: true)
            }
            isScanning = false
        }
    }

    /// Says once per source which folders of it can't be read (issue #401):
    /// before the import, so a card isn't taken for fully copied and erased.
    /// Scans of the same source again name only what is new.
    private func reportUnreadable(_ unreadable: [ImportFailure], of source: ImportSource) {
        let new = unreadable.filter { reportedUnreadable.insert($0.path).inserted }
        guard !new.isEmpty else { return }
        serverAlert = UnreadableText.alert(new, of: source.name, root: source.url)
        report(UnreadableText.activity(new, of: source.name, root: source.url), source: source, warning: true)
    }

    // MARK: Selection

    /// Click toggles a shot; shift-click sets the range since the last click to
    /// the clicked shot's new state.
    func click(_ shot: SourceShot, extend: Bool) {
        let visible = visibleShots
        let selecting = !selection.contains(shot.id)
        if extend, let anchor = lastClicked, let from = visible.firstIndex(where: { $0.id == anchor }),
           let to = visible.firstIndex(where: { $0.id == shot.id }) {
            for index in min(from, to)...max(from, to) where !visible[index].isDuplicate {
                if selecting { selection.insert(visible[index].id) } else { selection.remove(visible[index].id) }
            }
        } else if selecting {
            selection.insert(shot.id)
        } else {
            selection.remove(shot.id)
        }
        lastClicked = shot.id
        doneText = nil
    }

    /// A copy is running (or starting): the selection can't change
    /// (design.md I16: the Edit menu, the Selection pull-down and the grid's
    /// context menu share these rules).
    var isCopying: Bool { progress != nil || isImporting }
    public var canSelectAll: Bool { !isCopying && shots.contains { !$0.isDuplicate } }
    public var canDeselectAll: Bool { !isCopying && !selection.isEmpty }

    func selectAll() {
        selection = ImportSelection.all(of: shots)
        doneText = nil
    }

    func selectNone() {
        selection = []
        doneText = nil
    }

    // MARK: Presets

    func loadPresets() async {
        presets = (try? await presetStore.metadataPresets()) ?? []
        if let presetID, !presets.contains(where: { $0.id == presetID }) { self.presetID = nil }
    }

    func savePreset(_ preset: MetadataPreset) {
        let store = presetStore
        Task {
            let saved = try? await store.saveMetadataPreset(preset)
            await loadPresets()
            if let id = saved?.id { presetID = id }
        }
    }

    func deletePreset(_ id: Int64) {
        let store = presetStore
        Task {
            try? await store.deleteMetadataPreset(id: id)
            await loadPresets()
        }
    }

    // MARK: Importing

    /// The first selected shot, as the templates see it.
    var exampleContext: TemplateContext? {
        guard let shot = selectedShots.first ?? visibleShots.first else { return nil }
        let metadata = shot.primary.metadata
        return TemplateContext(captureDate: metadata.captureDate, captureOffsetSeconds: metadata.captureOffsetSeconds,
                               fileDate: shot.primary.modifiedAt, importDate: Date(), make: metadata.cameraMake,
                               model: metadata.cameraModel, serial: metadata.cameraSerial, lens: metadata.lensModel,
                               originalName: shot.primary.name, sequence: 1, counter: counter, jobCode: jobCode)
    }

    /// What the templates make of the first selected shot.
    var example: String? {
        exampleContext.map(template.example)
    }

    public func startImport() {
        if browse != nil { return startServerImport() }
        guard let source, importTask == nil else { return }
        let shots = selectedShots
        guard !shots.isEmpty else { return }
        let job = jobCode.trimmingCharacters(in: .whitespaces)
        if !job.isEmpty {
            recentJobCodes = Array(([job] + recentJobCodes.filter { $0 != job }).prefix(10))
        }
        let options = CopyImportOptions(
            destination: destination, template: template,
            project: existingProjectID.map(ProjectChoice.existing) ?? .new(nameTemplate: projectNameTemplate),
            jobCode: job, firstCounter: counter,
            metadata: presets.first { $0.id == presetID }?.values)
        let importer = makeImporter(library?.catalog, library?.sidecars)
        doneText = nil
        alertText = nil
        progress = CopyImportProgress()
        let volume = volumeOf(source.url)
        importTask = Task {
            do throws(CopyImportInterrupted) {
                let result = try await importer.run(shots: shots, sourceRoot: source.url, options: options) { update in
                    Task { @MainActor in
                        guard self.importTask != nil else { return }
                        self.progress = update
                    }
                }
                // A pulled card is an import that ended early, as below: the
                // importer keeps the counter for when the card is back.
                if !(copiesOnly && result.wasCutOff) { counter = result.nextCounter }
                importTask = nil
                progress = nil
                if deletesOriginals, !result.verifiedSources.isEmpty, !QuitGuard.allowsQuit {
                    pendingDeletion = PendingDeletion(files: result.verifiedSources, source: source, volume: volume, result: result)
                } else {
                    await finish(result, source: source, volume: volume)
                }
            } catch {
                // The next import's names go on from the photos this one
                // cataloged. Without a catalog the counter stays: the next
                // import finds those photos in place by getting their names
                // again, and would copy them a second time under new ones.
                if !copiesOnly { counter = error.result.nextCounter }
                importTask = nil
                progress = nil
                if !error.isStop {
                    alert(String(localized: "Import failed: \(error.reason.localizedDescription)"), source: source, warning: true)
                } else if copiesOnly {
                    alert(String(localized: "Import cancelled. Photos copied so far are in the destination folder."), source: source)
                } else {
                    alert(String(localized: "Import cancelled. Photos copied so far are in the library."), source: source)
                }
                await library?.refreshProjects()
                rescan(keepingPicks: true)
            }
        }
    }

    public func cancelImport() {
        importTask?.cancel()
    }

    /// The standalone importer asks before a quit or a window close stops
    /// a copy; true when it may go ahead (Stop and Quit, or nothing running).
    public func confirmQuit(_ trigger: QuitConfirmation.Trigger) async -> Bool {
        guard !QuitGuard.allowsQuit,
              let confirmation = QuitConfirmation.needed(app: copiesOnly ? .importer : .library, trigger: trigger,
                                                         isCopying: isImporting)
        else { return true }
        let text = QuitGuard.text(for: confirmation, source: sourceName ?? "", copied: progress?.filesImported ?? 0,
                                  total: progress?.filesTotal ?? 0)
        guard await QuitGuard.ask(text, in: window) else { return false }
        cancelImport()
        // The copy finishes the shot it was putting in place, or removes its
        // hidden partial file, before the app goes (as in the library app's
        // quit), and says nothing more.
        await waitUntilDone(timeout: .seconds(10))
        return true
    }

    /// After the person answered the deletion question. A card pulled in the
    /// meantime doesn't withdraw it: one put back is still cleared, file by
    /// file as each is checked again. With another card in its place, or none,
    /// or the folder gone, nothing is deleted.
    func confirmDeletion(_ delete: Bool) {
        guard let pending = pendingDeletion else { return }
        pendingDeletion = nil
        if delete, volumeOf(pending.source.url) != pending.volume {
            alert(String(localized: "No files were deleted. “\(pending.source.name)” was removed or replaced after the import.",
                         comment: "Delete originals: the imported card or folder is not there any more"),
                  source: pending.source, warning: true)
        } else if delete {
            let kept = CopyImporter.deleteSources(pending.files)
            var sentences: [String] = []
            if !kept.failed.isEmpty {
                sentences.append(String(localized: "\(kept.failed.count) files could not be deleted from \(pending.source.name)."))
            }
            if !kept.changed.isEmpty {
                sentences.append(String(localized: "\(kept.changed.count) files no longer match what was copied and were not deleted.",
                                        comment: "Delete originals: files whose size or date differ from what was copied"))
            }
            if !sentences.isEmpty { alert(sentences.joined(separator: " "), source: pending.source, warning: true) }
        }
        Task { await finish(pending.result, source: pending.source, volume: pending.volume) }
    }

    /// Posts to the library's Activity item, titled Import from “‹source›”
    /// (section 1 of docs/UI_REDESIGN.md).
    private func report(_ text: String, source: ImportSource, warning: Bool = false) {
        library?.report(text, action: Self.activityTitle(source), warning: warning)
    }

    public static func activityTitle(_ source: ImportSource) -> String {
        activityTitle(name: source.name)
    }

    public static func activityTitle(name: String) -> String {
        String(localized: "Import from “\(name)”", comment: "Activity row title: a copying import")
    }

    /// While copying: "File 12 of 412 · 1.2 of 18 GB", for the import
    /// window's toolbar and the library's Activity item (the copy goes on
    /// when the window closes).
    public var progressDetail: String? {
        guard let progress else { return nil }
        // A server request being tried again (design §6.1).
        if progress.waitingForServer, let name = sourceName { return ServerText.waiting(name) }
        let done = ByteCountFormatter.string(fromByteCount: progress.bytesDone, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: progress.bytesTotal, countStyle: .file)
        return String(localized: "File \(progress.filesDone) of \(progress.filesTotal) · \(done) of \(total)",
                      comment: "Import window and Activity: files copied, then bytes")
    }

    /// The deletion question's message.
    var deletionMessage: String {
        var sentences = [copiesOnly
            ? String(localized: "Every one of them was copied and checked.")
            : String(localized: "Every one of them was copied and checked. Photos that were already in the library are not deleted.")]
        if let duplicates = pendingDeletion?.result.duplicates, duplicates > 0 {
            sentences.append(String(localized: "\(duplicates) duplicates were not copied and are not deleted.",
                                    comment: "Delete-from-card confirmation: files left out because another file has the same content"))
        }
        if let kept = pendingDeletion?.result.keptInPlace, kept > 0 { sentences.append(Self.keptInPlaceSentence(kept)) }
        return sentences.joined(separator: " ")
    }

    private static func keptInPlaceSentence(_ count: Int) -> String {
        String(localized: "\(count) files were already in the destination folder and are not deleted.",
               comment: "Delete originals: files left alone because each is already where the import puts it")
    }

    /// What an import that reached its last shot did: "Imported 3 files. 1
    /// duplicate was not copied."
    static func summary(_ result: CopyImportResult) -> String {
        let imported = result.imported
        let failures = result.failures.count
        let duplicates = result.duplicates
        var sentences = [failures > 0
            ? String(localized: "Imported \(imported) files. \(failures) could not be copied.")
            : String(localized: "Imported \(imported) files.")]
        if duplicates > 0 {
            sentences.append(String(localized: "\(duplicates) duplicates were not copied.",
                                    comment: "Card or folder import report: files left out because another file has the same content"))
        }
        return sentences.joined(separator: " ")
    }

    /// A window-modal alert in the import window, and the Activity row. After
    /// Stop and Quit no alert comes up in the app that is quitting.
    private func alert(_ text: String, source: ImportSource, warning: Bool = false) {
        if !QuitGuard.allowsQuit { alertText = text }
        report(text, source: source, warning: warning)
    }

    /// `volume`: the source's when the import began.
    private func finish(_ result: CopyImportResult, source: ImportSource, volume: SourceVolume?) async {
        if alertText == nil {
            let summary = Self.summary(result)
            let failed = !result.failures.isEmpty
            if deletesOriginals, result.verifiedSources.isEmpty, result.keptInPlace > 0 {
                // The originals were to be deleted and no question came up:
                // say why, as an alert (design review D6).
                alert(summary + " " + Self.keptInPlaceSentence(result.keptInPlace), source: source, warning: failed)
            } else if failed {
                alert(summary, source: source, warning: true)
            } else {
                report(summary, source: source)
            }
            if !failed {
                // The importer has no Activity item, so the window says it all.
                doneText = result.duplicates > 0 ? summary
                    : String(localized: "Imported \(result.imported) files", comment: "Import window subtitle after an import")
            }
        }
        await library?.didFinishCopyImport(result)
        // Not a card that was pulled, nor another one in its place by now.
        if ejectsWhenDone, source.isEjectable, volumeOf(source.url) == volume {
            // A new URL: the one from before a card was put back still means
            // the mount that is gone, and doesn't eject.
            let url = URL(fileURLWithPath: source.url.path, isDirectory: true)
            let ejected = await Task.detached { (try? NSWorkspace.shared.unmountAndEjectDevice(at: url)) != nil }.value
            if ejected {
                self.source = nil
                refreshSources()
            } else {
                alert(String(localized: "\(source.name) could not be ejected. It may still be in use."), source: source, warning: true)
            }
        } else {
            rescan(keepingPicks: true)
        }
    }
}
