import CoreMedia
import Foundation

/// A video's in and out points (video-editing-export PRD R2; issue #368).
///
/// Stored in the version's edit stack as one operation of its own (kind
/// `videoTrim`, kind version 1), so undo, History, Duplicate and the
/// protection of stacks a build can't read treat it as every other edit, and
/// the render hash (the poster's cache key) follows it. Points are integer
/// counts of `timescale` (the video track's own), so a point lands exactly on
/// a frame boundary of the source, variable frame rates included: `start` is
/// the first kept frame's presentation time, `end` the end of the last kept
/// frame. Either may be missing: the clip's own start or end.
///
/// `Adjustments` does not know the kind and keeps it as it is
/// (`Adjustments.preserved`), so presets, Copy and Paste Adjustments and the
/// photo Reset All never carry or remove it.
public struct VideoTrim: Hashable, Sendable {
    public static let kind: EditOperationKind = "videoTrim"
    static let kindVersion = 1

    /// Ticks per second of `start` and `end`.
    public var timescale: Int32
    /// The first frame kept starts here; nil: the clip's start.
    public var start: Int64?
    /// The last frame kept ends here; nil: the clip's end.
    public var end: Int64?

    public init(timescale: Int32, start: Int64? = nil, end: Int64? = nil) {
        self.timescale = timescale
        self.start = start
        self.end = end
    }

    /// Neither point is set: the whole clip.
    public var isEmpty: Bool { start == nil && end == nil }

    public var startTime: CMTime? { start.map { CMTime(value: $0, timescale: timescale) } }
    public var endTime: CMTime? { end.map { CMTime(value: $0, timescale: timescale) } }

    /// The range of the clip that plays and exports, for a clip of `duration`.
    public func range(in duration: CMTime) -> CMTimeRange {
        let lower = startTime ?? .zero
        var upper = endTime ?? duration
        if duration.isNumeric, upper > duration { upper = duration }
        return CMTimeRange(start: lower, end: max(lower, upper))
    }

    /// Seconds the trimmed clip lasts, for a clip of `duration` seconds.
    public func duration(ofClipLasting duration: Double) -> Double {
        let lower = startTime?.seconds ?? 0
        let upper = min(endTime?.seconds ?? duration, duration)
        return max(0, upper - lower)
    }

    // MARK: Stack

    enum ReadError: Error, Equatable {
        case invalid(String)
    }

    init(parameters: [String: EditParameter]) throws(ReadError) {
        func integer(_ key: String) throws(ReadError) -> Int64? {
            guard let value = parameters[key] else { return nil }
            guard case .number(let number) = value, number.isFinite, number.rounded() == number,
                  number >= 0, number <= 9_007_199_254_740_992 else { throw .invalid("\(key) is not a whole number of ticks") }
            return Int64(number)
        }
        guard let scale = try integer("timescale"), scale > 0, scale <= Int64(Int32.max) else {
            throw .invalid("no timescale")
        }
        timescale = Int32(scale)
        start = try integer("start")
        end = try integer("end")
        guard start != nil || end != nil else { throw .invalid("neither start nor end") }
        if let start, let end, end <= start { throw .invalid("end before start") }
        let known: Set<String> = ["timescale", "start", "end"]
        guard parameters.keys.allSatisfy(known.contains) else { throw .invalid("unknown parameter") }
    }

    var parameters: [String: EditParameter] {
        var values: [String: EditParameter] = ["timescale": .number(Double(timescale))]
        if let start { values["start"] = .number(Double(start)) }
        if let end { values["end"] = .number(Double(end)) }
        return values
    }

    /// A stored trim that does not read makes the whole stack unreadable
    /// (`EditStack.decode`): it is never written over.
    static func validate(_ operation: EditOperation) throws(ReadError) {
        guard operation.kind == kind, operation.kindVersion == kindVersion else { return }
        _ = try VideoTrim(parameters: operation.parameters)
    }
}

/// What this build can do with a video's edit stack (video-editing-export
/// design §2): read it, or refuse it as a whole.
///
/// A video stack holds only operations this build knows for videos (the trim
/// today). Anything else (a later build's look or audio, a trim of a newer
/// kind version) makes the stack unreadable for videos: the loupe plays the
/// whole original, editing is off and export fails for it rather than drop
/// the edits. Photos never read video stacks through this.
public struct VideoEdits: Hashable, Sendable {
    public var trim: VideoTrim?

    public init(trim: VideoTrim? = nil) {
        self.trim = trim
    }

    public static let none = VideoEdits()

    /// No edit at all: the original as it is.
    public var isEmpty: Bool { trim?.isEmpty ?? true }

    public enum ReadFailure: Error, Hashable, Sendable {
        /// An operation this build does not know for videos.
        case unsupported(String)
        /// A trim that does not read.
        case invalid
    }

    public init(stack: EditStack) throws(ReadFailure) {
        for operation in stack.operations {
            guard operation.kind == VideoTrim.kind, operation.kindVersion == VideoTrim.kindVersion else {
                throw .unsupported(operation.kind.rawValue)
            }
            guard trim == nil else { throw .unsupported(operation.kind.rawValue) }
            guard operation.isEnabled else { continue }
            do {
                trim = try VideoTrim(parameters: operation.parameters)
            } catch {
                throw .invalid
            }
        }
    }

    /// Reads `stack`, or nil when this build can't (`init(stack:)`).
    public static func read(_ stack: EditStack) -> VideoEdits? {
        try? VideoEdits(stack: stack)
    }

    /// The stack for these edits: nothing for no edits, so a reset gives
    /// back `EditStack.identity` and the original's cached poster.
    public var editStack: EditStack {
        guard let trim, !trim.isEmpty else { return .identity }
        return EditStack(operations: [EditOperation(kind: VideoTrim.kind, kindVersion: VideoTrim.kindVersion,
                                                    parameters: trim.parameters)])
    }
}
