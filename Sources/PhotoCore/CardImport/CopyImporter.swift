import CryptoKit
import Foundation
import os

/// Where copied photos go in the catalog.
public enum ProjectChoice: Hashable, Sendable {
    case existing(Int64)
    /// A new project, its name rendered from a template such as
    /// "{capture:yyyy-MM-dd} {job}" with the first shot.
    case new(nameTemplate: String)
}

public struct CopyImportOptions: Sendable {
    public var destination: URL
    public var template: ImportTemplate
    public var project: ProjectChoice
    public var jobCode: String
    /// The persistent counter's next value (`{counter}`).
    public var firstCounter: Int
    /// Creator, copyright, usage terms and contact to give every copied photo.
    /// Text may use template tokens ("© {capture:yyyy} Pat Doe"). Applying it
    /// always writes sidecars, whatever the sidecar setting.
    public var metadata: SidecarValues?
    /// Where every file gets a second checked copy, under the same subfolders
    /// and names (issue #97); nil for none. Checked with `BackupFolderCheck`
    /// first.
    public var backup: URL?

    public init(destination: URL, template: ImportTemplate = ImportTemplate(),
                project: ProjectChoice = .new(nameTemplate: "{capture:yyyy-MM-dd} {job}"), jobCode: String = "",
                firstCounter: Int = 1, metadata: SidecarValues? = nil, backup: URL? = nil) {
        self.destination = destination
        self.template = template
        self.project = project
        self.jobCode = jobCode
        self.firstCounter = firstCounter
        self.metadata = metadata
        self.backup = backup
    }
}

public struct CopyImportProgress: Sendable, Equatable {
    public var filesDone = 0
    public var filesTotal = 0
    /// Files a card or folder import has in place and verified: `filesDone`
    /// without the failed ones and the duplicates left out.
    public var filesImported = 0
    public var bytesDone: Int64 = 0
    public var bytesTotal: Int64 = 0
    public var currentName = ""
    /// A request failed and is being tried again: "Waiting for “‹name›”…"
    /// (Immich import, design §6.1).
    public var waitingForServer = false
    /// Files that didn't get a checked copy in the backup folder so far.
    public var notBackedUp = 0
    /// Grows with every byte written or read back, so a quit can tell an
    /// import at work from one that hangs. Kept with a backup folder only.
    public var work: Int64 = 0

    public init() {}
}

public struct CopyImportResult: Sendable {
    public var project: ProjectRecord?
    /// Source files whose copies were read back and matched by hash; only these
    /// may be deleted from the source. Never a file that is its own copy: one
    /// already lying where the import would put it. With a backup folder, only
    /// files with a verified copy there too.
    public var verifiedSources: [VerifiedSource] = []
    public var failures: [ImportFailure] = []
    public var insertedVersionIDs: [Int64] = []
    /// Value for the persistent counter after this import.
    public var nextCounter: Int
    public var copied = 0
    /// Files already at the destination with the same content (not copied again).
    public var alreadyAtDestination = 0
    /// Files left out because their content is another file's of this import,
    /// or came into the library after the source was scanned. They are not
    /// copied and not in `verifiedSources`, so they stay on the card.
    public var duplicates = 0
    /// Of `alreadyAtDestination`: files that are, or may be, the very file
    /// found there, so they are not in `verifiedSources`.
    public var keptInPlace = 0
    /// The last file tried failed, and at that moment the source or the
    /// destination folder was missing or on another volume than when the import
    /// began, or the error says that a device or server doesn't answer
    /// (`isLost`). So the import never got to its end. A full disk or an
    /// unreadable file is not that. Told at the failure, not afterwards: a
    /// card's empty mount folder stays for a moment after the card has gone.
    public var wasCutOff = false
    /// With a backup folder: what became of each file there.
    public var backup: BackupReport?
    /// Files this import brought in: cataloged, when there is a catalog.
    public var imported: Int { copied + alreadyAtDestination }

    public init(project: ProjectRecord? = nil, insertedVersionIDs: [Int64] = [], nextCounter: Int) {
        self.project = project
        self.insertedVersionIDs = insertedVersionIDs
        self.nextCounter = nextCounter
    }
}

/// An import that ended before its last shot: `reason` is a `CancellationError`
/// after a Stop, else what failed. `result` is what it had done by then, all of
/// it cataloged.
public struct CopyImportInterrupted: Error {
    public var reason: any Error
    public var result: CopyImportResult

    public var isStop: Bool { reason is CancellationError }
}

