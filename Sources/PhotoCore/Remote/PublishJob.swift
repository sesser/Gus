import CryptoKit
import Foundation
import os

/// Publishes photos to one server (issue #28): renders each like an export,
/// uploads it, records it, then files it in the album and stacks it on its
/// original, each photo's steps right after its own upload (R21). Also runs
/// Retry Failed (R23) over a run it ran before.
///
/// Stopping is cancelling the task that runs it. An upload not fully sent is
/// cancelled at once; one fully sent waits for its answer until `endingBound`
/// after the run began to end, and is recorded if accepted (R17). A fault
/// (no server after the retries, a rejected key, a changed certificate, a
/// missing permission) stops the run the same way (R22).
///
/// An upload is written down before it is sent and its answer recorded as it
/// comes (issue #400), so one the catalog has no answer for is known: a
/// later publish of that photo asks the server for the file and sends it
/// only if it isn't there (`ItemContext.settleEarlierUploads`).
public struct PublishJob: Sendable {
    public let catalog: Catalog
    public let renderer: ExportRenderer
    public let destination: any RemotePublishDestination
    /// The key's account, for finding originals (stacking only).
    public let accountID: String?
    public let folderMap: [PublishFolderMapping]
    public var retry: RemoteRetryPolicy
    /// How long an ending run waits for answers to fully sent files (R17;
    /// the quit wait import and merge use).
    public var endingBound: Duration
    /// Photos worked on at once: renders are large (`ExportJob`).
    public var concurrency: Int
    public var copyNaming: CopyNaming
    /// Where the run's rendered files and upload bodies go; removed when the
    /// run ends, however it ends (R24).
    public var temporaryRoot: URL
    public var timeZone: TimeZone
    /// Told when an upload's whole body went to the system (tests and the
    /// debug script stop a run at that point, R17, AC23).
    public var onFullySent: (@Sendable () -> Void)?
    /// Told, with the photo's version, as each accepted upload is recorded
    /// (the import window marks it In Library at once, design §11).
    public var onRecorded: (@Sendable (Int64) -> Void)?
    /// Tests: awaited once the job's own reads are done and before its first
    /// photo starts, so a Stop can land there (code review C12).
    var beforeFirstPhoto: (@Sendable () async -> Void)?
    /// Tests: replaces the ending's wait for its deadline (`RemoteUploadEnding`),
    /// to see when it is asked for and when it returns.
    var waitForEndingDeadline: (@Sendable (ContinuousClock.Instant) async -> Void)?
    /// The share link's password typed for this run (issue #297, R18): sent
    /// only in the run's one create, never stored; dropped with the job when
    /// the run ends. Nil or empty: none.
    public var shareLinkPassword: ShareLinkPassword?

