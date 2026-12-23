import AppKit
import os
import PhotoCore
import PhotoUI
import SwiftUI

/// File ▸ Publish… (issue #28): the sheet's frozen targets and choices, the
/// server check, Check Originals, the folder map and File Settings pages, the
/// Skip or New Copy question, and the runs behind it with Retry Failed. Apple
/// Photos (issue #299) is a destination beside the saved servers: its access
/// state in place of a server check, and its own job.
@MainActor
@Observable
final class PublishModel: ServerSheetHost {
    @ObservationIgnored weak var library: LibraryModel?
    @ObservationIgnored private let defaults: UserDefaults
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "publish")
    /// The destination last published to: a server's uuid, or
    /// `PhotoLibraryPublishing.destinationID` (issue #299, design §3.1).
    static let lastServerKey = "publish.lastServer"
    /// Apple Photos' remembered render settings and preset (issue #299, R19):
    /// app-wide, as Export's settings are, since the System Photo Library is
    /// the user's, not the library's.
    static let photoLibraryChoicesKey = "publish.photoLibrary.choices"

    enum Page: Equatable { case main, settings, folderMap }

    enum CheckState: Equatable {
        case idle
        case checking
        case failed(ConnectionCheckResult)
        case passed(PublishServerInfo)
    }

    enum AlbumsState: Equatable {
        case notLoaded
        case loading
        case loaded
        case failed(String)
    }

    /// What Check Originals came to (design §7).
    enum OriginalsCheck: Equatable {
        case notRun
        case running(done: Int, total: Int)
        case result(OriginalsResult)
        case failed(String)
    }

    /// Check Originals' tally, in PhotoCore with its test (QA Q2).
    typealias OriginalsResult = OriginalsTally

    /// Everything a run takes from the sheet, as shown when Publish was
    /// pressed: the server check, a folder map still being saved and the Skip
    /// or New Copy question come between the press and the run, and nothing
    /// that changes meanwhile may reach it, since what is published can't be
    /// taken back (issue #401, code review C19).
    struct Pressed {
        /// Tells this press from an earlier or later one.
        let number: Int
        /// The opening of the sheet it was pressed in.
        let session: Int
        /// The server shown; nil for Apple Photos (code review C23).
        let server: RemoteServiceRecord?
        let items: [PublishItem]
        let videos: Int
        let choices: PublishChoices
        let description: String
        let shareLink: ShareLinkForm
        let folderMap: [PublishFolderMapping]
        /// The save of `folderMap`, if it was still on its way.
        let unsavedMap: Int?

        var versionIDs: [Int64] { items.map(\.versionID) }
    }

    /// The Skip / New Copy question (design §8), with the server, client and
    /// check it was asked for, so the answer starts that run (review F1); or
    /// with Apple Photos (issue #299, design §4).
    struct Question: Identifiable {
        enum Target {
            case server(service: RemoteServiceRecord, client: ImmichClient, info: PublishServerInfo)
            case photoLibrary(any PhotoLibraryDestination)
        }

        let id = UUID()
        let published: Int
        let total: Int
        /// What the run will have, whatever the sheet shows by the answer.
        let pressed: Pressed
        let alreadyPublished: Set<Int64>
        let target: Target

        /// The server it was asked for; nil for Apple Photos.
        var service: RemoteServiceRecord? {
            if case .server(let service, _, _) = target { service } else { nil }
        }

        var isPhotoLibrary: Bool { service == nil }
    }

    /// What the Destination pop-up can choose (design §3.1).
    enum DestinationChoice: Hashable {
        case photoLibrary
        case server(Int64)
    }

    // MARK: The sheet

    private(set) var page: Page = .main
    private(set) var servers: [RemoteServiceRecord] = []
    /// Each opening of the sheet, and each dismissal, is a new session: an
    /// answer applies only to the session it was asked in (review F1).
    /// Observed, as `isConfirming` reads it.
    private var session = 0
    /// The Publish that was pressed, while its check and lookup run.
    private var confirming: Pressed?
    @ObservationIgnored private var presses = 0
    @ObservationIgnored private var confirmTask: Task<Bool, Never>?
    private(set) var serviceID: Int64?
    /// The chosen server was removed in the import window while the sheet
    /// was open: the Server pop-up reads None with a line saying so, until
    /// another server is chosen or added (design §3.3, review D-13).
    private(set) var chosenServerRemoved = false
    /// The chosen server's address or trusted certificate changed while
    /// Publish was being confirmed or its Skip or New Copy question was up:
    /// both were given up, and a line under Server says nothing was
    /// published (design §3.3, review D-15).
    private(set) var connectionChangedLine = false
    private(set) var check: CheckState = .idle
    /// Observed: `canPublish` reads it, and Publish N Photos must redraw when
    /// the check sets it (review F19).
    private(set) var client: ImmichClient?
    private(set) var albums: [RemoteAlbum] = []
    private(set) var albumsState: AlbumsState = .notLoaded
    /// The album, visibility, stacking and render settings chosen. A change
    /// of album leaves Check Originals' result as it is (design §7).
    var album: PublishAlbumChoice = .none
    var newAlbumName = ""
    var visibility: PublishVisibility = .timeline
    var stacking = true {
        didSet {
            guard stacking != oldValue else { return }
            resetOriginals()
            // The account is read only with stacking (design §3.3).
            if stacking, case .passed(let info) = check, info.ownerID == nil, info.has("user.read") { runCheck() }
        }
    }
    var presetID: Int64?
    /// Counts what chooses a preset (a pick, a save, a load of the form), so
    /// a save that lands later selects its preset only if nothing did since.
    @ObservationIgnored private var presetChoices = 0
    /// Typed for this run, never remembered (R5, R7).
    var description = ""
    /// The Share Link section (issue #297, design §2, §4): the option, the
    /// two choices, the expiry and the password. Reset at every opening and
    /// when a run starts; the password also on Cancel.
    var shareLink = ShareLinkForm()
    /// The chosen server's choices as saved, so a run with Create share link
    /// off leaves its remembered pair as it was (design §4.1).
    @ObservationIgnored private var savedChoices: PublishChoices?
    /// The server's saved folder map.
    private(set) var folderMap: [PublishFolderMapping] = []
    /// The folder map page's copy, saved on Done.
    var editingMap: [PublishFolderMapping] = []
    /// The server the page was opened for: Done saves to no other.
    @ObservationIgnored private var editingMapServiceID: Int64?
    /// The newest save of a folder map, the newest one that has ended, and
    /// the newest that failed, by number.
    @ObservationIgnored private var mapSaves = 0
    @ObservationIgnored private var endedMapSave = 0
    @ObservationIgnored private var failedMapSave: Int?
    /// The settings as they were on entering File Settings (Cancel restores them).
    @ObservationIgnored private var settingsOnEntry: ExportSettings?
    let editor: ExportSettingsEditor
    private(set) var presets: [ExportPreset] = []

    /// The targets frozen when the sheet opened (pairs to their raw).
    private(set) var versionIDs: [Int64] = []
    private(set) var skippedVideos = 0
    private(set) var hdrPhotos = 0
    private(set) var offlinePhotos = 0
    private(set) var sourceName = ""
    /// What finding the targets' originals needs (folder map examples, R16).
    private(set) var sources: [Int64: PublishSource] = [:]
    private(set) var names: [Int64: String] = [:]
    /// No selected photo was imported from this server (design §3.5's line).
    private(set) var noneLinked = true
    private(set) var originals: OriginalsCheck = .notRun
    @ObservationIgnored private var originalsTask: Task<Void, Never>?
    /// Publish was pressed: permissions confirmed again and records looked up.
    var isConfirming: Bool { confirming != nil }
    /// The sheet is reading its servers, or the chosen server's saved choices
    /// and folder map (issue #401, code review C14).
    private(set) var isLoading = false
    /// Nothing in the form can be changed (Cancel stays on): Publish is being
    /// confirmed, or saved choices are on their way into the form and would
    /// replace what the person chose meanwhile. A load that keeps the
    /// person's choices replaces nothing, so the form stays on (review D14).
    var formIsOff: Bool { isConfirming || (isLoading && !loadKeepsChoices) }
    private var loadKeepsChoices = false
    /// The newest load of the form. An older one that lands later changes
    /// nothing: only the newest says what the form holds.
    @ObservationIgnored private var loadNumber = 0
    /// The load that opens the sheet, until it has chosen a destination.
    @ObservationIgnored private var openingLoad: Int?
    /// The server the form was filled for: from its remembered choices, or
    /// from first-run ones where those couldn't be read. Only a Try Again
    /// that works replaces the latter (code review C24).
    @ObservationIgnored private var choicesServiceID: Int64?
    @ObservationIgnored private var choicesWereRead = false
    /// The server `folderMap` was read for; nil while it isn't loaded.
    private var folderMapServiceID: Int64?
    /// The server whose saved choices and folder map couldn't be read, or
    /// were damaged. The sheet says so, with Try Again (review D12).
    private var unreadServiceID: Int64?
    /// `folderMap` is the chosen server's. Until it is, an empty map says
    /// nothing: no count is shown, and nothing that needs it runs.
    var folderMapIsLoaded: Bool { serviceID != nil && folderMapServiceID == serviceID }
    var savedSettingsUnread: Bool { serviceID != nil && unreadServiceID == serviceID }
    /// Edit Folder Map…: only a map that is loaded can be edited, so none is
    /// saved over another server's, or over one that couldn't be read.
    var canEditFolderMap: Bool { !isLoading && folderMapIsLoaded }
    var question: Question?
    /// A problem found when Publish was pressed, shown in the sheet.
    private(set) var startIssue: String?
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    /// A check left at Checking… by a change saved meanwhile (code review C14).
    @ObservationIgnored private var checkRecovery = PublishCheckRecovery()
    @ObservationIgnored private var albumsTask: Task<Void, Never>?

    // MARK: Apple Photos (issue #299, design §3)

    /// The Photos library this launch may publish to: the real one for the
    /// library app's normal launch, none for a scripted or test launch until
    /// the debug script gives it the fake (R14, design §2). Nil keeps Apple
    /// Photos out of the pop-up.
    var photoLibrary: (any PhotoLibraryDestination)?
    /// Apple Photos is the chosen destination (no server is then).
    private(set) var photoLibraryChosen = false
    /// Its add-only access as last read without prompting (design §3.3), or
    /// as the request made at Publish answered it; nil before any read.
    private(set) var photoAccess: PhotoLibraryAccess? {
        didSet { if photoAccess != oldValue { photoAccessUnchanged = false } }
    }
    /// Check Again found the same blocked state (design review F3): its line
    /// shows until the state changes or the sheet opens again.
    private(set) var photoAccessUnchanged = false
    /// Publish was pressed and the system's permission request is up (design §3.5).
    private(set) var isWaitingForPermission = false
    /// Opens System Settings at a URL (Open System Settings…, design §3.3):
    /// false when it could not. The debug script records it instead (D7).
    @ObservationIgnored var openSettings: @MainActor (URL) -> Bool = PublishModel.openInWorkspace
    /// Debug script and tests: told as each add is handed to Photos.
    @ObservationIgnored var debugOnHandedOver: (@Sendable () -> Void)?

    // MARK: The Server sheet in place of this one (design §4)

    var serverSheet: ServerSheetModel?
    @ObservationIgnored private var pendingServerSheet: ServerSheetModel?
    /// The publish sheet comes back when the Server sheet has gone.
    @ObservationIgnored private var returnsAfterServerSheet = false
    @ObservationIgnored private var serverBeforeSheet: Int64?

    // MARK: Runs

    private(set) var progress: PublishProgress?
    private(set) var started: Date?
    private(set) var jobName = ""
    /// The running publish goes to Apple Photos (its title, detail and quit text).
    private(set) var jobIsPhotoLibrary = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// One publish at a time, held from a run's start (a retry's check
    /// included) until it has ended (R21, code review C2).
    private(set) var slot = PublishSlot()
    /// Retry Failed was pressed and the servers are being read again.
    private(set) var isRetryPending = false
    /// The server the running publish goes to (its uuid), nil when none runs.
    private(set) var runningServerUUID: String?
    /// Runs over saved choices that couldn't be read: nothing of theirs is
    /// remembered (code review C27).
    @ObservationIgnored private var unrememberedRuns: Set<UUID> = []
    /// Every run since launch, newest last (R23: Retry Failed until quit).
    private(set) var runs: [PublishRun] = []
    /// The run the results sheet shows; a change reads its later
    /// publications (design §10.3, review D-12).
    var resultsRunID: UUID? {
        didSet { if resultsRunID != oldValue { readLaterPublications() } }
    }
    /// Per run, its photos not uploaded that a later run has published
    /// (R23): read when the results sheet appears, when its run changes and
    /// when a publish ends while it is open (design §10.3, review D-12).
    private(set) var laterPublished: [UUID: Set<Int64>] = [:]
    @ObservationIgnored private var laterReads = 0
    /// Debug script: the client whose server holds the next upload; tests stop there.
    @ObservationIgnored var debugOnFullySent: (@Sendable () -> Void)?
    /// Debug script: how many server checks the sheet has started (review F28).
    @ObservationIgnored private(set) var debugChecksStarted = 0
    /// Debug script and tests: the ending bound (the quit wait's 10 s otherwise).
    @ObservationIgnored var endingBound: Duration = .seconds(10)

    /// A run or retry holds the slot: its Activity job, Stop and the quit
    /// question apply (a retry's check included, review D-2).
    var isPublishing: Bool { slot.isBusy }
    /// The run is ending: Stop was asked, or a fault met. Nothing clears it
    /// before the run has ended (design §9, review F2).
    var isEnding: Bool { slot.isStopping || progress?.phase == .ending }

    init(defaults: UserDefaults = .standard,
         photoLibrary: (any PhotoLibraryDestination)? = PublishModel.photoLibraryForLaunch()) {
        self.defaults = defaults
        self.photoLibrary = photoLibrary
        editor = ExportSettingsEditor(settings: ExportSettings())
    }

    /// The real Photos library for the library app's normal launch, nothing
    /// for any other (R14): `swift run`, `--debug-script`, `--benchmark-scroll`.
    static func photoLibraryForLaunch(bundleIdentifier: String? = Bundle.main.bundleIdentifier,
                                      options: LaunchOptions = .current) -> (any PhotoLibraryDestination)? {
        PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: bundleIdentifier, options: options)
            ? SystemPhotoLibrary() : nil
    }

    var service: RemoteServiceRecord? { servers.first { $0.id == serviceID } }
    var serverInfo: PublishServerInfo? { if case .passed(let info) = check { info } else { nil } }

    // MARK: Opening

    /// File ▸ Publish…: freezes the targets and opens the sheet.
    func begin() {
        guard let library, !isPublishing else { return }
        let targets = library.actionTargets.map { library.items[$0] }
        let resolved = ExportTargets.resolve(targets)
        guard !resolved.versionIDs.isEmpty else { return }
        versionIDs = resolved.versionIDs
        skippedVideos = resolved.videos
        hdrPhotos = ExportTargets.hdrCount(targets)
        let byVersion = Dictionary(targets.map { ($0.versionID, $0) }, uniquingKeysWith: { first, _ in first })
        offlinePhotos = versionIDs.filter { id in byVersion[id].map(library.isOffline) ?? false }.count
        sourceName = library.title(for: library.sidebarSelection)
        session += 1
        let opened = session
        cancelSheetWork()
        page = .main
        description = ""
        // Off, Never and no password at every opening (R1, R18, AC2, AC21).
        shareLink.reset()
        question = nil
        startIssue = nil
        chosenServerRemoved = false
        connectionChangedLine = false
        photoLibraryChosen = false
        // No server, so none of the last opening's is shown while this one
        // waits for pending saves (review D13).
        serviceID = nil
        clearFolderMap()
        photoAccess = nil
        photoAccessUnchanged = false
        isWaitingForPermission = false
        // Nothing from the last opening counts until this one has checked
        // its server (review F9).
        check = .checking
        checkRecovery = PublishCheckRecovery()
        client = nil
        albums = []
        albumsState = .notLoaded
        editor.library = library
        editor.show(first: targets.first { !$0.isVideo }, versionID: versionIDs.first)
        let load = startLoading(keepingChoices: false)
        openingLoad = load
        choicesServiceID = nil
        Task {
            await refreshPresets()
            await loadServers()
            guard session == opened, load == loadNumber else { return }
            openingLoad = nil
            // The destination last published to, else the first server by
            // name, else Apple Photos (design §3.1).
            let remembered = defaults.string(forKey: Self.lastServerKey)
            if remembered == PhotoLibraryPublishing.destinationID, photoLibrary != nil {
                await choosePhotoLibrary()
            } else if let chosen = servers.first(where: { $0.uuid == remembered }) ?? servers.first {
                await choose(chosen)
            } else if photoLibrary != nil {
                await choosePhotoLibrary()
            } else {
                check = .idle
                isLoading = false
            }
        }
        library.showsPublishSheet = true
    }

    /// The form is about to be filled: it is off until this load, or a newer
    /// one, has landed (`formIsOff`).
    private func startLoading(keepingChoices: Bool) -> Int {
        loadNumber += 1
        isLoading = true
        loadKeepsChoices = keepingChoices
        return loadNumber
    }

    /// No load on its way may land any more.
    private func stopLoading() {
        loadNumber += 1
        openingLoad = nil
        isLoading = false
    }

    /// No folder map is loaded.
    private func clearFolderMap() {
        folderMap = []
        folderMapServiceID = nil
        unreadServiceID = nil
    }

    /// The saved choices and folder map of the chosen server couldn't be
    /// read: the map is unknown, not empty. The folder map page closes, since
    /// its Done would save over what couldn't be read; the sheet's line says
    /// why (code review C20, C21).
    private func savedSettingsNotRead(_ id: Int64, _ error: any Error) {
        Self.log.error("Reading a server's saved settings failed: \(error.localizedDescription, privacy: .public)")
        clearFolderMap()
        unreadServiceID = id
        resetOriginals()
        closeFolderMapPageUnsaved()
    }

    private func closeFolderMapPageUnsaved() {
        guard page == .folderMap else { return }
        editingMap = []
        focusedMapping = nil
        page = .main
    }

    /// Try Again (review D12): the server is loaded again. Choices read
    /// before stay; first-run ones, shown because none could be read, give way
    /// to the saved ones if those are read now.
    func readSavedSettingsAgain() async {
        guard let service else { return }
        await choose(service, keepingChoices: choicesWereRead, keepingLine: true)
    }

    func loadServers() async {
        guard let library else { return }
        servers = (try? await library.catalog.remoteServices()) ?? []
    }

    /// The saved servers changed in either window (review F4): Retry
    /// Failed's reasons and the sheet's menu follow at once. The chosen
    /// server removed clears what the sheet holds of it (review D-13); its
    /// address or trusted certificate changed checks it again, keeping the
    /// person's choices (review F28).
    func serversChanged() {
        Task {
            let before = service
            await loadServers()
            // An opening sheet has chosen nothing yet; it reads the servers
            // again and chooses then.
            if openingLoad != nil, openingLoad == loadNumber { return }
            switch PublishServerChange.after(reload: servers, chosenID: serviceID, before: before) {
            case .unchanged:
                break
            case .removed:
                chosenServerWasRemoved()
            case .connectionChanged(let now):
                // The destination a Publish being confirmed, or its question,
                // was agreed to is gone: both are given up, as for a removal,
                // and the line says so (review D-15).
                if confirming != nil || question != nil {
                    cancelSheetWork()
                    question = nil
                    connectionChangedLine = true
                }
                // Only while the sheet shows it: nothing is contacted otherwise.
                if library?.showsPublishSheet == true { await choose(now, keepingChoices: true, keepingLine: true) }
            }
        }
    }

    /// The chosen server is gone (design §3.3, review D-13): no other is
    /// chosen by itself, since what is published can't be taken back by the
    /// app. Nothing of the removed server stays: its check, albums, folder
    /// map and links, Check Originals, a Publish being confirmed and the
    /// Skip or New Copy question are given up, and the folder map page
    /// closes without saving. Show in, stacking, the file settings and the
    /// description stay.
    private func chosenServerWasRemoved() {
        cancelSheetWork()
        stopLoading()
        serviceID = nil
        clearFolderMap()
        choicesServiceID = nil
        check = .idle
        client = nil
        albums = []
        albumsState = .notLoaded
        album = .none
        newAlbumName = ""
        sources = [:]
        noneLinked = true
        question = nil
        startIssue = nil
        connectionChangedLine = false
        closeFolderMapPageUnsaved()
        // Apple Photos is always a choice, so the line shows with no saved
        // server left too (issue #299, design §3.1); nothing is chosen by itself.
        chosenServerRemoved = true
    }

    /// Chooses a server and runs the check. Its remembered choices are
    /// loaded unless `keepingChoices` (back from editing the chosen server:
    /// the form stays as the person left it, review F5); its folder map,
    /// links and names are read again either way. D-15's line goes unless
    /// `keepingLine` (the recheck after the change it reports).
    func choose(_ service: RemoteServiceRecord, keepingChoices: Bool = false, keepingLine: Bool = false) async {
        guard let library, let id = service.id else { return }
        // Choices are kept only once they are this server's: a load of them
        // that this one overtakes would never fill the form.
        let keepingChoices = keepingChoices && choicesServiceID == id
        // The form holds choices for this server that were not read from it.
        let isUnread = choicesServiceID == id && !choicesWereRead
        let load = startLoading(keepingChoices: keepingChoices)
        // The server and its map change together (code review C15): none of
        // the previous server's until this one's is read.
        if serviceID != id {
            clearFolderMap()
            savedChoices = nil
            startIssue = nil
        }
        // Said again if this read fails too.
        unreadServiceID = isUnread && keepingChoices ? id : nil
        serviceID = id
        if !keepingChoices, !isUnread { choicesServiceID = nil }
        photoLibraryChosen = false
        photoAccess = nil
        chosenServerRemoved = false
        if !keepingLine { connectionChangedLine = false }
        // A Publish pressed for what was shown before is given up (C23).
        cancelSheetWork()
        // Dimmed until this server's check passes (review F9).
        check = .checking
        checkRecovery.checkStarted()
        client = nil
        albums = []
        albumsState = .notLoaded
        let catalog = library.catalog
        /// Fills the form unless the person's choices stay.
        func fill(with saved: PublishChoices?) {
            if !keepingChoices {
                let choices = saved ?? .firstRun(exportSettings: library.export.settings)
                editor.settings = choices.settings
                choosePreset(choices.presetID)
                album = choices.album
                newAlbumName = album.name ?? ""
                if case .new = album { album = .none }
                visibility = choices.visibility
                stacking = choices.stacking
                // The remembered pair only; the option, expiry and password stay
                // as typed: they are this run's (design §4.1).
                shareLink.load(choices)
            }
        }
        do {
            // After the changes still on their way (a folder map just kept,
            // the last run's choices and album), and again if one is made
            // while it reads.
            try await library.writes.read { try await catalog.publishSettings(serviceID: id) } apply: { saved in
                guard load == loadNumber else { return }
                // The person's choices stay, so the line does too (C24).
                if isUnread, keepingChoices { return isLoading = false }
                fill(with: saved.choices)
                savedChoices = saved.choices
                choicesServiceID = id
                choicesWereRead = true
                folderMap = saved.folderMap
                folderMapServiceID = id
                isLoading = false
            }
        } catch {
            guard load == loadNumber else { return }
            // First-run choices, said not to be the saved ones. Filled in
            // once: what the person made of them stays (C24).
            if !isUnread, !keepingChoices {
                fill(with: nil)
                choicesServiceID = id
                choicesWereRead = false
            }
            savedSettingsNotRead(id, error)
            isLoading = false
        }
        guard load == loadNumber else { return }
        let sources = (try? await library.catalog.publishSources(versionIDs: versionIDs, address: service.address)) ?? [:]
        let details = (try? await ExportJob(catalog: library.catalog, renderer: ExportRenderer(), copyNaming: PhotoName.naming)
            .items(for: versionIDs)) ?? []
        guard load == loadNumber else { return }
        self.sources = sources
        noneLinked = !sources.values.contains { !$0.linkedAssetIDs.isEmpty }
        names = Dictionary(details.map { ($0.versionID, $0.reportName) }, uniquingKeysWith: { first, _ in first })
        runCheck()
    }

    /// Chooses Apple Photos (issue #299, design §3.1): no server is chosen,
    /// Create share link goes off, the hidden Immich choices stay as they
    /// were, and Files takes Apple Photos' remembered settings. Its access is
    /// read, never requested (AP3).
    func choosePhotoLibrary() async {
        guard let library, photoLibrary != nil else { return }
        // Its choices are at hand: the form is filled now.
        stopLoading()
        let load = loadNumber
        // A Publish pressed for what was shown before is given up (C23).
        cancelSheetWork()
        serviceID = nil
        photoLibraryChosen = true
        chosenServerRemoved = false
        connectionChangedLine = false
        startIssue = nil
        check = .idle
        client = nil
        albums = []
        albumsState = .notLoaded
        clearFolderMap()
        sources = [:]
        noneLinked = true
        choicesServiceID = nil
        savedChoices = nil
        shareLink.isOn = false
        photoAccessUnchanged = false
        let choices = rememberedPhotoLibraryChoices() ?? .firstRun(exportSettings: library.export.settings)
        editor.settings = choices.settings
        choosePreset(choices.presetID)
        readPhotoAccess()
        let details = (try? await ExportJob(catalog: library.catalog, renderer: ExportRenderer(), copyNaming: PhotoName.naming)
            .items(for: versionIDs)) ?? []
        guard load == loadNumber else { return }
        names = Dictionary(details.map { ($0.versionID, $0.reportName) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reads Apple Photos' access without prompting (design §3.3): on
    /// choosing it, on Check Again, and when the app becomes active.
    func readPhotoAccess() {
        guard photoLibraryChosen, let photoLibrary else { return }
        photoAccess = photoLibrary.accessStatus()
    }

    /// Check Again (design §3.3): reads access, and when it is still off,
    /// says so beside the buttons and announces it, so the press shows it was
    /// heard (design review F3). Coming back to the app says nothing.
    func checkPhotoAccessAgain() {
        let before = photoAccess
        readPhotoAccess()
        guard photoLibraryChosen, photoAccess == before, let line = PublishText.photoAccessStill(photoAccess) else { return }
        photoAccessUnchanged = true
        AccessibilityText.announce(line, priority: .medium)
    }

    /// The line Check Again left, while the state it found lasts (F3).
    var photoAccessStillLine: String? {
        photoAccessUnchanged ? PublishText.photoAccessStill(photoAccess) : nil
    }

    /// The app became active while the sheet is up: a setting changed in
    /// System Settings shows without a button (design §3.3, M6).
    func applicationBecameActive() {
        guard library?.showsPublishSheet == true, !isConfirming else { return }
        readPhotoAccess()
    }

    /// Open System Settings…: Privacy & Security ▸ Photos, else System
    /// Settings itself, with no error shown (design §3.3, AP6).
    func openPhotoSettings() {
        if !openSettings(PhotoLibraryPublishing.privacySettingsURL) {
            _ = openSettings(URL(fileURLWithPath: "/System/Applications/System Settings.app", isDirectory: true))
        }
    }

    /// The default opener: the workspace for the library app's normal
    /// launch; a scripted launch never opens System Settings (R14).
    private static func openInWorkspace(_ url: URL) -> Bool {
        guard PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: Bundle.main.bundleIdentifier, options: .current)
        else { return true }
        return NSWorkspace.shared.open(url)
    }

    /// The line that clears a stale grant for this very bundle (design §3.3, AP5).
    var resetCommand: String {
        PhotoLibraryPublishing.resetCommand(bundleIdentifier: Bundle.main.bundleIdentifier ?? AppBranding.bundleIdentifier)
    }

    /// Copy Command: the command alone, no trailing newline (design §3.3).
    func copyResetCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(resetCommand, forType: .string)
        AccessibilityText.announce(PublishText.commandCopied, priority: .medium)
    }

    /// Apple Photos' render settings and preset from its last run (R19). A
    /// preset is kept only while it is in this library with those settings:
    /// the value is app-wide and preset ids are each library's own.
    private func rememberedPhotoLibraryChoices() -> PublishChoices? {
        guard let text = defaults.string(forKey: Self.photoLibraryChoicesKey),
              var choices = try? JSONDecoder().decode(PublishChoices.self, from: Data(text.utf8)) else { return nil }
        if let id = choices.presetID, presets.first(where: { $0.id == id })?.settings != choices.settings {
            choices.presetID = nil
        }
        return choices
    }

    private func rememberPhotoLibraryChoices(_ choices: PublishChoices) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(choices) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.photoLibraryChoicesKey)
    }

    /// The Destination pop-up's current choice.
    var destinationChoice: DestinationChoice? {
        if photoLibraryChosen { return .photoLibrary }
        return serviceID.map { .server($0) }
    }

    /// The check of design §3.3: contacts only the chosen server.
    func runCheck() {
        guard let library, let service else { return }
        checkTask?.cancel()
        albumsTask?.cancel()
        check = .checking
        checkRecovery.checkStarted()
        client = nil
        albums = []
        albumsState = .notLoaded
        let keys = library.remoteKeyStore
        let catalog = library.catalog
        let readsAccount = stacking
        let opened = session
        debugChecksStarted += 1
        checkTask = Task {
            let outcome = await PublishConnection.connect(service, catalog: catalog, keys: keys, readsAccount: readsAccount)
            guard !Task.isCancelled, session == opened, self.serviceID == service.id else { return }
            switch outcome {
            case .failed(let result):
                client = nil
                check = .failed(result)
            case .changed(.connectionChanged):
                // Saved since it was chosen: nothing was sent. The reload the
                // change posts checks it again as saved (review F28, security
                // review N7), but only while the sheet shows: checked again
                // here if that reload has already come, else when the sheet
                // shows again if no recheck came first (code review C14).
                if checkRecovery.checkFoundChange(checked: service, listed: self.service,
                                                  sheetShown: library.showsPublishSheet) {
                    // Not in this task: choosing cancels it, and the reads
                    // that follow must not see that cancellation.
                    Task { await self.recheckSavedServer() }
                }
            case .changed:
                // Removed: the reload clears it (review D-13).
                break
            case .unreadable(let message):
                check = .idle
                startIssue = message
            case .ready(let client, let info):
                self.client = client
                check = .passed(info)
                if PublishPermissions.canListAlbums(info.permissions) { loadAlbums() }
            }
        }
    }

    /// Checks the chosen server again as saved now, every choice kept, after
    /// a check left waiting by a change (code review C14).
    private func recheckSavedServer() async {
        let opened = session
        await loadServers()
        guard session == opened, let service else { return }
        await choose(service, keepingChoices: true, keepingLine: true)
    }

    func loadAlbums() {
        guard let client else { return }
        albumsTask?.cancel()
        albumsState = .loading
        albumsTask = Task {
            do throws(PublishFailure) {
                let found = try await client.ownAlbums(holding: nil)
                guard !Task.isCancelled else { return }
                albums = found
                albumsState = .loaded
            } catch {
                guard !Task.isCancelled else { return }
                albumsState = .failed(PublishText.cause(PublishCause(error)))
            }
        }
    }

    // MARK: What the sheet shows

    /// The permissions the current options lack (R8, design §5).
    var missing: PublishPermissions.Missing {
        guard let info = serverInfo else { return PublishPermissions.Missing() }
        return PublishPermissions.missing(from: info.permissions, album: albumChoiceForRun, stacking: stacking,
                                          shareLink: shareLink.isOn)
    }

    /// The album as the run would use it: a new album named by the field.
    var albumChoiceForRun: PublishAlbumChoice {
        if case .new = album { return .new(name: newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return album
    }

    var isNewAlbum: Bool { if case .new = album { true } else { false } }

    /// A remembered album that is no longer on the server (design §3.4).
    var rememberedAlbumGone: Bool {
        guard case .existing(let id, _) = album, albumsState == .loaded else { return false }
        return !albums.contains { $0.id == id }
    }

    /// An album of the typed name exists (design §3.4's note).
    var newAlbumNameTaken: RemoteAlbum? {
        guard isNewAlbum else { return nil }
        let name = newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
        return albums.first { $0.name == name }
    }

    var settingsIssue: String? { editor.settingsIssue }

    /// Publish N Photos is enabled (design §3.8): never over what an earlier
    /// opening or server left (review F9), nor for a server removed in the
    /// meantime (code review C10). Every input is observed (review F19).
    var canPublish: Bool {
        if photoLibraryChosen { return canPublishToPhotoLibrary }
        guard !isLoading, service != nil, client != nil, serverInfo != nil, missing.isEmpty, !isPublishing,
              !isConfirming, !versionIDs.isEmpty else { return false }
        if isNewAlbum, newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        // Stacking looks for originals through the map: never without it
        // (code review C20).
        if stacking, !folderMapIsLoaded { return false }
        // A typed share link password must be confirmed (design §4.2).
        return !rememberedAlbumGone && settingsIssue == nil && shareLink.passwordIssue == nil
    }

    /// Publish N Photos for Apple Photos (design §3.5): dimmed while access
    /// is denied or restricted; nothing about albums, stacking or share links.
    private var canPublishToPhotoLibrary: Bool {
        guard !isLoading, photoLibrary != nil, !isPublishing, !isConfirming, !versionIDs.isEmpty else { return false }
        if photoAccess == .denied || photoAccess == .restricted { return false }
        return settingsIssue == nil
    }

    /// What the Share Link section's exposure text says (design §2.2).
    var shareLinkExposure: ShareLinkExposure {
        if case .new = album { return .newAlbum(name: newAlbumName) }
        return ShareLinkExposure(album: album)
    }

    /// The metadata level omits descriptions (R5).
    var descriptionIsSent: Bool {
        editor.settings.metadata == .all || editor.settings.metadata == .noLocation
    }

    // MARK: Pages

    func showSettingsPage() {
        settingsOnEntry = editor.settings
        page = .settings
    }

    func closeSettingsPage(keeping: Bool) {
        if !keeping, let before = settingsOnEntry { editor.settings = before }
        settingsOnEntry = nil
        page = .main
    }

    func showFolderMapPage() {
        // The map is the chosen server's (review D-13).
        guard service != nil, canEditFolderMap else { return }
        editingMap = folderMap
        editingMapServiceID = serviceID
        page = .folderMap
    }

    var folderMapCanSave: Bool {
        editingMap.allSatisfy { PublishFolderMapping.issues(of: $0, in: editingMap).isEmpty }
    }

    /// Done: saved to the server at once, even if the publish is cancelled
    /// (design §6), each server path as kept (a trailing slash dropped,
    /// review F6).
    func closeFolderMapPage(saving: Bool) {
        defer { page = .main }
        // Opened on this server's map as read. A read that failed since has
        // closed the page (`savedSettingsNotRead`).
        guard page == .folderMap, saving, folderMapCanSave, let id = serviceID, id == editingMapServiceID else { return }
        let map = editingMap.map(\.kept)
        if map != folderMap { resetOriginals() }
        folderMap = map
        folderMapServiceID = id
        mapSaves += 1
        let save = mapSaves
        saveForServer(id) { try await $0.saveFolderMap(map, serviceID: id) } ended: { [weak self] saved in
            guard let self else { return }
            endedMapSave = save
            guard !saved else { return }
            failedMapSave = save
            // The map shown isn't the saved one: unknown until that is read.
            if save == mapSaves, serviceID == id { folderMapServiceID = nil }
        }
    }

    /// Saves what is remembered for a server in its turn among the window's
    /// writes. A failure is said as every failed save is
    /// (`LibraryModel.persist`, issue #399), and what this model holds of the
    /// server then goes back to what is saved.
    /// `ended` is told, in the same turn, whether it was saved.
    private func saveForServer(_ id: Int64, _ write: @escaping @Sendable (Catalog) async throws -> Void,
                               ended: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard let library else { return }
        let catalog = library.catalog
        library.persist { [weak self] in
            do {
                try await write(catalog)
                ended(true)
            } catch {
                ended(false)
                Task { await self?.showSavedSettings(of: id) }
                throw error
            }
        }
    }

    /// Puts the folder map and the remembered choices back to what the
    /// catalog holds, once no write is left. The form is the person's and
    /// stays as it is.
    private func showSavedSettings(of id: Int64) async {
        guard let library else { return }
        let catalog = library.catalog
        do {
            try await library.writes.read { try await catalog.publishSettings(serviceID: id) } apply: { saved in
                // Never read: Try Again's to load, with the choices.
                guard serviceID == id, !savedSettingsUnread else { return }
                savedChoices = saved.choices
                folderMapServiceID = id
                guard folderMap != saved.folderMap else { return }
                resetOriginals()
                folderMap = saved.folderMap
            }
        } catch is CancellationError {
        } catch {
            if serviceID == id { savedSettingsNotRead(id, error) }
        }
    }

    /// Add Folder… / Choose…: a folder on this Mac, by its volume (R12).
    func chooseFolder(replacing id: UUID? = nil, in window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choose Folder", comment: "Open panel button")
        panel.message = PublishText.folderPanelMessage
        ExportModel.run(panel, in: window) { [weak self] url in self?.addFolder(url, replacing: id) }
    }

    func addFolder(_ url: URL, replacing id: UUID? = nil) {
        guard let mapping = Self.mapping(for: url) else { return }
        if let id, let index = editingMap.firstIndex(where: { $0.id == id }) {
            editingMap[index].volumeIdentity = mapping.volumeIdentity
            editingMap[index].folderPath = mapping.folderPath
            editingMap[index].lastKnownPath = mapping.lastKnownPath
        } else {
            editingMap.append(mapping)
            // The new section's server field takes the keyboard (design §6, review F17).
            focusedMapping = mapping.id
        }
    }

    /// The folder map pair whose server field has the keyboard.
    var focusedMapping: UUID?

    /// The folder as a pair of the map, with no server path yet.
    static func mapping(for url: URL) -> PublishFolderMapping? {
        guard let volume = try? url.resourceValues(forKeys: [.volumeURLKey]).volume,
              let descriptor = try? VolumeResolver.descriptor(forVolumeAt: volume) else { return nil }
        let relative = VolumeResolver.relativePath(of: url, inVolumeAt: descriptor.mountPath) ?? ""
        return PublishFolderMapping(volumeIdentity: descriptor.identity, folderPath: relative,
                                    lastKnownPath: url.standardizedFileURL.path, serverPath: "")
    }

    /// "‹name› is looked for at ‹path›" for the first target this pair wins
    /// (design §6), the raw's path for a pair.
    func example(for mapping: PublishFolderMapping) -> (name: String, path: String)? {
        for id in versionIDs {
            guard let source = sources[id] else { continue }
            for file in source.files {
                guard let won = PublishFolderMapping.winning(editingMap, volumeIdentity: file.volumeIdentity,
                                                             relativePath: file.relativePath),
                      won.mapping.id == mapping.id else { continue }
                return ((file.relativePath as NSString).lastPathComponent, won.path)
            }
        }
        return nil
    }

    /// The pair's Mac folder, and whether its volume is away.
    func displayPath(_ mapping: PublishFolderMapping) -> (path: String, connected: Bool) {
        guard let library else { return (mapping.lastKnownPath, false) }
        let volumes = library.volumesByIdentity
        guard let volume = volumes[mapping.volumeIdentity], library.onlineVolumeIDs.contains(volume.id ?? -1) else {
            return (mapping.lastKnownPath, false)
        }
        let path = mapping.folderPath.isEmpty ? volume.mountPath
            : URL(fileURLWithPath: volume.mountPath).appending(path: mapping.folderPath).path
        return (path, true)
    }

    // MARK: Presets (the export presets, design §3.6)
    //
    // Saved and deleted in their turn among the window's writes; a failure is
    // said as every failed save is (`LibraryModel.persist`), and the list and
    // the selection, which change only once a write has landed, stay.

    /// Lists the export presets as saved, once no write is left.
    func refreshPresets() async {
        guard let library else { return }
        await library.writes.settled()
        await listPresets()
    }

    /// The list as saved now. Unlike `refreshPresets` it doesn't wait for the
    /// write chain: the writes on it end with this.
    private func listPresets() async {
        guard let library else { return }
        presets = (try? await library.catalog.exportPresets()) ?? []
        if let presetID, !presets.contains(where: { $0.id == presetID }) { self.presetID = nil }
    }

    private func choosePreset(_ id: Int64?) {
        presetChoices += 1
        presetID = id
    }

    func applyPreset(id: Int64?) {
        choosePreset(id)
        guard let id, let preset = presets.first(where: { $0.id == id }) else { return }
        editor.settings = preset.settings
    }

    var modifiedPreset: ExportPreset? {
        guard let preset = presets.first(where: { $0.id == presetID }), preset.settings != editor.settings else { return nil }
        return preset
    }

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library, !trimmed.isEmpty else { return }
        let settings = editor.settings
        let catalog = library.catalog
        presetChoices += 1
        let choice = presetChoices
        library.persist { [weak self] in
            // Looked up in its turn: a save just before may have made it.
            let existing = try await catalog.exportPresets()
                .first { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
            var preset = existing ?? ExportPreset(name: trimmed, settings: settings)
            preset.settings = settings
            let saved = try await catalog.saveExportPreset(preset)
            await self?.listPresets()
            // Unless another was picked, saved or loaded since (code review C16).
            if self?.presetChoices == choice { self?.presetID = saved.id }
            await library.export.refreshPresets()
        }
    }

    func deleteSelectedPreset() {
        guard let library, let id = presetID else { return }
        let catalog = library.catalog
        library.persist { [weak self] in
            try await catalog.deleteExportPreset(id: id)
            // Not listed any more, so not selected either.
            await self?.listPresets()
            await library.export.refreshPresets()
        }
    }

    // MARK: Check Originals (R16, design §7)

    var canCheckOriginals: Bool {
        guard service != nil, client != nil, let info = serverInfo, info.ownerID != nil, stacking,
              folderMapIsLoaded else { return false }
        return missing.server.isEmpty && missing.stacking.isEmpty && !isPublishing
    }

    func checkOriginals() {
        guard canCheckOriginals, let library, let client, let service, let account = serverInfo?.ownerID else { return }
        resetOriginals()
        let finder = OriginalFinder(destination: client, catalog: library.catalog, address: service.address,
                                    accountID: account, folderMap: folderMap)
        let ids = versionIDs
        let byVersion = Dictionary(library.items.map { ($0.versionID, $0) }, uniquingKeysWith: { first, _ in first })
        let offline = Set(ids.filter { id in byVersion[id].map(library.isOffline) ?? false })
        let checkable = ids.filter { !offline.contains($0) }
        let sources = self.sources
        let names = self.names
        originals = .running(done: 0, total: checkable.count)
        originalsTask = Task {
            let result: OriginalsTally
            do throws(PublishFailure) {
                guard let tally = try await OriginalsTally.check(ids, offline: offline, sources: sources, names: names,
                                                                 find: { source async throws(PublishFailure) in
                                                                     try await finder.find(source)
                                                                 },
                                                                 progress: { done, total in
                                                                     originals = .running(done: done, total: total)
                                                                 }) else { return }
                result = tally
            } catch {
                originals = .failed(PublishText.cause(PublishCause(error)))
                return
            }
            originals = .result(result)
            AccessibilityText.announce(PublishText.originalsSummary(found: result.found, of: result.checked),
                                       priority: .medium)
        }
    }

    func stopOriginalsCheck() {
        resetOriginals()
    }

    /// Check Originals' result or check in progress no longer applies (a
    /// change of server, folder map or stacking box, a new opening, the
    /// sheet closing): cancelled and cleared, so nothing stale comes back
    /// (review F11).
    private func resetOriginals() {
        originalsTask?.cancel()
        originalsTask = nil
        originals = .notRun
    }

    /// The sheet's own requests stop: its check, albums, Check Originals and
    /// a Publish being confirmed.
    private func cancelSheetWork() {
        confirmTask?.cancel()
        confirmTask = nil
        confirming = nil
        checkTask?.cancel()
        albumsTask?.cancel()
        resetOriginals()
    }

    /// The sheet went away. Closed for the Server sheet in its place, its
    /// state stays for its return; closed any other way (Cancel, Esc, a
    /// run started), nothing it asked for may act any more (review F1).
    func sheetClosed() {
        resetOriginals()
        guard pendingServerSheet == nil, !returnsAfterServerSheet else { return }
        session += 1
        stopLoading()
        cancelSheetWork()
        question = nil
        // Cancel, Esc or a run started: the password goes (design §4.2); the
        // Server sheet's detour above keeps it.
        shareLink.clearPassword()
    }

    // MARK: Pressing Publish (design §3.8)

    /// Publish N Photos was pressed: takes what the sheet shows now, before
    /// anything else can run, and turns the form off. Nil when it is dimmed.
    func press() -> Pressed? {
        guard canPublish else { return nil }
        presses += 1
        let choices = photoLibraryChosen
            ? PublishChoices(settings: editor.settings, presetID: presetID, stacking: false)
            : PublishChoices(settings: editor.settings, presetID: presetID, album: albumChoiceForRun,
                             visibility: visibility, stacking: stacking)
        let items = versionIDs.map {
            PublishItem(versionID: $0, name: names[$0] ?? "", album: choices.album.usesAlbum, stacking: choices.stacking)
        }
        let pressed = Pressed(number: presses, session: session, server: photoLibraryChosen ? nil : service, items: items,
                              videos: skippedVideos, choices: choices, description: description,
                              shareLink: shareLink, folderMap: folderMap,
                              unsavedMap: choices.stacking && endedMapSave < mapSaves ? mapSaves : nil)
        confirming = pressed
        startIssue = nil
        return pressed
    }

    /// `pressed` is still the Publish being confirmed: not given up by
    /// Cancel, another opening, or a change of its server.
    private func isCurrent(_ pressed: Pressed) -> Bool {
        !Task.isCancelled && confirming?.number == pressed.number
    }

    private func confirmed(_ pressed: Pressed) {
        if confirming?.number == pressed.number { confirming = nil }
    }

    /// Publish N Photos: confirms permissions again and looks up records
    /// (design §3.8), closing the sheet when the run starts. Cancel, or the
    /// sheet closing any other way, stops it (review F1). True when started.
    @discardableResult
    func confirm() async -> Bool {
        guard let pressed = press() else { return false }
        return await confirm(pressed)
    }

    @discardableResult
    func confirm(_ pressed: Pressed) async -> Bool {
        guard confirming?.number == pressed.number else { return false }
        confirmTask?.cancel()
        let task = Task { await requestPublish(pressed) }
        confirmTask = task
        let started = await task.value
        if started { library?.showsPublishSheet = false }
        return started
    }

    /// The folder map `pressed` shows is saved. One still on its way is
    /// waited for; if its save fails, the sheet goes back to the saved map, so
    /// this Publish is given up (C19).
    private func folderMapIsSaved(_ pressed: Pressed) async -> Bool {
        guard let save = pressed.unsavedMap else { return true }
        // Throws only when cancelled, which `isCurrent` sees.
        try? await library?.writes.settledUnlessCancelled()
        return isCurrent(pressed) && failedMapSave != save
    }

    /// Asks Skip or New Copy when any photo was published to this server,
    /// else starts. After every wait it gives up unless the same opening of
    /// the sheet is still there, and it works with the server and client it
    /// checked, never one chosen since. It never starts or asks with an
    /// address or trusted certificate other than the saved ones (review
    /// D-15).
    private func requestPublish(_ pressed: Pressed) async -> Bool {
        defer { confirmed(pressed) }
        guard isCurrent(pressed) else { return false }
        guard let service = pressed.server else { return await requestPhotoLibraryPublish(pressed) }
        guard let library else { return false }
        // Publishing while a check runs cancels it (design §7).
        resetOriginals()
        connectionChangedLine = false
        guard await folderMapIsSaved(pressed) else {
            // Not after Cancel (review D16).
            if isCurrent(pressed) { startIssue = PublishText.folderMapNotSaved }
            return false
        }
        let outcome = await PublishConnection.connect(service, catalog: library.catalog, keys: library.remoteKeyStore,
                                                      readsAccount: pressed.choices.stacking)
        guard isCurrent(pressed), serviceID == service.id else { return false }
        let client: ImmichClient
        let info: PublishServerInfo
        switch outcome {
        case .failed(let result):
            self.client = nil
            check = .failed(result)
            return false
        case .changed(let change):
            // Saved since it was checked: nothing was sent, nothing starts
            // (security review N7), and the sheet says so as `stillSaved`
            // does (review D-15; a removal is D-13's reload's to say).
            if case .connectionChanged = change { connectionChangedLine = true }
            return false
        case .unreadable(let message):
            startIssue = message
            return false
        case .ready(let ready, let readyInfo):
            client = ready
            info = readyInfo
            self.client = ready
            check = .passed(readyInfo)
            guard PublishPermissions.missing(from: readyInfo.permissions, album: pressed.choices.album,
                                             stacking: pressed.choices.stacking,
                                             shareLink: pressed.shareLink.isOn).isEmpty else { return false }
        }
        let records: [Int64: [RemotePublicationRecord]]
        do {
            records = try await library.catalog.publications(address: service.address, versionIDs: pressed.versionIDs)
        } catch {
            guard isCurrent(pressed) else { return false }
            startIssue = error.localizedDescription
            return false
        }
        guard isCurrent(pressed) else { return false }
        guard await stillSaved(service, for: pressed), isCurrent(pressed) else { return false }
        let published = Set(records.keys)
        if !published.isEmpty {
            question = Question(published: published.count, total: pressed.items.count, pressed: pressed,
                                alreadyPublished: published, target: .server(service: service, client: client, info: info))
            return false
        }
        return start(pressed, items: pressed.items, skipped: 0, service: service, client: client, info: info)
    }

    /// Publish N Photos to Apple Photos (design §3.5): access first (the
    /// system's request only if never answered), then the records and the
    /// Skip or New Copy question. Denied or restricted leaves the sheet up
    /// with its block; nothing is rendered, recorded or sent.
    private func requestPhotoLibraryPublish(_ pressed: Pressed) async -> Bool {
        guard let library, let destination = photoLibrary else { return false }
        defer { if session == pressed.session { isWaitingForPermission = false } }
        var access = destination.accessStatus()
        if access == .notDetermined {
            isWaitingForPermission = true
            access = await destination.requestAccess()
        }
        guard isCurrent(pressed), photoLibraryChosen else { return false }
        isWaitingForPermission = false
        photoAccess = access
        guard access == .authorized else { return false }
        let published: Set<Int64>
        do {
            published = try await PhotoLibraryPublishing.publishedBefore(pressed.versionIDs, catalog: library.catalog)
        } catch {
            if isCurrent(pressed) { startIssue = error.localizedDescription }
            return false
        }
        guard isCurrent(pressed), photoLibraryChosen else { return false }
        if !published.isEmpty {
            question = Question(published: published.count, total: pressed.items.count, pressed: pressed,
                                alreadyPublished: published, target: .photoLibrary(destination))
            return false
        }
        return startPhotoLibrary(pressed, items: pressed.items, skipped: 0, destination: destination)
    }

    /// Skip (true) or New Copy (false) for the question's photos. The run
    /// starts only if the server is still saved with the address and trusted
    /// certificate the question was asked for (review D-15); until that is
    /// read, the answer counts as a Publish being confirmed, so a change or
    /// removal arriving then gives it up. For Apple Photos, access is read
    /// again first, never asked for: turned off while the question was up,
    /// nothing starts and the sheet shows the block (R5, code review C1).
    func answer(skip: Bool) {
        guard let question, let library else { return }
        self.question = nil
        // The run has the values of the press the question was asked for. Its
        // folder map is saved: the question comes only after that.
        let pressed = question.pressed
        confirmTask?.cancel()
        confirming = pressed
        let task = Task { () -> Bool in
            defer { confirmed(pressed) }
            let items = skip ? pressed.items.filter { !question.alreadyPublished.contains($0.versionID) } : pressed.items
            let skipped = skip ? question.published : 0
            switch question.target {
            case .photoLibrary(let destination):
                guard isCurrent(pressed), photoLibraryChosen else { return false }
                // A status read; not answered (reset meanwhile) waits for the
                // next Publish, which asks.
                let access = destination.accessStatus()
                photoAccess = access
                guard access == .authorized else { return false }
                return startPhotoLibrary(pressed, items: items, skipped: skipped, destination: destination)
            case .server(let service, let client, let info):
                guard await stillSaved(service, for: pressed), isCurrent(pressed) else { return false }
                return start(pressed, items: items, skipped: skipped, service: service, client: client, info: info)
            }
        }
        confirmTask = task
        Task {
            if await task.value { library.showsPublishSheet = false }
        }
    }

    /// The server as saved now has the address and trusted certificate
    /// `service` was checked with (review D-15). A change shows D-15's line;
    /// a removal leaves D-13's reload to say so; a catalog that can't be read
    /// says why and starts nothing.
    private func stillSaved(_ service: RemoteServiceRecord, for pressed: Pressed) async -> Bool {
        guard let library else { return false }
        let change: PublishServerChange
        do {
            change = try await PublishServerChange.since(service, in: library.catalog)
        } catch {
            if session == pressed.session { startIssue = error.localizedDescription }
            return false
        }
        switch change {
        case .unchanged:
            return true
        case .connectionChanged:
            if session == pressed.session { connectionChangedLine = true }
            return false
        case .removed:
            return false
        }
    }

    /// Starts a run of `items` with what `pressed` holds, never what the form
    /// shows by now; false, with the reason in the sheet, when another
    /// publish holds the slot (R21).
    private func start(_ pressed: Pressed, items: [PublishItem], skipped: Int, service: RemoteServiceRecord,
                       client: ImmichClient, info: PublishServerInfo) -> Bool {
        guard library != nil else { return false }
        let choices = pressed.choices
        let link = pressed.shareLink
        let run = PublishRun(service: service, choices: choices, description: pressed.description, items: items,
                             skipped: skipped, videos: pressed.videos, shareLink: link.options)
        guard claim(run) else {
            startIssue = PublishText.retryRefusal(.running)
            return false
        }
        // The run's own copy of the password, for its one create (R18); the
        // form's goes now, before the sheet closes (design §4.2).
        let password: ShareLinkPassword? = link.isOn && !link.password.isEmpty ? link.password : nil
        // Remembered when a run starts, never on Cancel (design §3.7). The
        // share link's pair only from a run with the option on (S8). Never
        // over saved choices that couldn't be read (code review C20).
        if let id = service.id, !savedSettingsUnread {
            var remembered = link.remembering(into: choices, previously: savedChoices)
            if case .new = remembered.album { remembered.album = .none }
            savedChoices = remembered
            saveForServer(id) { [remembered] in try await $0.savePublishChoices(remembered, serviceID: id) }
        } else {
            unrememberedRuns.insert(run.id)
        }
        // Off once a run starts (R1).
        shareLink.reset()
        defaults.set(service.uuid, forKey: Self.lastServerKey)
        runs.append(run)
        task = Task {
            await execute(run, client: client, accountID: info.ownerID, folderMap: pressed.folderMap, password: password)
        }
        return true
    }

    /// Starts an Apple Photos run (issue #299); false, with the reason in the
    /// sheet, when another publish holds the slot.
    private func startPhotoLibrary(_ pressed: Pressed, items: [PublishItem], skipped: Int,
                                   destination: any PhotoLibraryDestination) -> Bool {
        let choices = pressed.choices
        let run = PublishRun(service: PhotoLibraryPublishing.service(named: PublishText.applePhotos), choices: choices,
                             description: pressed.description, items: items, skipped: skipped, videos: pressed.videos)
        guard claim(run) else {
            startIssue = PublishText.retryRefusal(.running)
            return false
        }
        // Remembered when a run starts, never on Cancel (design §3.6).
        rememberPhotoLibraryChoices(choices)
        defaults.set(PhotoLibraryPublishing.destinationID, forKey: Self.lastServerKey)
        runs.append(run)
        task = Task { await executePhotoLibrary(run, destination: destination) }
        return true
    }

    private func photoLibraryJob(_ destination: any PhotoLibraryDestination) -> PhotoLibraryPublishJob? {
        guard let library else { return nil }
        var job = PhotoLibraryPublishJob(catalog: library.catalog,
                                         renderer: ExportRenderer(generator: library.previews.generator,
                                                                  watermarks: editor.watermarks),
                                         destination: destination, endingBound: endingBound, copyNaming: PhotoName.naming)
        job.onHandedOver = debugOnHandedOver
        return job
    }

    private func executePhotoLibrary(_ run: PublishRun, destination: any PhotoLibraryDestination) async {
        guard let job = photoLibraryJob(destination) else {
            // Not reached: the library owns this model for the app's life.
            var ended = run
            ended.ending = .stopped(.stopped)
            ended.endedAt = Date()
            return finish(ended)
        }
        finish(await job.run(run, progress: report(for: run.id)))
    }

    /// Retry Failed of an Apple Photos run: its access check is the job's
    /// first phase (design §5, §6.3). A Stop before it started on a photo is
    /// not an ending, as for a server's retry (review D-10).
    private func retryPhotoLibraryRun(_ run: PublishRun, destination: any PhotoLibraryDestination) async {
        guard let job = photoLibraryJob(destination) else { return release(run.id) }
        let outcome = await job.retry(run, progress: report(for: run.id))
        if let ended = outcome.ended(stopAsked: slot.isStopping) {
            finish(ended)
        } else {
            release(run.id)
        }
    }

    private func job(client: any RemotePublishDestination, accountID: String?, folderMap: [PublishFolderMapping]) -> PublishJob? {
        guard let library else { return nil }
        var job = PublishJob(catalog: library.catalog,
                             renderer: ExportRenderer(generator: library.previews.generator, watermarks: editor.watermarks),
                             destination: client, accountID: accountID, folderMap: folderMap,
                             endingBound: endingBound, copyNaming: PhotoName.naming)
        job.onFullySent = debugOnFullySent
        // Each upload is marked In Library in the import window as it is
        // recorded, not when the run ends (design §11, review F14).
        job.onRecorded = { [weak library] _ in Task { @MainActor in library?.cardImport.libraryMarksChanged() } }
        return job
    }

    /// Takes the slot for `run` and shows its Activity job (R21): from here
    /// until `finish`, nothing else publishes, and Stop and the quit question
    /// apply.
    private func claim(_ run: PublishRun, phase: PublishProgress.Phase = .rendering, total: Int? = nil) -> Bool {
        guard slot.claim(run.id) else { return false }
        jobName = run.service.name
        jobIsPhotoLibrary = run.isPhotoLibrary
        started = Date()
        runningServerUUID = run.isPhotoLibrary ? nil : run.service.uuid
        progress = PublishProgress(done: 0, total: total ?? run.items.count, current: 0, phase: phase)
        return true
    }

    /// Runs a new `run` (it holds the slot) and finishes it. Retries go
    /// through `retryRun`.
    private func execute(_ run: PublishRun, client: any RemotePublishDestination, accountID: String?,
                         folderMap: [PublishFolderMapping], password: ShareLinkPassword?) async {
        guard var job = job(client: client, accountID: accountID, folderMap: folderMap) else {
            // Not reached: the library owns this model for the app's life.
            // A new run that never started has nothing to report but the stop.
            var ended = run
            ended.ending = .stopped(.stopped)
            ended.endedAt = Date()
            return finish(ended)
        }
        job.shareLinkPassword = password
        let ended = await job.run(run, progress: report(for: run.id))
        finish(ended)
    }

    /// The job's reports, on the main actor, while `id` holds the slot.
    private func report(for id: UUID) -> @Sendable (PublishProgress) -> Void {
        { progress in
            Task { @MainActor in
                guard self.slot.holder == id, let current = self.progress else { return }
                // A report sent before the stop may arrive after it (review F2).
                self.progress = current.followed(by: progress)
            }
        }
    }

    /// Reports in Activity only, never an alert (design §10): the run's row,
    /// with Show Results…. Releases the slot.
    private func finish(_ run: PublishRun) {
        var run = run
        if run.endedAt == nil { run.endedAt = Date() }
        // As stored before this ending replaces it: a Retry Failed ends with its run's earlier link
        // attached, which is not a link made now (issue #326, design §2).
        let addedLink = PublishResultsRequest.endAddedLink(replacing: runs.first { $0.id == run.id }, with: run)
        if let index = runs.firstIndex(where: { $0.id == run.id }) { runs[index] = run } else { runs.append(run) }
        release(run.id)
        // An album the run made is remembered as an existing album (R7): the
        // album only, and only while no later run to that server has started
        // (review F18).
        if case .ready(let id, let name, true) = run.album, let library, let serviceID = run.service.id,
           run.mayRememberItsAlbum(among: runs) {
            if !unrememberedRuns.contains(run.id) {
                saveForServer(serviceID) { try await $0.rememberMadeAlbum(id: id, name: name, serviceID: serviceID) }
            }
            if self.serviceID == serviceID, !library.showsPublishSheet || album.name == name {
                album = .existing(id: id, name: name)
            }
        }
        let counts = run.counts
        let lines = PublishText.activityLines(run)
        library?.report(lines.joined(separator: "\n"), action: PublishText.jobTitle(for: run),
                        warning: counts.isWarning(ending: run.ending) || run.linkWarns, announcing: lines.first ?? "",
                        actionID: PublishText.resultsActionID(run.id))
        library?.cardImport.libraryMarksChanged()
        // A publish ended: the results sheet's Retry Failed follows (review D-12).
        if library?.showsPublishResults == true { readLaterPublications() }
        // A link was made: its results come up by themselves, or wait for the window (issue #326).
        if addedLink { library?.openPublishResultsWhenFree(run.id) }
    }

    /// The slot goes, with the Activity job; nothing is reported.
    private func release(_ id: UUID) {
        progress = nil
        started = nil
        task = nil
        runningServerUUID = nil
        jobIsPhotoLibrary = false
        slot.release(id)
    }

    /// Stop (Activity, File ▸ Stop Publishing, Stop and Quit): the run ends
    /// by R17's rule, showing Stopping until it has (design §9, review D-1).
    func cancel() {
        guard isPublishing else { return }
        slot.stop()
        progress?.phase = .ending
        task?.cancel()
    }

    /// Stop and Quit: waits for the run to end (it bounds itself, design §9).
    func waitUntilDone(timeout: Duration) async {
        await MainActorWait.whileTrue({ task != nil }, timeout: timeout)
    }

    // MARK: Results and Retry Failed (design §10)

    /// Runs that have ended, by the time they ended, the last one last (a
    /// retry's ending included, review D-9): the results, the Run pop-up and
    /// File ▸ Publish Results… never show one still going (review F8).
    var endedRuns: [PublishRun] {
        PublishRun.byEnding(runs.filter { $0.ending != nil && $0.id != slot.holder })
    }

    var resultsRun: PublishRun? {
        let ended = endedRuns
        return ended.first { $0.id == resultsRunID } ?? ended.last
    }

    /// The results of run `id`, or with none given (File ▸ Publish Results…)
    /// the run that ended last. A run being retried is never shown, and never
    /// replaced by another (design §10.1, review D-11).
    func showResults(_ id: UUID? = nil) {
        let ended = endedRuns
        let shown = if let id { ended.first { $0.id == id } } else { ended.last }
        guard let run = shown else { return }
        resultsRunID = run.id
        library?.showsPublishResults = true
    }

    /// Show Results… on a run's Activity row is dimmed while that run is
    /// being retried, its check included (review D-11).
    func isBeingRetried(_ id: UUID) -> Bool { slot.holder == id }

    /// The results sheet appeared: the servers are read again, so Retry
    /// Failed's reason is current (review F4).
    func resultsAppeared() {
        serversChanged()
        readLaterPublications()
    }

    /// Reads which of the shown run's photos a later run has published
    /// (review D-12). Until it returns, the run's own coverage decides; a
    /// retry pressed meanwhile reads again before it starts.
    func readLaterPublications() {
        guard let library, let run = resultsRun else { return }
        let catalog = library.catalog
        laterReads += 1
        let read = laterReads
        Task {
            // A catalog that can't be read leaves Retry Failed offered; the job
            // reads it again and sends nothing while it can't (issue #400).
            let later = (try? await catalog.laterPublications(of: run)) ?? []
            // Only the newest read lands, so an older one never shows less.
            guard read == laterReads else { return }
            laterPublished[run.id] = later
        }
    }

    /// Retry Failed is offered for `run`: it covers a photo still to send or
    /// finish (design §10.3, review D-12).
    func offersRetry(_ run: PublishRun) -> Bool {
        run.offersRetry(laterPublished: laterPublished[run.id] ?? [])
    }

    /// Every photo `run`'s retry would cover was published by a later run:
    /// the caption stands in Retry Failed's place (review D-12).
    func retrySentByLaterRuns(_ run: PublishRun) -> Bool {
        run.retrySentByLaterRuns(laterPublished: laterPublished[run.id] ?? [])
    }

    enum RetryRefusal: Equatable { case running, serverRemoved, addressChanged, makingLink }

    func retryRefusal(_ run: PublishRun) -> RetryRefusal? {
        if isPublishing { return .running }
        // A retry's ending would replace the run before its link lands (R16-6).
        if linkCreations.isMaking(run.id) { return .makingLink }
        // Apple Photos has no server to be removed or moved (design §6.3).
        if run.isPhotoLibrary { return nil }
        guard let current = servers.first(where: { $0.uuid == run.service.uuid }) else { return .serverRemoved }
        return current.address == run.service.address ? nil : .addressChanged
    }

    /// Retry Failed (R23): the run's server, settings and choices. The
    /// servers are read again first; a refusal found then leaves the sheet
    /// open with its reason (review F4). Otherwise the retry takes the slot
    /// at once and its server check is part of the run, in Activity with
    /// Stop (review D-2), so nothing else can start meanwhile (code review C2).
    func retry(_ id: UUID) {
        guard let library, !isRetryPending, !isPublishing, !isMakingLink(id), let run = runs.first(where: { $0.id == id }),
              offersRetry(run) else { return }
        isRetryPending = true
        // A sheet read still on its way never lands over this one.
        laterReads += 1
        Task {
            await loadServers()
            // Nothing left to send once later runs are read: no run starts,
            // and the sheet shows the caption (review D-12).
            let later = (try? await library.catalog.laterPublications(of: run)) ?? []
            laterPublished[run.id] = later
            isRetryPending = false
            if run.isPhotoLibrary {
                guard run.offersRetry(laterPublished: later), retryRefusal(run) == nil, let destination = photoLibrary,
                      claim(run, phase: .checking, total: run.retryVersionIDs(laterPublished: later).count) else { return }
                library.showsPublishResults = false
                task = Task { await retryPhotoLibraryRun(run, destination: destination) }
                return
            }
            guard run.offersRetry(laterPublished: later), retryRefusal(run) == nil,
                  let service = servers.first(where: { $0.uuid == run.service.uuid }),
                  claim(run, phase: .checking, total: run.retryVersionIDs(laterPublished: later).count) else { return }
            library.showsPublishResults = false
            task = Task { await retryRun(run, service: service) }
        }
    }

    /// A retry holding the slot: its check, then the run (`PublishRetry`).
    /// A check that fails ends it, saying what the check found (review D-5).
    /// A Stop while it checks, or before it has started on any photo, is not
    /// an ending: the slot goes, and the run, its end time, its results and
    /// its Activity message stay as they were (PRD revision 7, review D-10).
    /// The job keeps showing Checking until the run's first report.
    private func retryRun(_ run: PublishRun, service: RemoteServiceRecord) async {
        guard let keys = library?.remoteKeyStore, let catalog = library?.catalog else { return release(run.id) }
        let outcome = await PublishRetry.perform(
            run,
            check: { await PublishConnection.connect(service, catalog: catalog, keys: keys,
                                                     readsAccount: run.choices.stacking) },
            makeJob: { [weak self] client, info in
                await self?.retryJob(service: service, client: client, info: info, stacking: run.choices.stacking)
            },
            progress: report(for: run.id))
        if let ended = outcome.ended(stopAsked: slot.isStopping) {
            finish(ended)
        } else {
            release(run.id)
        }
    }

    /// The retry's job, with the server's folder map as saved now. Nil when
    /// the map can't be read: without it originals would be reported as not
    /// found, so the retry is called off, as when its check can't read the
    /// catalog (issue #400). A run without stacking has no use for it.
    private func retryJob(service: RemoteServiceRecord, client: ImmichClient, info: PublishServerInfo,
                          stacking: Bool) async -> PublishJob? {
        guard let library else { return nil }
        guard stacking else { return job(client: client, accountID: info.ownerID, folderMap: []) }
        do {
            // A map just kept may still be on its way. Stop ends the wait:
            // nothing has been sent (code review C17).
            try await library.writes.settledUnlessCancelled()
            let map = try await library.catalog.publishFolderMap(serviceID: service.id ?? -1)
            return job(client: client, accountID: info.ownerID, folderMap: map)
        } catch is CancellationError {
            return nil
        } catch {
            Self.log.error("The folder map couldn't be read; the retry was called off: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: Share links in the results (issue #297, design §6, §7)

    /// The run File ▸ Copy Share Link copies from: the one Publish Results…
    /// opens (design §6.1).
    var newestShareLink: ShareLinkAddress? { endedRuns.last?.newestLink }

    /// Copy Link and File ▸ Copy Share Link (R9, design §6.3): the address
    /// as a plain string, marked concealed so clipboard managers that honor
    /// the convention don't keep it. Written nowhere else.
    func copy(_ link: ShareLinkAddress) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, Self.concealedType], owner: nil)
        pasteboard.setString(link.revealed, forType: .string)
        pasteboard.setString("", forType: Self.concealedType)
        AccessibilityText.announce(PublishText.linkCopied, priority: .medium)
    }

    /// nspasteboard.org's marker for a secret on the pasteboard: a convention
    /// clipboard managers honor, not an Apple API (design §6.3, M2).
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    func copyNewestShareLink() {
        if let link = newestShareLink { copy(link) }
    }

    /// The results sheet's Create Share Link page and the creates on their
    /// way (design §7, R16-3, R16-6).
    private(set) var linkCreations = ShareLinkCreations()

    /// The page shown; nil shows the results' main page.
    var linkPage: ShareLinkCreations.Page? { linkCreations.page }

    /// The page's controls: the run's choices, expiry Never, no password.
    var linkPageForm: ShareLinkForm {
        get { linkCreations.form }
        set { linkCreations.form = newValue }
    }

    /// A Create Link for `runID` is on its way: the results show Making in
    /// place of Create Link…, and Retry Failed waits (R16-6).
    func isMakingLink(_ runID: UUID) -> Bool { linkCreations.isMaking(runID) }

    /// Create Link… (R15): opens the page with the run's choices, the expiry
    /// Never and the password empty (AC24).
    func showLinkPage(for run: PublishRun) {
        linkCreations.open(for: run)
    }

    /// Cancel or Close on the page, Esc, or the sheet closing: back to the
    /// main page, the password gone. A create already sent goes on and lands
    /// in its run (R16-6).
    func closeLinkPage() {
        linkCreations.close()
    }

    /// Create Link: the server is checked as Retry Failed checks it, then one
    /// request is sent (R15, design §7). A made link or a lost answer returns
    /// to the main page; anything else stays on the page with its words and
    /// the password as typed (R16-3).
    func createLink() {
        guard let library, !isRetryPending, let page = linkCreations.page,
              let run = runs.first(where: { $0.id == page.runID }), retryRefusal(run) == nil,
              let service = servers.first(where: { $0.uuid == run.service.uuid }),
              let ticket = linkCreations.begin() else { return }
        let keys = library.remoteKeyStore
        let catalog = library.catalog
        let bound = endingBound
        Task {
            let result: ShareLinkCreations.Result
            switch await PublishConnection.connect(service, catalog: catalog, keys: keys, readsAccount: false) {
            case .failed(let check):
                result = .notSent(PublishText.checkTitle(check, service: service))
            case .changed:
                result = .notSent(PublishText.retryRefusal(.addressChanged))
            case .unreadable(let message):
                result = .notSent(message)
            case .ready(let client, let info):
                if !info.has("sharedLink.create") {
                    result = .notSent(PublishText.linkReason(.server(status: 403, message: nil),
                                                             missingPermission: "sharedLink.create"))
                } else if let current = runs.first(where: { $0.id == ticket.runID }) {
                    result = .attempt(await ShareLinkMaker(destination: client, endingBound: bound)
                        .make(for: current, options: ticket.options, password: ticket.password))
                } else {
                    // Not reached: runs are kept until quit.
                    result = .notSent(PublishText.linkNotMade)
                }
            }
            linkCreations.finish(ticket, with: result, runs: &runs)
        }
    }

    // MARK: Hosting the Server sheet (design §4)

    var savedServers: [RemoteServiceRecord] { servers }
    var serverCatalog: Catalog? { library?.catalog }
    var serverSheetWindow: NSWindow? { library?.window }

    /// Add Server… or Edit Server…: this sheet closes, the Server sheet comes
    /// up, and this one comes back after it (HIG Sheets: one at a time).
    func showServerSheet(editing: Bool, reviewingCertificate: Bool = false) {
        guard let library else { return }
        let mode: ServerSheetModel.Mode = if editing, let service { .edit(service) } else { .add }
        let sheet = ServerSheetModel(mode: mode, host: self, purpose: .publishing, keys: library.remoteKeyStore)
        if reviewingCertificate, case .failed(let result) = check {
            if case .certificateChanged(let summary) = result { sheet.page = .certificate(summary, changed: true) }
            if case .untrustedCertificate(let summary) = result { sheet.page = .certificate(summary, changed: false) }
        }
        serverBeforeSheet = serviceID
        pendingServerSheet = sheet
        library.showsPublishSheet = false
    }

    /// The debug script's `quit` (QA Q3): the publish sheet, its Server sheet,
    /// the Skip or New Copy question and the results close, and the publish
    /// sheet doesn't come back after the Server sheet.
    func closeSheetsForQuit() {
        guard let library else { return }
        pendingServerSheet = nil
        returnsAfterServerSheet = false
        question = nil
        serverSheet = nil
        library.showsPublishSheet = false
        library.showsPublishResults = false
    }

    /// A library sheet closed: the waiting Server sheet comes up, or, after
    /// it, the publish sheet again.
    func sheetDidClose() -> Bool {
        guard let library else { return false }
        if let pending = pendingServerSheet, !library.showsPublishSheet {
            pendingServerSheet = nil
            returnsAfterServerSheet = true
            serverSheet = pending
            return true
        }
        if returnsAfterServerSheet, serverSheet == nil {
            returnsAfterServerSheet = false
            library.showsPublishSheet = true
            // A check that ended on a change while the sheet was hidden
            // (code review C14).
            if checkRecovery.sheetShown() { Task { await recheckSavedServer() } }
            return true
        }
        return false
    }

    /// Back from the Server sheet: the server saved is chosen. Editing the
    /// one already chosen keeps every choice as the person left it; only a
    /// move to another server (a new one included) loads that server's
    /// remembered choices (design §4, review F5).
    func serverSheetSaved(_ service: RemoteServiceRecord) async {
        await loadServers()
        serverSheet = nil
        if let saved = servers.first(where: { $0.id == service.id }) {
            await choose(saved, keepingChoices: saved.id == serverBeforeSheet)
        }
        await library?.cardImport.loadServersAfterPublish()
    }

    func serverSheetCancelled() {
        serverSheet = nil
        if let before = serverBeforeSheet, before != serviceID, let service = servers.first(where: { $0.id == before }) {
            Task { await choose(service) }
        }
    }

    func serverSheetRemove(_ service: RemoteServiceRecord) {}

    /// Save found the server being edited removed in the import window
    /// (review D-16): nothing was saved; this sheet comes back in D-13's
    /// removed state, and no other server is chosen.
    func serverSheetFoundRemoved(_ service: RemoteServiceRecord) async {
        serverSheet = nil
        await loadServers()
        // Already done when the import window's reload came first.
        if serviceID == service.id { chosenServerWasRemoved() }
    }
}
