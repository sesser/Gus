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

    public init(destination: URL, template: ImportTemplate = ImportTemplate(),
                project: ProjectChoice = .new(nameTemplate: "{capture:yyyy-MM-dd} {job}"), jobCode: String = "",
                firstCounter: Int = 1, metadata: SidecarValues? = nil) {
        self.destination = destination
        self.template = template
        self.project = project
        self.jobCode = jobCode
        self.firstCounter = firstCounter
        self.metadata = metadata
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

    public init() {}
}

public struct CopyImportResult: Sendable {
    public var project: ProjectRecord?
    /// Source files whose copies were read back and matched by hash; only these
    /// may be deleted from the source. Never a file that is its own copy: one
    /// already lying where the import would put it.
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
public final class CopyImporter: Sendable {
    public let catalog: Catalog?
    public let sidecars: SidecarSync?
    private let volumeOf: @Sendable (URL) -> SameFile.Volume?
    private let openSource: @Sendable (URL) throws -> FileHandle
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "copy-import")

    /// `catalog` nil: copy only. Preset metadata then goes into new sidecars
    /// next to the copies.
    public convenience init(catalog: Catalog?, sidecars: SidecarSync? = nil) {
        self.init(catalog: catalog, sidecars: sidecars, openSource: { try FileHandle(forReadingFrom: $0) })
    }

    /// `volumeOf` stands in for mounts a test can't make, `openSource` for a
    /// card that stops answering.
    init(catalog: Catalog?, sidecars: SidecarSync? = nil,
         volumeOf: @escaping @Sendable (URL) -> SameFile.Volume? = SameFile.Volume.of,
         openSource: @escaping @Sendable (URL) throws -> FileHandle) {
        self.openSource = openSource
        self.catalog = catalog
        self.sidecars = sidecars
        self.volumeOf = volumeOf
    }

