import Foundation
import os

/// One version as the export sees it.
public struct ExportItem: Sendable {
    public var versionID: Int64
    public var details: VersionDetails
    /// The library's keywords and descriptive fields for the version.
    public var values: SidecarValues
    /// The master's location at its volume's last known mount point.
    public var sourceURL: URL
    /// The master is reachable (its volume is mounted and the file is there).
    public var isOnline: Bool
    /// A copy's name in the library ("IMG_0412 copy 2"); nil for an original.
    public var copyName: String? = nil

    /// What reports call the photo: a copy's name, or the file name.
    public var reportName: String { copyName ?? details.image.fileName }

    public var isVideo: Bool { FileKind(pathExtension: (details.image.fileName as NSString).pathExtension) == .video }

    /// What the file name template can refer to, for the `sequence`th image of an export.
    public func templateContext(sequence: Int, exportDate: Date) -> TemplateContext {
        let image = details.image
        return TemplateContext(captureDate: image.captureDate, captureOffsetSeconds: image.captureOffsetSeconds,
                               fileDate: image.modifiedAt, importDate: image.importedAt, make: image.cameraMake,
                               model: image.cameraModel, serial: image.cameraSerial, lens: image.lensModel,
                               originalName: image.fileName, sequence: sequence, counter: sequence, jobCode: "",
                               exportDate: exportDate, displayName: copyName)
    }
}

/// What to export and where.
public struct ExportRequest: Sendable {
    public var versionIDs: [Int64]
    public var settings: ExportSettings
    public var destination: URL
    public var policy: ExportConflictPolicy
    public var date: Date
    /// Videos are exported with `video` (issue #368, R16); otherwise they are
    /// counted and skipped, as `photocli export` still does (R27 is a later
    /// slice).
    public var includesVideos: Bool
    public var video: VideoExportSettings

    public init(versionIDs: [Int64], settings: ExportSettings, destination: URL,
                policy: ExportConflictPolicy = .keepBoth, date: Date = Date(), includesVideos: Bool = false,
                video: VideoExportSettings = VideoExportSettings()) {
        self.versionIDs = versionIDs
        self.settings = settings
        self.destination = destination
        self.policy = policy
        self.date = date
        self.includesVideos = includesVideos
        self.video = video
    }
}

/// How an export went.
public struct ExportSummary: Sendable, Hashable {
    public struct Failure: Sendable, Hashable {
        public enum Reason: Sendable, Hashable {
            /// The master's volume is not mounted (its name) or the file is gone.
            case offline(volumeName: String)
            case unreadable
            case missingWatermark
            case writeFailed(String)
            /// An HDR export (issue #286, R11): the HDR version could not be
            /// made, or its gain map could not be attached. No file was written.
            case hdrFailed
            /// An HDR export: the original has no gain map that can be used
            /// now (the file changed since its HDR choice was made, say). No
            /// file was written.
            case noUsableGainMap
            /// A video whose stored edits this build can't read: it is not
            /// exported without them (issue #368, design §2).
            case unreadableEdits
            /// A video the encoder could not convert or write, with no reason given.
            case encodingFailed
            /// A video whose added audio file's copy is not in the library
            /// (issue #370): it is not exported without its sound.
            case missingAudioFile
            /// A photo whose look-up table is not in the library (issue #397):
            /// not exported without it. `name` is the one the photo's edits
            /// recorded ("" when they have none).
            case missingLookTable(name: String)
            /// A photo with a step whose kernels can't run on this Mac (issue
            /// #397): not exported without it.
            case kernelUnavailable(step: RenderDegradation.Step)

            /// The reason for a photo an export renderer refused
            /// (`ExportRenderer.Failure.notRenderedAsEdited`).
            public init(_ degradation: RenderDegradation) {
                switch degradation {
                case .missingLookTable(_, let name): self = .missingLookTable(name: name)
                case .kernelUnavailable(let step): self = .kernelUnavailable(step: step)
                // Never refused (`allowsExport`); kept as a reason all the same.
                case .demosaicFallback(let reason): self = .writeFailed(reason)
                }
            }

