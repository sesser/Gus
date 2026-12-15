import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers
import OSLog
import PhotoCore
import PhotoUI

/// The edits of the video in the loupe (issue #368; video-editing-export
/// design §3 to §6): its trim, read from the catalog with the frame times
/// that points snap to, saved one undo step per change on the model's write
/// chain, and AVKit's trim mode as the window sees it.
///
/// The stored stack is the one source of truth; `edits` (PhotoCore's
/// `VideoEditState`) holds what this build read from it, kept in step with
/// every write (its own, undo, redo, a History entry). The video loupe builds
/// its player from `trim`.
@MainActor
@Observable
final class VideoEditor {
    @ObservationIgnored weak var library: LibraryModel?

    typealias State = VideoEditState.Phase

    private(set) var versionID: Int64?
    /// The stack, trim, frame times and read state of the loupe's video.
    private(set) var edits = VideoEditState()
    var state: State { edits.phase }
    /// The stored trim; nil for the whole clip.
    var trim: VideoTrim? { edits.trim }
    /// Where the clip's frames are; nil until read.
    var frames: VideoFrameTimes? { edits.frames }
    /// The stored look; nil for none (issue #369).
    var look: VideoLook? { edits.look }
    /// The clip is HDR: with a look it shows and exports in SDR (design §10.2).
    var isHDR: Bool { edits.isHDR }
    /// Show Original is on (design §10.4).
    var showsOriginal: Bool { edits.showsOriginal }
    /// What the player shows: the frames as decoded, the look, or the original.
    var picture: VideoLoupePicture { edits.picture }
    /// What the last preset left out of this video (design §10.3).
    var note: VideoLook.Note? { edits.note }
    /// The sound as it plays: the stored one, or a level being dragged
    /// (design §11), which the loupe follows before it is saved.
    var audio: VideoAudio { draggedAudio ?? edits.audio }
    /// The clip has sound of its own.
    var hasSound: Bool { edits.hasSound }
    /// A level while its slider is dragged; nil otherwise.
    private(set) var draggedAudio: VideoAudio?
    /// The videos an added file is being copied and checked for: their
    /// Audio controls wait (video-audio review R7, F6). A set, so one add
    /// ending doesn't clear another's.
    private var addingAudio: Set<Int64> = []
    /// This video's added file is being copied and checked.
    var isAddingAudio: Bool {
        guard let versionID else { return false }
        return addingAudio.contains(versionID)
    }
    /// The added file whose library copy was found missing (video-audio
    /// review F1); nil when it is there or there is none. Looked up when the
    /// stack is read or changes, and after an add.
    private(set) var missingAudioCopy: String?
    /// Bumped when an add put a missing copy back: the loupe rebuilds its
    /// item, since the stored sound (and so the stack) is unchanged.
    private(set) var restoredAudioCopies = 0
    /// AVKit's trim mode is on (design §4): every key and click is AVKit's.
    var isTrimming = false
    /// Bumped to ask the loupe to start trim mode (⌘T, the menu, the inspector).
    private(set) var trimRequest = 0
    /// Bumped when the stored trim changed underneath trim mode (undo, a
    /// History entry): the loupe ends it as Cancel.
    private(set) var trimInterruption = 0
    /// The source time on screen, from the loupe's player.
    @ObservationIgnored var playhead: () -> CMTime? = { nil }
    /// Trim… from the grid: trim mode starts once this video is ready in the loupe.
    @ObservationIgnored private var trimsWhenReady: Int64?
    /// Counts `open` calls: a loupe view closes only the session it opened,
    /// so a view made for the same video before the old one goes keeps it.
    @ObservationIgnored private var session = 0
    /// The stack as last read or saved.
    private var stack: EditStack? { edits.stack }
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var url: URL?

