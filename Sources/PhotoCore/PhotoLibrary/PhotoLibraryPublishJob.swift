import Foundation
import os

/// Publishes photos to the person's Photos library (issue #299): renders each
/// like an export (R2), adds it as a new photo (R3) and records it at once
/// (R6). The run's model, records, Skip or New Copy, progress, results and
/// Retry Failed are publishing's own (`PublishRun`, `RunState`,
/// `ProgressCounter`, `PublishRendering`); only the hand-over differs from a
/// server's (`PublishJob`).
///
/// Renders overlap (`concurrency`), adds never: each photo is added in grid
/// order, and its record is written before the next add starts (AC5).
/// Stopping is cancelling the task that runs it: a photo not yet handed to
/// Photos is not sent; one handed over can't be called back (PhotoKit has no
/// cancel), so its answer is awaited until `endingBound` after the run began
/// to end, and recorded if it comes in time (R10, RI-3). An access or library
/// error stops the run the same way (R12).
public struct PhotoLibraryPublishJob: Sendable {
    public let catalog: Catalog
    public let renderer: ExportRenderer
    public let destination: any PhotoLibraryDestination
    /// How long an ending run waits for the add in hand (publishing's quit
    /// wait, design §5).
    public var endingBound: Duration
    /// Photos rendering at once; adds are one at a time whatever this is.
    public var concurrency: Int
    public var copyNaming: CopyNaming
    /// Where the run's rendered files go; removed when the run ends (R13).
    public var temporaryRoot: URL
    /// Waits before trying an interrupted add again (R12): their count is the
    /// bound on tries after the first.
    public var interruptedDelays: [Duration] = [.milliseconds(500), .seconds(2)]
    /// Told, with the photo's version, as each accepted add is recorded.
    public var onRecorded: (@Sendable (Int64) -> Void)?
    /// Told as each add is handed to Photos (the debug script stops a run there).
    public var onHandedOver: (@Sendable () -> Void)?
    /// Tests: awaited once the job's own reads are done and before its first photo.
    var beforeFirstPhoto: (@Sendable () async -> Void)?
    /// Tests: replaces the ending's wait for its deadline, to see when it is
    /// asked for and to end it without a clock.
    var waitForEndingDeadline: (@Sendable (ContinuousClock.Instant) async -> Void)?

    public init(catalog: Catalog, renderer: ExportRenderer, destination: any PhotoLibraryDestination,
                endingBound: Duration = .seconds(10), concurrency: Int = 2, copyNaming: CopyNaming = .plain,
                temporaryRoot: URL = PublishJob.defaultTemporaryRoot) {
        self.catalog = catalog
        self.renderer = renderer
        self.destination = destination
        self.endingBound = endingBound
        self.concurrency = max(1, concurrency)
        self.copyNaming = copyNaming
        self.temporaryRoot = temporaryRoot
    }

    // MARK: Running

    /// Runs `run` and returns it with each photo's outcome and the ending.
    /// The sheet has asked for access before (design §3.5), so a run never
    /// asks; it reads the status once more, and access turned off since (while
    /// the Skip or New Copy question was up, say) ends it before anything is
    /// rendered or sent, with every photo left not published (R5, code review
    /// C1). Not answered counts as off here: only Publish asks.
    public func run(_ run: PublishRun, progress: @escaping @Sendable (PublishProgress) -> Void = { _ in }) async
        -> PublishRun {
        if let stop = destination.accessStatus().stop {
            var ended = run
            ended.ending = .stopped(.photoLibrary(stop))
            ended.endedAt = Date()
            return ended
        }
        return await perform(run, retrying: false, progress: progress).run
    }

    /// Retry Failed over `run` (R11): access is checked first, as the job's
    /// checking phase (design §5, §6.3), and asked for if never answered.
    /// Called off when it was stopped before it started on any photo, its
    /// check included: that Stop is not an ending, and the run stays as it was
    /// (publishing review D-10). Access off ends the run at the check (D-5),
    /// as a server's failed check does.
    public func retry(_ run: PublishRun, progress: @escaping @Sendable (PublishProgress) -> Void = { _ in }) async
        -> PublishRetryOutcome {
        var access = destination.accessStatus()
        if access == .notDetermined { access = await destination.requestAccess() }
        if Task.isCancelled { return .calledOff }
        if let stop = access.stop {
            var ended = run
            ended.ending = .stopped(.photoLibrary(stop))
            ended.endedAt = Date()
            return .checkStopped(ended)
        }
        let outcome = await perform(run, retrying: true, progress: progress)
        return outcome.calledOff ? .calledOff : .ran(outcome.run)
    }