    static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "publish")

    /// The folder every run's temporary folder is made in: this launch's
    /// own (`PublishTemporaryFolders`), so no other copy of the app removes it.
    public static var defaultTemporaryRoot: URL { PublishTemporaryFolders.launchFolder }

    public init(catalog: Catalog, renderer: ExportRenderer, destination: any RemotePublishDestination,
                accountID: String?, folderMap: [PublishFolderMapping], retry: RemoteRetryPolicy = .standard,
                endingBound: Duration = .seconds(10), concurrency: Int = 2, copyNaming: CopyNaming = .plain,
                temporaryRoot: URL = PublishJob.defaultTemporaryRoot, timeZone: TimeZone = .current) {
        self.catalog = catalog
        self.renderer = renderer
        self.destination = destination
        self.accountID = accountID
        self.folderMap = folderMap
        self.retry = retry
        self.endingBound = endingBound
        self.concurrency = max(1, concurrency)
        self.copyNaming = copyNaming
        self.temporaryRoot = temporaryRoot
        self.timeZone = timeZone
    }

    /// Removes the run folders of launches that have ended without cleaning
    /// up (a crash); another running copy's are left alone (code review C5).
    public static func removeLeftovers() {
        PublishTemporaryFolders.removeLeftovers()
    }

    // MARK: Running

    /// Runs `run` (fresh) or retries it (`retrying`), and returns it with
    /// each photo's steps and the ending.
    public func run(_ run: PublishRun, retrying: Bool = false,
                    progress: @escaping @Sendable (PublishProgress) -> Void = { _ in }) async -> PublishRun {
        await perform(run, retrying: retrying, progress: progress).run
    }

    /// Retry Failed over `run` (R23). Nil when it was stopped before it
    /// started on any photo: that Stop is not an ending, and the run stays as
    /// it was (PRD revision 7, design §10.3, review D-10).
    public func retry(_ run: PublishRun,
                      progress: @escaping @Sendable (PublishProgress) -> Void = { _ in }) async -> PublishRun? {
        let outcome = await perform(run, retrying: true, progress: progress)
        return outcome.calledOff ? nil : outcome.run
    }

    /// The run, and whether the person's Stop came before any photo was
    /// started (no request about a photo was made).
    private func perform(_ run: PublishRun, retrying: Bool,
                         progress: @escaping @Sendable (PublishProgress) -> Void) async -> (run: PublishRun, calledOff: Bool) {
        var run = run
        // Every photo as saved when the run starts (R2, R23).
        let reads = await PublishCatalogReads(run: run, retrying: retrying,
                                              exportJob: ExportJob(catalog: catalog, renderer: renderer, copyNaming: copyNaming))
        let versionIDs = reads.versionIDs
        var sources: [Int64: PublishSource] = [:]
        var sourcesFailure: String?
        do {
            sources = try await catalog.publishSources(versionIDs: versionIDs, address: run.service.address)
        } catch {
            sourcesFailure = CatalogReason.text(error)
        }
        let folder = temporaryRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let state = RunState(run: run)
        let albums = AlbumCoordinator(state: state, destination: destination, retry: retry)
        let sequencer = StackSequencer()
        let total = versionIDs.count
        let counter = ProgressCounter(total: total, report: progress)
        let ending = RemoteUploadEnding(bound: endingBound, onFullySent: onFullySent,
                                        onAwaitingChange: { counter.awaiting($0) },
                                        waitUntil: waitForEndingDeadline ?? RemoteUploadEnding.sleep(until:))

        // Whose uploads these are (issue #400): written with each, and what
        // tells the account's own files from a partner's. Without stacking
        // nothing has read it yet; a run with nothing to upload needs none.
        var account = Result<String, PublishFailure>.failure(.remote(.malformed))
        let waiting = Set(versionIDs)
        if let accountID {
            account = .success(accountID)
        } else if reads.failure == nil, run.items.contains(where: { !$0.isAccepted && waiting.contains($0.versionID) }) {
            do throws(PublishFailure) {
                account = .success(try await self.retrying({ counter.waiting($0) }) { () async throws(PublishFailure) in
                    try await destination.account()
                })
            } catch {
                account = .failure(error)
            }
        }

        if let beforeFirstPhoto { await beforeFirstPhoto() }

        let indexes = Dictionary(run.items.enumerated().map { ($1.versionID, $0) }, uniquingKeysWith: { first, _ in first })
        let work = versionIDs.compactMap { id in indexes[id].map { (order: $0, id: id) } }
        // The first photo starts at once: its step, never "0 of N"; a photo
        // whose upload is done finishes its steps under Uploading (review D-8).
        if let first = work.first {
            counter.step(run.items[first.order].isAccepted ? .uploading : .rendering, current: 1)
        } else {
            counter.step(.rendering)
        }
        let context = ItemContext(job: self, state: state, albums: albums, sequencer: sequencer, ending: ending,
                                  folder: folder, counter: counter, runDate: run.startedAt,
                                  service: run.service, choices: run.choices, description: run.description,
                                  readFailure: reads.failure, sourcesFailure: sourcesFailure, account: account)
        var stop: PublishStop?
        /// Photos started so far, also their 1-based sequence.
        var sequence = 0
        // The person's Stop ends the run as a fault does: every later report
        // says so (design §9, review F2).
        await withTaskCancellationHandler {
            await withTaskGroup(of: PublishStop?.self) { group in
                var pending = work.makeIterator()
                var running = 0
                func startNext() -> Bool {
                    guard stop == nil, !Task.isCancelled, let next = pending.next() else { return false }
                    sequence += 1
                    let item = (order: next.order, id: next.id, sequence: sequence)
                    let exportItem = reads.exportItems[next.id]
                    let source = sources[next.id]
                    group.addTask { await context.publish(order: item.order, versionID: item.id, sequence: item.sequence,
                                                          exportItem: exportItem, source: source, retrying: retrying) }
                    running += 1
                    return true
                }
                while running < concurrency, startNext() {}
                while let fault = await group.next() {
                    running -= 1
                    if let fault, stop == nil {
                        stop = fault
                        counter.stopping()
                        group.cancelAll()
                    }
                    _ = startNext()
                }
            }
        } onCancel: {
            counter.stopping()
        }
        let calledOff = stop == nil && Task.isCancelled && sequence == 0
        run = await state.run
        if let stop {
            run.ending = .stopped(stop)
        } else if Task.isCancelled {
            run.ending = .stopped(.stopped)
        } else {
            run.ending = .completed
        }
        if !retrying, let options = run.shareLink {
            run.linkAttempts.append(await shareLink(for: run, options: options, counter: counter))
        }
        // R16-7: what the results and Activity say about the link follows it.
        if retrying, !calledOff { run.hasBeenRetried = true }
        run.endedAt = Date()
        return (run, calledOff)
    }

    /// The run's share link (issue #297, R2, RI-3): made once, after every
    /// photo's steps, by a run neither stopped nor stopped by a fault, when a
    /// photo finished. A retry never makes one (R14, R15: Create Link… does).
    /// A Stop while it is made ends as design §5 says: before the create is
    /// sent, no link; after, its answer is awaited until the ending bound.
    private func shareLink(for run: PublishRun, options: ShareLinkOptions, counter: ProgressCounter) async
        -> ShareLinkAttempt {
        guard run.ending == .completed else { return ShareLinkAttempt(outcome: .stopped) }
        guard run.newLinkRequest != nil else { return ShareLinkAttempt(outcome: run.nothingToLink) }
        counter.step(.linking)
        let maker = ShareLinkMaker(destination: destination, endingBound: endingBound,
                                   onAwaitingAnswer: { awaiting in
                                       if awaiting { counter.stopping() }
                                       counter.awaiting(awaiting)
                                   },
                                   waitUntil: waitForEndingDeadline ?? RemoteUploadEnding.sleep(until:))
        return await maker.make(for: run, options: options, password: shareLinkPassword)
    }

    // MARK: Values sent (R3, R4)

    /// The upload's date (R4, RI-V1): the capture's wall-clock time labelled
    /// UTC; with no capture date, the original file's modification date as
    /// local wall-clock time.
    public static func uploadDate(captureDate: Date?, offsetSeconds: Int?, modifiedAt: Date, timeZone: TimeZone) -> Date {
        if let captureDate { return captureDate.addingTimeInterval(TimeInterval(offsetSeconds ?? 0)) }
        return modifiedAt.addingTimeInterval(TimeInterval(timeZone.secondsFromGMT(for: modifiedAt)))
    }

    /// The library's values with the typed description in place of each
    /// photo's own (R5).
    public static func values(_ values: SidecarValues, description: String?) -> SidecarValues {
        guard let description else { return values }
        var values = values
        values.caption = description
        return values
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(file: URL) throws -> String { try digests(file: file).sha256 }

    /// `file`'s SHA-256 in hexadecimal, and its SHA-1 in base64, as Immich
    /// lists it (`RemoteAsset.checksum`), in one reading.
    static func digests(file: URL) throws -> (sha256: String, sha1: String) {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var sha256 = SHA256()
        var sha1 = Insecure.SHA1()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            sha256.update(data: chunk)
            sha1.update(data: chunk)
        }
        return (sha256.finalize().map { String(format: "%02x", $0) }.joined(), Data(sha1.finalize()).base64EncodedString())
    }

    /// What decides the pixels (R17): the master, the edit stack, the render
    /// settings (names and metadata aside) and the pipeline. Include HDR is
    /// left out whatever its value: publishing is SDR (issue #286, R14), so
    /// the setting never changes what counts as an unchanged photo.
    static func pictureDigest(_ item: ExportItem, settings: ExportSettings) -> String {
        var render = settings
        render.naming = .original
        render.fileNameTemplate = ""
        render.metadata = .all
        render.hdr = false
        let json = (try? render.jsonString()) ?? ""
        return sha256("\(item.details.image.contentHash)|\(item.details.version.editStackHash)|\(json)|\(PreviewCacheKey.currentPipelineVersion)")
    }

    /// The values sent with the picture (R17).
    static func metadataDigest(values: SidecarValues, settings: ExportSettings, fields: PublishUploadBody.Fields) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = (try? encoder.encode(values)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return sha256("\(settings.metadata.rawValue)|\(text)|\(fields.fileName)|\(PublishUploadBody.isoUTC(fields.createdAt))|\(fields.visibility.rawValue)")
    }

    /// What tells the upload that made `digest` from one with these values;
    /// nil when nothing does. The digest can't be read back, but there are
    /// only a few Metadata settings: when one of them gives it with
    /// everything else as it is now, that setting is all that changed.
    static func kept(_ digest: String, values: SidecarValues, settings: ExportSettings,
                     fields: PublishUploadBody.Fields) -> KeptUpload? {
        let sent = ExportSettings.Metadata.allCases.first { level in
            var settings = settings
            settings.metadata = level
            return metadataDigest(values: values, settings: settings, fields: fields) == digest
        }
        guard let sent else { return .details }
        return sent == settings.metadata ? nil : .metadataSetting(sent: sent, now: settings.metadata)
    }

    // MARK: Requests, tried again (R22)

    /// `request`, tried again after the policy's delays while it fails for a
    /// temporary condition. `waiting` is told true when the first wait
    /// begins and false when the request is over, however it ends.
    func retrying<T: Sendable>(_ waiting: @Sendable (Bool) -> Void = { _ in },
                               _ request: @Sendable () async throws(PublishFailure) -> T) async throws(PublishFailure) -> T {
        var attempt = 0
        var waited = false
        defer { if waited { waiting(false) } }
        while true {
            do throws(PublishFailure) {
                return try await request()
            } catch {
                guard error.isTransient, attempt < retry.delays.count, !Task.isCancelled else { throw error }
                if !waited {
                    waited = true
                    waiting(true)
                }
                do {
                    try await Task.sleep(for: retry.delays[attempt])
                } catch {
                    throw .remote(.cancelled)
                }
                attempt += 1
            }
        }
    }
}

