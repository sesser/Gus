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

    public init(versionIDs: [Int64], settings: ExportSettings, destination: URL,
                policy: ExportConflictPolicy = .keepBoth, date: Date = Date()) {
        self.versionIDs = versionIDs
        self.settings = settings
        self.destination = destination
        self.policy = policy
        self.date = date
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

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "export")

    public init(catalog: Catalog, renderer: ExportRenderer, maxConcurrentRenders: Int = 2,
                copyNaming: CopyNaming = .plain) {
        self.catalog = catalog
        self.renderer = renderer
        self.maxConcurrentRenders = max(1, maxConcurrentRenders)
        self.copyNaming = copyNaming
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
                        date: Date = Date()) async throws -> ExportClashes {
        let masters = try await catalog.masterFiles(mounted: mountedVolumes())
        let contexts = items.filter { !$0.isVideo }.enumerated()
            .map { $1.templateContext(sequence: $0 + 1, exportDate: date) }
        return try Self.clashes(contexts, settings: settings, in: destination, masters: masters)
    }

    /// The count itself (`ExportNaming.clashes`), unless the task was cancelled
    /// while it was made: a file being read for its content then counts as a
    /// master (`MasterFiles.holdsContent`), so such a count is not an answer.
    static func clashes(_ contexts: [TemplateContext], settings: ExportSettings, in destination: URL,
                        masters: MasterFiles, holdsMasterContent: ((URL) -> Bool)? = nil,
                        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) })
        throws -> ExportClashes {
        let clashes = ExportNaming.clashes(contexts, settings: settings, in: destination, masters: masters,
                                           holdsMasterContent: holdsMasterContent, fileExists: fileExists)
        try Task.checkCancellation()
        return clashes
    }

    /// Exports `items` (or the request's versions when nil). Videos are
    /// counted and skipped. `progress` gets (done, total) after each image.
    public func run(_ request: ExportRequest, items: [ExportItem]? = nil,
                    progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async -> ExportSummary {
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
        let exportable = all.filter { !$0.isVideo }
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
                                           holdsMasterContent: masters.holdsContent(ofFileAt:))
        let destinations = entries.map(\.destination)
        summary.protectedMasters = entries.count { entry in
            if case .write = entry.destination { entry.isMaster } else { false }
        }
        let total = exportable.count
        var done = 0
        progress(0, total)

        let renderer = self.renderer
        let settings = request.settings
        // Include HDR on and available (issue #286, R1, R7); each photo then follows its own choice.
        let writesHDR = HDRExportRule.writesHDR(settings, offered: hdrOffered)
        await withTaskGroup(of: Outcome.self) { group in
            var pending = zip(exportable, destinations).makeIterator()
            var running = 0
            func startNext() -> Bool {
                guard !Task.isCancelled, let (item, destination) = pending.next() else { return false }
                group.addTask {
                    Self.export(item, to: destination, settings: settings, writesHDR: writesHDR, renderer: renderer)
                }
                running += 1
                return true
            }
            while running < maxConcurrentRenders, startNext() {}
            while let outcome = await group.next() {
                running -= 1
                if Self.tally(outcome, into: &summary) {
                    done += 1
                    progress(done, total)
                }
                _ = startNext()
            }
        }
        summary.cancelled = Task.isCancelled && done < total
        return summary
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
