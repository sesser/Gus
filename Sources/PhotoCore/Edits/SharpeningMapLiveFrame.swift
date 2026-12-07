import Foundation

/// Where the sharpening map's frames come from while values change (issue
/// #72, owner ruling 2a, 2026-12-06).
///
/// The live estimate (`LiveRenderSession`, content `.sharpeningMap`) is
/// computed on a reduced decode, whose resampling has averaged noise away,
/// so at fit Masking holds back far more there than at full size, and the
/// map jumped when the refinement replaced it on release. How much noise a
/// reduced decode loses depends on the photo, so no correction of the
/// estimate predicts the full-size map (docs/features/sharpen-masking-scale/
/// status.md). While the refiner keeps the full-resolution input for the
/// values (only Sharpening or Grain changed since it rendered it), the
/// frame is drawn from that input instead, at the same size the refinement
/// renders: what the release shows, during the drag. Otherwise (no input yet,
/// another control changed, or such frames proved too slow) it is the
/// estimate, as before. This never decodes: the input is rendered only by
/// the refinement after a pause, and a frame asked for while one is filling
/// it does not wait for it (code review C1).
public enum SharpeningMapLiveFrame {
    /// A frame from the kept input slower than this (seconds) is over the
    /// live frames' own budget (`LiveRenderSession.draftDropThreshold`),
    /// past which they would drop to a smaller draft.
    public static let budget = LiveRenderSession.draftDropThreshold

    /// How many kept-input frames in a row must go over `budget` before the
    /// following ones are estimates again (`KeptFrames`): one stall (another
    /// app, an export running) must not change the map's look in the middle
    /// of a drag (designer review F1).
    public static let overBudgetRun = 3

    /// The map frame for `values` while they change: from `refiner`'s kept
    /// input when `usesKeptInput` and it holds one for these values, else
    /// the session's estimate.
    ///
    /// Nonisolated and async, so the kept-input frame renders off the
    /// caller's actor (the editor's is the main actor).
    ///
    /// - Parameter longEdge: The refinement's size: the session's frame size
    ///   at fit, nil (whole) when zoomed in.
    public static func render(_ values: Adjustments, session: LiveRenderSession, refiner: SharpeningMapRefiner?,
                              longEdge: Int?, usesKeptInput: Bool, interactive: Bool, allowsDrafts: Bool = true,
                              cancellation: RenderCancellation? = nil) async throws -> LiveRenderSession.Frame {
        if usesKeptInput, let refiner,
           let frame = try refiner.renderFromKeptInput(values, longEdge: longEdge, cancellation: cancellation) {
            return frame
        }
        return try await session.render(values, interactive: interactive, allowsDrafts: allowsDrafts,
                                        content: .sharpeningMap, cancellation: cancellation)
    }

    /// Whether `frame` came from the kept input and took longer than the budget.
    public static func isOverBudget(_ frame: LiveRenderSession.Frame) -> Bool {
        frame.isFullResolutionMap && frame.seconds > budget
    }

    /// What the loupe makes of the map frames it shows, and whether the
    /// next one may come from the kept input. Owned by the editor (one per
    /// loupe), reset when the zoom or the photo changes or the map is shown
    /// anew.
    public struct KeptFrames: Equatable, Sendable {
        /// Kept-input frames in a row over `budget`, up to `overBudgetRun`.
        public private(set) var overBudgetRun = 0

        public init() {}

        /// The next map frame may come from the kept input: fewer than
        /// `overBudgetRun` of them in a row went over budget. Once that many
        /// have, it stays false until `reset` (not after every refinement:
        /// a slow Mac would then go from exact to estimate at the start of
        /// every drag; designer review F1).
        public var usesKeptInput: Bool { overBudgetRun < SharpeningMapLiveFrame.overBudgetRun }

        /// How the loupe takes a map frame that has landed.
        public enum Landing: Equatable, Sendable {
            /// What the refinement would show for its values at this zoom:
            /// nothing to refine after it.
            case fullResolution
            /// An estimate, or a kept-input frame of a size the loupe no
            /// longer shows: refine after it as after any estimate.
            case estimate
        }

        /// Takes a map frame that landed: asked for at `askedLongEdge` (the
        /// refinement's size then: nil when zoomed in), with the loupe now
        /// at `currentLongEdge`.
        ///
        /// A kept-input frame asked for at another zoom (the zoom changed
        /// while it rendered) is not the map for this zoom: it counts as an
        /// estimate, so it neither stops the new zoom's refinement nor
        /// counts toward its budget (code review C2). Estimates leave the
        /// run as it is: only kept-input frames time the kept input.
        public mutating func land(_ frame: LiveRenderSession.Frame, askedLongEdge: Int?,
                                  currentLongEdge: Int?) -> Landing {
            guard frame.isFullResolutionMap, askedLongEdge == currentLongEdge else { return .estimate }
            if SharpeningMapLiveFrame.isOverBudget(frame) {
                overBudgetRun = min(overBudgetRun + 1, SharpeningMapLiveFrame.overBudgetRun)
            } else if usesKeptInput {
                overBudgetRun = 0
            }
            return .fullResolution
        }

        public mutating func reset() {
            self = Self()
        }
    }
}
