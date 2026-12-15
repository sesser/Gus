import Foundation

/// What the loupe's video editor knows of its video's stored edits
/// (issue #368; video-editing-export design §3 to §5, §10): the stack as last
/// read or written, the trim, look and sound read from it, the clip's frame
/// times, and how far the read has come.
///
/// The catalog's stack is the source of truth. Opening a video starts one
/// read (stack, then frame times) off the main actor; a write that lands while
/// it runs (an Undo pressed as the video opens) is adopted at once, and the
/// read's own stack, taken before that write, never replaces it (code review
/// C1). The `VideoEditor` in the app holds one of these and drives it.
public struct VideoEditState: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        /// No video.
        case idle
        case loading
        case ready
        /// The original's volume is not connected, or the file can't be read.
        case offline
        /// The stored edits can't be read by this build: nothing is written,
        /// the loupe plays the whole original.
        case unreadable(EditStack.ReadFailure)
    }

    public private(set) var phase: Phase = .idle
    /// The stored trim; nil for the whole clip.
    public private(set) var trim: VideoTrim?
    /// The stored look; nil for none (issue #369).
    public private(set) var look: VideoLook?
    /// The stored sound; `.original` for no audio edit (issue #370).
    public private(set) var audio = VideoAudio.original
    /// The clip has sound of its own (an enabled audio track), once read.
    public private(set) var hasSound = false
    /// Where the clip's frames are; nil until read.
    public private(set) var frames: VideoFrameTimes?
    /// The stack as last read or written; nil until known.
    public private(set) var stack: EditStack?
    /// The clip holds HDR video (HLG, PQ): with a look it is shown and
    /// exported in SDR, which the Look section says (design §10.2).
    public private(set) var isHDR = false
    /// Show Original is on (design §10.4): only while the video has a look;
    /// off again when it leaves the loupe or its look changes.
    public private(set) var showsOriginal = false
    /// What the last preset applied to this video left out (design §10.3),
    /// shown until another item is shown or the look changes.
    public private(set) var note: VideoLook.Note?

    public init() {}

    /// A video opens with `trim` (its item's, shown until the read lands);
    /// `reading` is false when its original can't be reached.
    public mutating func open(trim: VideoTrim?, reading: Bool) {
        self.trim = trim
        look = nil
        audio = .original
        hasSound = false
        frames = nil
        stack = nil
        isHDR = false
        showsOriginal = false
        note = nil
        phase = reading ? .loading : .offline
    }

    /// What the player shows now.
    public var picture: VideoLoupePicture { .of(look: look, showsOriginal: showsOriginal) }

    /// The loupe may give its player the clip now (code review C3): once the
    /// stack is read, or while it is read for a clip the catalog says has
    /// no look and no audio edit. A clip with either waits for it, so no
    /// frame plays without the look and no sound plays but the edited one
    /// (R13, design §10.4, §11); one without plays at once, as before.
    public func playsNow(itemHasLook: Bool, itemHasAudioEdit: Bool = false) -> Bool {
        phase != .loading || !(itemHasLook || itemHasAudioEdit)
    }

    /// Show Original can be turned on: the video is read and has a look.
    public var canShowOriginal: Bool { phase == .ready && look != nil }

    /// Show Original on or off; nothing when it can't be on.
    public mutating func setShowsOriginal(_ on: Bool) {
        showsOriginal = on && canShowOriginal
    }

    /// Trim mode starts: Show Original ends, so trim mode shows the look
    /// (design §10.4) and Show Original, dimmed there, is never stuck on
    /// (code review C2, design review I1).
    public mutating func trimmingBegins() {
        showsOriginal = false
    }

    /// A preset was just applied to this video, after its write (if any)
    /// was adopted: `note` stays until the look changes.
    public mutating func noted(_ note: VideoLook.Note?) {
        guard phase == .ready else { return }
        self.note = note
    }

    /// No video any more.
    public mutating func close() {
        self = VideoEditState()
    }

    /// The read finished with `stack`, taken when it began, and the clip's
    /// frames. A stack adopted since is newer and stays.
    public mutating func loaded(_ stack: EditStack, frames: VideoFrameTimes, isHDR: Bool = false,
                                hasSound: Bool = false) {
        guard phase == .loading else { return }
        self.frames = frames
        self.isHDR = isHDR
        self.hasSound = hasSound
        let newest = self.stack ?? stack
        phase = .ready
        trim = nil
        look = nil
        audio = .original
        adopt(newest)
    }

    /// The read found edits this build can't read.
    public mutating func loaded(unreadable failure: EditStack.ReadFailure) {
        guard phase == .loading else { return }
        trim = nil
        look = nil
        audio = .original
        phase = .unreadable(failure)
    }

    /// The stored stack, read again after a save failed (issue #399), can't
    /// be read by this build: as when the read found it so.
    public mutating func storedStackUnreadable(_ failure: EditStack.ReadFailure) {
        guard phase == .ready || phase == .loading else { return }
        trim = nil
        look = nil
        audio = .original
        showsOriginal = false
        note = nil
        phase = .unreadable(failure)
    }

    /// The read failed: the version or the file is gone.
    public mutating func loadFailed() {
        guard phase == .loading else { return }
        phase = .offline
    }

    /// A stack written for this video (a save, its undo or redo, a History
    /// entry), while loading or ready. Returns true when the trim, the look
    /// or the sound changed.
    @discardableResult
    public mutating func adopt(_ stack: EditStack) -> Bool {
        guard phase == .ready || phase == .loading else { return false }
        self.stack = stack
        guard let read = VideoEdits.read(stack) else {
            phase = .unreadable(Self.failure(of: stack))
            trim = nil
            look = nil
            audio = .original
            showsOriginal = false
            note = nil
            return true
        }
        guard read.trim != trim || read.look != look || read.audio != audio else { return false }
        if read.look != look {
            // The caption speaks of the look it was made for (design §10.3);
            // a new look is shown, as a change to a photo ends Show Original.
            note = nil
            showsOriginal = false
        }
        trim = read.trim
        look = read.look
        audio = read.audio
        return true
    }

    /// Adopts `stack` while trim mode is on; true when trim mode must end as
    /// Cancel: the trim changed under it (Undo, a History entry) or the
    /// stack can't be read (design §4). A look applied meanwhile shows in
    /// trim mode (§10.4) and does not end it.
    public mutating func adoptEndsTrimming(_ stack: EditStack) -> Bool {
        let trimBefore = trim
        guard adopt(stack) else { return false }
        return trim != trimBefore || phase != .ready
    }

    /// Why this build can't read a video stack that decodes: an operation
    /// it does not know for videos is a newer build's.
    public static func failure(of stack: EditStack) -> EditStack.ReadFailure {
        do {
            _ = try VideoEdits(stack: stack)
            return .damaged
        } catch .unsupported {
            return .newerVersion(EditStack.currentSchemaVersion)
        } catch {
            return .damaged
        }
    }
}