/// The run's mutable state, shared by its photos.
actor RunState {
    private(set) var run: PublishRun

    init(run: PublishRun) {
        self.run = run
    }

    func item(_ order: Int) -> PublishItem { run.items[order] }

    func update(_ order: Int, _ change: @Sendable (inout PublishItem) -> Void) {
        change(&run.items[order])
    }

    var album: PublishAlbumState { run.album }

    func setAlbum(_ album: PublishAlbumState) { run.album = album }
}

/// Counts photos whose steps all ended, and reports the phase (design §9):
/// ending once the run began to end, whatever comes after (review F2);
/// waiting while any request is being tried again, then back to the step in
/// hand (review F15); else the newest step reported.
final class ProgressCounter: Sendable {
    private struct State {
        var done = 0
        var current = 0
        var step = PublishProgress.Phase.rendering
        var waiting = 0
        var ending = false
        var awaitsAnswer = false

        func progress(total: Int) -> PublishProgress {
            let phase: PublishProgress.Phase = ending ? .ending : waiting > 0 ? .waiting : step
            return PublishProgress(done: done, total: total, current: current, phase: phase,
                                   awaitsAnswer: ending && awaitsAnswer)
        }
    }

    private let total: Int
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let reportTo: @Sendable (PublishProgress) -> Void

    init(total: Int, report: @escaping @Sendable (PublishProgress) -> Void) {
        self.total = total
        reportTo = report
    }

    /// Each report is delivered inside the lock, so reports reach the
    /// listener in the order of the states they describe (code review C9).
    /// The listener must not block or call back: the app's makes a task, the
    /// tests' append under a lock of their own.
    private func change(_ body: @Sendable (inout State) -> Void) {
        let total = self.total
        let reportTo = self.reportTo
        state.withLock { state in
            body(&state)
            reportTo(state.progress(total: total))
        }
    }

