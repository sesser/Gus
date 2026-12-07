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
/// the refinement after a pause.
public enum SharpeningMapLiveFrame {
    /// A frame from the kept input slower than this (seconds) makes the
    /// following ones estimates again: the live frames' own budget
    /// (`LiveRenderSession.draftDropThreshold`), past which they would drop
    /// to a smaller draft.
    public static let budget = LiveRenderSession.draftDropThreshold

    /// The map frame for `values` while they change: from `refiner`'s kept
    /// input when `usesKeptInput` and it holds one for these values, else
    /// the session's estimate.
    ///
    /// - Parameter longEdge: The refinement's size: the session's frame size
    ///   at fit, nil (whole) when zoomed in.
    public static func render(_ values: Adjustments, session: LiveRenderSession, refiner: SharpeningMapRefiner?,
                              longEdge: Int?, usesKeptInput: Bool, interactive: Bool, allowsDrafts: Bool = true,
                              cancellation: RenderCancellation? = nil) async throws -> LiveRenderSession.Frame {
        if usesKeptInput, let refiner,
           let frame = try await refiner.renderFromKeptInput(values, longEdge: longEdge, cancellation: cancellation) {
            return frame
        }
        return try await session.render(values, interactive: interactive, allowsDrafts: allowsDrafts,
                                        content: .sharpeningMap, cancellation: cancellation)
    }

    /// Whether `frame` came from the kept input and took longer than the budget.
    public static func isOverBudget(_ frame: LiveRenderSession.Frame) -> Bool {
        frame.isFullResolutionMap && frame.seconds > budget
    }
}