    private func perform(_ run: PublishRun, retrying: Bool,
                         progress: @escaping @Sendable (PublishProgress) -> Void) async -> (run: PublishRun, calledOff: Bool) {
        var run = run
        var versionIDs = run.items.map(\.versionID)
        if retrying {
            // A photo not added that a later run published is left out (R11,
            // publishing R23); a catalog that can't be read leaves nothing out.
            let later = (try? await catalog.laterPublications(of: run)) ?? []
            versionIDs = run.retryVersionIDs(laterPublished: later)
        }
        let folder = temporaryRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Every photo as saved when the run starts (R2).
        let exportJob = ExportJob(catalog: catalog, renderer: renderer, copyNaming: copyNaming)
        let exportItems = Dictionary(((try? await exportJob.items(for: versionIDs)) ?? []).map { ($0.versionID, $0) },
                                     uniquingKeysWith: { first, _ in first })
        let state = RunState(run: run)
        let counter = ProgressCounter(total: versionIDs.count, report: progress)
        let ending = RemoteUploadEnding(bound: endingBound, onFullySent: nil,
                                        onAwaitingChange: { counter.awaiting($0) },
                                        waitUntil: waitForEndingDeadline ?? RemoteUploadEnding.sleep(until:))
        let turns = AddTurns(halted: OSAllocatedUnfairLock(initialState: false))

        if let beforeFirstPhoto { await beforeFirstPhoto() }

        let indexes = Dictionary(run.items.enumerated().map { ($1.versionID, $0) }, uniquingKeysWith: { first, _ in first })
        let work = versionIDs.compactMap { id in indexes[id].map { (order: $0, id: id) } }
        if let first = work.first {
            counter.step(run.items[first.order].isAccepted ? .uploading : .rendering, current: 1)
        } else {
            counter.step(.rendering)
        }
        let context = PhotoLibraryItemContext(job: self, state: state, ending: ending, turns: turns, folder: folder,
                                              counter: counter, runDate: run.startedAt, settings: run.choices.settings,
                                              description: run.description)
        var stop: PublishStop?
        var sequence = 0
        await withTaskCancellationHandler {
            await withTaskGroup(of: PublishStop?.self) { group in
                var pending = work.makeIterator()
                var running = 0
                func startNext() -> Bool {
                    guard stop == nil, !Task.isCancelled, let next = pending.next() else { return false }
                    sequence += 1
                    let item = (order: next.order, id: next.id, sequence: sequence)
                    let exportItem = exportItems[next.id]
                    group.addTask {
                        await context.publish(order: item.order, versionID: item.id, sequence: item.sequence,
                                              exportItem: exportItem)
                    }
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
        if retrying, !calledOff { run.hasBeenRetried = true }
        run.endedAt = Date()
        return (run, calledOff)
    }

    // MARK: Values (R6, R9)

    /// What the record keeps of the values sent (R6): the level, the
    /// library's fields as written into the file, the name and the creation
    /// date set on the asset, if any.
    static func metadataDigest(values: SidecarValues, settings: ExportSettings, fileName: String,
                               creationDate: Date?) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = (try? encoder.encode(values)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let date = creationDate.map(PublishUploadBody.isoUTC) ?? "-"
        return PublishJob.sha256("\(settings.metadata.rawValue)|\(text)|\(fileName)|\(date)")
    }
}

/// Lets photos add one at a time in the order they were started (AC5): a
/// photo waits its turn after rendering, and every started photo ends its
/// turn, added or not, so a later one never waits for nothing.
actor AddTurns {
    private var next = 1
    private var ended: Set<Int> = []
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
    /// A photo met a fault (R12): set before its turn ends, so the next photo
    /// never hands over in the moment before the run's group cancels it.
    nonisolated let halted: OSAllocatedUnfairLock<Bool>

    init(halted: OSAllocatedUnfairLock<Bool>) {
        self.halted = halted
    }

    /// Nothing more may be handed over: the run is ending or a fault was met.
    nonisolated var isHalted: Bool { Task.isCancelled || halted.withLock { $0 } }

    /// Returns once every photo started before `sequence` has ended its turn.
    func wait(_ sequence: Int) async {
        guard sequence != next else { return }
        await withCheckedContinuation { waiters[sequence] = $0 }
    }

    func end(_ sequence: Int) {
        ended.insert(sequence)
        while ended.remove(next) != nil { next += 1 }
        waiters.removeValue(forKey: next)?.resume()
    }
}

/// The first of two answers wins: an add's own, or the ending's deadline.
/// Later answers are dropped (RI-3: an add answered after the bound is not
/// recorded).
final class FirstAnswer<Value: Sendable>: Sendable {
    private struct State {
        var value: Value?
        var waiter: CheckedContinuation<Value, Never>?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func resolve(_ value: Value) {
        let waiter = state.withLock { state -> CheckedContinuation<Value, Never>? in
            guard state.value == nil else { return nil }
            state.value = value
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: value)
    }

    /// The winning answer, whenever it comes. Not ended by cancellation.
    func value() async -> Value {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Value? in
                if let value = state.value { return value }
                state.waiter = continuation
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }
}

/// What one photo's work needs from its run.
struct PhotoLibraryItemContext: Sendable {
    let job: PhotoLibraryPublishJob
    let state: RunState
    let ending: RemoteUploadEnding
    let turns: AddTurns
    let folder: URL
    let counter: ProgressCounter
    let runDate: Date
    let settings: ExportSettings
    let description: String?

    /// How a hand-over came out.
    enum HandOver: Sendable {
        /// Accepted, with the new asset's identifier if Photos gave one (C2).
        case added(String?)
        case failed(PhotoLibraryFailure)
        /// The run ended before it was handed over (or between tries): not sent.
        case notSent
        /// Handed over, and the ending's deadline came first (RI-3).
        case noAnswer
    }

    /// One photo. Returns the fault that stops the run, if it met one.
    func publish(order: Int, versionID: Int64, sequence: Int, exportItem: ExportItem?) async -> PublishStop? {
        defer { counter.finished() }
        let stop = await steps(order: order, versionID: versionID, sequence: sequence, exportItem: exportItem)
        if stop != nil { turns.halted.withLock { $0 = true } }
        await turns.end(sequence)
        return stop
    }

    private func steps(order: Int, versionID: Int64, sequence: Int, exportItem: ExportItem?) async -> PublishStop? {
        let item = await state.item(order)
        if item.isAccepted {
            // A retry of a photo Photos accepted: only its record is left (R6).
            counter.step(.uploading, current: sequence)
            if let record = item.unrecorded, await ItemContext.record(record, in: job.catalog) == nil {
                job.onRecorded?(versionID)
                await state.update(order) {
                    $0.unrecorded = nil
                    $0.recordFailure = nil
                }
            }
            return nil
        }
        // The catalog refuses a read from a cancelled task: a photo the run's
        // end reaches here is not reached, never "removed from the library".
        if Task.isCancelled { return nil }
        let inLibrary = (try? await job.catalog.version(id: versionID)) != nil
        if Task.isCancelled { return nil }
        guard let exportItem, inLibrary else {
            await state.update(order) { $0.upload = .failed(.removedFromLibrary) }
            return nil
        }
        guard exportItem.isOnline else {
            await state.update(order) { $0.upload = .failed(.offline(volumeName: exportItem.details.volume.name)) }
            return nil
        }
        counter.step(.rendering, current: sequence)
        let itemFolder = folder.appending(path: "\(order)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: itemFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: itemFolder) }
        let rendered: PublishRendering.Rendered
        switch PublishRendering.render(exportItem, settings: settings, description: description, sequence: sequence,
                                       runDate: runDate, renderer: job.renderer, in: itemFolder) {
        case .rendered(let result):
            rendered = result
        case .failed(let failure):
            await state.update(order) { $0.upload = .failed(failure) }
            return nil
        case .cancelled:
            return nil
        }
        let image = exportItem.details.image
        let creationDate = PhotoLibraryPublishing.creationDate(captureDate: image.captureDate,
                                                                offsetSeconds: image.captureOffsetSeconds,
                                                                level: settings.metadata)
        let fileDigest: String
        do {
            fileDigest = try PublishJob.sha256(file: rendered.file)
        } catch {
            await state.update(order) { $0.upload = .failed(.render(error.localizedDescription)) }
            return nil
        }
        // One add at a time, in grid order; nothing is handed over once the
        // run is ending (R10).
        await turns.wait(sequence)
        if turns.isHalted { return nil }
        counter.step(.uploading, current: sequence)
        let request = PhotoLibraryAddRequest(file: rendered.file, fileName: rendered.fileName, creationDate: creationDate)
        switch await handOver(request) {
        case .added(let given):
            // Accepted with no identifier (C2): the photo is in Photos, so it
            // is recorded and reported as added all the same, and Retry
            // Failed never adds it a second time.
            let identifier = given.flatMap { $0.isEmpty ? nil : $0 } ?? PhotoLibraryPublishing.unidentifiedRemoteID()
            let record = RemotePublicationRecord(
                provider: .applePhotos, address: PhotoLibraryPublishing.address, remoteId: identifier,
                versionId: exportItem.versionID, serviceId: nil, answer: .created,
                pictureDigest: PublishJob.pictureDigest(exportItem, settings: settings),
                metadataDigest: PhotoLibraryPublishJob.metadataDigest(values: rendered.values, settings: settings,
                                                                      fileName: rendered.fileName,
                                                                      creationDate: creationDate),
                fileDigest: fileDigest)
            // Recorded even when the run is ending (R10): outside its task.
            let recordError = await ItemContext.record(record, in: job.catalog)
            if recordError == nil { job.onRecorded?(exportItem.versionID) }
            await state.update(order) { item in
                item.upload = .accepted(.created(identifier))
                if let recordError {
                    item.unrecorded = record
                    item.recordFailure = recordError
                }
            }
            return nil
        case .failed(let failure):
            await state.update(order) { $0.upload = .failed(.photoLibrary(failure)) }
            return failure.stop.map { .photoLibrary($0) }
        case .notSent, .noAnswer:
            // Counted as not published (R10, RI-3).
            return nil
        }
    }

    /// Hands the add to Photos, trying an interrupted one again after each
    /// of the job's delays (R12). Never sends once the run is ending.
    private func handOver(_ request: PhotoLibraryAddRequest) async -> HandOver {
        var tries = 0
        while true {
            let answer = await addOnce(request)
            guard case .failed(.interrupted) = answer, tries < job.interruptedDelays.count else { return answer }
            do {
                try await Task.sleep(for: job.interruptedDelays[tries])
            } catch {
                return .notSent
            }
            if turns.isHalted { return .notSent }
            tries += 1
        }
    }

    /// One add. Its answer is awaited in full while the run goes on; once the
    /// run is ending (now or later), only until the ending's deadline, after
    /// which the add is left to Photos and not recorded (R10, RI-3).
    private func addOnce(_ request: PhotoLibraryAddRequest) async -> HandOver {
        let destination = job.destination
        let answer = FirstAnswer<HandOver>()
        job.onHandedOver?()
        Task.detached {
            do throws(PhotoLibraryFailure) {
                answer.resolve(.added(try await destination.add(request)))
            } catch {
                answer.resolve(.failed(error))
            }
        }
        // "Waiting for Photos to finish adding…" while an ending waits for it;
        // begun and ended under one lock so the count stays balanced.
        let awaiting = OSAllocatedUnfairLock(initialState: (answered: false, awaiting: false))
        let ending = self.ending
        let result = await withTaskCancellationHandler {
            await answer.value()
        } onCancel: {
            awaiting.withLock { flags in
                guard !flags.answered, !flags.awaiting else { return }
                flags.awaiting = true
                ending.beganAwaiting()
            }
            Task.detached {
                await ending.waitForDeadline()
                answer.resolve(.noAnswer)
            }
        }
        awaiting.withLock { flags in
            flags.answered = true
            if flags.awaiting { ending.endedAwaiting() }
        }
        return result
    }
}