    /// A photo's step: rendering or uploading.
    func step(_ phase: PublishProgress.Phase, current: Int? = nil) {
        change { state in
            state.step = phase
            if let current { state.current = max(state.current, current) }
        }
    }

    /// A request started (true) or stopped (false) being tried again.
    func waiting(_ isWaiting: Bool) {
        change { state in state.waiting = max(0, state.waiting + (isWaiting ? 1 : -1)) }
    }

    /// The run began to end (a fault, or the person's Stop): it stays so.
    func stopping() {
        change { state in state.ending = true }
    }

    /// An answer to a fully sent file is awaited, or no longer.
    func awaiting(_ isAwaiting: Bool) {
        change { state in state.awaitsAnswer = isAwaiting }
    }

    func finished() {
        change { state in state.done += 1 }
    }
}

/// Stacks for one original are created one at a time, in grid order (R14;
/// status.md, item 11): a photo's stack step waits until every earlier photo
/// has either a different original or has ended its stack step.
actor StackSequencer {
    private enum Known: Equatable {
        case original(String?)
        case ended
    }

    private var known: [Int: Known] = [:]
    private var waiters: [(order: Int, original: String, continuation: CheckedContinuation<Void, Never>)] = []
    private var started: Set<Int> = []

    func start(_ order: Int) { started.insert(order) }

    /// The photo's original is known (nil: none, or the look failed).
    func resolved(_ order: Int, original: String?) {
        if known[order] != .ended { known[order] = .original(original) }
        wake()
    }

    func ended(_ order: Int) {
        known[order] = .ended
        wake()
    }

    func turn(_ order: Int, original: String) async {
        guard !isClear(order, original) else { return }
        await withCheckedContinuation { waiters.append((order, original, $0)) }
    }

    private func isClear(_ order: Int, _ original: String) -> Bool {
        started.filter { $0 < order }.allSatisfy { earlier in
            switch known[earlier] {
            case .ended?: true
            case .original(let other)?: other != original
            case nil: false
            }
        }
    }

    private func wake() {
        let ready = waiters.filter { isClear($0.order, $0.original) }
        waiters.removeAll { waiter in ready.contains { $0.order == waiter.order } }
        for waiter in ready { waiter.continuation.resume() }
    }
}

/// The run's album (R6, R22): made with the first photo that gets an album
/// step; a lost answer to the create is looked for among the account's
/// albums of that name holding that photo and not there before the create,
/// so an older album of the same name is never taken for it; made again only
/// when the server shows none. One album request at a time.
actor AlbumCoordinator {
    private let state: RunState
    private let destination: any RemotePublishDestination
    private let retry: RemoteRetryPolicy
    private var busy = false
    private var queue: [CheckedContinuation<Void, Never>] = []

    init(state: RunState, destination: any RemotePublishDestination, retry: RemoteRetryPolicy) {
        self.state = state
        self.destination = destination
        self.retry = retry
    }

    private func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { queue.append($0) }
    }

    private func release() {
        if queue.isEmpty { busy = false } else { queue.removeFirst().resume() }
    }

    enum Outcome: Sendable {
        case done
        case failed(PublishItemFailure, fault: PublishStop?)
        /// The run ended first: the step is left, not failed.
        case cutOff
    }

    /// Files `assetID` in the run's album.
    func add(_ assetID: String, job: PublishJob, waiting: @escaping @Sendable (Bool) -> Void) async -> Outcome {
        await acquire()
        defer { release() }
        if Task.isCancelled { return .cutOff }
        var album = await state.album
        let name = album.name ?? ""
        // A create is never sent again before the album it may have made was
        // looked for (R22); the whole cycle is tried as often as a request.
        var creates = 0
        do throws(PublishFailure) {
            while true {
                switch album {
                case .none:
                    return .done
                case .ready(let id, _, _):
                    let refused = try await job.retrying(waiting) { () async throws(PublishFailure) in
                        try await destination.addToAlbum(id, assetIDs: [assetID])
                    }
                    if let error = refused[assetID] {
                        return .failed(.addToAlbum(album: name, .itemRefused(error.isEmpty ? nil : error)), fault: nil)
                    }
                    return .done
                case .toMake(let name):
                    let before = try await job.retrying(waiting) { () async throws(PublishFailure) in
                        try await destination.ownAlbums(holding: nil)
                    }.filter { $0.name == name }.map(\.id)
                    creates += 1
                    do throws(PublishFailure) {
                        // Not through `retrying`: a repeat could make a second album.
                        let made = try await destination.createAlbum(named: name, assetIDs: [assetID])
                        album = .ready(id: made.id, name: name, madeByRun: true)
                        await state.setAlbum(album)
                        return .done
                    } catch where error.isTransient || error.isCancelled {
                        // The answer was lost: the album may have been made.
                        album = .unknown(name: name, before: Set(before), first: assetID)
                        await state.setAlbum(album)
                        if error.isCancelled { throw error }
                        if creates > job.retry.delays.count {
                            return .failed(.albumUnknown(album: name, PublishCause(error)), fault: .unreachable)
                        }
                        waiting(true)
                        defer { waiting(false) }
                        do {
                            try await Task.sleep(for: job.retry.delays[creates - 1])
                        } catch {
                            return .cutOff
                        }
                    } catch {
                        return .failed(.makeAlbum(album: name, PublishCause(error)), fault: error.stop)
                    }
                case .unknown(let name, let before, let first):
                    let holding: [RemoteAlbum]
                    do throws(PublishFailure) {
                        holding = try await job.retrying(waiting) { () async throws(PublishFailure) in
                            try await destination.ownAlbums(holding: first)
                        }
                    } catch {
                        if error.isCancelled { return .cutOff }
                        return .failed(.albumUnknown(album: name, PublishCause(error)), fault: error.stop)
                    }
                    // Made by this run: of that name, holding its first photo,
                    // and not among the albums of that name before the create.
                    let made = holding.filter { $0.name == name && !before.contains($0.id) }
                    if let found = made.first {
                        album = .ready(id: found.id, name: name, madeByRun: true)
                        await state.setAlbum(album)
                        if first == assetID { return .done }
                    } else {
                        album = .toMake(name: name)
                        await state.setAlbum(album)
                    }
                }
            }
        } catch {
            if error.isCancelled { return .cutOff }
            let failure: PublishItemFailure = switch album {
            case .unknown: .albumUnknown(album: name, PublishCause(error))
            case .toMake: .makeAlbum(album: name, PublishCause(error))
            default: .addToAlbum(album: name, PublishCause(error))
            }
            return .failed(failure, fault: error.stop)
        }
    }
}

