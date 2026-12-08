import Foundation

/// What the loupe's video editor knows of its video's stored edits
/// (issue #368; video-editing-export design §3 to §5, §10): the stack as last
/// read or written, the trim and look read from it, the clip's frame times,
/// and how far the read has come.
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
    /// Where the clip's frames are; nil until read.
    public private(set) var frames: VideoFrameTimes?
    /// The stack as last read or written; nil until known.
    public private(set) var stack: EditStack?

    public init() {}

    /// A video opens with `trim` (its item's, shown until the read lands);
    /// `reading` is false when its original can't be reached.
    public mutating func open(trim: VideoTrim?, reading: Bool) {
        self.trim = trim
        look = nil
        frames = nil
        stack = nil
        phase = reading ? .loading : .offline
    }

    /// No video any more.
    public mutating func close() {
        self = VideoEditState()
    }

    /// The read finished with `stack`, taken when it began, and the clip's
    /// frames. A stack adopted since is newer and stays.
    public mutating func loaded(_ stack: EditStack, frames: VideoFrameTimes) {
        guard phase == .loading else { return }
        self.frames = frames
        let newest = self.stack ?? stack
        phase = .ready
        trim = nil
        look = nil
        adopt(newest)
    }

    /// The read found edits this build can't read.
    public mutating func loaded(unreadable failure: EditStack.ReadFailure) {
        guard phase == .loading else { return }
        trim = nil
        look = nil
        phase = .unreadable(failure)
    }

    /// The read failed: the version or the file is gone.
    public mutating func loadFailed() {
        guard phase == .loading else { return }
        phase = .offline
    }

    /// A stack written for this video (a save, its undo or redo, a History
    /// entry), while loading or ready. Returns true when the trim or the
    /// look changed.
    @discardableResult
    public mutating func adopt(_ stack: EditStack) -> Bool {
        guard phase == .ready || phase == .loading else { return false }
        self.stack = stack
        guard let read = VideoEdits.read(stack) else {
            phase = .unreadable(Self.failure(of: stack))
            trim = nil
            look = nil
            return true
        }
        guard read.trim != trim || read.look != look else { return false }
        trim = read.trim
        look = read.look
        return true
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
