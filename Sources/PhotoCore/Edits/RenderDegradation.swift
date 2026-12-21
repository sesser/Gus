import Foundation

/// A way a render fell short of its edit stack (issue #397): a step was left
/// out, or done another way than it will be next time.
///
/// A rendition with any of these is shown (the loupe, the grid, a live frame)
/// but never kept as the result for its preview cache key, on disk or in
/// memory, so it is made again once what was missing is back: a key names the
/// stack, not the library's tables, this Mac's kernels or one decode's GPU
/// failure. An export writes nothing for a photo with any of them but the
/// demosaic fallback (`allowsExport`; owner rulings, 2026-12-20).
///
/// A step that would render nothing anyway (a table at intensity 0, a group
/// turned off) is no degradation: `AdjustmentRenderer.degradations` reads the
/// effective values, as the render does.
public enum RenderDegradation: Hashable, Sendable {
    /// A step that runs on Core Image kernels compiled at run time.
    public enum Step: String, Hashable, Sendable, CaseIterable, CustomStringConvertible {
        /// Distortion and Lens Vignetting (`LensCorrectionRenderer`).
        case lensCorrections
        case colorAlignment
        case colorFringes
        /// Heal and clone spots (`SpotRenderer`).
        case spots

        public var description: String { rawValue }
    }

    /// The stack's look-up table is not in the library, or its copy can't be
    /// read: rendered without it. `name` is the one the stack recorded when
    /// the table was applied ("" when it has none).
    case missingLookTable(identifier: String, name: String)
    /// The step's kernels can't run on this Mac: rendered without it.
    case kernelUnavailable(Step)
    /// The GPU demosaic of a raw LibRaw decodes failed, and LibRaw's own
    /// demosaic made the picture instead (`LibRawDecoder.decode`): complete,
    /// slightly different, and the next decode tries the GPU again.
    case demosaicFallback(reason: String)

    /// Whether an export may write a photo rendered with it: only a picture
    /// that is complete, made another way (owner ruling 2).
    public var allowsExport: Bool {
        if case .demosaicFallback = self { return true }
        return false
    }
}

extension Collection where Element == RenderDegradation {
    /// The first that keeps an export from writing the photo (owner ruling 1).
    public var blockingExport: RenderDegradation? {
        first { !$0.allowsExport }
    }

    /// The missing look-up table's recorded name ("" when the stack has
    /// none), or nil when no table is missing.
    public var missingLookTableName: String? {
        for degradation in self {
            if case .missingLookTable(_, let name) = degradation { return name }
        }
        return nil
    }
}