/// What one photo's work needs from its run.
struct ItemContext: Sendable {
    let job: PublishJob
    let state: RunState
    let albums: AlbumCoordinator
    let sequencer: StackSequencer
    let ending: RemoteUploadEnding
    let folder: URL
    let counter: ProgressCounter
    let runDate: Date
    let service: RemoteServiceRecord
    let choices: PublishChoices
    let description: String?
    /// Why the catalog couldn't be read as the run started, if it couldn't.
    let readFailure: String?
    /// The same for what finding originals needs.
    let sourcesFailure: String?
    /// The key's account, or why it isn't known: a key made only for
    /// publishing may lack `user.read`.
    let account: Result<String, PublishFailure>

    private var destination: any RemotePublishDestination { job.destination }

    private func waiting() -> @Sendable (Bool) -> Void {
        let counter = self.counter
        return { counter.waiting($0) }
    }

    /// One photo, every step that is left. Returns the fault that stops the
    /// run, if this photo met one.
    func publish(order: Int, versionID: Int64, sequence: Int, exportItem: ExportItem?, source: PublishSource?,
                 retrying: Bool) async -> PublishStop? {
        await sequencer.start(order)
        defer { counter.finished() }
        let result = await steps(order: order, versionID: versionID, sequence: sequence, exportItem: exportItem,
                                 source: source)
        await sequencer.ended(order)
        return result
    }

    private func steps(order: Int, versionID: Int64, sequence: Int, exportItem: ExportItem?,
                       source: PublishSource?) async -> PublishStop? {
        var item = await state.item(order)
        var original: OriginalMatch?
        var originalFailure: PublishFailure?

        if case .accepted = item.upload {
            // A retry: the upload is done; the rest follows, under Uploading
            // (design §9, review D-8).
            counter.step(.uploading, current: sequence)
        } else {
            let photo: ExportItem
            switch await PublishCatalogReads.photo(versionID, exportItem: exportItem, failure: readFailure,
                                                   catalog: job.catalog) {
            case .ready(let ready):
                photo = ready
            case .failed(let failure):
                await state.update(order) { $0.upload = .failed(failure) }
                return nil
            case .cancelled:
                return nil
            }
            // The original is looked for first, so stacks for one original go
            // in grid order whatever order the uploads finish in (R14).
            if item.stacking == .pending, let source, let finder = finder() {
                do throws(PublishFailure) {
                    original = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                        try await finder.find(source)
                    }
                } catch {
                    if error.isCancelled { return nil }
                    originalFailure = error
                }
            }
            await sequencer.resolved(order, original: original.flatMap { if case .found(let id) = $0 { id } else { nil } })
            let outcome = await upload(order: order, sequence: sequence, exportItem: photo)
            if let stop = outcome { return stop }
            item = await state.item(order)
            guard item.isAccepted else { return nil }
        }
        // An accepted upload that met the run's end gets no further step (design §9).
        if Task.isCancelled { return nil }
        guard let assetID = item.assetID else { return nil }

        // A record that failed is written again first (R17).
        if let record = item.unrecorded {
            if await Self.record(record, answering: item.attemptID, in: job.catalog) == nil {
                job.onRecorded?(versionID)
                await state.update(order) {
                    $0.unrecorded = nil
                    $0.recordFailure = nil
                }
            }
        }

