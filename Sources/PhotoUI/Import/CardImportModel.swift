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
    /// The same; VoiceOver hears `announcing`, a long message's beginning.
    func report(_ text: String, action: String, warning: Bool, announcing: String)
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
        didSet {
            guard oldValue != source else { return }
            // What the last import did is not about another card. With none in
            // its place, as after an eject, it stays.
            if source != nil { doneText = nil }
            scannedVolume = nil
            rescan(keepingPicks: false)
        }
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
        didSet {
            defaults.set(destination.path, forKey: Keys.destination)
            dropBackupCheck(changing: oldValue, to: destination)
            refreshBackup()
        }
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
    // The backup folder (issue #97; `BackupImport.swift`): both choices are
    // remembered, the folder also while the backup is off.
    public var makesBackup: Bool {
        didSet {
            defaults.set(makesBackup, forKey: Keys.backupEnabled)
            guard oldValue != makesBackup else { return }
            cancelBackupStart()
            refreshBackup()
            // A scan under way starts it at its end.
            if !hasBackup { dropUnlistedLook() } else if let source, !isScanning { startUnlistedLook(of: source) }
        }
    }
    public var backupFolder: URL? {
        didSet {
            defaults.set(backupFolder?.path, forKey: Keys.backupFolder)
            dropBackupCheck(changing: oldValue, to: backupFolder)
            refreshBackup()
        }
    }
    /// Whether the backup folder can be used, as last looked at; nil until then.
    public internal(set) var backupStatus: BackupFolderStatus?
    /// Which of the source's files in the library a backup covers.
    var backupCoverage = BackupCoverage()
    /// Videos of the source that Show Videos hides.
    @ObservationIgnored var hiddenVideos: [SourceFile] = []
    /// Those have been looked up in the library.
    @ObservationIgnored var hiddenVideosAreMarked = false
    /// The scan couldn't read parts of the source.
    @ObservationIgnored var hasUnreadableParts = false
    /// The volume the source's shots were read from: another card can have the
    /// same name, and so the same place, and then reads as the same source.
    /// It stays while nothing is there (`isAnotherCard`).
    @ObservationIgnored var scannedVolume: SourceVolume?
    @ObservationIgnored var backupTask: Task<Void, Never>?
    /// The check an Import started.
    @ObservationIgnored var backupStartTask: Task<Void, Never>?
    /// The folder was just chosen: what is wrong with it is announced.
    @ObservationIgnored var announcesBackupStatus = false
    /// An Import that was pressed and isn't copying yet.
    var backupStart: BackupStart?
    /// Import was pressed and the folder is being checked.
    public var isCheckingBackup: Bool { backupStart?.isChecking == true }
    /// A refusal, or the same-disk question. Its Import ends with it, unless
    /// the answer goes on with it.
    var backupAlert: BackupAlert? {
        didSet { if backupAlert == nil, !isCheckingBackup { backupStart = nil } }
    }
    /// What the running import backs up; nil when it doesn't.
    @ObservationIgnored var backupPlan: BackupPlan?
    /// Stop was pressed, and both copies of the shot in progress are finished.
    public internal(set) var isStopping = false
    /// Everything is copied, and the look through the rest of the source has no
    /// answer yet (R18, design §16.17).
    public private(set) var isWaitingForLook = false
    /// The last import's summary, when it had a backup folder.
    public internal(set) var importSummary: BackupSummary?
    public var showsImportSummary = false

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
        var plan: BackupPlan?
    }
    /// Lets a test make reads fail as they do when a card is pulled.
    @ObservationIgnored var makeImporter = { CopyImporter(catalog: $0, sidecars: $1) }
    /// Stands in for mounts a test can't make.
    @ObservationIgnored var volumeOf: (URL) -> SourceVolume? = SourceVolume.of
    /// The same for the cards that are in, and for ejecting one.
    @ObservationIgnored var mountedCards = ImportSource.mountedCards
    @ObservationIgnored var eject: @Sendable (URL) -> Bool = {
        (try? NSWorkspace.shared.unmountAndEjectDevice(at: $0)) != nil
    }
    /// The backup folder's check: a test holds it, or puts the folder on a disk of its own.
    @ObservationIgnored var checkBackupFolder: @Sendable (URL?, URL?, URL, Catalog?) async throws -> BackupFolderStatus = {
        try await BackupFolderCheck.run(folder: $0, source: $1, destination: $2, catalog: $3)
    }
    /// The look through the rest of the source (issue #97, R18), nil until it
    /// starts; and how it is done, by the source's folder and whether it is a
    /// card, so that a test can hold it.
    @ObservationIgnored var unlistedLook: UnlistedLook?
    @ObservationIgnored var lookForUnlisted: @Sendable (URL, Bool) async -> UnlistedFiles = { UnlistedFiles.look(in: $0, isCard: $1) }
    /// How long the end of an import waits for it; a test doesn't.
    @ObservationIgnored var lookWaitLimit = UnlistedLook.waitLimit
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
        static let backupEnabled = "import.backupEnabled"
        static let backupFolder = "import.backupFolder"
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
        makesBackup = defaults.bool(forKey: Keys.backupEnabled)
        backupFolder = defaults.string(forKey: Keys.backupFolder).map { URL(fileURLWithPath: $0) }
    }

    // MARK: Sources

    /// Lists mounted cards; picks `preferred` (a card that just mounted) or keeps
    /// the current source.
    public func refreshSources(preferring preferred: URL? = nil) {
        var found = mountedCards()
        if let current = source, !current.isEjectable, !found.contains(current) { found.append(current) }
        sources = found
        if let preferred {
            let mounted = found.first { $0.url.standardizedFileURL == preferred.standardizedFileURL } ?? ImportSource.describe(preferred)
            if !sources.contains(mounted) { sources.append(mounted) }
            // Not while Import waits for a check or an answer: it is for the
            // card that was on screen (issue #97, design §16.10).
            if !holdsSourceForBackup { source = mounted }
        } else if browse == nil, source == nil || !(found.contains { $0 == source }) {
            source = found.first { $0.isCard } ?? found.first
        }
        showCardInPlace()
        Task {
            await loadPresets()
            await loadServers()
        }
    }

    /// Whether a card on `volume` is another one than the source as scanned.
    /// With nothing there it isn't: the card was pulled, and may come back.
    private func isAnotherCard(_ volume: SourceVolume?) -> Bool {
        volume != nil && scannedVolume != nil && volume != scannedVolume
    }

    /// A card of the same name took the source's place, which changes nothing
    /// in `source` (design review F1). Not while an import holds the source:
    /// whatever ends that looks again.
    func showCardInPlace() {
        guard let source, !holdsSource, isAnotherCard(volumeOf(source.url)) else { return }
        rescan(keepingPicks: false)
    }

    /// A volume was mounted while the import window is open. The library app
    /// passes a card on only while its setting to open the window is on, and an
    /// open window must not go on showing a card that was swapped (F10).
    func volumeDidMount() {
        showCardInPlace()
        refreshBackup()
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
    static func run(_ panel: NSOpenPanel, in window: NSWindow?, then pick: @escaping @MainActor (URL) -> Void) {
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
    /// which starts with every shot not already in the library. Another card in
    /// the source's place is a new source, whatever the caller took it for.
    public func rescan(keepingPicks: Bool) {
        let volume = source.flatMap { volumeOf($0.url) }
        let isNewCard = isAnotherCard(volume)
        if isNewCard { doneText = nil }
        let keepingPicks = keepingPicks && !isNewCard
        // While a scan is still running no shots are shown, so the shots
        // remembered as left out carry over unchanged.
        if !keepingPicks { reportedUnreadable = [] }
        leftOut = keepingPicks ? ImportSelection.leftOut(remembered: leftOut, shown: shots, selection: selection) : []
        let keptOut = leftOut
        dropBackupStart()
        dropUnlistedLook()
        scanTask?.cancel()
        shots = []
        camera = nil
        readError = nil
        selection = []
        hiddenVideos = []
        hiddenVideosAreMarked = false
        hasUnreadableParts = false
        isScanning = false
        backupCoverage = BackupCoverage()
        refreshBackup()
        guard let source else { return }
        if let volume { scannedVolume = volume }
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
                hiddenVideos = scan.hiddenVideos
                hasUnreadableParts = !(scan.unreadable + scan.unreadableHidden).isEmpty
                reportUnreadable(scan.unreadable, of: source)
                refreshBackup()
                if hasBackup { startUnlistedLook(of: source) }
            } catch {
                // Another scan took over, or the source went: `rescan` has set the state.
                guard !Task.isCancelled else { return }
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
        guard !holdsSourceForBackup else { return }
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
    /// The same from the moment Import was pressed with a backup folder, for
    /// the source and what is listed too.
    public var holdsSource: Bool { isCopying || holdsSourceForBackup }
    public var canSelectAll: Bool { !holdsSource && shots.contains { !$0.isDuplicate } }
    public var canDeselectAll: Bool { !holdsSource && !selection.isEmpty }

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
        if makesBackup { return startBackupImport() }
        let shots = selectedShots
        guard !shots.isEmpty else { return }
        copy(shots, from: source)
    }

    /// `plan`: with a backup folder, checked just before (`startBackupImport`).
    func copy(_ shots: [SourceShot], from source: ImportSource, plan: BackupPlan? = nil) {
        let job = jobCode.trimmingCharacters(in: .whitespaces)
        if !job.isEmpty {
            recentJobCodes = Array(([job] + recentJobCodes.filter { $0 != job }).prefix(10))
        }
        let options = CopyImportOptions(
            destination: destination, template: template,
            project: existingProjectID.map(ProjectChoice.existing) ?? .new(nameTemplate: projectNameTemplate),
            jobCode: job, firstCounter: counter,
            metadata: presets.first { $0.id == presetID }?.values, backup: plan?.folder)
        let importer = makeImporter(library?.catalog, library?.sidecars)
        doneText = nil
        alertText = nil
        discardImportSummary()
        backupPlan = plan
        progress = CopyImportProgress()
        let volume = volumeOf(source.url)
        importTask = Task {
            var plan = plan
            do throws(CopyImportInterrupted) {
                let result = try await importer.run(shots: shots, sourceRoot: source.url, options: options) { update in
                    Task { @MainActor in
                        guard self.importTask != nil else { return }
                        self.progress = update
                    }
                }
                // A pulled card is an import that ended early, as below: the
                // importer keeps the counter for when the card is back.
                // So is one that left files without a copy in either folder
                // (issue #97, R16, design §16.11): the summary says to import
                // again, and the copy that did arrive is found by its name.
                let isUnfinished = result.wasCutOff || result.backup?.isComplete == false
                if !(copiesOnly && isUnfinished) { counter = result.nextCounter }
                // Before the originals or the card can go. The copy didn't wait
                // for it, and it is usually over long before the copy is.
                plan = await finishLook(of: plan)
                // Stop during the last photo or that wait: nothing is asked,
                // deleted or ejected, as after any Stop (design §8.2).
                let isStopped = plan != nil && Task.isCancelled
                copyEnded()
                if isStopped {
                    await finishEarly(result, plan: plan, volume: volume, ending: .stopped)
                } else if deletesOriginals, !result.verifiedSources.isEmpty, !QuitGuard.allowsQuit {
                    pendingDeletion = PendingDeletion(files: result.verifiedSources, source: source, volume: volume, result: result, plan: plan)
                } else {
                    await finish(result, source: source, volume: volume, plan: plan)
                }
            } catch {
                // The next import's names go on from the photos this one
                // cataloged. Without a catalog the counter stays: the next
                // import finds those photos in place by getting their names
                // again, and would copy them a second time under new ones.
                if !copiesOnly { counter = error.result.nextCounter }
                plan = await finishLook(of: plan)
                copyEnded()
                if plan != nil {
                    // The summary says it, below.
                } else if !error.isStop {
                    alert(String(localized: "Import failed: \(error.reason.localizedDescription)"), source: source, warning: true)
                } else if copiesOnly {
                    alert(String(localized: "Import cancelled. Photos copied so far are in the destination folder."), source: source)
                } else {
                    alert(String(localized: "Import cancelled. Photos copied so far are in the library."), source: source)
                }
                await finishEarly(error.result, plan: plan, volume: volume,
                                  ending: error.isStop ? .stopped : .failed(error.reason.localizedDescription))
            }
        }
    }

    /// After a Stop or a failure. The library app takes in what was copied, as
    /// after a finished import: the disk's volume can be new to it, and the
    /// project's photos are to be shown (code review C12). It stays where it is
    /// when nothing was. Nothing is deleted or ejected.
    private func finishEarly(_ result: CopyImportResult, plan: BackupPlan?, volume: SourceVolume?, ending: BackupSummary.Ending) async {
        var copied = result
        if copied.insertedVersionIDs.isEmpty { copied.project = nil }
        await tellLibrary { [copied] in await $0.didFinishCopyImport(copied) }
        rescan(keepingPicks: true)
        if let plan { showSummary(of: result, plan: plan, volume: volume, ending: ending, deletion: deletesOriginals ? .init() : nil) }
    }

    /// Has the library app take in what an import did, and waits for it. Not in
    /// the import's own task: after Stop that is cancelled, and every read of
    /// the catalog in it fails, so the new photos stayed out of the window (QA Q1).
    func tellLibrary(_ update: @escaping @MainActor (any CardImportLibrary) async -> Void) async {
        guard let library else { return }
        await Task { await update(library) }.value
    }

    /// The plan with what the look through its source found; the status says so
    /// while that takes longer than the copying.
    private func finishLook(of plan: BackupPlan?) async -> BackupPlan? {
        guard var plan else { return nil }
        isWaitingForLook = plan.look.found == nil
        plan.unlisted = await plan.look.result(within: lookWaitLimit)
        isWaitingForLook = false
        return plan
    }

    private func copyEnded() {
        importTask = nil
        progress = nil
        backupPlan = nil
        isStopping = false
    }

    public func cancelImport() {
        if importTask != nil, backupPlan != nil { isStopping = true }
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
        await waitUntilStopped()
        return true
    }

    /// After the person answered the deletion question. A card pulled in the
    /// meantime doesn't withdraw it: one put back is still cleared, file by
    /// file as each is checked again. With another card in its place, or none,
    /// or the folder gone, nothing is deleted.
    func confirmDeletion(_ delete: Bool) {
        guard let pending = pendingDeletion else { return }
        pendingDeletion = nil
        var outcome = BackupSummary.Deletion(inPlace: pending.result.keptInPlace)
        if delete, volumeOf(pending.source.url) != pending.volume {
            outcome.sourceWasGone = true
            if pending.plan == nil {
                alert(Self.sourceWasGoneSentence(pending.source.name), source: pending.source, warning: true)
            }
        } else if delete {
            let kept = CopyImporter.deleteSources(pending.files)
            outcome.couldNotDelete = kept.failed.count
            outcome.changed = kept.changed.count
            outcome.deleted = pending.files.count - kept.failed.count - kept.changed.count
            var sentences: [String] = []
            if !kept.failed.isEmpty { sentences.append(Self.couldNotDeleteSentence(kept.failed.count, source: pending.source.name)) }
            if !kept.changed.isEmpty { sentences.append(Self.changedSentence(kept.changed.count)) }
            if !sentences.isEmpty, pending.plan == nil {
                alert(sentences.joined(separator: " "), source: pending.source, warning: true)
            }
        }
        Task { await finish(pending.result, source: pending.source, volume: pending.volume, plan: pending.plan, deletion: outcome) }
    }

    static func sourceWasGoneSentence(_ name: String) -> String {
        String(localized: "No files were deleted. “\(name)” was removed or replaced after the import.",
               comment: "Delete originals: the imported card or folder is not there any more")
    }

    static func couldNotDeleteSentence(_ count: Int, source: String) -> String {
        String(localized: "\(count) files could not be deleted from \(source).")
    }

    static func changedSentence(_ count: Int) -> String {
        String(localized: "\(count) files no longer match what was copied and were not deleted.",
               comment: "Delete originals: files whose size or date differ from what was copied")
    }

    static func couldNotEjectSentence(_ name: String) -> String {
        String(localized: "\(name) could not be ejected. It may still be in use.")
    }

    /// Posts to the library's Activity item, titled Import from “‹source›”
    /// (section 1 of docs/UI_REDESIGN.md).
    func report(_ text: String, source: ImportSource, warning: Bool = false) {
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
        if isStopping { return BackupText.stopping }
        if isWaitingForLook { return BackupText.looking }
        if progress.notBackedUp > 0 { return BackupText.progress(progress) }
        let done = ByteCountFormatter.string(fromByteCount: progress.bytesDone, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: progress.bytesTotal, countStyle: .file)
        return String(localized: "File \(progress.filesDone) of \(progress.filesTotal) · \(done) of \(total)",
                      comment: "Import window and Activity: files copied, then bytes")
    }

    /// The deletion question's message.
    var deletionMessage: String {
        if pendingDeletion?.plan != nil { return backupDeletionMessage }
        var sentences = [copiesOnly
            ? String(localized: "Every one of them was copied and checked.")
            : String(localized: "Every one of them was copied and checked. Photos that were already in the library are not deleted.")]
        if let duplicates = pendingDeletion?.result.duplicates, duplicates > 0 {
            sentences.append(Self.duplicatesKeptSentence(duplicates))
        }
        if let kept = pendingDeletion?.result.keptInPlace, kept > 0 { sentences.append(Self.keptInPlaceSentence(kept)) }
        return sentences.joined(separator: " ")
    }

    static func duplicatesKeptSentence(_ count: Int) -> String {
        String(localized: "\(count) duplicates were not copied and are not deleted.",
               comment: "Delete-from-card confirmation: files left out because another file has the same content")
    }

    static func keptInPlaceSentence(_ count: Int) -> String {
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

    static func ejectedSentence(_ name: String) -> String {
        String(localized: "“\(name)” was ejected.")
    }

    /// The subtitle after an import from `source` on `volume`, unless the
    /// window shows another one by now, which can have the same name.
    func say(_ done: String, of source: ImportSource, on volume: SourceVolume?) {
        guard browse == nil else { return }
        if self.source == nil || (self.source == source && (scannedVolume == nil || scannedVolume == volume)) { doneText = done }
    }

    /// `volume`: the source's when the import began. `deletion`: what the
    /// question's answer came to, when it was asked.
    private func finish(_ result: CopyImportResult, source: ImportSource, volume: SourceVolume?, plan: BackupPlan? = nil,
                        deletion: BackupSummary.Deletion? = nil) async {
        // The subtitle when ejecting brings up another source: it names the
        // card that went (issue #97, design §16.13).
        var ejectedLine: String?
        if plan == nil, alertText == nil {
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
                say(result.duplicates > 0 ? summary
                    : String(localized: "Imported \(result.imported) files", comment: "Import window subtitle after an import"), of: source, on: volume)
                ejectedLine = summary + " " + Self.ejectedSentence(source.name)
            }
        }
        await tellLibrary { await $0.didFinishCopyImport(result) }
        // Shown once ejecting has been tried: the summary says how it went.
        var ejection: Bool?
        defer {
            if let plan {
                showSummary(of: result, plan: plan, volume: volume, deletion: deletion ?? (deletesOriginals ? .init(inPlace: result.keptInPlace) : nil),
                            ejected: ejection)
            }
        }
        // Not a card that was pulled, nor another one in its place by now.
        if ejectsWhenDone, source.isEjectable, volumeOf(source.url) == volume {
            // A new URL: the one from before a card was put back still means
            // the mount that is gone, and doesn't eject.
            let url = URL(fileURLWithPath: source.url.path, isDirectory: true)
            let ejected = await Task.detached { [eject] in eject(url) }.value
            ejection = ejected
            if ejected {
                self.source = nil
                refreshSources()
                // After the refresh: that, or the unmount before it, cleared
                // the line with the change of source.
                if let ejectedLine, self.source != nil { doneText = ejectedLine }
            } else if plan == nil {
                alert(Self.couldNotEjectSentence(source.name), source: source, warning: true)
            }
        } else {
            rescan(keepingPicks: true)
        }
    }
}
