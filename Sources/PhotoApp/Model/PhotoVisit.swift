import AppKit
import Observation
import PhotoCore

/// What the editor holds for one photo while it is open: one visit to the
/// photo, from `AdjustmentEditor.follow` opening it to the editor leaving it
/// (issue #404). The editor replaces the visit whole when it leaves a photo,
/// so nothing of one photo has to be reset by hand to keep it from reaching
/// the next.
///
/// The editor owns the behavior: it reads and writes these through
/// forwarding properties of the same names, and keeps what outlives a visit
/// itself (the loupe's settings, preferences, generation counters).
/// Observation is per property, as on the editor: a class rather than a
/// value, so a change during a drag invalidates only the views that read it.
@MainActor
@Observable
final class PhotoVisit {
    // MARK: The file
    @ObservationIgnored var sourceURL: URL?
    var isRaw: Bool = false
    var usesFallbackDecoder: Bool = false
    var whiteBalanceControls: WhiteBalanceControls = .relative
    var sourceIsMonochrome: Bool = false
    var rawDefaults: RawDefaults?
    var hasGainMap: Bool = false
    @ObservationIgnored var cameraRect: CropRect?
    var lensState: CameraLensState?
    @ObservationIgnored var previewWasCached: Bool = true
    @ObservationIgnored var arrivedWithFailedFallback: Bool = false
    @ObservationIgnored var offlineAsksMachineLearning: Bool = false

    // MARK: Values
    var adjustments = Adjustments()
    var showsOriginal = false
    @ObservationIgnored var committed: Adjustments = Adjustments()
    @ObservationIgnored var sessionHashes: Set<String> = []
    @ObservationIgnored var isChanging: Bool = false
    @ObservationIgnored var lensFrameAnswer: Int?
    @ObservationIgnored var commitSkipsLensQuestion: Bool = false

    // MARK: Rendering
    @ObservationIgnored var loupeAwaitsFullRendition = false
    @ObservationIgnored var loupeLoadsFullRendition = false
    @ObservationIgnored var session: LiveRenderSession?
    @ObservationIgnored var regionRenderer: LiveRegionRenderer?
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var loadAwaitingFirstFrame: Int?
    @ObservationIgnored var renderTask: Task<Void, Never>?
    @ObservationIgnored var pendingRender: (values: Adjustments, interactive: Bool, cancellation: RenderCancellation?)?
    @ObservationIgnored var refinement: RenderCancellation?
    @ObservationIgnored var refineTask: Task<Void, Never>?
    @ObservationIgnored var prefill: RenderCancellation?
    @ObservationIgnored var prefillTask: Task<Void, Never>?
    @ObservationIgnored var regionPrepareTask: Task<Void, Never>?
    @ObservationIgnored var regionPrepareCancellation: RenderCancellation?
    @ObservationIgnored var frame: LiveRenderSession.Frame?
    @ObservationIgnored var regionFrame: LiveRegionRenderer.Frame?
    var showsLive: Bool = false
    var missingLookTableName: String?
    var histogram: Histogram?
    var hdrHistogram: HDRHistogram?
    @ObservationIgnored var hdrHistogramValues: Adjustments?
    var maskFrameSize: CGSize?
    var isAwaitingSharpFrame: Bool = false
    @ObservationIgnored var sharpWaitTask: Task<Void, Never>?
    @ObservationIgnored var lastFrameWasInteractive: Bool = false
    @ObservationIgnored var wholeFrameIsInteractive: Bool = false
    /// The whole frame and the region's frame on screen no longer show
    /// their values as they render now (a missing look-up table arrived):
    /// the next render makes both again even when their values are current
    /// (issue #397, QA Q1). Only a frame whose render started after the
    /// last arrival (`tableArrivals`) clears its mark: one already rendering
    /// when the table arrived may have been made without it.
    @ObservationIgnored var wholeFrameIsStale: Bool = false
    @ObservationIgnored var regionFrameIsStale: Bool = false
    @ObservationIgnored var tableArrivals: Int = 0
    @ObservationIgnored var renderingInteractive: Bool = false

    // MARK: Hover preview
    @ObservationIgnored var isPreviewing: Bool = false
    @ObservationIgnored var previewValues: Adjustments?
    @ObservationIgnored var previewRestoresCache: Bool = false
    @ObservationIgnored var hoverAlignmentTask: Task<Void, Never>?

    // MARK: Crop
    var cropSession: CropSession?
    var cropImage: CGImage?
    @ObservationIgnored var cropImageTask: Task<Void, Never>?

