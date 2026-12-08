import AVFoundation
import Foundation

/// Where a video's frames start and end on its timeline, so in and out points
/// land on the source's own frame boundaries, variable frame rates included
/// (video-editing-export design §5, AC3).
///
/// Read from sample references (`AVAssetReaderSampleReferenceOutput`), which
/// reads no media data, so even a long 4K clip costs a pass over its sample
/// table. Those times are the media's own: the track's edit list (segments)
/// maps them onto the timeline the player and the export use, as it does for
/// B-frame delays in phone and exported files.
public struct VideoFrameTimes: Hashable, Sendable {
    /// Ticks per second of `starts` and `end` (the video track's).
    public let timescale: Int32
    /// Each frame's presentation time, ascending.
    public let starts: [Int64]
    /// Where the last frame ends.
    public let end: Int64

    public init(timescale: Int32, starts: [Int64], end: Int64) {
        self.timescale = timescale
        self.starts = starts.sorted()
        self.end = max(end, self.starts.last.map { $0 + 1 } ?? end)
    }

    public enum Failure: Error, Equatable {
        case noVideoTrack
        case noFrames
    }

    /// Reads the frame times of the first video track of the file at `url`.
    public static func load(_ url: URL) async throws -> VideoFrameTimes {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideoTrack }
        let (naturalScale, range, segments) = try await track.load(.naturalTimeScale, .timeRange, .segments)
        let scale = naturalScale > 0 ? naturalScale : 600
        let mediaStarts = try readStarts(asset: asset, track: track, timescale: scale)
        let starts = map(mediaStarts, through: segments.map(\.timeMapping).filter { !$0.source.isEmpty && $0.source.start.isNumeric },
                         timescale: scale)
        guard !starts.isEmpty else { throw Failure.noFrames }
        let trackEnd = range.end.convertScale(scale, method: .roundHalfAwayFromZero).value
        return VideoFrameTimes(timescale: scale, starts: starts, end: trackEnd)
    }

    /// Media times to timeline times: each frame shows from where its part of
    /// the media falls inside a segment. Frames no segment shows are left out.
    static func map(_ media: [Int64], through mappings: [CMTimeMapping], timescale: Int32) -> [Int64] {
        guard !mappings.isEmpty else { return media }
        var result: [Int64] = []
        for (index, start) in media.enumerated() {
            let begin = CMTime(value: start, timescale: timescale)
            let end = index + 1 < media.count ? CMTime(value: media[index + 1], timescale: timescale) : CMTime.positiveInfinity
            for mapping in mappings {
                let source = mapping.source
                let shown = max(begin, source.start)
                guard shown < min(end, source.end) else { continue }
                let scale = source.duration.seconds > 0 ? mapping.target.duration.seconds / source.duration.seconds : 1
                let offset = (shown - source.start).seconds * scale
                let time = mapping.target.start + CMTime(seconds: offset, preferredTimescale: timescale)
                result.append(time.convertScale(timescale, method: .roundHalfAwayFromZero).value)
            }
        }
        return Array(Set(result)).sorted()
    }

    private static func readStarts(asset: AVAsset, track: AVAssetTrack, timescale: Int32) throws -> [Int64] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderSampleReferenceOutput(track: track)
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure.noFrames }
        var starts: [Int64] = []
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            // Markers (no samples) carry times of their own.
            guard CMSampleBufferGetNumSamples(buffer) > 0 else { continue }
            var count: CMItemCount = 0
            CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
            if count > 1 {
                var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
                CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timings,
                                                       entriesNeededOut: &count)
                let samples = CMSampleBufferGetNumSamples(buffer)
                if count == samples {
                    for timing in timings where timing.presentationTimeStamp.isNumeric {
                        starts.append(timing.presentationTimeStamp.convertScale(timescale, method: .roundHalfAwayFromZero).value)
                    }
                    continue
                }
            }
            let time = CMSampleBufferGetPresentationTimeStamp(buffer)
            if time.isNumeric { starts.append(time.convertScale(timescale, method: .roundHalfAwayFromZero).value) }
        }
        if reader.status == .failed { throw reader.error ?? Failure.noFrames }
        return Array(Set(starts)).sorted()
    }

    // MARK: Frames

    public var frameCount: Int { starts.count }

    /// The index of the frame shown at `time`: the last that starts at or
    /// before it (the first before the clip starts, the last after it ends).
    public func frameIndex(at time: CMTime) -> Int {
        let ticks = time.convertScale(timescale, method: .roundTowardNegativeInfinity).value
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= ticks { low = middle + 1 } else { high = middle }
        }
        return max(0, low - 1)
    }

    /// Where frame `index` ends: the next one's start, or the clip's end.
    public func frameEnd(_ index: Int) -> Int64 {
        index + 1 < starts.count ? starts[index + 1] : end
    }

    public func time(_ ticks: Int64) -> CMTime { CMTime(value: ticks, timescale: timescale) }

    /// The clip's first frame starts here (usually zero).
    public var start: Int64 { starts.first ?? 0 }

    // MARK: Trims

    /// The trim AVKit's handles chose (`reverse` and `forward` playback end
    /// times; invalid: that end of the clip), on frame boundaries: the in
    /// point takes the start of the frame at its handle, the out point the
    /// end of the frame its handle is inside, so a handle never cuts a
    /// frame. Handles at both ends give no trim.
    public func trim(reverse: CMTime, forward: CMTime) -> VideoTrim? {
        var startIndex = reverse.isNumeric ? frameIndex(at: reverse) : 0
        var endTicks = end
        if forward.isNumeric {
            let ticks = forward.convertScale(timescale, method: .roundTowardPositiveInfinity).value
            let index = frameIndex(at: forward)
            // Exactly on a boundary: the frame there is not kept.
            endTicks = starts[index] >= ticks && index > 0 ? starts[index] : frameEnd(index)
            endTicks = min(endTicks, end)
        }
        if endTicks <= starts[startIndex] {
            // At least one frame.
            startIndex = min(startIndex, frameIndex(at: time(endTicks - 1)))
            endTicks = frameEnd(startIndex)
        }
        return normalized(start: starts[startIndex], end: endTicks)
    }

    /// `trim` with its in point at the start of the frame shown at `playhead`
    /// (Set In Point, design §5); nil: the whole clip. Inside the trimmed
    /// range only, so in and out never cross.
    public func settingIn(at playhead: CMTime, of trim: VideoTrim?) -> VideoTrim? {
        let range = frameRange(of: trim)
        var index = frameIndex(at: playhead)
        index = min(max(index, range.lowerBound), range.upperBound - 1)
        return normalized(start: starts[index], end: frameEnd(range.upperBound - 1))
    }

    /// `trim` with its out point at the end of the frame shown at `playhead`
    /// (Set Out Point): that frame is kept.
    public func settingOut(at playhead: CMTime, of trim: VideoTrim?) -> VideoTrim? {
        let range = frameRange(of: trim)
        var index = frameIndex(at: playhead)
        index = min(max(index, range.lowerBound), range.upperBound - 1)
        return normalized(start: starts[range.lowerBound], end: frameEnd(index))
    }

    /// The frames `trim` keeps, as indices.
    public func frameRange(of trim: VideoTrim?) -> Range<Int> {
        let lower = trim?.startTime.map(frameIndex(at:)) ?? 0
        var upper = starts.count
        if let end = trim?.endTime {
            let ticks = end.convertScale(timescale, method: .roundTowardPositiveInfinity).value
            upper = starts.firstIndex { $0 >= ticks } ?? starts.count
        }
        return lower..<max(lower + 1, upper)
    }

    /// A trim of these ticks, with an end at the clip's start or end left out.
    private func normalized(start: Int64, end endTicks: Int64) -> VideoTrim? {
        let trim = VideoTrim(timescale: timescale, start: start > self.start ? start : nil,
                             end: endTicks < end ? endTicks : nil)
        return trim.isEmpty ? nil : trim
    }
}