    private nonisolated static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "video")

    // MARK: Opening

    /// The loupe shows `item` (its original at `url`, nil while offline).
    /// Returns the session to pass to `close`.
    @discardableResult
    func open(_ item: CatalogItem, url: URL?) -> Int {
        session += 1
        guard versionID != item.versionID || self.url != url else { return session }
        loading?.cancel()
        versionID = item.versionID
        self.url = url
        isTrimming = false
        guard let url, let library else {
            edits.open(trim: item.videoTrim, reading: false)
            trimsWhenReady = nil
            return session
        }
        edits.open(trim: item.videoTrim, reading: true)
        let catalog = library.catalog
        let id = item.versionID
        loading = Task { [weak self] in
            let read = await Self.read(versionID: id, catalog: catalog, url: url)
            guard !Task.isCancelled, let self, versionID == id else { return }
            switch read {
            case .ready(let stack, let frames, let isHDR, let hasSound):
                // A stack written while this read ran (an Undo pressed as the
                // video opened) is newer than `stack` and stays (C1).
                edits.loaded(stack, frames: frames, isHDR: isHDR, hasSound: hasSound)
                lookUpAudioCopy()
                if trimsWhenReady == id {
                    trimsWhenReady = nil
                    if canBeginTrimming { trimRequest += 1 }
                }
            case .unreadable(let failure):
                edits.loaded(unreadable: failure)
                trimsWhenReady = nil
            case .failed:
                edits.loadFailed()
                trimsWhenReady = nil
            }
        }
        return session
    }

    /// The loupe view that opened `session` no longer shows the video.
    func close(session: Int) {
        guard self.session == session else { return }
        loading?.cancel()
        self.versionID = nil
        url = nil
        edits.close()
        draggedAudio = nil
        missingAudioCopy = nil
        isTrimming = false
        trimsWhenReady = nil
    }

    private enum Read: Sendable {
        case ready(EditStack, VideoFrameTimes, isHDR: Bool, hasSound: Bool)
        case unreadable(EditStack.ReadFailure)
        case failed
    }

    /// The stored stack and the clip's frame times, off the main actor.
    private nonisolated static func read(versionID: Int64, catalog: Catalog, url: URL) async -> Read {
        let stack: EditStack
        do {
            guard let version = try await catalog.version(id: versionID) else { return .failed }
            stack = try version.decodedEditStack()
        } catch {
            return .unreadable(EditStack.ReadFailure(error))
        }
        guard VideoEdits.read(stack) != nil else { return .unreadable(VideoEditState.failure(of: stack)) }
        do {
            let frames = try await VideoFrameTimes.load(url)
            let hasSound = try await VideoSound.hasSound(AVURLAsset(url: url))
            return .ready(stack, frames, isHDR: await VideoFrames.isHDR(url), hasSound: hasSound)
        } catch {
            log.error("Reading a video's frames failed: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    // MARK: State for menus and the inspector

    /// The trim can be changed: the video is read and not in review.
    var canEdit: Bool {
        state == .ready && frames != nil && !(library?.isReviewing ?? true)
    }

    var canBeginTrimming: Bool { canEdit && !isTrimming }
    var canSetPoints: Bool { canEdit && !isTrimming }
    var canResetTrim: Bool { canSetPoints && trim != nil }
    /// The look can be changed (a table applied, the look removed).
    var canChangeLook: Bool { canEdit }
    var canRemoveLook: Bool { canEdit && look != nil }
    /// Show Original / Show Adjustments can act: a look to compare with,
    /// not trimming (design §10.4). Review too: it is a way of looking, not
    /// an edit, as for a photo (owner's ruling on design review N8).
    var canShowOriginal: Bool { state == .ready && frames != nil && !isTrimming && edits.canShowOriginal }

    /// The clip's whole length in seconds, once read.
    var clipSeconds: Double? { frames.map { $0.time($0.end).seconds } }

    /// The trimmed range in seconds (the whole clip without a trim).
    var range: (start: Double, end: Double)? {
        guard let frames else { return nil }
        let end = frames.time(frames.end)
        let range = trim?.range(in: end) ?? CMTimeRange(start: frames.time(frames.start), end: end)
        return (range.start.seconds, range.end.seconds)
    }

    // MARK: Commands

    /// Trim… (⌘T): the loupe starts AVKit's trim mode.
    func beginTrimming() {
        guard canBeginTrimming else { return }
        trimRequest += 1
    }

    /// Trim… on a focused video in the grid: the loupe opens and trims once
    /// `versionID` is ready there (design §4).
    func trimWhenReady(versionID: Int64) {
        if self.versionID == versionID, canBeginTrimming {
            trimsWhenReady = nil
            trimRequest += 1
        } else {
            trimsWhenReady = versionID
        }
    }

    /// I: the in point at the start of the frame on screen.
    func setInPoint() {
        guard canSetPoints, let frames, let time = playhead() else { return }
        save(frames.settingIn(at: time, of: trim), actionName: VideoText.setInPoint)
    }

    /// O: the out point at the end of the frame on screen.
    func setOutPoint() {
        guard canSetPoints, let frames, let time = playhead() else { return }
        save(frames.settingOut(at: time, of: trim), actionName: VideoText.setOutPoint)
    }

    /// Reset Trim: the whole clip again.
    func resetTrim() {
        guard canResetTrim else { return }
        save(nil, actionName: VideoText.resetTrim)
    }

    // MARK: Looks (issue #369, design §10)

    /// Trim mode starts (the loupe, whichever command asked): Show Original ends.
    func trimmingBegins() {
        edits.trimmingBegins()
    }

    /// Show Original / Show Adjustments (`\`, View menu, the Look section).
    func toggleOriginal() {
        guard canShowOriginal else { return }
        edits.setShowsOriginal(!showsOriginal)
    }

    /// The browser's Apply: `table` at full strength becomes the whole look (R7, R10).
    func applyLookTable(_ table: LookTable) {
        guard canChangeLook else { return }
        var changed = edits.stack.flatMap(VideoEdits.read) ?? .none
        changed.look = VideoLook.lookTable(table)
        save(changed, actionName: VideoText.lookTableUndo)
    }

    /// Remove Look on the loupe's video (the Look section, the browser).
    func removeLook() {
        guard canRemoveLook else { return }
        var changed = edits.stack.flatMap(VideoEdits.read) ?? .none
        changed.look = nil
        save(changed, actionName: VideoText.removeLook)
    }

    /// A preset just reached `versionID` (after its write landed): the Look
    /// section says what it left out (design §10.3).
    func noted(_ note: VideoLook.Note?, forVersion versionID: Int64) {
        guard versionID == self.versionID else { return }
        edits.noted(note)
    }

    /// Identifies what `lookTablePreviewBase` gives (the browser's previews).
    var lookTablePreviewKey: String {
        "video-\(versionID ?? 0)-\(trim.map { "\($0.start ?? -1)-\($0.end ?? -1)" } ?? "whole")"
    }

    /// The video's thumbnail frame without its look, for the look-up table
    /// browser's previews (design §10.2).
    func lookTablePreviewBase() async -> DecodedImage? {
        guard state == .ready, let url else { return nil }
        let trim = self.trim
        let image = await Task.detached(priority: .userInitiated) {
            try? await VideoFrames.poster(of: url, longEdge: 720, trim: trim)
        }.value
        return image.map(DecodedImage.init)
    }

    // MARK: Audio (issue #370, design §11)

    /// The sound can be changed: the video is read and not in review.
    var canChangeAudio: Bool { canEdit && !isAddingAudio }
    /// Original Sound can be turned on or off: the clip has sound.
    var canChangeOriginalSound: Bool { canChangeAudio && hasSound }
    var canRemoveAudioFile: Bool { canChangeAudio && edits.audio.added != nil }
    /// The stored added file's copy is missing from the library: the loupe
    /// plays without it and an export of the video fails (video-audio review F1).
    var addedFileIsMissing: Bool {
        guard let missing = missingAudioCopy else { return false }
        return missing == edits.audio.added?.identifier
    }

    /// Looks up whether the stored added file's copy is in the library (a
    /// file-system check, no read).
    private func lookUpAudioCopy() {
        guard let added = edits.audio.added, let store = library?.audioFiles else {
            missingAudioCopy = nil
            return
        }
        let missing = store.url(for: added.identifier) == nil ? added.identifier : nil
        if missing != missingAudioCopy { missingAudioCopy = missing }
    }

    /// Original Sound on or off (the check box, Adjust ▸ Video ▸ Original Sound).
    func setKeepsOriginal(_ on: Bool) {
        guard canChangeOriginalSound else { return }
        var changed = edits.audio
        changed.keepsOriginal = on
        saveAudio(changed, actionName: VideoText.originalSound)
    }

    /// The Original level: followed live while `phase` is `.changing`,
    /// saved as one undo step when it is `.committed` (one per drag).
    func setOriginalVolume(_ percent: Int, phase: EditPhase) {
        guard canChangeOriginalSound else { return }
        var changed = edits.audio
        changed.originalVolume = min(max(percent, 0), 100)
        level(changed, phase: phase, actionName: VideoText.originalVolumeUndo)
    }

    /// The added file's level, as `setOriginalVolume`.
    func setAddedVolume(_ percent: Int, phase: EditPhase) {
        var changed = edits.audio
        guard canChangeAudio, changed.added != nil else { return }
        changed.added?.volume = min(max(percent, 0), 100)
        level(changed, phase: phase, actionName: VideoText.addedVolumeUndo)
    }

    private func level(_ changed: VideoAudio, phase: EditPhase, actionName: String) {
        switch phase {
        case .changing:
            draggedAudio = changed
        case .committed:
            draggedAudio = nil
            saveAudio(changed, actionName: actionName)
        }
    }

    /// Remove (the Audio section), Adjust ▸ Video ▸ Remove Audio File.
    func removeAudioFile() {
        guard canRemoveAudioFile else { return }
        var changed = edits.audio
        changed.added = nil
        saveAudio(changed, actionName: VideoText.removeAudioUndo)
    }

    /// Add Audio File… or Replace…: an open panel as a sheet on the window,
    /// limited to audio files (design §11), then `addAudioFile(at:)`.
    func chooseAudioFile() {
        guard canChangeAudio else { return }
        let replacing = edits.audio.added != nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio]
        panel.prompt = replacing ? VideoText.replacePrompt : VideoText.addPrompt
        Task { [weak self] in
            guard await WindowModal.run(panel), let url = panel.url, let self else { return }
            await addAudioFile(at: url)
        }
    }

    /// Copies `url` into the library, checks it and makes it the video's
    /// added file: one undo step, "Add Audio" or "Replace Audio". A file that
    /// can't be added changes nothing and gets a sheet alert with the reason
    /// (R6). Returns the failure, if any (tests, the debug script).
    @discardableResult
    func addAudioFile(at url: URL, alerts: Bool = true) async -> AudioFileStore.AddFailure? {
        guard canChangeAudio, let versionID, let store = library?.audioFiles else { return nil }
        addingAudio.insert(versionID)
        let videoName = library?.focusedItem.flatMap { $0.versionID == versionID ? PhotoName.display($0) : nil } ?? ""
        let replacingAtStart = edits.audio.added != nil
        let seconds = clipSeconds
        let result: Result<VideoAudio.AddedFile, AudioFileStore.AddFailure>
        do {
            result = .success(try await store.add(url, checkedSeconds: seconds))
        } catch {
            result = .failure(error)
        }
        addingAudio.remove(versionID)
        switch result {
        case .success(let file):
            // The person moved to another video, closed the loupe or entered review meanwhile:
            // the copy is kept, the video is unchanged, and Activity says so (review R8, F7).
            guard self.versionID == versionID, canChangeAudio else {
                library?.report(VideoText.addDropped(file: file.name, video: videoName),
                                action: replacingAtStart ? VideoText.replaceAudioUndo : VideoText.addAudioUndo,
                                warning: true)
                return nil
            }
            let replacing = edits.audio.added != nil
            if missingAudioCopy == file.identifier {
                // The same file again: its copy is back, and the stored sound may not change.
                missingAudioCopy = nil
                restoredAudioCopies += 1
            }
            saveAudio(edits.audio.adding(file),
                      actionName: replacing ? VideoText.replaceAudioUndo : VideoText.addAudioUndo)
            return nil
        case .failure(let failure):
            Self.log.error("An audio file was refused: \(String(describing: failure), privacy: .public)")
            if alerts, failure != .cancelled {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = VideoText.cantAdd(url.lastPathComponent)
                alert.informativeText = VideoText.reason(failure)
                _ = await WindowModal.run(alert)
            }
            return failure
        }
    }

    private func saveAudio(_ audio: VideoAudio, actionName: String) {
        guard let before = stack else { return }
        var changed = VideoEdits.read(before) ?? .none
        changed.audio = audio
        save(changed, actionName: actionName)
    }

    /// AVKit's Cancel, Escape, or trim mode ended under it: nothing is saved.
    func cancelTrimming() {
        isTrimming = false
    }

    /// AVKit's Trim button with its handles at `reverse` and `forward`.
    func finishTrimming(reverse: CMTime, forward: CMTime) {
        isTrimming = false
        guard canEdit, let frames else { return }
        save(frames.trim(reverse: reverse, forward: forward), actionName: VideoText.trim)
    }

    /// Announces what I, O and Reset left (design §14).
    private func announce() {
        guard let range else { return }
        let duration = VideoText.time(range.end - range.start)
        AccessibilityText.announce(VideoText.pointsAnnouncement(inPoint: VideoText.time(range.start),
                                                                duration: duration))
    }

    // MARK: Saving

    /// Saves `newTrim` as one undo step named `actionName`; nothing when it
    /// is the stored trim (a press that changes nothing makes no step).
    private func save(_ newTrim: VideoTrim?, actionName: String) {
        guard let before = stack, newTrim != trim else { return }
        var changed = VideoEdits.read(before) ?? .none
        changed.trim = newTrim
        save(changed, actionName: actionName)
        announce()
    }

    /// Saves `changed` as one undo step; nothing when it is what is stored.
    private func save(_ changed: VideoEdits, actionName: String) {
        guard let versionID, let before = stack, VideoEdits.read(before) != changed else { return }
        library?.applyVideoStack(changed.editStack, toVersion: versionID, undoingTo: before, actionName: actionName)
    }

    /// A stack written for `versionID` (this editor's save, its undo or
    /// redo, a History entry): the loupe follows it, and trim mode ends as
    /// Cancel when the trim changed under it.
    func catalogChanged(_ stack: EditStack, forVersion versionID: Int64) {
        guard versionID == self.versionID, state == .ready || state == .loading else { return }
        adopt(stack)
        lookUpAudioCopy()
    }

    /// The video's stack as the catalog holds it, read after a save failed
    /// (issue #399): the loupe showed an unsaved change at once
    /// (`applyVideoStack`), so it goes back to the catalog's, as after a
    /// write by something else. A stack this build can't read turns editing
    /// off, as when the video was opened.
    func restoreSaved(_ stored: Result<EditStack, any Error>, forVersion versionID: Int64) {
        guard versionID == self.versionID, state == .ready else { return }
        switch stored {
        case .success(let saved):
            // Nothing changes when the loupe already shows it (trim mode included).
            adopt(saved)
            lookUpAudioCopy()
        case .failure(let error):
            if isTrimming {
                isTrimming = false
                trimInterruption += 1
            }
            edits.storedStackUnreadable(EditStack.ReadFailure(error))
        }
    }

    /// Only a trim changed underneath ends trim mode (design §4); a look
    /// applied meanwhile shows in it (§10.4).
    private func adopt(_ stack: EditStack) {
        if edits.adoptEndsTrimming(stack), isTrimming {
            isTrimming = false
            trimInterruption += 1
        }
    }

    /// Reverting to a History entry: one undo step, as for photos.
    func revert(toHistoryEntry entry: EditHistoryEntry, ofVersion versionID: Int64) {
        guard canSetPoints, versionID == self.versionID, let library, let current = stack else { return }
        let catalog = library.catalog
        Task { [weak self] in
            let snapshot: EditStack?
            do {
                snapshot = try await catalog.editHistoryStack(entryID: entry.id, forVersion: versionID)
            } catch {
                let message = String(localized: "Its saved state can't be read. The video is unchanged.",
                                     comment: "Activity, after choosing a History entry of a video whose saved state is damaged or from a newer version")
                self?.library?.report(message, action: HistoryText.revert(toLabel: entry.label), warning: true)
                return
            }
            guard let stack = snapshot, let self, canSetPoints, self.versionID == versionID,
                  VideoEdits.read(stack) != nil, !stack.hasSameContent(as: current) else { return }
            library.applyVideoStack(stack, toVersion: versionID, undoingTo: current,
                                    actionName: HistoryText.revert(toLabel: entry.label))
            AccessibilityText.announce(String(localized: "Reverted to \(entry.label)"))
        }
    }

    /// The stack this editor last read or saved for its video (tests, debug script).
    var storedStack: EditStack? { stack }

    /// Shown at once, before the write lands: the loupe rebuilds its player
    /// from it (a video has no preview render to wait for).
    func show(_ stack: EditStack, forVersion versionID: Int64) {
        guard versionID == self.versionID, state == .ready else { return }
        adopt(stack)
    }
}

extension LibraryModel {
    /// Adjust ▸ Video ▸ Trim… (⌘T): trim mode in the video loupe; from the
    /// grid, the focused video opens in the loupe and trims (design §4).
    func trimVideo() {
        if mode == .loupe {
            video.beginTrimming()
            return
        }
        guard let index = focusIndex, items.indices.contains(index), items[index].isVideo,
              !isOffline(items[index]), !isReviewing else { return }
        let versionID = items[index].versionID
        openLoupe(at: index)
        video.trimWhenReady(versionID: versionID)
    }

    /// Adjust ▸ Video ▸ Remove Look (design §10.2) can act: the loupe's video
    /// has a look it can remove, or in the grid a targeted video has a look
    /// (offline ones too: the write needs no original, as for presets).
    var canRemoveLookFromTargets: Bool {
        if mode == .loupe { return focusedItem?.isVideo == true && video.canRemoveLook }
        return actionTargets.contains { items[$0].isVideo && items[$0].videoHasLook }
    }

    /// Adjust ▸ Video ▸ Remove Look: every targeted video's look, one undo step.
    func removeLookFromTargets() {
        if mode == .loupe {
            video.removeLook()
            return
        }
        let ids = actionTargets.map { items[$0] }.filter { $0.isVideo && $0.videoHasLook }.map(\.versionID)
        guard !ids.isEmpty else { return }
        changeAdjustments(ofVersions: [], actionName: VideoText.removeLook,
                          videos: VideoStackChange(ids: ids, transform: VideoLook.removing(from:))) { _, values in values }
    }

    /// Writes `stack` for a video as one undo step named `actionName`, with
    /// `previous` for its undo. The loupe shows it at once; the grid, the
    /// History list and the poster once the write has landed.
    func applyVideoStack(_ stack: EditStack, toVersion versionID: Int64, undoingTo previous: EditStack,
                         actionName: String, isUndo: Bool? = nil) {
        let catalog = self.catalog
        let label = HistoryText.label(actionName, undoing: isUndo == true, redoing: isUndo == false)
        video.show(stack, forVersion: versionID)
        persist { [weak self] in
            try await catalog.setEditStack(stack, forVersion: versionID, historyLabel: label)
            self?.historyChanged()
            self?.showSavedEditStack(stack, forVersion: versionID)
            self?.video.catalogChanged(stack, forVersion: versionID)
        }
        undoManager.registerUndo(withTarget: self) { model in
            model.applyVideoStack(previous, toVersion: versionID, undoingTo: stack, actionName: actionName,
                                  isUndo: isUndo.map { !$0 } ?? true)
        }
        undoManager.setActionName(actionName)
    }
}