/// Copies shots from a card or folder into the library's folders, verifies each
/// copy, and catalogs the copies as referenced masters. Without a catalog it
/// only copies (the standalone importer).
///
/// Each file is read once while being written to a hidden temporary name and
/// hashed, given the original's modification date, then read back without the
/// file cache and hashed again. Only when both hashes match is the file
/// verified, renamed into place (and later deletable from the card).
///
/// A shot is cataloged as soon as its files are in place, in a step a Stop
/// does not interrupt, so however the import ends no copy is left that the
/// catalog does not know (issue #398).
///
/// With a backup folder every file gets a second copy, written and verified the
/// same way, once its shot is cataloged. Shots already in the library
/// (`SourceFile.isDuplicate`) then have work to do too: the ones whose library
/// copy is under the destination are copied to the same place in the backup
/// folder. The backup folder is never cataloged and gets no sidecars.
public final class CopyImporter: Sendable {
    public let catalog: Catalog?
    public let sidecars: SidecarSync?
    private let volumeOf: @Sendable (URL) -> SameFile.Volume?
    private let steps: Steps
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "copy-import")

    /// `catalog` nil: copy only. Preset metadata then goes into new sidecars
    /// next to the copies.
    public convenience init(catalog: Catalog?, sidecars: SidecarSync? = nil) {
        self.init(catalog: catalog, sidecars: sidecars, openSource: { try FileHandle(forReadingFrom: $0) })
    }

    /// What a test can stand in for while a file is copied.
    struct Steps: Sendable {
        /// Opens a file of the source: a card that stops answering.
        var openSource: @Sendable (URL) throws -> FileHandle = { try FileHandle(forReadingFrom: $0) }
        /// Called with a copy's temporary name before it is read back: a disk
        /// that stores something else, or fails.
        var wrote: @Sendable (URL) throws -> Void = { _ in }
    }

    /// `volumeOf` stands in for mounts a test can't make, `openSource` for a
    /// card that stops answering.
    convenience init(catalog: Catalog?, sidecars: SidecarSync? = nil,
                     volumeOf: @escaping @Sendable (URL) -> SameFile.Volume? = SameFile.Volume.of,
                     openSource: @escaping @Sendable (URL) throws -> FileHandle) {
        self.init(catalog: catalog, sidecars: sidecars, volumeOf: volumeOf, steps: Steps(openSource: openSource))
    }

    init(catalog: Catalog?, sidecars: SidecarSync? = nil,
         volumeOf: @escaping @Sendable (URL) -> SameFile.Volume? = SameFile.Volume.of, steps: Steps) {
        self.steps = steps
        self.catalog = catalog
        self.sidecars = sidecars
        self.volumeOf = volumeOf
    }

    public struct VerificationFailed: Error, CustomStringConvertible {
        public var description: String { "the copy does not match the original" }
    }

    /// The file is not the one whose content was expected.
    struct SourceChanged: Error {}

    /// A master with other content has the copy's path in the catalog; its
    /// file is missing, or the name would not have been free.
    struct PathTaken: Error, CustomStringConvertible {
        var description: String { "the library has another photo at this path" }
    }

    /// The volume, project and import run copies are catalogued under.
    private struct CatalogTarget {
        var catalog: Catalog
        var volume: VolumeRecord
        var volumeID: Int64
        var project: ProjectRecord
        var runID: Int64?
    }

    /// What an import has done so far; kept when it ends early.
    private struct RunState {
        var result: CopyImportResult
        var progress = CopyImportProgress()
        var target: CatalogTarget?
        /// Content this import has put in place.
        var hashes: Set<String> = []
        /// Masters whose preset metadata goes into sidecars at the end.
        var forcedSidecars: [Int64] = []
        var backup: BackupRun?
        /// Twice the source bytes done: a new file with a backup counts half
        /// for each copy, and halves of odd sizes don't get lost.
        var halfBytes: Int64 = 0

        /// Bytes of a copy that is one of `copies` of its file, never past the
        /// end of its share (`end`, in half bytes).
        mutating func advance(_ bytes: Int64, copies: Int64, end: Int64) {
            halfBytes = min(halfBytes + bytes * 2 / copies, end)
            progress.bytesDone = halfBytes / 2
            progress.work += bytes
        }

        mutating func fail(_ file: SourceFile, _ error: any Error) {
            CopyImporter.log.error("Copying \(file.url.path, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            result.failures.append(ImportFailure(path: file.url.path, reason: String(describing: error)))
        }
    }

    /// One verified file at its destination.
    private struct Landed {
        var file: SourceFile
        /// The source as it was before its content was read.
        var facts: SourceFacts?
        var url: URL
        var hash: String
        /// Copied by this import, rather than found there already.
        var isNew: Bool
        /// Nil without a catalog.
        var master: NewMaster?
    }

    /// Runs `work` to its end even when this task is cancelled: GRDB refuses
    /// to start an access in a cancelled task, which is the one a Stop leaves.
    private static func uninterrupted<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await Task(operation: work).value
    }

    public func run(shots: [SourceShot], sourceRoot: URL, options: CopyImportOptions,
                    progress report: @Sendable (CopyImportProgress) -> Void = { _ in }) async throws(CopyImportInterrupted)
        -> CopyImportResult {
        var state = RunState(result: CopyImportResult(nextCounter: options.firstCounter))
        var ended: (any Error)?
        do {
            if let folder = options.backup {
                let run = BackupRun(folder: BackupFolder(folder, source: sourceRoot, destination: options.destination, steps: steps),
                                    placement: LibraryPlacement(destination: options.destination), shots: shots)
                state.backup = run
                try await copy(shots.filter { $0.files.contains(where: run.covers) }, sourceRoot: sourceRoot, options: options,
                               state: &state, report: report)
            } else {
                try await copy(shots.filter { !$0.isDuplicate }, sourceRoot: sourceRoot, options: options, state: &state,
                               report: report)
            }
        } catch {
            ended = error
        }
        // Metadata given at import always goes into sidecars, those of a
        // stopped import too.
        if let sidecars, let target = state.target, !state.forcedSidecars.isEmpty {
            let images = state.forcedSidecars
            do {
                _ = try await Self.uninterrupted {
                    try await sidecars.writeSidecars(forImages: images, mountedVolumes: [target.volumeID])
                }
            } catch {
                Self.log.error("Writing sidecars failed: \(String(describing: error), privacy: .public)")
                ended = ended ?? error
            }
        }
        state.result.backup = state.backup?.report
        if let ended { throw CopyImportInterrupted(reason: ended, result: state.result) }
        return state.result
    }

    /// One new file of a shot on its way.
    private struct Incoming {
        var file: SourceFile
        /// The source as it was before its content was read.
        var facts: SourceFacts?
        var destination: Destination
        /// Its content, once known.
        var hash: String?
        /// Its verified copy, while it is this import's or was found there.
        var copy: URL?
    }

    private func copy(_ shots: [SourceShot], sourceRoot: URL, options: CopyImportOptions, state: inout RunState,
                      report: @Sendable (CopyImportProgress) -> Void) async throws {
        if let backup = state.backup {
            state.progress.filesTotal = backup.coveredCount
            state.progress.bytesTotal = shots.flatMap(\.files).filter(backup.covers).map(\.size).reduce(0, +)
        } else {
            state.progress.filesTotal = shots.flatMap(\.files).filter { !$0.isDuplicate }.count
            state.progress.bytesTotal = shots.map(\.byteCount).reduce(0, +)
        }
        report(state.progress)

        let importDate = Date()
        // A run with nothing new makes no project (issue #97, R10).
        if let first = shots.first(where: { !$0.isDuplicate }) {
            try FileManager.default.createDirectory(at: options.destination, withIntermediateDirectories: true)
            if let catalog {
                state.target = try await catalogTarget(catalog, first: first, sourceRoot: sourceRoot, options: options,
                                                       importDate: importDate)
                guard let target = state.target else { return }
                state.result.project = target.project
            }
        }

        let sourceVolume = SourceVolume.of(sourceRoot), destinationVolume = SourceVolume.of(options.destination)
        var writtenSidecars: Set<URL> = []
        // Shots that took a number: one left out whole as a duplicate leaves
        // no gap in {seq} and {counter}.
        var numbered = 0
        for shot in shots {
            try Task.checkCancellation()
            if shot.isDuplicate {
                try await backUpLibraryFiles(of: shot, sourceRoot: sourceRoot, sourceVolume: sourceVolume, state: &state, report: report)
                continue
            }
            let sequence = numbered + 1
            let counter = options.firstCounter + numbered
            func context(_ file: SourceFile) -> TemplateContext {
                Self.context(shot, file: file, sequence: sequence, counter: counter, importDate: importDate,
                             job: options.jobCode)
            }
            let rendered = options.template.render(context(shot.primary))
            let folder = rendered.folders.reduce(options.destination) { $0.appending(path: $1, directoryHint: .isDirectory) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Both files of a pair get the same stem (and the same suffix on a clash).
            let stem = (rendered.fileName as NSString).deletingPathExtension
            let files = shot.files.filter { !$0.isDuplicate }
            // Before anything reads their content: a change after this shows.
            let facts = files.map { SourceFacts.of($0.url) }
            let destinations = if state.backup == nil {
                try Self.freeNames(stem: stem, files: files, in: folder)
            } else {
                try namesForBothCopies(stem: stem, shot: shot, files: files, folder: folder, folders: rendered.folders, state: &state,
                                       report: report)
            }
            var incoming = zip(zip(files, facts), destinations).map { Incoming(file: $0.0, facts: $0.1, destination: $1) }
            var landed: [Landed] = []
            var duplicates = 0

            for index in incoming.indices {
                let (file, facts, destination) = (incoming[index].file, incoming[index].facts, incoming[index].destination)
                state.progress.currentName = file.name
                report(state.progress)
                let share = state.halfBytes + file.size
                do {
                    var master: NewMaster?
                    if let target = state.target {
                        guard let relative = VolumeResolver.relativePath(of: destination.url,
                                                                         inVolumeAt: target.volume.mountPath) else {
                            throw CocoaError(.fileWriteInvalidFileName)
                        }
                        var metadata = file.metadata
                        if let preset = options.metadata { Self.apply(preset, to: &metadata, context: context(file)) }
                        master = NewMaster(relativePath: relative, fileSize: file.size, modifiedAt: file.modifiedAt,
                                           contentHash: "", metadata: metadata)
                    }
                    // A Stop once one file of a pair is in place takes effect
                    // after the other: split, the rest of the pair would get
                    // another number, and so another name, in the next import.
                    // With a backup folder a Stop finishes the whole shot (R9).
                    let hasBackup = state.backup != nil
                    let stoppable = landed.isEmpty && !hasBackup
                    let hashes = state.hashes
                    let hash: String?
                    if destination.existing {
                        // With a backup folder it was read around the cache when its name was chosen.
                        let found = try destination.hash
                            ?? Self.hash(of: destination.url, uncached: false, checksCancellation: stoppable)
                        incoming[index].hash = found
                        hash = try await isKnown(found, hashes: hashes) ? nil : found
                    } else if hasBackup {
                        hash = try await Self.copySteps(
                            file.url, to: destination.url, modifiedAt: file.modifiedAt, checksCancellation: false,
                            isUnbuffered: true, wrote: steps.wrote, open: steps.openSource
                        ) { hash in
                            try await self.isKnown(hash, hashes: hashes)
                        } progress: {
                            state.advance($0, copies: 2, end: share)
                            report(state.progress)
                        } readBack: {
                            state.progress.work += $0
                            report(state.progress)
                        } sawHash: {
                            incoming[index].hash = $0
                        }
                    } else {
                        hash = try await Self.copyVerified(file.url, to: destination.url, modifiedAt: file.modifiedAt,
                                                           checksCancellation: stoppable) { hash in
                            try await self.isKnown(hash, hashes: hashes)
                        } progress: {
                            state.progress.bytesDone += $0
                            report(state.progress)
                        } open: { try steps.openSource($0) }
                    }
                    if let hash {
                        master?.contentHash = hash
                        landed.append(Landed(file: file, facts: facts, url: destination.url, hash: hash, isNew: !destination.existing,
                                             master: master))
                        state.hashes.insert(hash)
                        incoming[index].copy = destination.url
                    } else {
                        duplicates += 1
                    }
                    state.backup?.didCopy(file)
                    state.result.wasCutOff = false
                    state.backup?.totals.cutOff = nil
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let cause = (error as? BackupFolder.SourceReadFailure)?.underlying ?? error
                    state.fail(file, cause)
                    state.backup?.failedToCopy(file, BackupFolder.reason(error, isBackup: false))
                    // Its content is unknown, or no copy of it: the backup asks the original.
                    incoming[index].hash = nil
                    let source = SourceVolume.of(sourceRoot), target = SourceVolume.of(options.destination)
                    state.result.wasCutOff = source == nil || source != sourceVolume
                        || target == nil || target != destinationVolume || Self.isLost(cause)
                    state.backup?.totals.cutOff = state.result.wasCutOff ? BackupFolder.text(cause) : nil
                }
                if state.backup == nil {
                    state.progress.filesDone += 1
                } else {
                    state.advance(0, copies: 2, end: share)
                    state.halfBytes = share
                }
                report(state.progress)
            }
            state.result.duplicates += duplicates
            let cataloged = try await Self.catalogLanded(landed, options: options, importDate: importDate, state: &state)
            landed = cataloged.imported
            if duplicates < files.count { numbered += 1 }
            state.result.nextCounter = options.firstCounter + numbered
            for item in landed {
                if item.isNew { state.result.copied += 1 } else { state.result.alreadyAtDestination += 1 }
            }
            for index in incoming.indices where cataloged.refused.contains(incoming[index].file.url) { incoming[index].copy = nil }
            if state.backup != nil {
                try await backUp(incoming, landed: landed, folders: rendered.folders, state: &state, report: report)
                try await backUpLibraryFiles(of: shot, sourceRoot: sourceRoot, sourceVolume: sourceVolume, state: &state, report: report)
            }
            for item in landed {
                // A file found at the destination may be the source itself:
                // deleting it would remove the only copy. A new copy got a
                // name that was free, so it is another file.
                if !item.isNew, SameFile.isPossible(item.file.url, item.url, volumeOf: volumeOf) {
                    state.result.keptInPlace += 1
                } else if state.backup?.isBackedUp(item.file) ?? true {
                    state.result.verifiedSources.append(VerifiedSource(url: item.file.url, facts: item.facts))
                }
            }
            if state.backup == nil { state.progress.filesImported = state.result.imported }
            report(state.progress)
            if state.target == nil, let preset = options.metadata, let item = landed.first {
                var metadata = item.file.metadata
                Self.apply(preset, to: &metadata, context: context(item.file))
                do {
                    try Self.writeNewSidecar(SidecarSync.values(from: metadata), forCopy: item.url, written: &writtenSidecars)
                } catch {
                    Self.log.error("Writing a sidecar for \(item.url.path, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    // MARK: The backup copy (issue #97)

    /// Backs up a shot's new files, each at the path its copy has at the
    /// destination, also the ones that didn't arrive there.
    private func backUp(_ incoming: [Incoming], landed: [Landed], folders: [String], state: inout RunState,
                        report: @Sendable (CopyImportProgress) -> Void) async throws {
        for item in landed { state.backup?.placed[item.hash] = folders + [item.url.lastPathComponent] }
        for item in incoming {
            let ownPath = folders + [item.destination.url.lastPathComponent]
            var path = ownPath
            // Not this import's copy: its content is another file's of the
            // import, or came into the library since the scan. That one's
            // place is the backup's too.
            if let hash = item.hash, item.copy == nil {
                if let placed = state.backup?.placed[hash] {
                    path = placed
                } else if let catalog,
                          let copy = try await Self.uninterrupted({ try await catalog.libraryCopies(withHashes: [hash]) })[hash] {
                    guard let place = state.backup?.placement.path(of: copy) else {
                        state.backup?.isElsewhere(item.file)
                        finishFile(item.file, end: state.halfBytes + item.file.size, state: &state, report: report)
                        continue
                    }
                    path = place
                }
            }
            await backUp(BackupFolder.Item(file: item.file, path: path, hash: item.hash, copy: item.copy,
                                           wasFound: item.destination.isInBackup && path == ownPath),
                         copies: 2, state: &state, report: report)
        }
    }

    /// Backs up a shot's files that are in the library, at their library
    /// copies' paths.
    private func backUpLibraryFiles(of shot: SourceShot, sourceRoot: URL, sourceVolume: SourceVolume?, state: inout RunState,
                                    report: @Sendable (CopyImportProgress) -> Void) async throws {
        for file in shot.files where file.isDuplicate {
            guard let path = state.backup?.paths[file.url] else { continue }
            await backUp(BackupFolder.Item(file: file, path: path), copies: 1, state: &state, report: report)
            // The run never got to its end: the card went while only the backup needed it.
            let source = SourceVolume.of(sourceRoot)
            if source == nil || source != sourceVolume {
                state.backup?.totals.cutOff = CocoaError(.fileNoSuchFile).localizedDescription
            }
        }
    }

    private func backUp(_ item: BackupFolder.Item, copies: Int64, state: inout RunState,
                        report: @Sendable (CopyImportProgress) -> Void) async {
        guard let backup = state.backup else { return }
        state.progress.currentName = item.file.name
        report(state.progress)
        let end = state.halfBytes + item.file.size * 2 / copies
        let (outcome, hash) = await backup.folder.backUp(item, secured: backup.secured) {
            state.advance($0, copies: copies, end: end)
            report(state.progress)
        } read: {
            state.progress.work += $0
            report(state.progress)
        }
        if case .failed(let reason) = outcome {
            Self.log.error("Backing up \(item.file.url.path, privacy: .public) failed: \(String(describing: reason), privacy: .public)")
        } else if let hash {
            state.backup?.secured.insert(hash)
        }
        state.backup?.settle(item.file, outcome)
        finishFile(item.file, end: end, state: &state, report: report)
    }

    private func finishFile(_ file: SourceFile, end: Int64, state: inout RunState, report: @Sendable (CopyImportProgress) -> Void) {
        state.halfBytes = end
        state.progress.bytesDone = end / 2
        state.progress.filesDone += 1
        state.progress.notBackedUp = state.backup?.failureCount ?? 0
        if let backup = state.backup, backup.hasEveryCopy(file) { state.progress.filesImported += 1 }
        report(state.progress)
    }

    /// Names free at the destination and in the backup folder alike, so both
    /// copies get the same path (R3). A file already at the destination keeps
    /// its name there, even when another file has it in the backup folder:
    /// a new name would make a second copy at the destination.
    ///
    /// Both folders' files are read around the file cache here, and not again
    /// when they turn out to be the copies.
    private func namesForBothCopies(stem: String, shot: SourceShot, files: [SourceFile], folder: URL, folders: [String],
                                    state: inout RunState,
                                    report: @Sendable (CopyImportProgress) -> Void) throws -> [Destination] {
        guard let backup = state.backup else { return [] }
        func read(_ bytes: Int64) {
            state.progress.work += bytes
            report(state.progress)
        }
        let usesBackup = backup.folder.isAvailable
        var hashes: [URL: Result<String, any Error>] = [:]
        // A file that can't be read is copied nowhere, and says so when it is
        // tried: here its name only has to be free.
        func hash(of file: SourceFile) throws -> String {
            let known = hashes[file.url] ?? Result { try Self.hash(of: file.url, uncached: false, progress: read) }
            hashes[file.url] = known
            return try known.get()
        }
        // The other file of a pair came in earlier under a suffix: this one
        // goes beside it, so the pair stays one and its backup is found again.
        var stems = (0..<1000).lazy.map { $0 == 0 ? stem : "\(stem)-\($0)" }[...]
        let partner = shot.files.lazy.filter(\.isDuplicate).compactMap { backup.paths[$0.url] }.first
        if let partner, Array(partner.dropLast()) == folders, let name = partner.last.map({ ($0 as NSString).deletingPathExtension }),
           let attempt = stems.firstIndex(of: name) {
            stems = stems[attempt...]
        }
        for base in stems {
            var names: [Destination] = []
            var isFree = true, isPlaced = false, isTaken = false
            for file in files {
                var name = Destination(url: folder.appending(path: base + "." + file.url.pathExtension, directoryHint: .notDirectory),
                                       existing: false)
                if let size = (try? name.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    guard Int64(size) == file.size, let source = try? hash(of: file),
                          (try? Self.hash(of: name.url, uncached: true, progress: read)) == source else {
                        isFree = false
                        break
                    }
                    name.existing = true
                    name.hash = source
                    isPlaced = true
                }
                if usesBackup {
                    let occupant = (try? backup.folder.occupant(of: folders + [name.url.lastPathComponent], size: file.size,
                                                                hash: { try hash(of: file) }, read: read)) ?? .other
                    name.isInBackup = occupant == .same
                    if occupant == .other { isTaken = true }
                }
                names.append(name)
            }
            if isFree, isPlaced || !isTaken { return names }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    /// Whether a read or write failed because the device or server behind it
    /// doesn't answer. An unreadable or missing file is not that. A damaged
    /// spot on a card can be (EIO), but then the files after it are read.
    static func isLost(_ error: any Error) -> Bool {
        if let error = error as? POSIXError {
            return [.EIO, .ENXIO, .ENODEV, .ESTALE, .ENOTCONN, .ETIMEDOUT, .EHOSTDOWN, .EHOSTUNREACH, .ENETDOWN].contains(error.code)
        }
        return ((error as NSError).userInfo[NSUnderlyingErrorKey] as? any Error).map(isLost) ?? false
    }

    /// Whether this import has put this content in place already, or the
    /// library has it.
    private func isKnown(_ hash: String, hashes: Set<String>) async throws -> Bool {
        if hashes.contains(hash) { return true }
        guard let catalog else { return false }
        return try await !Self.uninterrupted { try await catalog.existingContentHashes([hash]) }.isEmpty
    }

    /// Catalogs one shot's files and returns those that count as imported (all
    /// of them without a catalog), with the source files of the others. A copy
    /// that gets no row is taken away again, and its original stays on the card.
    private static func catalogLanded(_ landed: [Landed], options: CopyImportOptions, importDate: Date,
                                      state: inout RunState) async throws -> (imported: [Landed], refused: Set<URL>) {
        let masters = landed.compactMap(\.master)
        guard let target = state.target, let projectID = target.project.id, !masters.isEmpty else { return (landed, []) }
        let inserted: MasterInsertionResult
        do {
            inserted = try await uninterrupted {
                try await target.catalog.insertMasters(masters, volumeID: target.volumeID, projectID: projectID,
                                                       importRunID: target.runID, importedAt: importDate)
            }
        } catch {
            for item in landed where item.isNew {
                try? FileManager.default.removeItem(at: item.url)
                state.backup?.failedToCopy(item.file, BackupFolder.reason(error, isBackup: false))
            }
            throw error
        }
        state.result.insertedVersionIDs += inserted.insertedVersionIDs
        if options.metadata != nil { state.forcedSidecars += inserted.insertedImageIDs }
        let imported = landed.filter { item in
            if inserted.duplicateHashes.contains(item.hash) {
                // Another import cataloged this content since `isKnown` asked.
                // The file stays even if that leaves it without a row: it may
                // be that import's master, under this path or another.
                state.result.duplicates += 1
                return false
            }
            if let path = item.master?.relativePath, inserted.conflictingPaths.contains(path) {
                if item.isNew { try? FileManager.default.removeItem(at: item.url) }
                state.hashes.remove(item.hash)
                state.fail(item.file, PathTaken())
                state.backup?.failedToCopy(item.file, BackupFolder.reason(PathTaken(), isBackup: false))
                return false
            }
            return true
        }
        return (imported, Set(landed.map(\.file.url)).subtracting(imported.map(\.file.url)))
    }

    /// Registers the destination's volume and creates the project and import run.
    private func catalogTarget(_ catalog: Catalog, first: SourceShot, sourceRoot: URL, options: CopyImportOptions,
                               importDate: Date) async throws -> CatalogTarget? {
        let volumeURL = try options.destination.resourceValues(forKeys: [.volumeURLKey]).volume ?? URL(fileURLWithPath: "/")
        let volume = try await catalog.registerVolume(try VolumeResolver.descriptor(forVolumeAt: volumeURL))
        guard let volumeID = volume.id else { return nil }

        let project: ProjectRecord
        switch options.project {
        case .existing(let id):
            guard let existing = try await catalog.projectSummaries(groupingPairs: false).first(where: { $0.id == id })?.project
            else { throw CocoaError(.fileNoSuchFile) }
            project = existing
        case .new(let nameTemplate):
            let context = Self.context(first, file: first.primary, sequence: 1, counter: options.firstCounter,
                                       importDate: importDate, job: options.jobCode)
            var name = ImportTemplate.sanitize(ImportTemplate.expand(nameTemplate, context))
            if name.isEmpty { name = sourceRoot.lastPathComponent }
            project = try await catalog.createProject(name: name, sourcePath: options.destination.path)
        }
        let run = try await catalog.createImportRun(sourcePath: sourceRoot.path, projectID: project.id)
        return CatalogTarget(catalog: catalog, volume: volume, volumeID: volumeID, project: project, runID: run.id)
    }

    /// Source files `deleteSources` left where they are.
    public struct KeptSources: Equatable, Sendable {
        /// Another file than the one that was copied: changed since, or on
        /// another card.
        public var changed: [URL] = []
        /// Gone, out of reach, or not deletable.
        public var failed: [URL] = []

        public var isEmpty: Bool { changed.isEmpty && failed.isEmpty }
    }

    /// Deletes source files (after the person confirmed), each only if it is
    /// still the file that was copied and verified.
    public static func deleteSources(_ sources: [VerifiedSource]) -> KeptSources {
        var kept = KeptSources()
        for source in sources {
            guard let now = SourceFacts.of(source.url) else {
                kept.failed.append(source.url)
                continue
            }
            guard now == source.facts else {
                kept.changed.append(source.url)
                continue
            }
            do { try FileManager.default.removeItem(at: source.url) } catch { kept.failed.append(source.url) }
        }
        return kept
    }

    // MARK: Pieces

    static func context(_ shot: SourceShot, file: SourceFile, sequence: Int, counter: Int, importDate: Date,
                        job: String) -> TemplateContext {
        let metadata = shot.primary.metadata
        return TemplateContext(captureDate: metadata.captureDate, captureOffsetSeconds: metadata.captureOffsetSeconds,
                               fileDate: shot.primary.modifiedAt, importDate: importDate, make: metadata.cameraMake,
                               model: metadata.cameraModel, serial: metadata.cameraSerial, lens: metadata.lensModel,
                               originalName: file.name, sequence: sequence, counter: counter, jobCode: job)
    }

    /// The preset's fields, with tokens expanded, in place of the file's.
    static func apply(_ preset: SidecarValues, to metadata: inout ImageMetadata, context: TemplateContext) {
        func expand(_ text: String?) -> String? {
            text.map { ImportTemplate.expand($0, context) }?.trimmedNonEmpty
        }
        if let creator = expand(preset.creator) { metadata.artist = creator }
        if let rights = expand(preset.rights) { metadata.copyright = rights }
        if let usage = expand(preset.usageTerms) { metadata.usageTerms = usage }
        if let caption = expand(preset.caption) { metadata.caption = caption }
        if let contact = preset.contact, !contact.isEmpty { metadata.creatorContact = contact }
        if let title = expand(preset.title) { metadata.title = title }
        if let altText = expand(preset.altText) { metadata.altText = altText }
        if let description = expand(preset.extendedDescription) { metadata.extendedDescription = description }
        if let jobTitle = expand(preset.jobTitle) { metadata.jobTitle = jobTitle }
    }

    /// Writes `values` into a new sidecar for `copy` (a pair's sidecar is named
    /// after its RAW and shared). A sidecar already there belongs to another app
    /// or an earlier import and is left alone. `written` holds this import's
    /// sidecars, so a photo and a video with the same stem each get their own.
    static func writeNewSidecar(_ values: SidecarValues, forCopy copy: URL, written: inout Set<URL>) throws {
        let folder = copy.deletingLastPathComponent()
        var name = SidecarFiles.preferredName(forMaster: copy.lastPathComponent, stemIsShared: false)
        if written.contains(folder.appending(path: name, directoryHint: .notDirectory)) {
            name = SidecarFiles.preferredName(forMaster: copy.lastPathComponent, stemIsShared: true)
        } else if SidecarFiles.locate(in: folder, names: SidecarFiles.candidateNames(forMaster: copy.lastPathComponent,
                                                                                    preferred: name)) != nil {
            return
        }
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        _ = try SidecarFiles.write(values, previous: nil, to: url)
        written.insert(url)
    }

    struct Destination {
        var url: URL
        /// An identical file is already there.
        var existing: Bool
        /// The content of the file there, when it was read around the cache.
        var hash: String?
        /// The backup folder has an identical file under this name.
        var isInBackup = false
    }

    /// `stem.ext` for each file, or `stem-1.ext`, `stem-2.ext`… for all of them
    /// when any name is taken by a different file.
    static func freeNames(stem: String, files: [SourceFile], in folder: URL) throws -> [Destination] {
        for attempt in 0..<1000 {
            let base = attempt == 0 ? stem : "\(stem)-\(attempt)"
            var destinations: [Destination] = []
            var free = true
            for file in files {
                let url = folder.appending(path: base + "." + file.url.pathExtension, directoryHint: .notDirectory)
                guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
                    destinations.append(Destination(url: url, existing: false))
                    continue
                }
                if Int64(size) == file.size, try sameContent(url, file.url) {
                    destinations.append(Destination(url: url, existing: true))
                } else {
                    free = false
                    break
                }
            }
            if free { return destinations }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    static func sameContent(_ a: URL, _ b: URL) throws -> Bool {
        try hash(of: a, uncached: false) == hash(of: b, uncached: false)
    }

    /// Copies `source` to `destination` (which must not exist) and returns the
    /// content hash after verifying the copy. The copy has a hidden temporary
    /// name until it is verified, so a file under its own name is always whole.
    ///
    /// The hash is known once the source has been read. When `isDuplicate`
    /// says that content is not wanted, nothing is kept and nil is returned:
    /// the source is read once either way (hashing it first would read every
    /// file twice on a card whose files are all the same size, as uncompressed
    /// raws are). `checksCancellation` false finishes in a cancelled task.
    static func copyVerified(_ source: URL, to destination: URL, modifiedAt: Date, checksCancellation: Bool = true,
                             isDuplicate: (String) async throws -> Bool = { _ in false },
                             progress: (Int64) -> Void,
                             open: (URL) throws -> FileHandle = { try FileHandle(forReadingFrom: $0) }) async throws -> String? {
        do {
            return try await copySteps(source, to: destination, modifiedAt: modifiedAt, checksCancellation: checksCancellation,
                                       isUnbuffered: false, wrote: { _ in }, open: open, isDuplicate: isDuplicate,
                                       progress: progress, readBack: { _ in }, sawHash: { _ in })
        } catch let error as BackupFolder.SourceReadFailure {
            throw error.underlying
        }
    }

    /// `copyVerified` for an import with a backup folder. Trouble reading the
    /// source is a `BackupFolder.SourceReadFailure`; content other than
    /// `expected` is `SourceChanged`. `isUnbuffered` writes around the file
    /// cache, so `progress` is what the disk took and no long flush follows.
    /// `wrote` is called before the copy is read back, `readBack` with the
    /// bytes read then, `sawHash` with the source's content hash.
    static func copySteps(_ source: URL, to destination: URL, modifiedAt: Date, expected: String? = nil,
                          checksCancellation: Bool, isUnbuffered: Bool, wrote: (URL) throws -> Void,
                          open: (URL) throws -> FileHandle, isDuplicate: (String) async throws -> Bool,
                          progress: (Int64) -> Void, readBack: (Int64) -> Void,
                          sawHash: (String) -> Void) async throws -> String? {
        let folder = destination.deletingLastPathComponent()
        let temporary = folder.appending(path: ".\(destination.lastPathComponent).\(UUID().uuidString).partial")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
            guard isUnbuffered else { throw CocoaError(.fileWriteNoPermission) }
            throw creationFailure(at: temporary)
        }
        var moved = false
        defer { if !moved { try? FileManager.default.removeItem(at: temporary) } }

        func reading<T>(_ body: () throws -> T) throws -> T {
            do { return try body() } catch { throw BackupFolder.SourceReadFailure(underlying: error) }
        }
        let input = try reading { try open(source) }
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: temporary)
        if isUnbuffered { _ = fcntl(output.fileDescriptor, F_NOCACHE, 1) }
        var hasher = SHA256()
        do {
            defer { try? output.close() }
            var writeFailure: (any Error)?
            do {
                try FileChunks.forEach(in: input.fileDescriptor, chunkSize: copyChunkSize,
                                       checksCancellation: checksCancellation) { chunk in
                    hasher.update(bufferPointer: chunk)
                    do { try FileChunks.write(chunk, to: output.fileDescriptor) } catch {
                        writeFailure = error
                        throw error
                    }
                    progress(Int64(chunk.count))
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw writeFailure ?? BackupFolder.SourceReadFailure(underlying: error)
            }
            try output.synchronize()
        }
        let sourceHash = hasher.finalize().hexString
        if let expected, expected != sourceHash { throw SourceChanged() }
        sawHash(sourceHash)
        if try await isDuplicate(sourceHash) { return nil }
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: temporary.path)
        try wrote(temporary)
        guard try hash(of: temporary, uncached: true, checksCancellation: checksCancellation, progress: readBack) == sourceHash else {
            throw VerificationFailed()
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        moved = true
        return sourceHash
    }

    /// Why a file can't be made: `createFile` only says that it can't.
    private static func creationFailure(at url: URL) -> any Error {
        let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
        guard descriptor < 0 else {
            close(descriptor)
            unlink(url.path)
            return CocoaError(.fileWriteUnknown)
        }
        return POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// How much of a file is read, and so held, at a time while copying and hashing.
    static let copyChunkSize = 4 << 20

    /// SHA-256 of a file; `uncached` reads around the file cache, so a copy is
    /// checked as stored rather than as still in memory. Holds one chunk at a
    /// time (`FileChunks`).
    static func hash(of url: URL, uncached: Bool, checksCancellation: Bool = false,
                     progress: (Int64) -> Void = { _ in }) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if uncached { _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1) }
        var hasher = SHA256()
        try FileChunks.forEach(in: handle.fileDescriptor, chunkSize: copyChunkSize, checksCancellation: checksCancellation) {
            hasher.update(bufferPointer: $0)
            progress(Int64($0.count))
        }
        return hasher.finalize().hexString
    }
}