    // MARK: Masks and detection
    var selectedMaskID: UUID?
    var isBrushing = false
    var isSamplingColor = false
    @ObservationIgnored var paintingStroke: (mask: UUID, component: Int, stroke: Int)?
    var pendingDetection: PendingDetection?
    @ObservationIgnored var detectionTask: Task<Void, Never>?
    @ObservationIgnored var unsavedRasters: [String: MaskRaster] = [:]
    var failedUpdates: Set<DetectionComponentKey> = []
    var isFlashingOverlay: Bool = false
    @ObservationIgnored var overlayFlashTask: Task<Void, Never>?
    @ObservationIgnored var overlayFlashSets: Bool = false

    // MARK: Camera mattes
    var cameraMatteSurvey: CameraMatteSurvey?
    @ObservationIgnored var cameraMatteTask: Task<Void, Never>?
    @ObservationIgnored var cameraMatteWarned: Bool = false

    // MARK: Spots
    var isEditingSpots = false
    var selectedSpotID: UUID?
    var spotNotice: SpotNotice?
    @ObservationIgnored var spotPlacements: [CGPoint] = []
    @ObservationIgnored var spotPlacementTask: Task<Void, Never>?
    @ObservationIgnored var spotSourceTask: Task<Void, Never>?
    @ObservationIgnored var spotNudge: (name: String, task: Task<Void, Never>)?

    // MARK: Maps
    var sharpeningMap: SharpeningMapState = SharpeningMapState()
    var mapKind: LiveRenderSession.Content = .sharpeningMap
    var shownSharpeningMap: SharpeningMapStatus?
    var shownFringeMap: FringeMapStatus?
    var isRefiningSharpeningMap: Bool = false
    @ObservationIgnored var mapRefiner: SharpeningMapRefiner?
    @ObservationIgnored var keptMapFrames: SharpeningMapLiveFrame.KeptFrames = SharpeningMapLiveFrame.KeptFrames()
    @ObservationIgnored var mapRefineTask: Task<Void, Never>?
    @ObservationIgnored var mapRefinement: RenderCancellation?

    // MARK: Fringes and alignment
    var pickingFringeSlot: Int?
    var fringeSamplePixels: FringeSamplePixels?
    @ObservationIgnored var samplePixelsTask: Task<FringeSamplePixels?, Never>?
    @ObservationIgnored var samplePixelsKey: AdjustmentEditor.SamplePixelsKey?
    var fringePickRefused: Bool = false
    var fringePixelsUnreadable: Bool = false
    @ObservationIgnored var lastFringeSample: (point: CGPoint, refused: Bool)?
    @ObservationIgnored var fringePickTask: Task<Void, Never>?
    @ObservationIgnored var lastFringePick: Date?
    var isRefiningPickPreview: Bool = false
    var fringeSwatches: [Int: SIMD3<Double>] = [:]
    @ObservationIgnored var swatchTask: Task<Void, Never>?
    var isMeasuringAlignment: Bool = false
    var alignmentMeasureFailed: Bool = false
    @ObservationIgnored var alignmentTask: Task<Void, Never>?

    // MARK: Auto and machine learning
    var isMeasuring: Bool = false
    @ObservationIgnored var autoMeasureTask: Task<Void, Never>?
    var machineLearning: MachineLearningNoiseReduction.Status?
    var machineLearningNotApplied: MachineLearningNoiseReduction.Reason?
    var isAwaitingMachineLearningFrame: Bool = false
    @ObservationIgnored var awaitedMachineLearningValues: Adjustments?
    @ObservationIgnored var machineLearningSpinnerTask: Task<Void, Never>?

    /// Stops everything the visit started: its tasks and render tokens. Its
    /// state is left as it is; the editor drops the visit next. A new task
    /// or token on the visit is added here.
    func cancelAll() {
        let tasks: [Task<Void, Never>?] = [
            loadTask, renderTask, refineTask, prefillTask, regionPrepareTask, sharpWaitTask,
            hoverAlignmentTask, cropImageTask, detectionTask, overlayFlashTask, cameraMatteTask,
            spotPlacementTask, spotSourceTask, spotNudge?.task, mapRefineTask, fringePickTask,
            swatchTask, alignmentTask, autoMeasureTask, machineLearningSpinnerTask,
        ]
        for task in tasks { task?.cancel() }
        samplePixelsTask?.cancel()
        let tokens: [RenderCancellation?] = [
            pendingRender?.cancellation, refinement, prefill, regionPrepareCancellation, mapRefinement,
        ]
        for token in tokens { token?.cancel() }
    }
}
