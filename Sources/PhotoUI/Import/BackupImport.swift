import AppKit
import PhotoCore

/// Which files of the source that are in the library a backup covers (issue
/// #97, R10, R15): by where their library copies are stored.
struct BackupCoverage: Equatable, Sendable {
    /// Shots with a file whose library copy is under the destination.
    var libraryShots = 0
    /// Shots with one stored elsewhere.
    var elsewhereShots = 0

    init() {}

    init(files: [[SourceFile]], placement: LibraryPlacement) {
        for shot in files {
            let known = shot.filter(\.isDuplicate)
            let covered = known.count { placement.path(of: $0) != nil }
            if covered > 0 { libraryShots += 1 }
            if covered < known.count { elsewhereShots += 1 }
        }
    }
}

/// An import's backup, decided when it starts.
struct BackupPlan {
    var folder: URL
    var sharing: BackupDiskSharing
    /// New files not chosen, hidden videos included.
    var leftOut: Int
    var hiddenVideos: Int
    var hasUnreadableParts: Bool
    var namesMayChange: Bool
    var source: ImportSource
    /// Looks through the rest of the source (R18): started when it was scanned.
    var look: UnlistedLook
    /// What it found, once the copying is over.
    var unlisted: UnlistedFiles?

    @MainActor mutating func finishLook(within limit: Duration) async { unlisted = await look.result(within: limit) }
}

/// A look through a source for what the import doesn't list (R18), running by
/// itself from the start, and what it found once it is over.
@MainActor
final class UnlistedLook {
    /// How long the end of an import waits for one that is still running (DQ9).
    /// It began before the copy, so few are. The longest measured, 100,000
    /// files on a FAT32 disk just mounted, took 30 s in all; one that needs
    /// twice that on top of the copy is taken to be stuck.
    static let waitLimit = Duration.seconds(60)

    private(set) var found: UnlistedFiles?
    private let task: Task<UnlistedFiles, Never>

    init(_ look: @escaping @Sendable () async -> UnlistedFiles) {
        task = Task.detached(priority: .utility, operation: look)
        Task { found = await task.value }
    }

    func cancel() { task.cancel() }

    /// What it found, or that it didn't get through the source: after `limit`,
    /// or at once when the caller's task is cancelled, as by Stop. The wait
    /// ends by itself, since a look stuck in a system call, on a server that
    /// stopped answering, doesn't heed `cancel`.
    func result(within limit: Duration) async -> UnlistedFiles {
        await MainActorWait.whileTrue({ found == nil && !Task.isCancelled }, timeout: limit)
        if let found { return found }
        cancel()
        return UnlistedFiles(couldNotReadAll: true)
    }
}

/// One press of Import with a backup folder, until it copies.
struct BackupStart: Identifiable {
    let id = UUID()
    /// The folder is being checked; otherwise an alert is up.
    var isChecking = true
    /// Import Anyway was the answer for these disks.
    var acceptedSharing: BackupDiskSharing?
}

/// Before an import with a backup folder starts: why it can't, or whether it
/// should with everything on one disk.
enum BackupAlert: Hashable {
    case refused(BackupFolderProblem, folder: URL?, sourceName: String)
    case sharesDisk(BackupDiskSharing, sourceName: String, onlyBacksUp: Bool)
}

extension CardImportModel {
    // MARK: Before an import

    /// A backup folder applies to cards and folders, not to a server.
    public var hasBackup: Bool { makesBackup && browse == nil }

    /// What the main button and File ▸ Import Selected Photos do.
    public var importAction: ImportAction {
        .of(chosen: selectedShots.count, libraryShots: backupCoverage.libraryShots, hasBackup: hasBackup)
    }

    private struct BackupLook: Sendable {
        var status: BackupFolderStatus
        var coverage: BackupCoverage
        var hiddenVideos: [SourceFile]
    }