        // Every duplicate is read before any album or stack step (R19).
        if item.isDuplicate, item.check != .usable {
            if case .alreadyThere = item.check { return nil }
            do throws(PublishFailure) {
                let asset = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                    try await destination.asset(id: assetID)
                }
                let check: PublishItem.Check = if let asset {
                    asset.isTrashed ? .alreadyThere(.inTrash) : asset.isHidden ? .alreadyThere(.hidden) : .usable
                } else {
                    .alreadyThere(.unreadable)
                }
                await state.update(order) { $0.check = check }
                guard check == .usable else { return nil }
            } catch {
                if error.isCancelled { return nil }
                await state.update(order) { $0.check = .failed(.checkFailed(PublishCause(error))) }
                return error.stop
            }
        }
        if Task.isCancelled { return nil }

        // The album (R6).
        item = await state.item(order)
        if item.album != nil, item.album != .done {
            switch await albums.add(assetID, job: job, waiting: waiting()) {
            case .done:
                await state.update(order) { $0.album = .done }
            case .failed(let failure, let fault):
                await state.update(order) { $0.album = .failed(failure) }
                if let fault { return fault }
            case .cutOff:
                // Left as it was: not finished (design §10.1).
                await state.update(order) { $0.album = .pending }
                return nil
            }
        }
        if Task.isCancelled { return nil }

        // The stack (R10 to R15).
        item = await state.item(order)
        guard item.stacking != nil, item.stacking != .stacked else { return nil }
        if case .noOriginal = item.stacking { return nil }
        return await stack(order: order, assetID: assetID, source: source, original: original,
                           originalFailure: originalFailure)
    }

    private func finder() -> OriginalFinder? {
        guard let account = job.accountID else { return nil }
        return OriginalFinder(destination: destination, catalog: job.catalog, address: service.address,
                              accountID: account, folderMap: job.folderMap)
    }

    /// What became of the photo's earlier uploads.
    private enum Earlier {
        /// None stands in the way: the photo may be sent. These attempts are
        /// answered.
        case clear([Int64])
        /// The photo is on the server as it is now, or can't go on: its item
        /// says which. The fault that stops the run, if one was met.
        case ended(PublishStop?)
    }

    /// Asks the server about this photo's uploads whose answers the catalog
    /// never got (issue #400): the app ended or lost the server between
    /// sending the file and recording the answer. One that arrived is
    /// recorded; if it is the picture this run would send, it is taken as the
    /// server's answer to that file sent again ("duplicate"), and nothing is
    /// sent. When the server can't say, nothing is sent either: a second copy
    /// could not be taken back.
    ///
    /// Only the key's own account counts. An attempt made for another account
    /// of this server is left alone, and one is removed as not there only
    /// when both accounts are known to be the same.
    private func settleEarlierUploads(order: Int, exportItem: ExportItem, values: SidecarValues,
                                      fields: PublishUploadBody.Fields) async -> Earlier {
        let versionID = exportItem.versionID
        let attempts: [RemoteUploadAttempt]
        let recorded: Set<String>
        do {
            attempts = try await job.catalog.uploadAttempts(address: service.address, versionID: versionID)
            recorded = attempts.isEmpty ? [] : Set(try await job.catalog
                .publications(address: service.address, versionIDs: [versionID])[versionID]?.map(\.remoteId) ?? [])
        } catch {
            if Task.isCancelled { return .ended(nil) }
            let reason = CatalogReason.text(error)
            await state.update(order) { $0.upload = .failed(.catalogUnreadable(reason)) }
            return .ended(nil)
        }
        let picture = PublishJob.pictureDigest(exportItem, settings: choices.settings)
        let account = try? self.account.get()
        var answered: [Int64] = []
        for attempt in attempts {
            guard let attemptID = attempt.id else { continue }
            if let account, let other = attempt.account, other != account { continue }
            let match: RemoteUploadMatch
            do throws(PublishFailure) {
                match = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                    try await destination.uploadedAsset(checksum: attempt.checksum, near: attempt.fileDate, ownerID: account)
                }
            } catch {
                if error.isCancelled { return .ended(nil) }
                return .ended(await lookupFailed(error, order: order, stop: error.stop))
            }
            let found: String
            switch match {
            case .absent:
                if account != nil, attempt.account == account { answered.append(attemptID) }
                continue
            case .tooMany:
                PublishJob.log.error("Too many photos around an earlier upload's date to look for it")
                await state.update(order) { $0.upload = .failed(.lookupTooMany) }
                return .ended(nil)
            case .ownerUnknown(let id):
                // Recorded for this photo already: nothing is in doubt.
                if recorded.contains(id) { continue }
                guard case .failure(let why) = self.account else { continue }
                return .ended(await lookupFailed(why, order: order, stop: nil))
            case .found(let id):
                if recorded.contains(id) {
                    answered.append(attemptID)
                    continue
                }
                found = id
            }
            // Dated when it was sent, so the run that sent it leaves the photo
            // out of its own retry (`Catalog.laterPublications`).
            var record = RemotePublicationRecord(
                address: attempt.address, remoteId: found, versionId: versionID, serviceId: service.id,
                answer: .duplicate, pictureDigest: attempt.pictureDigest, metadataDigest: attempt.metadataDigest,
                fileDigest: attempt.fileDigest, publishedAt: attempt.startedAt)
            // Metadata aside: a caption or metadata level changed since does
            // not make it another picture. The copy there stays as it was
            // sent, and the results say so (owner's ruling, 2026-12-22).
            if attempt.pictureDigest == picture {
                let kept = PublishJob.kept(attempt.metadataDigest, values: values, settings: choices.settings, fields: fields)
                await state.update(order) { $0.kept = kept }
                await accept(.duplicate(found), record: record, attemptID: attemptID, order: order)
                return .ended(nil)
            }
            // Edited since: that upload is recorded, and the photo goes as it
            // is now. When the upload was this run's own, its record must not
            // count as a later run's: the photo would be left out of the next
            // retry if this one fails. A record that can't be written leaves
            // the attempt.
            record.publishedAt = min(attempt.startedAt, runDate)
            if await Self.record(record, answering: attemptID, in: job.catalog) == nil { job.onRecorded?(versionID) }
        }
        return .clear(answered)
    }

    /// The server couldn't say whether it has an earlier upload: the photo
    /// isn't sent, and says why.
    private func lookupFailed(_ failure: PublishFailure, order: Int, stop: PublishStop?) async -> PublishStop? {
        PublishJob.log.error("Looking for an earlier upload failed: \(failure.kind, privacy: .public) \(String(describing: failure))")
        await state.update(order) { $0.upload = .failed(.lookupFailed(PublishCause(failure))) }
        return stop
    }

    /// Records the server's answer and marks the photo accepted. Recorded
    /// even when the run is ending (R17): the catalog refuses a write from a
    /// cancelled task, so it is made outside the run's task.
    private func accept(_ outcome: RemoteUploadOutcome, record: RemotePublicationRecord, attemptID: Int64, order: Int) async {
        let recordError = await Self.record(record, answering: attemptID, in: job.catalog)
        if recordError == nil { job.onRecorded?(record.versionId) }
        await state.update(order) { item in
            item.upload = .accepted(outcome)
            if case .duplicate = outcome { item.check = .pending }
            if let recordError {
                item.unrecorded = record
                item.attemptID = attemptID
                item.recordFailure = recordError
            }
        }
    }

    /// Renders, uploads and records one photo. Returns a fault that stops the run.
    private func upload(order: Int, sequence: Int, exportItem: ExportItem) async -> PublishStop? {
        counter.step(.rendering, current: sequence)
        let settings = choices.settings
        let image = exportItem.details.image
        let values = PublishJob.values(exportItem.values, description: description)
        let fields = PublishUploadBody.Fields(
            createdAt: PublishJob.uploadDate(captureDate: image.captureDate, offsetSeconds: image.captureOffsetSeconds,
                                             modifiedAt: image.modifiedAt, timeZone: job.timeZone),
            fileName: PublishRendering.fileName(exportItem, settings: settings, sequence: sequence, runDate: runDate),
            visibility: choices.visibility)
        let settled: [Int64]
        switch await settleEarlierUploads(order: order, exportItem: exportItem, values: values, fields: fields) {
        case .clear(let answered): settled = answered
        case .ended(let stop): return stop
        }
        if Task.isCancelled { return nil }
        let itemFolder = folder.appending(path: "\(order)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: itemFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: itemFolder) }
        let file: URL
        switch PublishRendering.render(exportItem, settings: settings, description: description, sequence: sequence,
                                       runDate: runDate, renderer: job.renderer, in: itemFolder) {
        case .rendered(let rendered):
            file = rendered.file
        case .failed(let failure):
            await state.update(order) { $0.upload = .failed(failure) }
            return nil
        case .cancelled:
            return nil
        }
        if Task.isCancelled { return nil }
        let body = itemFolder.appending(path: "body.multipart", directoryHint: .notDirectory)
        let contentType: String
        let digests: (sha256: String, sha1: String)
        do {
            contentType = try PublishUploadBody.write(file: file, fields: fields, to: body)
            digests = try PublishJob.digests(file: file)
            try? FileManager.default.removeItem(at: file)
        } catch {
            await state.update(order) { $0.upload = .failed(.render(error.localizedDescription)) }
            return nil
        }
        // Written down before it is sent (issue #400): from here until its
        // answer is recorded, the catalog knows the server may have it.
        let attempt = RemoteUploadAttempt(
            address: service.address, versionId: exportItem.versionID, account: try? account.get(),
            pictureDigest: PublishJob.pictureDigest(exportItem, settings: settings),
            metadataDigest: PublishJob.metadataDigest(values: values, settings: settings, fields: fields),
            fileDigest: digests.sha256, checksum: digests.sha1, fileDate: fields.createdAt)
        let attemptID: Int64
        do {
            attemptID = try await job.catalog.beginUploadAttempt(attempt, removing: settled)
        } catch {
            let reason = CatalogReason.text(error)
            await state.update(order) { $0.upload = .failed(.catalogUnwritable(reason)) }
            return nil
        }
        if Task.isCancelled {
            await notStored(attemptID)
            return nil
        }
        counter.step(.uploading, current: sequence)
        let outcome: RemoteUploadOutcome
        // A try the server may have taken the file in, whatever a later one says.
        let maybeStored = OSAllocatedUnfairLock(initialState: false)
        do throws(PublishFailure) {
            let ending = self.ending
            outcome = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                do throws(PublishFailure) {
                    return try await destination.upload(bodyFile: body, contentType: contentType, ending: ending)
                } catch {
                    if !error.refusesUpload { maybeStored.withLock { $0 = true } }
                    throw error
                }
            }
        } catch {
            if !maybeStored.withLock({ $0 }) { await notStored(attemptID) }
            if error.isCancelled { return nil }
            if let stop = error.stop {
                // The photo that met the fault counts it as its failure.
                let failure: PublishItemFailure = if case .remote = error { .uploadInterrupted } else { .uploadRefused(PublishCause(error)) }
                await state.update(order) { $0.upload = .failed(failure) }
                return stop
            }
            let failure: PublishItemFailure = if case .remote = error { .uploadInterrupted } else { .uploadRefused(PublishCause(error)) }
            await state.update(order) { $0.upload = .failed(failure) }
            return nil
        }
        let record = RemotePublicationRecord(
            address: service.address, remoteId: outcome.assetID, versionId: exportItem.versionID, serviceId: service.id,
            answer: { if case .duplicate = outcome { .duplicate } else { .created } }(),
            pictureDigest: attempt.pictureDigest, metadataDigest: attempt.metadataDigest, fileDigest: attempt.fileDigest)
        await accept(outcome, record: record, attemptID: attemptID, order: order)
        return nil
    }

    /// The server doesn't have the attempt's file: it goes. One that can't be
    /// removed only costs the next publish a look on the server.
    private func notStored(_ attemptID: Int64) async {
        do {
            try await job.catalog.removeUploadAttempt(id: attemptID)
        } catch {
            _ = CatalogReason.text(error)
        }
    }

    /// The stack step: the original (looked for again if needed), its stack's
    /// primary as read just before, then the create naming the edit, that
    /// primary and the original, one at a time per original (R14).
    private func stack(order: Int, assetID: String, source: PublishSource?, original: OriginalMatch?,
                       originalFailure: PublishFailure?) async -> PublishStop? {
        var match = original
        if let originalFailure {
            await state.update(order) { $0.stacking = .failed(.findOriginal(PublishCause(originalFailure))) }
            return originalFailure.stop
        }
        if match == nil || match == .found(assetID: assetID) {
            guard let source, let finder = finder() else {
                let cause = sourcesFailure.map(PublishCause.system) ?? .answerUnreadable
                await state.update(order) { $0.stacking = .failed(.findOriginal(cause)) }
                return nil
            }
            do throws(PublishFailure) {
                match = try await job.retrying(waiting()) { () async throws(PublishFailure) in try await finder.find(source) }
            } catch {
                if error.isCancelled { return nil }
                await state.update(order) { $0.stacking = .failed(.findOriginal(PublishCause(error))) }
                return error.stop
            }
            await sequencer.resolved(order, original: match.flatMap { if case .found(let id) = $0 { id } else { nil } })
        }
        guard case .found(let originalID)? = match, originalID != assetID else {
            let reason: NoOriginalReason = if case .none(let reason)? = match { reason } else { .noMappedFolder }
            await state.update(order) { $0.stacking = .noOriginal(reason) }
            return nil
        }
        await sequencer.turn(order, original: originalID)
        if Task.isCancelled { return nil }
        do throws(PublishFailure) {
            let read = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                try await destination.asset(id: originalID)
            }
            guard let read else {
                await state.update(order) {
                    $0.stacking = .failed(.findOriginal(.server(status: 400, message: nil)))
                }
                return nil
            }
            var ids = [assetID]
            if let primary = read.stack?.primaryAssetID, primary != originalID, primary != assetID { ids.append(primary) }
            ids.append(originalID)
            let named = ids
            _ = try await job.retrying(waiting()) { () async throws(PublishFailure) in
                try await destination.createStack(named)
            }
            await state.update(order) { $0.stacking = .stacked }
            return nil
        } catch {
            if error.isCancelled { return nil }
            let failure: PublishItemFailure = if case .refused(400, let message) = error {
                .stackRefused(message: message)
            } else {
                .stack(PublishCause(error))
            }
            await state.update(order) { $0.stacking = .failed(failure) }
            return error.stop
        }
    }

    /// Writes `record` whatever the run's cancellation, removing the attempt
    /// it answers; nil when written, else the reason.
    static func record(_ record: RemotePublicationRecord, answering attemptID: Int64? = nil, in catalog: Catalog) async
        -> String? {
        await Task.detached {
            do {
                try await catalog.recordPublication(record, answering: attemptID)
                return nil
            } catch {
                return CatalogReason.text(error)
            }
        }.value
    }

    /// A name for the temporary file: the template's, with no separator.
    static func safeFileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "photo.jpg" : cleaned
    }
}