            /// One of the two HDR failures: the photo can still be exported in
            /// SDR (design §9).
            public var isHDR: Bool { self == .hdrFailed || self == .noUsableGainMap }
        }

        /// The file name, or a copy's name in the library.
        public var fileName: String
        public var reason: Reason
    }

    /// A written file whose stack asked for machine learning noise reduction.
    public struct MachineLearningResult: Sendable, Hashable {
        public var fileName: String
        public var output: URL
        public var outcome: MachineLearningNoiseReduction.Outcome
    }

    public var destination: URL
    /// In completion order.
    public var written: [URL] = []
    /// The files of `written` holding a gain map (issue #286), in completion order.
    public var writtenInHDR: [URL] = []
    /// The written files that asked for machine learning noise reduction, in completion order.
    public var machineLearning: [MachineLearningResult] = []
    public var skippedExisting = 0
    /// Photos given a numbered name because theirs is a library master's
    /// place, which no export takes whatever its policy, or because the file
    /// there has a master's content, which is looked at only when the policy
    /// would replace it (as planned: some may have failed since).
    public var protectedMasters = 0
    public var skippedVideos = 0
    public var failures: [Failure] = []
    public var cancelled = false

    public init(destination: URL) {
        self.destination = destination
    }
}

/// Exports versions to a folder: a few renders at a time, cancellable with the
/// task that runs it.
public struct ExportJob: Sendable {
    public let catalog: Catalog
    public let renderer: ExportRenderer
    /// Full-resolution renders are large (a 60 MP RAW is about 1 GB in the
    /// working format), so only a few run at once.
    public var maxConcurrentRenders: Int
    /// The words of a copy's name, for file names and reports. Plain English
    /// unless the caller has localized ones.
    public var copyNaming: CopyNaming
    /// Where volumes are mounted right now, for placing the masters an export
    /// must not write over (`Catalog.masterFiles(mounted:)`). Tests inject it.
    public var mountedVolumes: @Sendable () -> [VolumeDescriptor] = { VolumeAvailability.mountedVolumes() }
    /// Whether this Mac offers HDR export (`HDRExportRule.isOffered`). Tests inject it.
    public var hdrOffered = HDRExportRule.isOffered
    /// Where a video's look reads its look-up table (issue #369): the photo
    /// renderer's, so a video's table is the one its photos use.
    public var lookTables: LookTableStore?
    /// Where a video's added audio file is read (issue #370): the library's
    /// store. Without one, a video with an added file fails rather than be
    /// written without it.
    public var audioFiles: AudioFileStore?

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "export")

    public init(catalog: Catalog, renderer: ExportRenderer, maxConcurrentRenders: Int = 2,
                copyNaming: CopyNaming = .plain) {
        self.catalog = catalog
        self.renderer = renderer
        self.maxConcurrentRenders = max(1, maxConcurrentRenders)
        self.copyNaming = copyNaming
        lookTables = (renderer.generator.renderer as? AdjustmentRenderer)?.lookTables
    }

    /// The versions with what export needs to know about them, in order.
    /// Unknown ids are left out.
    public func items(for versionIDs: [Int64]) async throws -> [ExportItem] {
        var items: [ExportItem] = []
        for id in versionIDs {
            guard let details = try await catalog.details(forVersion: id) else { continue }
            let image = details.image
            var values = image.descriptiveValues
            values.keywords = try await catalog.keywords(forVersion: id).map(\.name)
            let url = details.volume.url(forRelativePath: image.relativePath)
            items.append(ExportItem(versionID: id, details: details, values: values, sourceURL: url,
                                    isOnline: FileManager.default.fileExists(atPath: url.path),
                                    copyName: copyNaming.copyName(of: details.version, fileName: image.fileName)))
        }
        return items
    }

    /// The names `items` would use in `destination` that are taken there, and
    /// how many of those files are library masters, for asking before an
    /// export starts. Reads the catalog and the folder off the caller's actor.
    public func clashes(for items: [ExportItem], settings: ExportSettings, in destination: URL,
                        date: Date = Date(), video: VideoExportSettings? = nil) async throws -> ExportClashes {
        let masters = try await catalog.masterFiles(mounted: mountedVolumes())
        let exportable = Self.exportable(items, includesVideos: video != nil)
        let contexts = exportable.enumerated().map { $1.templateContext(sequence: $0 + 1, exportDate: date) }
        return try Self.clashes(contexts, settings: settings, in: destination, masters: masters,
                                fileExtensions: Self.fileExtensions(exportable, video: video))
    }

    /// What an export writes: every item, or the photos only.
    static func exportable(_ items: [ExportItem], includesVideos: Bool) -> [ExportItem] {
        includesVideos ? items : items.filter { !$0.isVideo }
    }

    /// Each item's file extension when it isn't the photo format's: a video's.
    static func fileExtensions(_ items: [ExportItem], video: VideoExportSettings?) -> [String?] {
        guard let video else { return [] }
        return items.map { $0.isVideo ? video.format.fileExtension : nil }
    }

    /// The count itself (`ExportNaming.clashes`), unless the task was cancelled
    /// while it was made: a file being read for its content then counts as a
    /// master (`MasterFiles.holdsContent`), so such a count is not an answer.
    static func clashes(_ contexts: [TemplateContext], settings: ExportSettings, in destination: URL,
                        masters: MasterFiles, holdsMasterContent: ((URL) -> Bool)? = nil,
                        fileExtensions: [String?] = [],
                        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) })
        throws -> ExportClashes {
        let clashes = ExportNaming.clashes(contexts, settings: settings, in: destination, masters: masters,
                                           holdsMasterContent: holdsMasterContent, fileExtensions: fileExtensions,
                                           fileExists: fileExists)
        try Task.checkCancellation()
        return clashes
    }

    /// Exports `items` (or the request's versions when nil). Videos are
    /// exported when the request includes them, otherwise counted and
    /// skipped. `progress` gets (done, total) after each item, where done
    /// counts the part of each running video written so far, so it moves
    /// within a long video (design §9).
    public func run(_ request: ExportRequest, items: [ExportItem]? = nil,
                    progress: @escaping @Sendable (Double, Int) -> Void = { _, _ in }) async -> ExportSummary {
        var summary = ExportSummary(destination: request.destination)
        let all: [ExportItem]
        do {
            if let items {
                all = items
            } else {
                all = try await self.items(for: request.versionIDs)
            }
        } catch {
            summary.cancelled = Task.isCancelled
            return summary
        }
        let exportable = Self.exportable(all, includesVideos: request.includesVideos)
        summary.skippedVideos = all.count - exportable.count

        // The masters first: without them nothing is written or made, since a name
        // could be a master's. Those of the destination are taken before it is made:
        // a folder resolves differently once it exists, and the masters' own folders
        // were resolved without it.
        let masters: MasterFiles
        let protected: MasterFiles.Names
        do {
            masters = try await catalog.masterFiles(mounted: mountedVolumes())
            protected = masters.names(in: request.destination)
        } catch {
            // A stopped export reads nothing more; that is not a failure of its photos.
            if Task.isCancelled {
                summary.cancelled = true
            } else {
                summary.failures = exportable.map {
                    .init(fileName: $0.reportName, reason: .writeFailed(error.localizedDescription))
                }
            }
            return summary
        }
        do {
            try FileManager.default.createDirectory(at: request.destination, withIntermediateDirectories: true)
        } catch {
            summary.failures = exportable.map {
                .init(fileName: $0.reportName, reason: .writeFailed(error.localizedDescription))
            }
            return summary
        }
        let contexts = exportable.enumerated().map { $1.templateContext(sequence: $0 + 1, exportDate: request.date) }
        // Files that would be replaced are asked for their content here: a master on a
        // volume the catalog can't place is still a master. A read cut short by Stop
        // counts as one, so nothing is replaced, and nothing starts below.
        let entries = ExportNaming.entries(contexts, settings: request.settings, in: request.destination,
                                           policy: request.policy, protected: protected,
                                           holdsMasterContent: masters.holdsContent(ofFileAt:),
                                           fileExtensions: Self.fileExtensions(exportable,
                                                                               video: request.includesVideos ? request.video : nil))
        let destinations = entries.map(\.destination)
        summary.protectedMasters = entries.count { entry in
            if case .write = entry.destination { entry.isMaster } else { false }
        }
        let total = exportable.count
        var done = 0
        progress(0, total)

        let renderer = self.renderer
        let lookTables = self.lookTables
        let audioFiles = self.audioFiles
        let settings = request.settings
        let video = request.video
        // Include HDR on and available (issue #286, R1, R7); each photo then follows its own choice.
        let writesHDR = HDRExportRule.writesHDR(settings, offered: hdrOffered)
        // Items finished, and the part of each running video written so far by
        // its place in the batch: one lock, so a report never mixes a finished
        // count with a part that count already includes.
        let counts = OSAllocatedUnfairLock(initialState: ExportProgressCounts())
        let report: @Sendable (Int, Double) -> Void = { index, fraction in
            progress(counts.withLock { $0.setting(fraction, at: index) }, total)
        }
        await withTaskGroup(of: (Int, Outcome).self) { group in
            var pending = zip(exportable, destinations).enumerated().makeIterator()
            var running = 0
            func startNext() -> Bool {
                guard !Task.isCancelled, let (index, (item, destination)) = pending.next() else { return false }
                group.addTask {
                    if item.isVideo {
                        let outcome = await Self.exportVideo(item, to: destination, metadata: settings.metadata,
                                                             video: video, lookTables: lookTables,
                                                             audioFiles: audioFiles) { report(index, $0) }
                        return (index, outcome)
                    }
                    return (index, Self.export(item, to: destination, settings: settings, writesHDR: writesHDR,
                                               renderer: renderer))
                }
                running += 1
                return true
            }
            while running < maxConcurrentRenders, startNext() {}
            while let (index, outcome) = await group.next() {
                running -= 1
                let counted = Self.tally(outcome, into: &summary)
                let value = counts.withLock { $0.ending(index, counted: counted) }
                if counted {
                    done += 1
                    progress(value, total)
                }
                _ = startNext()
            }
        }
        summary.cancelled = Task.isCancelled && done < total
        return summary
    }

    /// The progress an export reports (design §9): items finished, plus the
    /// part written of each video still running.
    struct ExportProgressCounts {
        var finished = 0
        var parts: [Int: Double] = [:]

        var value: Double { Double(finished) + parts.values.reduce(0, +) }

        /// A running video at `index` has written `fraction` of itself.
        mutating func setting(_ fraction: Double, at index: Int) -> Double {
            parts[index] = fraction
            return value
        }

        /// The item at `index` ended; `counted`: it counts as done.
        mutating func ending(_ index: Int, counted: Bool) -> Double {
            parts[index] = nil
            if counted { finished += 1 }
            return value
        }
    }

    enum Outcome: Sendable {
        /// `hdr`: the file holds a gain map.
        case written(URL, ExportSummary.MachineLearningResult?, hdr: Bool = false)
        case skipped
        case failed(ExportSummary.Failure)
        /// Stopped while it rendered (a raw LibRaw decodes checks between
        /// its unpack and the GPU work): not done, not failed, nothing written.
        case cancelled
    }

    /// Adds one photo's outcome to the summary; false for one that was
    /// stopped, which does not count as done, so the export reads as stopped
    /// (`summary.cancelled`) and lists no failure for it.
    static func tally(_ outcome: Outcome, into summary: inout ExportSummary) -> Bool {
        switch outcome {
        case .written(let url, let result, let hdr):
            summary.written.append(url)
            if hdr { summary.writtenInHDR.append(url) }
            if let result { summary.machineLearning.append(result) }
        case .skipped: summary.skippedExisting += 1
        case .failed(let failure): summary.failures.append(failure)
        case .cancelled: return false
        }
        return true
    }

    /// The outcome of an export whose render threw `error`, other than the
    /// failures `export` names itself.
    static func outcome(of error: any Error, name: String) -> Outcome {
        if error is CancellationError { return .cancelled }
        log.error("Export of \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        return .failed(.init(fileName: name, reason: .writeFailed(error.localizedDescription)))
    }

    /// One video with its stored edits (issue #368): offline, or edits this
    /// build can't read, fail without writing anything.
    static func exportVideo(_ item: ExportItem, to destination: ExportDestination, metadata: ExportSettings.Metadata,
                            video: VideoExportSettings, lookTables: LookTableStore?, audioFiles: AudioFileStore? = nil,
                            progress: @escaping @Sendable (Double) -> Void) async -> Outcome {
        let name = item.reportName
        guard case .write(let url, let replacing) = destination else { return .skipped }
        guard item.isOnline else { return .failed(.init(fileName: name, reason: .offline(volumeName: item.details.volume.name))) }
        let edits: VideoEdits
        do {
            edits = try VideoEdits(stack: try item.details.version.decodedEditStack())
        } catch {
            return .failed(.init(fileName: name, reason: .unreadableEdits))
        }
        do {
            try await VideoExporter(lookTables: lookTables, audioFiles: audioFiles).export(source: item.sourceURL, edits: edits, values: item.values, settings: video,
                                             metadata: metadata, to: url, replacing: replacing, progress: progress)
            return .written(url, nil)
        } catch VideoExporter.Failure.noVideoTrack {
            return .failed(.init(fileName: name, reason: .unreadable))
        } catch VideoExporter.Failure.failed(let reason) {
            log.error("Export of \(name, privacy: .public) failed: \(reason ?? "", privacy: .public)")
            return .failed(.init(fileName: name, reason: reason.map(ExportSummary.Failure.Reason.writeFailed) ?? .encodingFailed))
        } catch VideoExporter.Failure.missingAudioFile {
            return .failed(.init(fileName: name, reason: .missingAudioFile))
        } catch VideoExporter.Failure.unsupported, VideoExporter.Failure.emptyRange {
            return .failed(.init(fileName: name, reason: .encodingFailed))
        } catch {
            return outcome(of: error, name: name)
        }
    }

    /// `writesHDR`: the export writes HDR (`HDRExportRule.writesHDR`); the
    /// photo is written in HDR when its own choice is on too (R2), and fails
    /// rather than be written in SDR when that can't be done (R11).
    static func export(_ item: ExportItem, to destination: ExportDestination, settings: ExportSettings,
                       writesHDR: Bool, renderer: ExportRenderer) -> Outcome {
        let name = item.reportName
        guard case .write(let url, let replacing) = destination else { return .skipped }
        guard item.isOnline else { return .failed(.init(fileName: name, reason: .offline(volumeName: item.details.volume.name))) }
        do {
            let stack = try item.details.version.decodedEditStack()
            let hdr = writesHDR && stack.hdrChoice
            let machineLearning = try renderer.export(source: item.sourceURL, stack: stack, values: item.values,
                                                      settings: settings, to: url, replacing: replacing, hdr: hdr)
            return .written(url, machineLearning == .notRequested ? nil
                                 : .init(fileName: name, output: url, outcome: machineLearning), hdr: hdr)
        } catch ExportRenderer.Failure.missingWatermark {
            return .failed(.init(fileName: name, reason: .missingWatermark))
        } catch ExportRenderer.Failure.hdrFailed {
            return .failed(.init(fileName: name, reason: .hdrFailed))
        } catch ExportRenderer.Failure.noUsableGainMap {
            return .failed(.init(fileName: name, reason: .noUsableGainMap))
        } catch ExportRenderer.Failure.notRenderedAsEdited(let degradation) {
            return .failed(.init(fileName: name, reason: .init(degradation)))
        } catch PreviewGenerator.Failure.undecodable {
            return .failed(.init(fileName: name, reason: .unreadable))
        } catch is GainMap.ReadFailure {
            // An HDR export reads the original for its gain map first: gone since the check.
            return .failed(.init(fileName: name, reason: .unreadable))
        } catch {
            return outcome(of: error, name: name)
        }
    }
}