    /// Looks at the backup folder again, and at which library photos it would
    /// cover, off the main thread. Called when a folder, the source or what is
    /// mounted changes and when the window becomes key.
    public func refreshBackup() {
        backupTask?.cancel()
        guard hasBackup else {
            backupStatus = nil
            backupCoverage = BackupCoverage()
            return
        }
        guard !isImporting else { return }
        backupTask = Task {
            guard let look = try? await lookAtBackup(), !Task.isCancelled else { return }
            apply(look)
        }
    }

    private func lookAtBackup() async throws -> BackupLook {
        try await Self.look(folder: backupFolder, source: source?.url, destination: destination, catalog: library?.catalog,
                            shots: shots, hiddenVideos: hiddenVideos, areMarked: hiddenVideosAreMarked, check: checkBackupFolder)
    }

    private nonisolated static func look(folder: URL?, source: URL?, destination: URL, catalog: Catalog?, shots: [SourceShot],
                                         hiddenVideos: [SourceFile], areMarked: Bool,
                                         check: @Sendable (URL?, URL?, URL, Catalog?) async throws -> BackupFolderStatus) async throws -> BackupLook {
        var hidden = hiddenVideos
        if let catalog, !areMarked {
            hidden = try await SourceScanner.markDuplicates(in: hidden.map { SourceShot(files: [$0]) }, catalog: catalog).flatMap(\.files)
        }
        let coverage = catalog == nil ? BackupCoverage()
            : BackupCoverage(files: shots.map(\.files) + hidden.map { [$0] }, placement: LibraryPlacement(destination: destination))
        try Task.checkCancellation()
        let status = try await check(folder, source, destination, catalog)
        return BackupLook(status: status, coverage: coverage, hiddenVideos: hidden)
    }

    private func apply(_ look: BackupLook) {
        // A scan may have ended meanwhile; it looks again itself.
        if look.hiddenVideos.map(\.url) == hiddenVideos.map(\.url) {
            hiddenVideos = look.hiddenVideos
            hiddenVideosAreMarked = true
        }
        if backupCoverage != look.coverage { backupCoverage = look.coverage }
        if backupStatus != look.status { backupStatus = look.status }
        if announcesBackupStatus {
            announcesBackupStatus = false
            if let text = backupStatusText { AccessibilityText.announce(BackupText.warning + ": " + text, priority: .medium) }
        }
    }

    /// The line under the backup folder: why it can't be used, or which disk
    /// it shares.
    var backupStatusText: String? {
        switch backupStatus {
        case .refused(let problem): BackupText.message(problem, source: source?.name ?? "")
        case .usable(let sharing) where sharing.isShared: BackupText.title(sharing, source: source?.name ?? "") + ". " + BackupText.message(sharing)
        default: nil
        }
    }