    public struct VerificationFailed: Error, CustomStringConvertible {
        public var description: String { "the copy does not match the original" }
    }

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
            try await copy(shots.filter { !$0.isDuplicate }, sourceRoot: sourceRoot, options: options, state: &state,
                           report: report)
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
        if let ended { throw CopyImportInterrupted(reason: ended, result: state.result) }
        return state.result
    }

    private func copy(_ shots: [SourceShot], sourceRoot: URL, options: CopyImportOptions, state: inout RunState,
                      report: @Sendable (CopyImportProgress) -> Void) async throws {
        state.progress.filesTotal = shots.flatMap(\.files).filter { !$0.isDuplicate }.count
        state.progress.bytesTotal = shots.map(\.byteCount).reduce(0, +)
        report(state.progress)
        guard let first = shots.first else { return }

        try FileManager.default.createDirectory(at: options.destination, withIntermediateDirectories: true)
        let importDate = Date()
        if let catalog {
            state.target = try await catalogTarget(catalog, first: first, sourceRoot: sourceRoot, options: options,
                                                   importDate: importDate)
            guard let target = state.target else { return }
            state.result.project = target.project
        }

        let sourceVolume = SourceVolume.of(sourceRoot), destinationVolume = SourceVolume.of(options.destination)
        var writtenSidecars: Set<URL> = []
        // Shots that took a number: one left out whole as a duplicate leaves
        // no gap in {seq} and {counter}.
        var numbered = 0
        for shot in shots {
            try Task.checkCancellation()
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
            let destinations = try Self.freeNames(stem: stem, files: files, in: folder)
            var landed: [Landed] = []
            var duplicates = 0

            for ((file, facts), destination) in zip(zip(files, facts), destinations) {
                state.progress.currentName = file.name
                report(state.progress)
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
                    let stoppable = landed.isEmpty
                    let hashes = state.hashes
                    let hash: String?
                    if destination.existing {
                        let found = try Self.hash(of: destination.url, uncached: false, checksCancellation: stoppable)
                        hash = try await isKnown(found, hashes: hashes) ? nil : found
                    } else {
                        hash = try await Self.copyVerified(file.url, to: destination.url, modifiedAt: file.modifiedAt,
                                                           checksCancellation: stoppable) { hash in
                            try await self.isKnown(hash, hashes: hashes)
                        } progress: {
                            state.progress.bytesDone += $0
                            report(state.progress)
                        } open: { try openSource($0) }
                    }
                    if let hash {
                        master?.contentHash = hash
                        landed.append(Landed(file: file, facts: facts, url: destination.url, hash: hash, isNew: !destination.existing,
                                             master: master))
                        state.hashes.insert(hash)
                    } else {
                        duplicates += 1
                    }
                    state.result.wasCutOff = false
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    state.fail(file, error)
                    let source = SourceVolume.of(sourceRoot), target = SourceVolume.of(options.destination)
                    state.result.wasCutOff = source == nil || source != sourceVolume
                        || target == nil || target != destinationVolume || Self.isLost(error)
                }
                state.progress.filesDone += 1
                report(state.progress)
            }
            state.result.duplicates += duplicates
            landed = try await Self.catalogLanded(landed, options: options, importDate: importDate, state: &state)
            if duplicates < files.count { numbered += 1 }
            state.result.nextCounter = options.firstCounter + numbered
            for item in landed {
                if item.isNew { state.result.copied += 1 } else { state.result.alreadyAtDestination += 1 }
                // A file found at the destination may be the source itself:
                // deleting it would remove the only copy. A new copy got a
                // name that was free, so it is another file.
                if item.isNew || !SameFile.isPossible(item.file.url, item.url, volumeOf: volumeOf) {
                    state.result.verifiedSources.append(VerifiedSource(url: item.file.url, facts: item.facts))
                } else {
                    state.result.keptInPlace += 1
                }
            }
            state.progress.filesImported = state.result.imported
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
    /// of them without a catalog). A copy that gets no row is taken away again,
    /// and its original stays on the card.
    private static func catalogLanded(_ landed: [Landed], options: CopyImportOptions, importDate: Date,
                                      state: inout RunState) async throws -> [Landed] {
        let masters = landed.compactMap(\.master)
        guard let target = state.target, let projectID = target.project.id, !masters.isEmpty else { return landed }
        let inserted: MasterInsertionResult
        do {
            inserted = try await uninterrupted {
                try await target.catalog.insertMasters(masters, volumeID: target.volumeID, projectID: projectID,
                                                       importRunID: target.runID, importedAt: importDate)
            }
        } catch {
            for item in landed where item.isNew { try? FileManager.default.removeItem(at: item.url) }
            throw error
        }
        state.result.insertedVersionIDs += inserted.insertedVersionIDs
        if options.metadata != nil { state.forcedSidecars += inserted.insertedImageIDs }
        return landed.filter { item in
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
                return false
            }
            return true
        }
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
        let folder = destination.deletingLastPathComponent()
        let temporary = folder.appending(path: ".\(destination.lastPathComponent).\(UUID().uuidString).partial")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        var moved = false
        defer { if !moved { try? FileManager.default.removeItem(at: temporary) } }

        let input = try open(source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: temporary)
        var hasher = SHA256()
        do {
            defer { try? output.close() }
            try FileChunks.forEach(in: input.fileDescriptor, chunkSize: copyChunkSize,
                                   checksCancellation: checksCancellation) { chunk in
                hasher.update(bufferPointer: chunk)
                try FileChunks.write(chunk, to: output.fileDescriptor)
                progress(Int64(chunk.count))
            }
            try output.synchronize()
        }
        let sourceHash = hasher.finalize().hexString
        if try await isDuplicate(sourceHash) { return nil }
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: temporary.path)
        guard try hash(of: temporary, uncached: true, checksCancellation: checksCancellation) == sourceHash else {
            throw VerificationFailed()
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        moved = true
        return sourceHash
    }

    /// How much of a file is read, and so held, at a time while copying and hashing.
    static let copyChunkSize = 4 << 20

    /// SHA-256 of a file; `uncached` reads around the file cache, so a copy is
    /// checked as stored rather than as still in memory. Holds one chunk at a
    /// time (`FileChunks`).
    static func hash(of url: URL, uncached: Bool, checksCancellation: Bool = false) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if uncached { _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1) }
        return try FileChunks.sha256(of: handle.fileDescriptor, chunkSize: copyChunkSize,
                                     checksCancellation: checksCancellation)
    }
}
