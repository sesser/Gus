import AppKit
import os
import PhotoCore
import SwiftUI

/// The export window's state and the export running behind it: what is being
/// exported, the settings (remembered between exports, and saved as presets),
/// and the progress of the export once it starts.
@MainActor
@Observable
final class ExportModel {
    @ObservationIgnored weak var library: LibraryModel?
    @ObservationIgnored private let defaults: UserDefaults

    enum Keys {
        static let settings = "export.settings"
        static let destination = "export.destination"
        static let revealsInFinder = "export.revealsInFinder"
    }

    /// What the frozen targets are (issue #368, design §8): the sheet's
    /// title, sections and every message follow it.
    enum Content: Equatable {
        case photos, videos, items
    }

    /// The settings and what the form shows beside them (shared with the
    /// Publish sheet's File Settings page, issue #28 design §3.6).
    let editor: ExportSettingsEditor

    var settings: ExportSettings {
        get { editor.settings }
        set { editor.settings = newValue }
    }

    var destination: URL {
        didSet { defaults.set(destination.path, forKey: Keys.destination) }
    }

    var revealsInFinder: Bool {
        didSet { defaults.set(revealsInFinder, forKey: Keys.revealsInFinder) }
    }

    /// The Video section's choices (issue #368, design §8), remembered on
    /// their own: export presets are photo settings.
    var video: VideoExportSettings {
        didSet {
            video.remember(in: defaults)
            editor.videoExtension = video.format.fileExtension
        }
    }

    /// The versions the window exports (pairs resolved to their RAW), photos
    /// and videos in selection order.
    private(set) var versionIDs: [Int64] = []
    private(set) var photoCount = 0
    private(set) var videoCount = 0
    /// Photos being exported whose HDR choice is on (issue #282, R13; #286, R10), known when the sheet opens.
    private(set) var hdrPhotos = 0
    /// Videos being exported that are HDR (R23); nil until their files have been read.
    private(set) var hdrVideos: Int?
    @ObservationIgnored private var hdrVideoTask: Task<Void, Never>?

    var content: Content {
        if videoCount == 0 { return .photos }
        return photoCount == 0 ? .videos : .items
    }
    var previewImage: CGImage? { editor.previewImage }
    var watermarkImage: CGImage? { editor.watermarkImage }
    var example: String? { editor.example }
    var exampleContext: TemplateContext? { editor.exampleContext }

    private(set) var presets: [ExportPreset] = []
    /// The preset the settings were last loaded from or saved as.
    var presetID: Int64?

    /// Names already taken in the destination, waiting for the person to say
    /// what to do with them.
    struct Conflict: Identifiable {
        let id = UUID()
        let count: Int
        /// Those of `count` that are originals in the library: never replaced.
        let masters: Int
        let items: [ExportItem]
    }

    var conflict: Conflict?
    /// Why the export cannot start, shown next to the part of the sheet it
    /// concerns (form conventions, section 8 of docs/UI_REDESIGN.md).
    var issue: Issue?

    struct Issue: Equatable {
        enum Place: Equatable { case general, destination, preset, watermark }
        let place: Place
        let text: String
    }