/// One photo rendered as its export would be (issue #28 R3, issue #299 R2),
/// for either destination: the naming setting's name, the library's values
/// with the run's description, always SDR.
enum PublishRendering {
    struct Rendered: Sendable {
        /// The rendered file, in the run's own temporary folder (R13, R24).
        let file: URL
        /// The naming setting's name, as the destination is told it.
        let fileName: String
        /// The values written into the file.
        let values: SidecarValues
    }

    enum Outcome: Sendable {
        case rendered(Rendered)
        case failed(PublishItemFailure)
        /// The run ended while it rendered: nothing to report.
        case cancelled
    }

    /// The naming setting's name for the photo.
    static func fileName(_ exportItem: ExportItem, settings: ExportSettings, sequence: Int, runDate: Date) -> String {
        ExportNaming.fileName(for: exportItem.templateContext(sequence: sequence, exportDate: runDate), settings: settings)
    }

    static func render(_ exportItem: ExportItem, settings: ExportSettings, description: String?, sequence: Int,
                       runDate: Date, renderer: ExportRenderer, in folder: URL) -> Outcome {
        let fileName = fileName(exportItem, settings: settings, sequence: sequence, runDate: runDate)
        let file = folder.appending(path: ItemContext.safeFileName(fileName), directoryHint: .notDirectory)
        let values = PublishJob.values(exportItem.values, description: description)
        do {
            let stack = try exportItem.details.version.decodedEditStack()
            // Always SDR, whatever Include HDR says (issue #286, R14).
            try renderer.export(source: exportItem.sourceURL, stack: stack, values: values, settings: settings,
                                to: file, replacing: false, hdr: false)
        } catch ExportRenderer.Failure.missingWatermark {
            return .failed(.missingWatermark)
        } catch ExportRenderer.Failure.notRenderedAsEdited(.missingLookTable(_, let name)) {
            return .failed(.missingLookTable(name: name))
        } catch ExportRenderer.Failure.notRenderedAsEdited(.kernelUnavailable(let step)) {
            return .failed(.kernelUnavailable(step: step))
        } catch PreviewGenerator.Failure.undecodable {
            return .failed(.unreadable)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed(.render(error.localizedDescription))
        }
        return .rendered(Rendered(file: file, fileName: fileName, values: values))
    }
}
