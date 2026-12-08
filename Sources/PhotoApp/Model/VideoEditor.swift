import AVFoundation
import Observation
import OSLog
import PhotoCore
import PhotoUI

/// The edits of the video in the loupe (issue #368; video-editing-export
/// design §3 to §6): its trim, read from the catalog with the frame times
/// that points snap to, saved one undo step per change on the model's write
/// chain, and AVKit's trim mode as the window sees it.
///
/// The stored stack is the one source of truth; `trim` is what this build
/// read from it, kept in step with every write (its own, undo, redo, a
/// History entry). The video loupe builds its player from `trim`.
@MainActor
@Observable
final class VideoEditor {
    @ObservationIgnored weak var library: LibraryModel?

    enum State: Equatable {
        /// No video in the loupe.
        case idle
        case loading
        case ready
        /// The original's volume is not connected.
        case offline
        /// The stored edits can't be read by this build: nothing is written,
        /// the loupe plays the whole original.
        case unreadable(EditStack.ReadFailure)
    }

    private(set) var versionID: Int64?
    private(set) var state: State = .idle
    /// The stored trim; nil for the whole clip.
    private(set) var trim: VideoTrim?
    /// Where the clip's frames are; nil until read.
    private(set) var frames: VideoFrameTimes?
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
    @ObservationIgnored private var stack: EditStack?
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
        trim = item.videoTrim
        frames = nil
        stack = nil
        isTrimming = false
        guard let url, let library else {
            state = .offline
            trimsWhenReady = nil
            return session
        }
        state = .loading
        let catalog = library.catalog
        let id = item.versionID
        loading = Task { [weak self] in
            let read = await Self.read(versionID: id, catalog: catalog, url: url)
            guard !Task.isCancelled, let self, versionID == id else { return }
            switch read {
            case .ready(let stack, let edits, let frames):
                self.stack = stack
                trim = edits.trim
                self.frames = frames
                state = .ready
                if trimsWhenReady == id {
                    trimsWhenReady = nil
                    if canBeginTrimming { trimRequest += 1 }
                }
            case .unreadable(let failure):
                trim = nil
                state = .unreadable(failure)
                trimsWhenReady = nil
            case .failed:
                state = .offline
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
        state = .idle
        trim = nil
        frames = nil
        stack = nil
        isTrimming = false
        trimsWhenReady = nil
    }

    private enum Read: Sendable {
        case ready(EditStack, VideoEdits, VideoFrameTimes)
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
        guard let edits = VideoEdits.read(stack) else { return .unreadable(Self.failure(of: stack)) }
        do {
            return .ready(stack, edits, try await VideoFrameTimes.load(url))
        } catch {
            log.error("Reading a video's frames failed: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    /// Why this build can't read a video stack that decodes: an operation
    /// it does not know for videos is a newer build's.
    nonisolated static func failure(of stack: EditStack) -> EditStack.ReadFailure {
        do {
            _ = try VideoEdits(stack: stack)
            return .damaged
        } catch .unsupported {
            return .newerVersion(EditStack.currentSchemaVersion)
        } catch {
            return .damaged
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
        guard let versionID, let before = stack, newTrim != trim else { return }
        var edits = VideoEdits.read(before) ?? .none
        edits.trim = newTrim
        let after = edits.editStack
        library?.applyVideoStack(after, toVersion: versionID, undoingTo: before, actionName: actionName)
        announce()
    }

    /// A stack written for `versionID` (this editor's save, its undo or
    /// redo, a History entry): the loupe follows it, and trim mode ends as
    /// Cancel when the trim changed under it.
    func catalogChanged(_ stack: EditStack, forVersion versionID: Int64) {
        guard versionID == self.versionID, state == .ready || state == .loading else { return }
        adopt(stack)
    }

    private func adopt(_ stack: EditStack) {
        self.stack = stack
        let read = VideoEdits.read(stack)
        guard let read else {
            state = .unreadable(Self.failure(of: stack))
            trim = nil
            return
        }
        if read.trim != trim {
            trim = read.trim
            if isTrimming {
                isTrimming = false
                trimInterruption += 1
            }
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