    /// Items written so far (a running video counts its written part) of the total.
    private(set) var progress: (done: Double, total: Int)? {
        didSet { if (oldValue == nil) != (progress == nil) { progressStarted = progress == nil ? nil : Date() } }
    }
    /// When the running export started (File ▸ Stop names the newest job).
    private(set) var progressStarted: Date?
    var isExporting: Bool { progress != nil }
    private(set) var lastSummary: ExportSummary?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Export pressed: the photos being read and the files in the way counted.
    @ObservationIgnored private var requests = ExportRequestGate()
    @ObservationIgnored private var requestTask: Task<Bool, Never>?
    /// A request is reading or counting (debug script; not observed).
    var isRequesting: Bool { requests.isPending }

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "export")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        editor = ExportSettingsEditor(settings: defaults.string(forKey: Keys.settings)
            .flatMap { try? ExportSettings.decode(from: $0) } ?? ExportSettings())
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        destination = defaults.string(forKey: Keys.destination).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? pictures.appending(path: String(localized: "Exports"), directoryHint: .isDirectory)
        revealsInFinder = defaults.object(forKey: Keys.revealsInFinder) as? Bool ?? true
        video = VideoExportSettings.remembered(in: defaults)
        editor.videoExtension = video.format.fileExtension
        editor.onChange = { settings in
            if let json = try? settings.jsonString() { defaults.set(json, forKey: Keys.settings) }
        }
        // The shared form's Choose Image… comes here, so a good pick clears
        // Export's issue as it did before the form was shared (code review C3).
        editor.onWatermarkPicked = { [weak self] url in self?.useWatermark(at: url) }
    }

    var watermarks: WatermarkStore? { editor.watermarks }

    /// Makes HDR photos of later exports fail (the debug script's `export
    /// hdrfail`, issue #286 design §13.2); nil in normal use.
    @ObservationIgnored var hdrFault: ExportRenderer.HDRFault?

    private var job: ExportJob? {
        guard let library else { return nil }
        var job = ExportJob(catalog: library.catalog,
                            renderer: ExportRenderer(generator: library.previews.generator, watermarks: watermarks,
                                                     hdrFault: hdrFault),
                            copyNaming: PhotoName.naming)
        job.audioFiles = library.audioFiles
        return job
    }

    /// The header's line about HDR (issue #286, design §5.1), from the
    /// frozen photos and the current settings.
    var hdrNotice: HDRExportNotice {
        HDRExportNotice(settings: settings, photos: photoCount, hdrPhotos: hdrPhotos)
    }

    // MARK: Opening

    /// Takes the library's action targets and asks for the window.
    func begin() {
        guard let library else { return }
        cancelRequest()
        let targets = library.actionTargets.map { library.items[$0] }
        let resolved = ExportTargets.resolveIncludingVideos(targets)
        versionIDs = resolved.versionIDs
        photoCount = resolved.photos
        videoCount = resolved.videos
        hdrPhotos = ExportTargets.hdrCount(targets)
        readHDRVideos(targets.filter(\.isVideo).compactMap { library.sourceURL(for: $0) })
        issue = nil
        conflict = nil
        editor.library = library
        // The first photo shows the watermark; with videos only, the first video names the example.
        let first = targets.first { !$0.isVideo } ?? targets.first
        editor.show(first: first, versionID: first.flatMap { item in
            resolved.versionIDs.first { $0 == item.versionID || $0 == item.partnerVersionID }
        })
        Task {
            await refreshPresets()
            editor.updateExample()
        }
        library.showsExportSheet = true
    }

    /// Counts the HDR videos from their files, off the main actor; the
    /// header's line appears once they are read (design §8).
    private func readHDRVideos(_ urls: [URL]) {
        hdrVideoTask?.cancel()
        hdrVideos = urls.isEmpty ? 0 : nil
        guard !urls.isEmpty else { return }
        hdrVideoTask = Task {
            var count = 0
            for url in urls {
                if Task.isCancelled { return }
                if await VideoFrames.isHDR(url) { count += 1 }
            }
            guard !Task.isCancelled else { return }
            hdrVideos = count
        }
    }

    // MARK: Choosing files

    /// Choose Folder…, as a sheet on the export sheet's window.
    func chooseDestination(in window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = destination
        panel.prompt = String(localized: "Choose Folder", comment: "Open panel button")
        panel.message = String(localized: "Choose the folder to export to.", comment: "Export window: folder panel message")
        Self.run(panel, in: window) { [weak self] url in self?.destination = url }
    }

    /// Choose Image… for the watermark.
    func chooseWatermark(in window: NSWindow?) {
        editor.chooseWatermark(in: window)
    }

    /// Attached to `window` when there is one (window-modal), else app-modal.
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

    /// Copies the PNG into the library and draws it with the current placement.
    func useWatermark(at url: URL) {
        if editor.useWatermark(at: url) {
            issue = nil
        } else if let text = editor.watermarkIssue {
            editor.watermarkIssue = nil
            issue = Issue(place: .watermark, text: text)
        }
    }

    // MARK: Presets

    func refreshPresets() async {
        guard let library else { return }
        do {
            presets = try await library.catalog.exportPresets()
        } catch {
            Self.log.error("Loading export presets failed: \(error.localizedDescription, privacy: .public)")
        }
        if let presetID, !presets.contains(where: { $0.id == presetID }) { self.presetID = nil }
    }

    func applyPreset(id: Int64?) {
        presetID = id
        guard let id, let preset = presets.first(where: { $0.id == id }) else { return }
        settings = preset.settings
    }

    /// The selected preset, when the settings no longer match it.
    var modifiedPreset: ExportPreset? {
        guard let preset = presets.first(where: { $0.id == presetID }), preset.settings != settings else { return nil }
        return preset
    }

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library, !trimmed.isEmpty else { return }
        let existing = presets.first { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
        var preset = existing ?? ExportPreset(name: trimmed, settings: settings)
        preset.settings = settings
        let catalog = library.catalog
        Task {
            do {
                let saved = try await catalog.saveExportPreset(preset)
                await refreshPresets()
                presetID = saved.id
            } catch {
                issue = Issue(place: .preset, text: String(localized: "Could not save the preset: \(error.localizedDescription)"))
            }
        }
    }

    func updateSelectedPreset() {
        guard let preset = modifiedPreset else { return }
        savePreset(named: preset.name)
    }

    func deleteSelectedPreset() {
        guard let library, let id = presetID else { return }
        let catalog = library.catalog
        Task {
            try? await catalog.deleteExportPreset(id: id)
            presetID = nil
            await refreshPresets()
        }
    }

    // MARK: Exporting

    /// Starts the export, or asks first when names are taken. Returns true
    /// when the export started (the window can close). Refused while another
    /// request reads or an export runs (a second Return); `cancelRequest`
    /// stops it, and then it neither asks nor starts (issue #163).
    func requestExport() async -> Bool {
        guard let job, let request = requests.begin(isExporting: isExporting) else { return false }
        let check = Task { await self.check(request, job: job) }
        requestTask = check
        return await check.value
    }

    /// Stops the request still reading the photos or counting the files in
    /// the way, when the sheet closes or opens again: its alert never shows
    /// and its export never starts.
    func cancelRequest() {
        requestTask?.cancel()
        requestTask = nil
        requests.cancel()
    }

    private enum Answer {
        case issue(Issue)
        case conflict(Conflict)
        case start([ExportItem])
    }

    private func check(_ request: ExportRequestGate.Request, job: ExportJob) async -> Bool {
        let answer = await answer(job)
        // Cancelled while it read: the sheet that asked is gone.
        guard requests.end(request) else { return false }
        requestTask = nil
        switch answer {
        case .issue(let issue):
            self.issue = issue
            return false
        case .conflict(let conflict):
            self.conflict = conflict
            return false
        case .start(let items):
            start(items: items, policy: .keepBoth)
            return true
        }
    }

    private func answer(_ job: ExportJob) async -> Answer {
        guard !versionIDs.isEmpty else {
            return .issue(Issue(place: .general, text: String(localized: "There is nothing to export.")))
        }
        // The videos-only sheet has no Watermark section to show it in (review F1).
        if let text = editor.settingsIssue(exportsPhotos: photoCount > 0) {
            return .issue(Issue(place: .watermark, text: text))
        }
        let items: [ExportItem]
        let clashes: ExportClashes
        do {
            items = try await job.items(for: versionIDs)
            clashes = try await job.clashes(for: items, settings: settings, in: destination, video: video)
        } catch {
            return .issue(Issue(place: .general, text: Self.unreadableMessage(content, error.localizedDescription)))
        }
        if clashes.existing > 0 {
            return .conflict(Conflict(count: clashes.existing, masters: clashes.masters, items: items))
        }
        return .start(items)
    }

    /// The existing-files alert's message for `count` files in the way,
    /// `masters` of them originals in the library: what Keep Both does, or,
    /// when there are originals, what happens to the photos whose names are
    /// theirs. The messages with originals say what happens and compare no
    /// buttons (owner, sign-off P1; review.md R1 before that).
    /// `ExportClashes.originals` picks the case; `content` says photos,
    /// videos or items (issue #368, design §17.7).
    static func conflictMessage(count: Int, masters: Int, content: Content) -> String {
        switch ExportClashes(existing: count, masters: masters).originals {
        case .none:
            String(localized: "Keep Both writes the new files under numbered names.",
                   comment: "Export window: existing files alert message")
        case .some(let masters):
            switch content {
            case .photos:
                String(localized: "\(masters) of them are originals in the library. Originals are never replaced, so those photos are written under numbered names.",
                       comment: "Export window: existing files alert message when some of the files are originals; how many")
            case .videos:
                String(localized: "\(masters) of them are originals in the library. Originals are never replaced, so those videos are written under numbered names.",
                       comment: "Export window: existing files alert message when some of the files are originals, exporting videos; how many")
            case .items:
                String(localized: "\(masters) of them are originals in the library. Originals are never replaced, so those items are written under numbered names.",
                       comment: "Export window: existing files alert message when some of the files are originals, exporting photos and videos; how many")
            }
        case .theOnlyFile:
            String(localized: "It is an original in the library. Originals are never replaced, so the new file is written under a numbered name.",
                   comment: "Export window: existing files alert message when the one file is an original")
        case .all:
            String(localized: "They are all originals in the library. Originals are never replaced, so the new files are written under numbered names.",
                   comment: "Export window: existing files alert message when every file is an original")
        }
    }

    /// Runs the export the window asked about with `policy` for taken names.
    func resolveConflict(_ policy: ExportConflictPolicy) {
        guard let conflict else { return }
        self.conflict = nil
        start(items: conflict.items, policy: policy)
    }

    private func start(items: [ExportItem], policy: ExportConflictPolicy) {
        guard let job, library != nil else { return }
        let request = ExportRequest(versionIDs: versionIDs, settings: settings, destination: destination, policy: policy,
                                    includesVideos: true, video: video)
        let reveals = revealsInFinder
        let content = self.content
        progress = (0, items.count)
        task = Task {
            let summary = await job.run(request, items: items) { done, total in
                Task { @MainActor in
                    guard self.progress != nil else { return }
                    self.progress = (max(done, self.progress?.done ?? 0), total)
                }
            }
            finish(summary, content: content, reveals: reveals)
        }
    }

    func cancel() {
        task?.cancel()
    }

    /// Reports in Activity only, never an alert: the sheet has closed
    /// (design.md I3, owner ruling D2). Files skipped by choice are an
    /// information row; the export's own row follows, a warning listing the
    /// files that failed when any did.
    private func finish(_ summary: ExportSummary, content: Content, reveals: Bool) {
        progress = nil
        task = nil
        lastSummary = summary
        let action = ActivityTitle.exportTo(summary.destination.lastPathComponent)
        let report = ExportActivityReport(summary)
        if let skipped = report.skippedByChoice {
            library?.report(Self.skippedMessage(skipped, content), action: action)
        }
        // Information, one row per reason, before the export's own (ml-denoise design §7).
        for row in report.machineLearningNotApplied {
            library?.report(MachineLearningText.exportedWithout(row.reason, count: row.count), action: action)
        }
        let finished = Self.finishedMessage(summary, content)
        library?.report(Self.detail(finished, report), action: action, warning: report.isWarning, announcing: finished)
        if reveals, !summary.written.isEmpty, !summary.cancelled {
            NSWorkspace.shared.activateFileViewerSelecting(summary.written)
        }
    }

    static func skippedMessage(_ count: Int, _ content: Content = .photos) -> String {
        switch content {
        case .photos:
            String(localized: "\(count) photos were skipped because their files already exist.",
                   comment: "Activity: an export skipped photos whose names were taken, as the person chose")
        case .videos:
            String(localized: "\(count) videos were skipped because their files already exist.",
                   comment: "Activity: an export skipped videos whose names were taken, as the person chose")
        case .items:
            String(localized: "\(count) items were skipped because their files already exist.",
                   comment: "Activity: an export of photos and videos skipped some whose names were taken, as the person chose")
        }
    }

    static func unreadableMessage(_ content: Content, _ reason: String) -> String {
        switch content {
        case .photos: String(localized: "Could not read the photos to export: \(reason)")
        case .videos: String(localized: "Could not read the videos to export: \(reason)")
        case .items: String(localized: "Could not read the items to export: \(reason)")
        }
    }

    /// The finished sentence, then one line per listed failure and "And N more.".
    static func detail(_ finished: String, _ report: ExportActivityReport) -> String {
        var lines = [finished] + report.listedFailures.map(text)
        if report.unlistedFailureCount > 0 {
            lines.append(String(localized: "And \(report.unlistedFailureCount) more.",
                                comment: "Activity: failures past the listed ones"))
        }
        // Once, after the failures, when one failed in HDR (issue #286, design §9).
        if report.suggestsSDR { lines.append(HDRText.exportSDRAdvice) }
        return lines.joined(separator: "\n")
    }

    /// The Activity row's message when an export ends (section 1 of
    /// docs/UI_REDESIGN.md): "Exported 24 photos." or "Exported 22 of 24
    /// photos. 2 could not be written."; "videos" when all are videos,
    /// "items" when mixed (issue #368, design §9).
    static func finishedMessage(_ summary: ExportSummary, _ content: Content = .photos) -> String {
        let written = summary.written.count
        let failed = summary.failures.count
        let total = written + failed
        if summary.cancelled {
            return switch content {
            case .photos: String(localized: "Export stopped after \(written) photos.")
            case .videos: String(localized: "Export stopped after \(written) videos.")
            case .items: String(localized: "Export stopped after \(written) items.")
            }
        }
        if failed == 0 {
            return switch content {
            case .photos: String(localized: "Exported \(written) photos.", comment: "Activity: an export finished")
            case .videos: String(localized: "Exported \(written) videos.", comment: "Activity: an export of videos finished")
            case .items: String(localized: "Exported \(written) items.", comment: "Activity: an export of photos and videos finished")
            }
        }
        if written == 0 {
            // Plurals follow the first number only, so "0 of 1 photos" is avoided.
            return switch content {
            case .photos: String(localized: "\(failed) photos could not be written.", comment: "Activity: an export wrote nothing")
            case .videos: String(localized: "\(failed) videos could not be written.", comment: "Activity: an export of videos wrote nothing")
            case .items: String(localized: "\(failed) items could not be written.", comment: "Activity: an export of photos and videos wrote nothing")
            }
        }
        return switch content {
        case .photos:
            String(localized: "Exported \(written) of \(total) photos. \(failed) could not be written.",
                   comment: "Activity: an export finished with failures")
        case .videos:
            String(localized: "Exported \(written) of \(total) videos. \(failed) could not be written.",
                   comment: "Activity: an export of videos finished with failures")
        case .items:
            String(localized: "Exported \(written) of \(total) items. \(failed) could not be written.",
                   comment: "Activity: an export of photos and videos finished with failures")
        }
    }

    /// Activity's detail line while an export runs: "3 of 24" for photos,
    /// "video 2 of 3" or "item 2 of 5" with videos (design §9).
    var progressDetail: String? {
        guard let progress else { return nil }
        let position = min(Int(progress.done) + 1, progress.total)
        return switch content {
        case .photos: String(localized: "\(Int(progress.done)) of \(progress.total)")
        case .videos: String(localized: "video \(position) of \(progress.total)", comment: "Activity: which video an export is writing")
        case .items: String(localized: "item \(position) of \(progress.total)", comment: "Activity: which photo or video an export is writing")
        }
    }

    /// The header's line about HDR videos (R23), once their files are read.
    var hdrVideoNotice: String? {
        guard let count = hdrVideos, count > 0 else { return nil }
        if count == 1, videoCount == 1 {
            return String(localized: "This video is HDR. It is exported in standard dynamic range (SDR).")
        }
        return String(localized: "\(count) videos are HDR. They are exported in standard dynamic range (SDR).")
    }

    static func text(_ failure: ExportSummary.Failure) -> String {
        let name = failure.fileName
        switch failure.reason {
        case .offline(let volume):
            return String(localized: "\(name): the volume “\(volume)” is not connected.")
        case .unreadable:
            return String(localized: "\(name): the original could not be read.")
        case .missingWatermark:
            return String(localized: "\(name): the watermark image is missing.")
        case .writeFailed(let reason):
            return String(localized: "\(name): \(reason)")
        case .hdrFailed:
            return HDRText.exportFailed(name)
        case .noUsableGainMap:
            return HDRText.exportNoGainMap(name)
        case .unreadableEdits:
            return String(localized: "\(name): its saved edits can't be read by this version of \(AppBranding.displayName).",
                          comment: "Activity: a video whose edits are from a newer version or damaged was not exported")
        case .encodingFailed:
            return String(localized: "\(name): the video could not be converted.",
                          comment: "Activity: the encoder failed on a video with no reason given")
        case .missingAudioFile:
            return String(localized: "\(name): its added audio file is missing from the library.",
                          comment: "Activity: a video whose added audio file's library copy is gone was not exported")
        case .missingLookTable(let table) where table.isEmpty:
            return String(localized: "\(name): its look-up table is missing from the library. Import it again, or choose another table.",
                          comment: "Activity: a photo whose look-up table's library copy is gone was not exported (issue #397)")
        case .missingLookTable(let table):
            return String(localized: "\(name): its look-up table “\(table)” is missing from the library. Import it again, or choose another table.",
                          comment: "Activity: a photo whose look-up table's library copy is gone was not exported; file name, table name (issue #397)")
        case .kernelUnavailable(let step):
            return String(localized: "\(name): \(AdjustText.stepName(step)) could not be set up on this Mac. Turn it off to export the photo without it.",
                          comment: "Activity: a photo with a step this Mac could not set up was not exported; file name, the step (lens correction or a group title) (issue #397)")
        }
    }
}