    public func chooseBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = backupFolder
        panel.prompt = String(localized: "Choose Folder", comment: "Open panel prompt")
        panel.message = String(localized: "Choose a folder for a second copy of the imported files.")
        Self.run(panel, in: window) { [weak self] url in
            self?.announcesBackupStatus = true
            self?.backupFolder = url
        }
    }

    /// Import with a backup folder: checks the folder again, then asks or
    /// says why not, or copies.
    func startBackupImport() {
        guard importAction.isEnabled, !isCheckingBackup else { return }
        // A question nobody answered, its window closed, is asked again.
        backupAlert = nil
        check(BackupStart())
    }

    /// The same-disk question that is up, by the Import it asks about.
    var diskQuestion: BackupStart.ID? {
        if case .sharesDisk? = backupAlert { backupStart?.id } else { nil }
    }

    /// The answer to it. Import Anyway goes on with the Import that was
    /// pressed, and with no other: not once the source or its files changed
    /// (`dropBackupStart`), nor with a later press.
    func answerDiskQuestion(_ id: BackupStart.ID?, importsAnyway: Bool) {
        guard backupStart == nil || backupStart?.id == id else { return }
        let asked = backupStart, alert = backupAlert
        guard importsAnyway else { return dismissBackupAlert() }
        backupAlert = nil
        guard var start = asked, case .sharesDisk(let sharing, _, _)? = alert else { return }
        start.acceptedSharing = sharing
        start.isChecking = true
        check(start)
    }

    /// A refusal or the question goes without an import. A card that took the
    /// source's place meanwhile was not shown then.
    func dismissBackupAlert() {
        backupAlert = nil
        showCardInPlace()
    }

    /// From Import until it copies, is refused or is answered, the source, what
    /// is listed and what is chosen stay as they were (design §16.10).
    var holdsSourceForBackup: Bool { backupStart != nil }

    /// The source, its files or where the copies go are others now: an Import
    /// pressed before is off, and what its check still finds is ignored.
    func dropBackupStart() {
        guard backupStart != nil else { return }
        backupStart = nil
        backupStartTask?.cancel()
    }

    /// Another backup or destination folder drops the Import at once: the check
    /// can wait on a disk for long, and choosing another is the way out (design
    /// §16.14). The same folder again drops nothing.
    func dropBackupCheck(changing old: URL?, to new: URL?) {
        if old?.standardizedFileURL.path != new?.standardizedFileURL.path { cancelBackupStart() }
    }

    /// Drops an Import that isn't copying yet, for a change that isn't the
    /// source's, and shows a card that took the source's place while it was held.
    func cancelBackupStart() {
        guard backupStart != nil else { return }
        dropBackupStart()
        showCardInPlace()
    }

    private func check(_ start: BackupStart) {
        backupStart = start
        backupTask?.cancel()
        backupStartTask = Task {
            var isCurrent: Bool { backupStart?.id == start.id }
            // Copying now, or ended here: then a card swapped meanwhile is shown.
            defer {
                if isCurrent, isCheckingBackup {
                    backupStart = nil
                    showCardInPlace()
                }
            }
            do {
                let look = try await lookAtBackup()
                // Off, or for another source or folder by now: what was found
                // is not about what is on screen.
                guard isCurrent else { return }
                apply(look)
                guard let source, hasBackup, importTask == nil, importAction.isEnabled else { return }
                // The card was pulled, or another of the same name is in its
                // place: this drops the Import and shows what is there.
                guard volumeOf(source.url) == scannedVolume else { return rescan(keepingPicks: false) }
                switch look.status {
                case .refused(let problem):
                    ask(.refused(problem, folder: backupFolder, sourceName: source.name))
                case .usable(let sharing) where sharing.isShared && sharing != start.acceptedSharing:
                    ask(.sharesDisk(sharing, sourceName: source.name, onlyBacksUp: selectedShots.isEmpty))
                case .usable(let sharing):
                    guard let backupFolder else { return }
                    copy(from: source, to: backupFolder, sharing: sharing)
                }
            } catch {
                guard isCurrent else { return }
                alertText = String(localized: "Import failed: \(error.localizedDescription)")
            }
        }
    }

    private func ask(_ alert: BackupAlert) {
        backupStart?.isChecking = false
        backupAlert = alert
    }

    private func copy(from source: ImportSource, to backupFolder: URL, sharing: BackupDiskSharing) {
        let hidden = hiddenVideos.count { !$0.isDuplicate }
        let unchosen = shots.filter { !selection.contains($0.id) || $0.isDuplicate }
        let plan = BackupPlan(folder: backupFolder, sharing: sharing,
                              leftOut: unchosen.flatMap(\.files).count { !$0.isDuplicate } + hidden, hiddenVideos: hidden,
                              hasUnreadableParts: hasUnreadableParts, namesMayChange: template.namesMayChange, source: source,
                              look: startUnlistedLook(of: source))
        // The new photos first, then what only the backup may lack.
        let known = (unchosen.map(\.files) + hiddenVideos.map { [$0] }).compactMap { files -> SourceShot? in
            let known = files.filter(\.isDuplicate)
            return known.isEmpty ? nil : SourceShot(files: known)
        }
        copy(selectedShots + known, from: source, plan: plan)
    }

    // MARK: What the import doesn't list (R18, design §16.8)

    /// Looks through all of `source` by file name, once per scan with a backup
    /// folder: right after the scan, or when the backup is turned on later. So
    /// it sees the source before an import writes anything, and is over before
    /// most are started. Nothing waits for it but the end of an import.
    @discardableResult
    func startUnlistedLook(of source: ImportSource) -> UnlistedLook {
        if let unlistedLook { return unlistedLook }
        let look = UnlistedLook { [lookForUnlisted, url = source.url, isCard = source.isCard] in await lookForUnlisted(url, isCard) }
        unlistedLook = look
        return look
    }

    /// The next one starts anew. A running import keeps its own.
    func dropUnlistedLook() {
        if unlistedLook !== backupPlan?.look { unlistedLook?.cancel() }
        unlistedLook = nil
    }

    // MARK: While it runs

    /// Stop and Quit: with a backup folder both copies of the shot in progress
    /// are finished, for as long as bytes are still being written (R9);
    /// otherwise at most 10 s.
    public func waitUntilStopped() async {
        guard backupPlan != nil else { return await waitUntilDone(timeout: .seconds(10)) }
        await MainActorWait.whileTrue({ importTask != nil }, idleLimit: .seconds(10), work: { progress?.work ?? 0 })
    }

    // MARK: After it

    /// The deletion question's message with a backup folder.
    var backupDeletionMessage: String {
        guard let pending = pendingDeletion, let report = pending.result.backup else { return "" }
        var sentences = [String(localized: "Each one was copied to the destination and backup folders and checked.")]
        let unfinished = Set(report.notBackedUp.map(\.url)).union(report.notCopied.map(\.url)).count
        if unfinished > 0 { sentences.append(String(localized: "\(unfinished) files don’t have both copies and are not deleted.")) }
        if !copiesOnly { sentences.append(String(localized: "Photos that were already in the library are not deleted.")) }
        if pending.result.duplicates > 0 { sentences.append(Self.duplicatesKeptSentence(pending.result.duplicates)) }
        if pending.result.keptInPlace > 0 { sentences.append(Self.keptInPlaceSentence(pending.result.keptInPlace)) }
        return sentences.joined(separator: " ")
    }

    func showSummary(of result: CopyImportResult, plan: BackupPlan, volume: SourceVolume?, ending: BackupSummary.Ending? = nil,
                     deletion: BackupSummary.Deletion?, ejected: Bool? = nil) {
        guard let report = result.backup else { return }
        let unlisted = plan.unlisted ?? UnlistedFiles(couldNotReadAll: true)
        let summary = BackupSummary(sourceName: plan.source.name, sourceRoot: plan.source.url, isCard: plan.source.isCard,
                                    report: report, imported: result.imported, ending: ending, sharing: plan.sharing,
                                    leftOut: plan.leftOut, hiddenVideos: plan.hiddenVideos,
                                    hasUnreadableParts: plan.hasUnreadableParts || unlisted.couldNotReadAll,
                                    holdsUnlisted: unlisted.holdsPhotosOrVideos, namesMayChange: plan.namesMayChange, hasLibrary: !copiesOnly,
                                    deletion: deletion, ejected: ejected)
        say(BackupText.subtitle(summary), of: plan.source, on: volume)
        library?.report(BackupText.activity(summary), action: Self.activityTitle(plan.source), warning: summary.isWarning,
                        announcing: BackupText.spoken(summary))
        // Nothing comes up in an app that is quitting.
        guard !QuitGuard.allowsQuit else { return }
        importSummary = summary
        showsImportSummary = true
    }

    func discardImportSummary() {
        importSummary = nil
        showsImportSummary = false
    }

    /// File ▸ Show Import Summary.
    public var canShowImportSummary: Bool { importSummary != nil && !isCopying }
}
