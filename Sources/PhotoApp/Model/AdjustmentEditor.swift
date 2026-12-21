import AppKit
import Observation
import PhotoCore
import PhotoUI
import os

/// Where a control's change is in its gesture.
enum EditPhase {
    /// A slider is being dragged: render, but do not save yet.
    case changing
    /// The drag ended, or a value was typed or picked: save, as one undo step.
    case committed
}

/// Adjustments of the photo shown in the loupe, while they are being edited.
///
/// Controls change `adjustments`; each change renders a frame through a
/// `LiveRenderSession`, which the loupe shows instead of its cached preview.
/// When a gesture ends the stack is saved (one undo step); once the write has
/// landed the item's edit hash changes, and the last frame becomes the new
/// preview in the memory cache, so the loupe switches back to its usual
/// renditions without a flash.
@MainActor
@Observable
final class AdjustmentEditor {
    enum State: Equatable {
        /// Nothing to edit yet, or the loupe is closed.
        case idle
        case loading
        case ready
        case video
        case offline
        /// The stored stack cannot be read (a newer build's, or damaged):
        /// editing is off so it is never written over.
        case unreadable(EditStack.ReadFailure)
    }

    @ObservationIgnored weak var library: LibraryModel?

    /// What is held for the photo open now (`PhotoVisit`): replaced whole
    /// when the editor leaves it. The properties below that read and write
    /// `visit` are its; the others outlive a visit.
    private(set) var visit = PhotoVisit()

    private(set) var state = State.idle
    /// The photo being edited.
    private(set) var item: CatalogItem?
    /// The system's RAW decoder reads the photo's file, so the stack's decode
    /// settings apply (`SystemRAWDecoder`): the Adjust tab offers the
    /// decoder's noise reduction (Color, Use machine learning). False for a
    /// raw LibRaw decodes, which has neither.
    private(set) var isRaw: Bool { get { visit.isRaw } set { visit.isRaw = newValue } }
    /// A raw file the system's RAW decoder gives no image for, decoded by
    /// LibRaw (issue #161): the machine learning captions say what that
    /// leaves out.
    private(set) var usesFallbackDecoder: Bool { get { visit.usesFallbackDecoder } set { visit.usesFallbackDecoder = newValue } }
    /// What the White Balance group offers this photo: Kelvin and tint from
    /// the as-shot values for a raw by either decoder, relative values for
    /// other files, nothing for a raw whose color data LibRaw cannot use
    /// (`WhiteBalanceControls`, issue #170).
    private(set) var whiteBalanceControls: WhiteBalanceControls { get { visit.whiteBalanceControls } set { visit.whiteBalanceControls = newValue } }
    /// The decode as the renderer sees it, for renders made without one
    /// (swatches): a raw the system decoder reads has its Exposure below 0
    /// from the decode, so a swatch never applies it a second time (design
    /// §19 DQ-5).
    var renderContextKind: RenderContext {
        RenderContext(isRaw: isRaw, balancedByDecoder: isRaw || usesFallbackDecoder,
                      decoderExposure: isRaw ? Double(adjustments.decodeSettings.exposure ?? 0) : 0)
    }
    /// The photo's file is known to hold no color (`SourceColorModel`): the
    /// Black & White heading says its filters change nothing (design §6).
    private(set) var sourceIsMonochrome: Bool { get { visit.sourceIsMonochrome } set { visit.sourceIsMonochrome = newValue } }
    /// What the decoder chose for a RAW file (as-shot white balance, defaults).
    /// Nil exactly when `isRaw` is false.
    private(set) var rawDefaults: RawDefaults? { get { visit.rawDefaults } set { visit.rawDefaults = newValue } }
    /// Current values, ahead of the catalog while a slider is dragged.
    private(set) var adjustments: Adjustments {
        // An undo, a revert or a delete that took the selected spot away deselects it (design §10).
        get { visit.adjustments }
        set {
            let oldValue = visit.adjustments
            visit.adjustments = newValue
            if let id = selectedSpotID, !adjustments.spots.spots.contains(where: { $0.id == id }) { selectedSpotID = nil }
            // Detection results named for the first time (an undo, a revert, a landing) are read for their captions.
            if adjustments.local != oldValue.local {
                loadDetectionResults()
                // An undo or revert can bring back a component whose data can't be read (design §7).
                reportUnreadableCameraMattes()
                // Any write that changes or removes a component a pending Update covers cancels it (DR-5).
                cancelUpdateIfCoveredChanged()
            }
        }
    }
    /// Histogram of the latest frame: the SDR version's (the Tone Curve's backdrop, issue #282 design §7.3).
    private(set) var histogram: Histogram? { get { visit.histogram } set { visit.histogram = newValue } }
    /// The whole HDR version's histogram, from the latest HDR frame of a
    /// gain-map photo (issue #282, R10); kept until the next one, so it never
    /// falls back to SDR counts while HDR is on screen (design §7.2).
    private(set) var hdrHistogram: HDRHistogram? { get { visit.hdrHistogram } set { visit.hdrHistogram = newValue } }
    /// The values `hdrHistogram` was counted for.
    private var hdrHistogramValues: Adjustments? { get { visit.hdrHistogramValues } set { visit.hdrHistogramValues = newValue } }
    /// Auto Tone or white balance is measuring.
    private(set) var isMeasuring: Bool { get { visit.isMeasuring } set { visit.isMeasuring = newValue } }
    /// The loupe should show `frame` rather than its cached renditions.
    private(set) var showsLive: Bool { get { visit.showsLive } set { visit.showsLive = newValue } }
    /// Bumped for every new frame.
    private(set) var frameRevision = 0
    private(set) var frame: LiveRenderSession.Frame? { get { visit.frame } set { visit.frame = newValue } }

    /// The recorded name of the photo's look-up table ("" when the stack has
    /// none) when the library has no copy of it, so the photo renders
    /// without it (issue #397): what the Adjust tab's Look-Up Table group
    /// says. Taken from the newest photo frame (not a map) of the photo's own table (`show`),
    /// so a hovered table's frame or a drag of Intensity doesn't flicker it;
    /// nil before such a frame, and while the table would apply nothing
    /// (intensity 0, the group turned off).
    private(set) var missingLookTableName: String? {
        get { visit.missingLookTableName }
        set { visit.missingLookTableName = newValue }
    }
    /// The newest sharp frame of the part of the photo on screen, at 100%
    /// and above (viewport-render-1to1); nil when none applies.
    private(set) var regionFrame: LiveRegionRenderer.Frame? { get { visit.regionFrame } set { visit.regionFrame = newValue } }
    /// The part of the photo on screen at 100% and above, in unit coordinates
    /// of the photo as shown, origin at the top left; nil below 100%. A map or
    /// crop session over the photo doesn't change it: `canRenderRegion` says
    /// when a frame can use it.
    @ObservationIgnored private(set) var loupeViewport: CGRect?
    /// The caption's spinner while the loupe waits for a sharp frame of what
    /// was asked for (design §2.1).
    private(set) var isAwaitingSharpFrame: Bool { get { visit.isAwaitingSharpFrame } set { visit.isAwaitingSharpFrame = newValue } }
    /// The loupe is loading the full rendition that replaces a sharp frame
    /// after a change was saved (a kind of wait §2.1 names).
    var loupeAwaitsFullRendition: Bool {
        get { visit.loupeAwaitsFullRendition }
        set {
            let oldValue = visit.loupeAwaitsFullRendition
            visit.loupeAwaitsFullRendition = newValue
            guard loupeAwaitsFullRendition != oldValue else { return }
            if loupeAwaitsFullRendition { debugFullRenditionWaits += 1 }
            refreshSharpFrameWait()
        }
    }
    /// A full rendition is loading. The texture's decode waits for it: on the
    /// same GPU it lengthens the rendition's render.
    var loupeLoadsFullRendition: Bool {
        get { visit.loupeLoadsFullRendition }
        set {
            let oldValue = visit.loupeLoadsFullRendition
            visit.loupeLoadsFullRendition = newValue
            if oldValue, !loupeLoadsFullRendition { scheduleRegionPrepare() }
        }
    }
    private var sharpWaitTask: Task<Void, Never>? { get { visit.sharpWaitTask } set { visit.sharpWaitTask = newValue } }
    /// When the person last changed a value or moved the photo.
    @ObservationIgnored private var lastInputDate: Date = .distantPast
    /// The crop being edited, while the loupe shows the crop frame.
    private(set) var cropSession: CropSession? { get { visit.cropSession } set { visit.cropSession = newValue } }
    /// A version whose crop session starts once it has loaded (Crop from the grid).
    @ObservationIgnored private var cropsWhenReady: Int64?
    /// The whole photo with its other adjustments, under the crop frame.
    private(set) var cropImage: CGImage? { get { visit.cropImage } set { visit.cropImage = newValue } }
    /// The mask the Masks heading and the loupe's handles edit.
    var selectedMaskID: UUID? {
        get { visit.selectedMaskID }
        set {
            let oldValue = visit.selectedMaskID
            visit.selectedMaskID = newValue
            guard oldValue != selectedMaskID else { return }
            // Selecting another mask ends a detection's overlay flash (ai-masks design §9).
            endOverlayFlash()
            // Selecting a mask ends Edit Spots: one on-photo tool at a time (healing design §4).
            if selectedMaskID != nil { isEditingSpots = false }
            if selectedMask?.components.contains(where: { $0.shape.brushComponent }) != true { isBrushing = false }
            if showsMaskOverlay, state == .ready { showsLive = true; requestRender(interactive: false) }
            schedulePrefill()
        }
    }
    /// Shows the selected mask in red over the photo.
    var showsMaskOverlay = false {
        didSet {
            // The person's own toggle (the eye, the menu) ends a flash (ai-masks design §9).
            if !overlayFlashSets, isFlashingOverlay {
                isFlashingOverlay = false
                overlayFlashTask?.cancel()
            }
            guard oldValue != showsMaskOverlay, state == .ready else { return }
            noteInput()
            // Showing the overlay ends the sharpening map: the last asked for wins (design §6).
            if showsMaskOverlay, sharpeningMap.isShown {
                _ = sharpeningMap.end()
                // The same exit as endSharpeningMap: frees the full-resolution input.
                leaveSharpeningMap()
            }
            showsLive = true
            requestRender(interactive: false)
        }
    }
    /// Interactive frames may be reduced drafts (`LiveRenderSession`); off
    /// while the loupe is zoomed in.
    @ObservationIgnored var allowsDrafts = true
    /// Set by the loupe (issue #282): the headroom the display allows now,
    /// which live frames of a gain-map photo with the HDR choice on are
    /// fitted to (`LiveRenderSession.render`); nil while the loupe can't
    /// show HDR (the View setting, a display without extended range, a
    /// failed HDR version). A change while a frame is up renders it again
    /// for the new headroom.
    @ObservationIgnored var hdrDisplayHeadroom: Float? {
        didSet {
            guard hdrDisplayHeadroom != oldValue, state == .ready else { return }
            // The image under the crop frame follows too (design §8).
            if cropSession != nil, adjustments.hdrIsOn { renderCropImage() }
            // HDR coming on screen however it got there (View ▸ Show HDR, a display that gains
            // extended range) makes the HDR counts: a frame for the histogram (design §19.2, review F1).
            // At 100% too: a frame rendered for another headroom, or SDR, is not current (`requestRender`).
            let countsHDR = oldValue == nil && adjustments.hdrIsOn
            guard showsLive || countsHDR else { return }
            requestRender(interactive: false)
        }
    }
    /// The photo's file has a gain map macOS reads (`GainMap.exists`), so it
    /// has an HDR choice (issue #282, R1): known before the editor is ready.
    private(set) var hasGainMap: Bool { get { visit.hasGainMap } set { visit.hasGainMap = newValue } }

    /// The headroom a frame of `values` is rendered for: HDR only for values
    /// whose HDR choice is on (`LiveRenderSession` gives other files SDR).
    private func hdrHeadroom(for values: Adjustments) -> Float? {
        values.hdrIsOn ? hdrDisplayHeadroom : nil
    }
    /// Drags on the photo paint into the selected mask's brush.
    var isBrushing: Bool {
        // Painting needs the photo on screen.
        get { visit.isBrushing }
        set {
            visit.isBrushing = newValue
            if isBrushing {
                endSharpeningMap()
                pickingFringeSlot = nil
                isEditingSpots = false
            }
        }
    }
    /// The settings the next stroke paints with (its points are unused).
    var brushTemplate = BrushStroke(size: 0.03)
    /// Clicks on the photo add a color to the selected mask's color range.
    var isSamplingColor: Bool {
        get { visit.isSamplingColor }
        set {
            visit.isSamplingColor = newValue
            if isSamplingColor {
                endSharpeningMap()
                pickingFringeSlot = nil
                isEditingSpots = false
            }
        }
    }
    // MARK: Detection state (ai-masks design §4 to §9)

    /// A detection under way, until its result lands or it is cancelled: the
    /// stack does not hold it yet (design A3).
    var pendingDetection: PendingDetection? { get { visit.pendingDetection } set { visit.pendingDetection = newValue } }
    var detectionTask: Task<Void, Never>? { get { visit.detectionTask } set { visit.detectionTask = newValue } }
    /// What is known of the stored results the masks name, for captions; read off the main actor.
    var detectionResults: [String: MaskRasterStore.Lookup] = [:]
    @ObservationIgnored var detectionResultLoads: Set<String> = []
    /// Results landed detections found that no saved stack holds yet, by
    /// digest. A write of a stack that names one stores it in the same
    /// transaction (`apply`), whenever that write comes: at the landing, or
    /// after the lens frame question's Change (issue #399, code review C1).
    /// A result leaves only when such a write has succeeded, or when the
    /// session ends; a write of a stack that doesn't name it (a waiting spot
    /// nudge) leaves it alone.
    var unsavedRasters: [String: MaskRaster] { get { visit.unsavedRasters } set { visit.unsavedRasters = newValue } }
    /// Requests this session found unable to run on this Mac (design §4,
    /// Unavailable). Kept across photos: it is the Mac's, not the photo's.
    var unavailableRequests: Set<MaskRaster.Request> = []
    /// Components whose Update failed on this visit to the photo: the old
    /// result still applies, the caption says Failed (design §7).
    var failedUpdates: Set<DetectionComponentKey> { get { visit.failedUpdates } set { visit.failedUpdates = newValue } }
    /// The overlay is on only for the flash after a result lands (design §9).
    var isFlashingOverlay: Bool { get { visit.isFlashingOverlay } set { visit.isFlashingOverlay = newValue } }
    var overlayFlashTask: Task<Void, Never>? { get { visit.overlayFlashTask } set { visit.overlayFlashTask = newValue } }
    /// The flash itself is turning the overlay on or off.
    var overlayFlashSets: Bool { get { visit.overlayFlashSets } set { visit.overlayFlashSets = newValue } }
    /// What detections run with: Vision, or the debug script's stand-in (`DebugMaskDetector`).
    @ObservationIgnored var maskDetector: any MaskDetecting = VisionMaskDetector()

    // MARK: Camera matte state (portrait-depth-mattes design §3 to §7)

    /// The open photo's camera mattes, read off the main actor when it opens;
    /// nil until then (Loading), and for a photo not open.
    var cameraMatteSurvey: CameraMatteSurvey? { get { visit.cameraMatteSurvey } set { visit.cameraMatteSurvey = newValue } }
    var cameraMatteTask: Task<Void, Never>? { get { visit.cameraMatteTask } set { visit.cameraMatteTask = newValue } }
    /// This visit to the photo has posted its Can't be read warning (design §7).
    var cameraMatteWarned: Bool { get { visit.cameraMatteWarned } set { visit.cameraMatteWarned = newValue } }
    /// States the debug script forces (design §12, 3): never a setting, kept
    /// until the script changes them.
    var cameraMatteOverride: [CameraMatteKind: CameraMatteRowState] = [:]

    // MARK: Spots state (healing design §4, §15)

    /// Edit Spots is on: a click on the photo adds a spot, a click on one
    /// selects it, a drag moves it. Never saved, never an undo step; one
    /// on-photo tool at a time, the last asked for wins (design §4).
    var isEditingSpots: Bool {
        get { visit.isEditingSpots }
        set {
            let oldValue = visit.isEditingSpots
            visit.isEditingSpots = newValue
            guard oldValue != isEditingSpots else { return }
            spotNotice = nil
            if isEditingSpots {
                endSharpeningMap()
                pickingFringeSlot = nil
                isBrushing = false
                isSamplingColor = false
                selectedMaskID = nil
                showsOriginal = false
                // The overlay starts shown each time the tool is turned on (design §4).
                showsSpotOverlay = true
            } else {
                selectedSpotID = nil
                spotPlacements.removeAll()
                commitSpotNudge()
            }
        }
    }
    /// The spot the Spots heading and the loupe's handles edit.
    var selectedSpotID: UUID? {
        get { visit.selectedSpotID }
        set {
            let oldValue = visit.selectedSpotID
            visit.selectedSpotID = newValue
            if oldValue != selectedSpotID { commitSpotNudge() }
        }
    }
    /// The spot rings and the selected spot's source are drawn; hidden, every click adds.
    var showsSpotOverlay = true
    /// What the next spot gets: the values last set (design §3), kept as preferences.
    var spotTemplate = SpotTemplate.stored() {
        didSet { if spotTemplate != oldValue { spotTemplate.store() } }
    }
    /// Why the last click added nothing, until the next action (design §3's caption).
    var spotNotice: SpotNotice? { get { visit.spotNotice } set { visit.spotNotice = newValue } }
    /// Clicks waiting for their automatic source, in order (output unit coordinates).
    var spotPlacements: [CGPoint] { get { visit.spotPlacements } set { visit.spotPlacements = newValue } }
    var spotPlacementTask: Task<Void, Never>? { get { visit.spotPlacementTask } set { visit.spotPlacementTask = newValue } }
    /// Choose Source Automatically, while it finds the source.
    var spotSourceTask: Task<Void, Never>? { get { visit.spotSourceTask } set { visit.spotSourceTask = newValue } }
    /// A held option-arrow nudge: committed as one undo step once the keys stop (design §6).
    var spotNudge: (name: String, task: Task<Void, Never>)? { get { visit.spotNudge } set { visit.spotNudge = newValue } }
    /// One screen point of the loupe at its zoom, in output unit coordinates:
    /// how far an option-arrow nudge moves (design §6). Set by the loupe.
    @ObservationIgnored var spotNudgeStep = CGSize(width: 0.001, height: 0.001)

    /// The mask frame's size in pixels, from the latest frame: its proportions
    /// place masks on screen.
    private(set) var maskFrameSize: CGSize? { get { visit.maskFrameSize } set { visit.maskFrameSize = newValue } }
    /// The stroke being painted: its mask, component and index.
    var paintingStroke: (mask: UUID, component: Int, stroke: Int)? { get { visit.paintingStroke } set { visit.paintingStroke = newValue } }
    /// The camera's crop of a RAW file's whole sensor, if it has one.
    private(set) var cameraRect: CropRect? { get { visit.cameraRect } set { visit.cameraRect = newValue } }
    /// What the open photo's file says about correcting its lens (issue #87):
    /// read with the photo, by the rule every render of it uses.
    private(set) var lensState: CameraLensState? { get { visit.lensState } set { visit.lensState = newValue } }
    /// The frame question (design §6) was answered Change on this visit to
    /// the photo, with this many masks and spots: asked again only after one
    /// is added, or on the next visit.
    var lensFrameAnswer: Int? { get { visit.lensFrameAnswer } set { visit.lensFrameAnswer = newValue } }
    /// The frame question is up; the change waits for its answer.
    var isAskingLensFrame = false
    /// Changes once the Lens kernels' compile has ended (`lensStatus`).
    private(set) var lensKernelsRevision = 0
    /// The next commit is Reset All, which never asks (design §6).
    var commitSkipsLensQuestion: Bool { get { visit.commitSkipsLensQuestion } set { visit.commitSkipsLensQuestion = newValue } }

    /// Shows the photo without adjustments (before/after).
    var showsOriginal: Bool {
        get { visit.showsOriginal }
        set {
            let oldValue = visit.showsOriginal
            visit.showsOriginal = newValue
            guard oldValue != showsOriginal, state == .ready else { return }
            // Show Original ends the sharpening map, by any path: the last asked for wins (design §6).
            if showsOriginal { endSharpeningMap() }
            noteInput()
            if showsOriginal {
                showsLive = true
                requestRender(interactive: false)
            } else if adjustments == committed, missingLookTableName == nil {
                // The cached preview already shows the saved adjustments. (With the table
                // missing there is none: a frame is rendered, which also says whether the
                // table arrived while the original was shown; code review C6.)
                showsLive = false
                // Show Original left the texture at no adjustments' settings:
                // the next drag starts from the saved ones (R1, code review C4).
                scheduleRegionPrepare()
            } else {
                requestRender(interactive: false)
            }
        }
    }

    // MARK: Sharpening map state

    /// Whether a map is asked for, and what it suspended (design §6). One
    /// slot serves both maps (chromatic-aberration design §6): `mapKind` says
    /// which; switching maps keeps what the first suspended.
    private(set) var sharpeningMap: SharpeningMapState { get { visit.sharpeningMap } set { visit.sharpeningMap = newValue } }
    /// The map the slot holds while `sharpeningMap.isShown`.
    private(set) var mapKind: LiveRenderSession.Content { get { visit.mapKind } set { visit.mapKind = newValue } }
    var showsSharpeningMap: Bool { sharpeningMap.isShown && mapKind == .sharpeningMap }
    var showsFringeMap: Bool { sharpeningMap.isShown && mapKind == .fringeMap }
    /// What the fringe map on screen says (badge, legend, VoiceOver); nil
    /// while it is not on screen.
    private(set) var shownFringeMap: FringeMapStatus? { get { visit.shownFringeMap } set { visit.shownFringeMap = newValue } }
    /// What frames show now: the photo, or the map asked for. The fringe map
    /// is suspended while an eyedropper is armed (chromatic-aberration design §6).
    var currentContent: LiveRenderSession.Content {
        guard sharpeningMap.isShown else { return .photo }
        return mapKind == .fringeMap && pickingFringeSlot != nil ? .photo : mapKind
    }

    // MARK: Color fringes and alignment state

    /// The fringe slot whose eyedropper is armed (1 or 2), nil when none
    /// (chromatic-aberration design §4). Never saved, never an undo step.
    var pickingFringeSlot: Int? {
        get { visit.pickingFringeSlot }
        set {
            let oldValue = visit.pickingFringeSlot
            visit.pickingFringeSlot = newValue
            guard oldValue != pickingFringeSlot else { return }
            fringePickRefused = false
            if pickingFringeSlot != nil { fringePixelsUnreadable = false }
            syncSamplePixels()
            if pickingFringeSlot != nil {
                // One picking or painting tool at a time; the photo being edited.
                isBrushing = false
                isSamplingColor = false
                isEditingSpots = false
                if showsSharpeningMap { endSharpeningMap() }
                showsOriginal = false
            }
            guard state == .ready else { return }
            if fringeSlotIsReplaced(oldValue) || fringeSlotIsReplaced(pickingFringeSlot) || showsFringeMap {
                showsLive = true
                requestRender(interactive: false)
            }
        }
    }
    /// The pixels picks sample, held while a slot is picking (status.md OQ14);
    /// nil until the first render is done, or after a change that alters them.
    private(set) var fringeSamplePixels: FringeSamplePixels? { get { visit.fringeSamplePixels } set { visit.fringeSamplePixels = newValue } }
    private var samplePixelsTask: Task<FringeSamplePixels?, Never>? { get { visit.samplePixelsTask } set { visit.samplePixelsTask = newValue } }
    private var samplePixelsKey: AdjustmentEditor.SamplePixelsKey? { get { visit.samplePixelsKey } set { visit.samplePixelsKey = newValue } }
    /// A context of its own, so holding the pixels never queues behind a preview or slows a live frame.
    @ObservationIgnored private lazy var samplePixelsEngine = RenderEngine(contextCount: 1, name: "pixel-magnifier")
    struct SamplePixelsKey: Equatable {
        var source: URL
        var settings: RAWDecodeSettings
        var alignment: ColorAlignment
        /// The picker reads the image after the lens corrections (issue #87, AC5).
        var lens: LensCorrectionPlan
    }
    /// The last click while picking found almost no color (design §4).
    private(set) var fringePickRefused: Bool { get { visit.fringePickRefused } set { visit.fringePickRefused = newValue } }
    /// Picking ended because the pixels couldn't be read (design §19 DQ-4).
    private(set) var fringePixelsUnreadable: Bool { get { visit.fringePixelsUnreadable } set { visit.fringePixelsUnreadable = newValue } }
    /// The debug script's way to make the sampled render fail (DR22) without touching a file.
    @ObservationIgnored var debugFailsSamplePixels = false
    /// The last sample: where it was taken (mask frame, unit) and whether it was refused.
    private(set) var lastFringeSample: (point: CGPoint, refused: Bool)? { get { visit.lastFringeSample } set { visit.lastFringeSample = newValue } }
    private var fringePickTask: Task<Void, Never>? { get { visit.fringePickTask } set { visit.fringePickTask = newValue } }
    /// When the last pick landed (the double-click after it is ignored).
    var lastFringePick: Date? { get { visit.lastFringePick } set { visit.lastFringePick = newValue } }
    /// The full-resolution frame of a replaced slot's preview is still rendering 0.5 s on.
    private(set) var isRefiningPickPreview: Bool { get { visit.isRefiningPickPreview } set { visit.isRefiningPickPreview = newValue } }
    /// Each filled slot's color as a pixel of it looks in the photo now (linear Rec. 2020).
    private(set) var fringeSwatches: [Int: SIMD3<Double>] { get { visit.fringeSwatches } set { visit.fringeSwatches = newValue } }
    private var swatchTask: Task<Void, Never>? { get { visit.swatchTask } set { visit.swatchTask = newValue } }
    /// Align automatically is measuring this photo.
    private(set) var isMeasuringAlignment: Bool { get { visit.isMeasuringAlignment } set { visit.isMeasuringAlignment = newValue } }
    /// The last measurement of this photo failed (its original could not be read).
    private(set) var alignmentMeasureFailed: Bool { get { visit.alignmentMeasureFailed } set { visit.alignmentMeasureFailed = newValue } }
    private var alignmentTask: Task<Void, Never>? { get { visit.alignmentTask } set { visit.alignmentTask = newValue } }
    /// Auto Tone or Auto White Balance, measuring (`measure`): cancelled with the photo.
    private var autoMeasureTask: Task<Void, Never>? { get { visit.autoMeasureTask } set { visit.autoMeasureTask = newValue } }
    /// Measures a hovered preset's automatic alignment on this photo.
    private var hoverAlignmentTask: Task<Void, Never>? { get { visit.hoverAlignmentTask } set { visit.hoverAlignmentTask = newValue } }
    /// What the sharpening map on screen says (badge, legend, VoiceOver);
    /// nil while the photo is on screen. Set with the frame that shows it,
    /// so nothing claims a map that is not on screen (design §5).
    private(set) var shownSharpeningMap: SharpeningMapStatus? { get { visit.shownSharpeningMap } set { visit.shownSharpeningMap = newValue } }
    /// The full-resolution map is still rendering about 0.5 s after the last input.
    private(set) var isRefiningSharpeningMap: Bool { get { visit.isRefiningSharpeningMap } set { visit.isRefiningSharpeningMap = newValue } }
    /// The loupe is zoomed in: the refined map renders at full size, not the fit size.
    @ObservationIgnored var loupeIsZoomed = false {
        didSet {
            guard loupeIsZoomed != oldValue else { return }
            // Another size: map frames from the kept input get another try (issue #72).
            keptMapFrames.reset()
            if refinementWanted != nil { scheduleMapRefinement() }
        }
    }
    private var mapRefiner: SharpeningMapRefiner? { get { visit.mapRefiner } set { visit.mapRefiner = newValue } }
    /// Map frames drawn from the refiner's kept input at this zoom: after a
    /// run of them over the live frames' budget, the estimate again until
    /// the zoom or the photo changes, or the map is shown anew (issue #72,
    /// designer review F1).
    private var keptMapFrames: SharpeningMapLiveFrame.KeptFrames { get { visit.keptMapFrames } set { visit.keptMapFrames = newValue } }
    /// Map frames are estimates again because kept-input ones were too slow (for the debug script).
    var keptMapFramesOverBudget: Bool { !keptMapFrames.usesKeptInput }
    /// The size a refinement of the map renders at now: the session's frame size at fit, whole zoomed in.
    private var mapLongEdge: Int? { loupeIsZoomed ? nil : session?.longEdge }
    /// Map frames drawn from the kept full-resolution input (for the debug script).
    @ObservationIgnored private(set) var debugKeptMapFrames = 0
    /// The full-resolution map's input is held (for the debug script).
    var holdsFullResolutionMap: Bool { mapRefiner != nil }
    private var mapRefineTask: Task<Void, Never>? { get { visit.mapRefineTask } set { visit.mapRefineTask = newValue } }
    private var mapRefinement: RenderCancellation? { get { visit.mapRefinement } set { visit.mapRefinement = newValue } }
    /// Tells the spinner of a superseded refinement from the current one's.
    @ObservationIgnored private var mapRefineGeneration = 0

    // MARK: Machine learning noise reduction state

    /// What machine learning noise reduction does for the values being
    /// edited (ml-denoise design §3): the inspector's check box, caption,
    /// and Color row read it. Nil until the photo is ready.
    private(set) var machineLearning: MachineLearningNoiseReduction.Status? { get { visit.machineLearning } set { visit.machineLearning = newValue } }
    /// Why the values on screen (a hover preview's included) asked for it
    /// and did not get it: the caption's badge and the canvas's VoiceOver
    /// value (design §6). Changes with the frame that shows it.
    private(set) var machineLearningNotApplied: MachineLearningNoiseReduction.Reason? { get { visit.machineLearningNotApplied } set { visit.machineLearningNotApplied = newValue } }
    /// The loupe has waited more than 0.5 s for a frame decoded with it (design §6).
    private(set) var isAwaitingMachineLearningFrame: Bool { get { visit.isAwaitingMachineLearningFrame } set { visit.isAwaitingMachineLearningFrame = newValue } }
    /// The latest values asked for whose frame decodes with it, until that frame arrives.
    private var awaitedMachineLearningValues: Adjustments? { get { visit.awaitedMachineLearningValues } set { visit.awaitedMachineLearningValues = newValue } }
    private var machineLearningSpinnerTask: Task<Void, Never>? { get { visit.machineLearningSpinnerTask } set { visit.machineLearningSpinnerTask = newValue } }
    /// The loupe had the photo's preview cached when it arrived, so the
    /// first frame (for the histogram) is not something the person waits on.
    private var previewWasCached: Bool { get { visit.previewWasCached } set { visit.previewWasCached = newValue } }
    /// An offline photo's stack asks for it (only "this Mac" can be told then).
    private var offlineAsksMachineLearning: Bool { get { visit.offlineAsksMachineLearning } set { visit.offlineAsksMachineLearning = newValue } }
    /// The cached preview the photo arrived with is a fallback from a failed
    /// machine learning decode of the saved values: S8 shows with it until a
    /// frame says otherwise (design §15, DQ-3).
    private var arrivedWithFailedFallback: Bool { get { visit.arrivedWithFailedFallback } set { visit.arrivedWithFailedFallback = newValue } }

    private var committed: Adjustments { get { visit.committed } set { visit.committed = newValue } }

    /// The values last saved for the photo; `adjustments` runs ahead of them
    /// while a control is being dragged.
    var savedAdjustments: Adjustments { committed }
    private(set) var sourceURL: URL? { get { visit.sourceURL } set { visit.sourceURL = newValue } }
    private var session: LiveRenderSession? { get { visit.session } set { visit.session = newValue } }
    /// Full-resolution region frames at 100% and above.
    private var regionRenderer: LiveRegionRenderer? { get { visit.regionRenderer } set { visit.regionRenderer = newValue } }
    private var regionPrepareTask: Task<Void, Never>? { get { visit.regionPrepareTask } set { visit.regionPrepareTask = newValue } }
    private var regionPrepareCancellation: RenderCancellation? { get { visit.regionPrepareCancellation } set { visit.regionPrepareCancellation = newValue } }
    private var loadTask: Task<Void, Never>? { get { visit.loadTask } set { visit.loadTask = newValue } }
    /// The load that is ready but has yet to ask for its first frame (it
    /// waits 250 ms for one), by `loads`: `isRenderSettled` holds only after
    /// that. Numbered so a cancelled load of the same photo, opened again,
    /// can't clear the new load's.
    private var loadAwaitingFirstFrame: Int? { get { visit.loadAwaitingFirstFrame } set { visit.loadAwaitingFirstFrame = newValue } }
    @ObservationIgnored private var loads = 0
    private var renderTask: Task<Void, Never>? { get { visit.renderTask } set { visit.renderTask = newValue } }
    private var cropImageTask: Task<Void, Never>? { get { visit.cropImageTask } set { visit.cropImageTask = newValue } }
    private var pendingRender: (values: Adjustments, interactive: Bool, cancellation: RenderCancellation?)? { get { visit.pendingRender } set { visit.pendingRender = newValue } }
    /// The full-quality render that follows a drag (on release, or after a
    /// pause), cancelled when new input arrives.
    private var refinement: RenderCancellation? { get { visit.refinement } set { visit.refinement = newValue } }
    private var refineTask: Task<Void, Never>? { get { visit.refineTask } set { visit.refineTask = newValue } }
    /// Fills the session's stage cache for the selected mask on idle.
    private var prefill: RenderCancellation? { get { visit.prefill } set { visit.prefill = newValue } }
    private var prefillTask: Task<Void, Never>? { get { visit.prefillTask } set { visit.prefillTask = newValue } }
    private var lastFrameWasInteractive: Bool { get { visit.lastFrameWasInteractive } set { visit.lastFrameWasInteractive = newValue } }
    /// `frame` (the whole-photo one) is a draft of a change under way.
    private var wholeFrameIsInteractive: Bool { get { visit.wholeFrameIsInteractive } set { visit.wholeFrameIsInteractive = newValue } }
    private var wholeFrameIsStale: Bool { get { visit.wholeFrameIsStale } set { visit.wholeFrameIsStale = newValue } }
    private var regionFrameIsStale: Bool { get { visit.regionFrameIsStale } set { visit.regionFrameIsStale = newValue } }
    private var tableArrivals: Int { get { visit.tableArrivals } set { visit.tableArrivals = newValue } }
    /// The frame being rendered is a draft.
    private var renderingInteractive: Bool { get { visit.renderingInteractive } set { visit.renderingInteractive = newValue } }
    private var isChanging: Bool { get { visit.isChanging } set { visit.isChanging = newValue } }
    /// Values shown without being applied (a table hovered in a menu).
    private var previewValues: Adjustments? { get { visit.previewValues } set { visit.previewValues = newValue } }
    /// Values are being previewed (a hovered preset or table); read by the
    /// debug script's `hover`.
    private(set) var isPreviewing: Bool { get { visit.isPreviewing } set { visit.isPreviewing = newValue } }
    /// The values a preview shows, for the debug script's `hover`.
    var debugPreviewValues: Adjustments? { previewValues }
    /// The loupe showed its cached rendition when the preview began.
    private var previewRestoresCache: Bool { get { visit.previewRestoresCache } set { visit.previewRestoresCache = newValue } }
    /// Hashes saved while this photo was open; their renditions are deleted
    /// when it closes, except the last one.
    private var sessionHashes: Set<String> { get { visit.sessionHashes } set { visit.sessionHashes = newValue } }

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "edits")

    // MARK: Following the loupe

    /// Called by the loupe with the photo it shows (nil when it closes).
    func follow(_ newItem: CatalogItem?) {
        if let newItem, newItem.versionID == item?.versionID {
            item = newItem
            return
        }
        // Moving to another photo (or closing the loupe) keeps the crop being edited.
        endCrop(save: true)
        endVisit()
        item = newItem
        guard let newItem, let library else {
            state = .idle
            return
        }
        if newItem.isVideo {
            state = .video
            return
        }
        guard let url = library.sourceURL(for: newItem) else {
            state = .offline
            loadOfflineMachineLearning(newItem, catalog: library.catalog, writes: library.writes)
            return
        }
        state = .loading
        sourceURL = url
        // The camera's mattes, on their own: the photo is ready without them (design §3).
        surveyCameraMattes(url, versionID: newItem.versionID)
        let catalog = library.catalog
        let generator = library.previews.interactiveGenerator
        let colorSpace = library.previews.displayColorSpace
        let versionID = newItem.versionID
        let cache = library.previews.cache
        let previewKey = library.previewRequest(for: newItem, tier: .preview)?.key
        let writes = library.writes
        // The Lens kernels compile once, the first time; not on the first frame that needs them.
        prepareLensKernelsOnce()
        loads += 1
        let load = loads
        loadTask = Task {
            let fileIsRaw = SupportedFormats.isRaw(pathExtension: url.pathExtension)
            let defaults = fileIsRaw
                ? await Task.detached(priority: .userInitiated) { RawDefaults(source: url) }.value : nil
            // The defaults exist exactly for a raw the system decoder reads
            // (`SystemRAWDecoder`): one read of the file answers both.
            let systemDecodes = defaults != nil
            // A raw the system decoder does not read: its as-shot white balance from LibRaw's
            // read of the header, before the tab lays out (design §12).
            let fallbackColor = fileIsRaw && !systemDecodes
                ? await Task.detached(priority: .userInitiated) { LibRawDecoder.cameraColor(url) }.value : nil
            // The file's lens: the decoder's own correction, or the tables Auto can use (issue #87).
            let lens = await Task.detached(priority: .userInitiated) {
                CameraLensState.read(url, systemDecodes: systemDecodes,
                                     decoderCorrects: defaults?.lensCorrectedByDecoder ?? false)
            }.value
            // A camera frame is undone only by the system decoder's whole-sensor decode.
            let camera = systemDecodes
                ? await Task.detached(priority: .userInitiated) { CameraFrame.rect(of: url) }.value : nil
            let cached = await Task.detached(priority: .userInitiated) { previewKey.map(cache.contains) ?? false }.value
            let fallback = previewKey.flatMap(cache.sessionOnlyReason)
            // The file's header only; never true for a raw.
            let monochrome = fileIsRaw ? false
                : await Task.detached(priority: .userInitiated) { SourceColorModel.isMonochrome(url) }.value
            // Whether it has an HDR choice (issue #282), from the file's header.
            let gainMap = fileIsRaw ? false
                : await Task.detached(priority: .userInitiated) { GainMap.exists(url) }.value
            guard !Task.isCancelled, item?.versionID == versionID else { return }
            // Through the write chain: a save of this photo can still be
            // queued (it was left and opened again before the save landed).
            // Loaded from before it, the next change would write the older
            // values back and drop that save (editor-follow-edit-drop).
            do {
                try await writes.read {
                    try await catalog.version(id: versionID)?.decodedEditStack() ?? .identity
                } apply: { stack in
                    guard item?.versionID == versionID else { return }
                    let loaded = Adjustments(stack: stack)
                    adjustments = loaded
                    committed = loaded
                    rawDefaults = defaults
                    isRaw = systemDecodes
                    usesFallbackDecoder = fileIsRaw && !systemDecodes
                    whiteBalanceControls = WhiteBalanceControls(systemDefaults: defaults,
                                                                usesFallbackDecoder: usesFallbackDecoder,
                                                                fallbackColor: fallbackColor)
                    previewWasCached = cached
                    arrivedWithFailedFallback = fallback == .failed
                    if let fallback { learnUnavailability(fallback) }
                    cameraRect = camera
                    lensState = lens
                    sourceIsMonochrome = monochrome
                    hasGainMap = gainMap
                    library.loupeDisplay.noteGainMap(gainMap, for: newItem)
                    if newItem.hdr != stack.hdrChoice {
                        // The catalog's copy of the choice disagrees with the stack (a write by an older
                        // build): the stack wins.
                        library.showSavedEditStack(stack, forVersion: versionID)
                        item?.hdr = stack.hdrChoice
                    }
                    session = LiveRenderSession(source: url, generator: generator, colorSpace: colorSpace,
                                                systemDecodesRaw: systemDecodes)
                    regionRenderer = LiveRegionRenderer(source: url, generator: generator, colorSpace: colorSpace,
                                                        systemDecodesRaw: systemDecodes)
                    state = .ready
                    loadAwaitingFirstFrame = load
                    refreshMachineLearning()
                    refreshFringeSwatches()
                    if cropsWhenReady == versionID {
                        cropsWhenReady = nil
                        beginCrop()
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, item?.versionID == versionID else { return }
                state = .unreadable(EditStack.ReadFailure(error))
                return
            }
            defer { if loadAwaitingFirstFrame == load { loadAwaitingFirstFrame = nil } }
            guard item?.versionID == versionID, state == .ready else { return }
            scheduleRegionPrepare()
            // A frame for the histogram, once the person settles on this photo.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, item?.versionID == versionID else { return }
            requestRender(interactive: false)
        }
    }

    /// Loads the open photo again (the debug script, after changing what this Mac reports).
    func reload() {
        let current = item
        follow(nil)
        follow(current)
    }

    /// Ends the visit to the photo open now (issue #404): the saves the visit
    /// owes that photo, what outlives it, then a new `PhotoVisit`. The crop
    /// being edited is saved before this (`follow`). Nothing of the photo is
    /// reset by hand: replacing the visit runs none of its properties'
    /// handlers, so none can ask for a render or a save for the photo being
    /// left (issue #409).
    private func endVisit() {
        // 1. A run of spot nudges still waiting is saved to the photo being
        // left, as one undo step, while it is ready and `committed` still
        // holds its values (status.md R1).
        commitSpotNudge()
        // 2. What outlives the visit: a flash ends, turning the overlay (a
        // preference) off (R2); the map ends, and the overlay it suspended
        // comes back below (R3). Leaving the photo stops a detection and
        // adds nothing (AC3): its task is cancelled with the others.
        endOverlayFlash()
        let restore = sharpeningMap.end()
        // Show Original turned off by leaving was input: the caption
        // spinner's clock restarts (its handler's `noteInput`, R9).
        if showsOriginal, state == .ready { lastInputDate = Date() }
        // 3. The renditions of this visit's intermediate edits (R4).
        pruneRenditions()
        // 4. Everything the visit started stops (R5), the two tasks no hand
        // reset cancelled included (F2, F3). A map refinement's spinner
        // checks the generation, which outlives the visit.
        visit.cancelAll()
        mapRefineGeneration += 1
        // 5. The next photo starts from nothing (F4, F6).
        visit = PhotoVisit()
        if restore.overlay {
            // With no session this renders nothing; drop what it asked for.
            showsMaskOverlay = true
            pendingRender = nil
            showsLive = false
        }
    }

    /// Deletes the cached renditions of intermediate edits of the photo being closed.
    private func pruneRenditions() {
        guard let item, let library else { return }
        let keep: Set<String> = [committed.editStack.renderHash, EditStack.identity.renderHash]
        for hash in sessionHashes.subtracting(keep) {
            for tier in PreviewTier.allCases {
                if let key = PreviewCacheKey(contentHash: item.contentHash, editStackHash: hash, tier: tier) {
                    library.previews.cache.remove(key)
                }
            }
        }
        sessionHashes = []
    }

    // MARK: Changing values

    /// Applies a change from a control. `actionName` names the undo step.
    func change(_ actionName: String, phase: EditPhase, _ body: (inout Adjustments) -> Void) {
        // While the lens frame question is up, nothing else changes the photo
        // (a menu's key equivalent included): the answer decides one change
        // (code review Q3).
        guard state == .ready, !isAskingLensFrame else { return }
        // A slider drag ends a detection's overlay flash (ai-masks design §9).
        if phase == .changing { endOverlayFlash() }
        // A run of spot nudges still waiting to be saved is its own undo step (code review C1).
        if SpotNudgeRule.savesPendingFirst(pending: spotNudge?.name, incoming: actionName, committing: phase == .committed) {
            commitSpotNudge()
        }
        // New input: a pending full-quality render or cache fill is out of date.
        refineTask?.cancel()
        refinement?.cancel()
        prefillTask?.cancel()
        prefill?.cancel()
        stopMapRefinement()
        noteInput()
        var next = adjustments
        body(&next)
        next.enableModules(changedFrom: adjustments)
        isPreviewing = false
        previewValues = nil
        showsOriginal = false
        isChanging = phase == .changing
        if next != adjustments {
            if next.colorAlignment != adjustments.colorAlignment { alignmentMeasureFailed = false }
            fringePixelsUnreadable = false
            adjustments = next
            sharpeningMap.valuesChanged()
            showsLive = true
            refreshMachineLearning()
            refreshFringeSwatches()
            syncSamplePixels()
            requestRender(interactive: phase == .changing)
            if cropSession != nil, phase == .committed { renderCropImage() }
        } else if phase == .committed, lastFrameWasInteractive || renderingInteractive
                    || pendingRender?.interactive == true {
            // The drag's frames were drafts: render the final one at full quality.
            requestRender(interactive: false)
        }
        if phase == .committed { commit(actionName) }
    }

    /// Back to the defaults for one heading.
    func reset(_ section: Adjustments.Section) {
        change(String(localized: "Reset \(AdjustText.title(section))", comment: "Undo action name; the heading's name"),
               phase: .committed) { $0 = $0.resetting(section) }
    }

    /// Turns a group's edits off (kept, not rendered) or back on, as one undo step.
    func setEnabled(_ group: Adjustments.Group, _ isEnabled: Bool) {
        let title = AdjustText.title(group)
        change(isEnabled ? String(localized: "Turn On \(title)", comment: "Undo action name; the group's name")
                         : String(localized: "Turn Off \(title)", comment: "Undo action name; the group's name"),
               phase: .committed) { $0.setEnabled(group, isEnabled) }
    }

    /// Turns every edited group of a heading off or back on, as one undo step.
    func setEnabled(_ section: Adjustments.Section, _ isEnabled: Bool) {
        let title = AdjustText.title(section)
        change(isEnabled ? String(localized: "Turn On \(title)", comment: "Undo action name; the group's name")
                         : String(localized: "Turn Off \(title)", comment: "Undo action name; the group's name"),
               phase: .committed) { values in
            for group in section.groups where values.isModified(group) {
                values.setEnabled(group, isEnabled)
            }
        }
    }

    func resetAll() {
        // It clears the masks and spots with the rest: nothing to ask (design §6).
        commitSkipsLensQuestion = true
        defer { commitSkipsLensQuestion = false }
        change(String(localized: "Reset Adjustments", comment: "Undo action name"), phase: .committed) {
            $0 = $0.resettingAll()
        }
    }

    /// The photo's HDR choice can be changed here now (issue #282, design
    /// §2.1, §2.2, §5 reason 1): a gain-map photo, not cropping, and its
    /// original online. A photo whose volume goes away while it is open
    /// keeps its Adjust tab, but not a way to change the choice (QA Q2);
    /// it comes back with the volume.
    var canSetHDR: Bool {
        guard hasGainMap, cropSession == nil, let item, let library else { return false }
        return !library.isOffline(item)
    }

    /// Turns the photo's HDR choice on or off, one undo step and one History
    /// entry (issue #282, design §2.3). Only for a gain-map photo whose
    /// original is online (`canSetHDR`).
    func setHDR(_ isOn: Bool) {
        guard canSetHDR, adjustments.hdrIsOn != isOn else { return }
        change(isOn ? HDRText.turnOn
                    : HDRText.turnOff,
               phase: .committed) { $0.hdrIsOn = isOn }
    }

    func toggleOriginal() {
        guard state == .ready, cropSession == nil else { return }
        // While the map is shown, this shows the original (which ends the map).
        if sharpeningMap.isShown {
            showsOriginal = true
            return
        }
        showsOriginal.toggle()
    }

    // MARK: Sharpening map

    /// The map can be shown: an editable photo, not cropping. (Review mode
    /// is the model's rule, `LibraryModel.canShowSharpeningMap`.)
    var canShowSharpeningMap: Bool {
        state == .ready && cropSession == nil && cropImageTask == nil
    }

    /// Shows the sharpening map in place of the photo. It suspends the mask
    /// overlay and Show Original and turns the mask tools off; the photo
    /// stays until the first map frame is ready.
    func showSharpeningMap() {
        showMap(.sharpeningMap)
    }

    /// Shows `kind` in the map slot. Over the other map it takes its place
    /// and keeps what that one suspended (chromatic-aberration design §6).
    func showMap(_ kind: LiveRenderSession.Content) {
        guard canShowSharpeningMap, kind.isMap else { return }
        if sharpeningMap.isShown {
            guard mapKind != kind else { return }
            stopMapRefinement()
            if kind == .sharpeningMap { pickingFringeSlot = nil }
            mapKind = kind
            requestRender(interactive: false)
            return
        }
        isBrushing = false
        isSamplingColor = false
        isEditingSpots = false
        if kind == .sharpeningMap { pickingFringeSlot = nil }
        mapKind = kind
        sharpeningMap.show(overlay: showsMaskOverlay, original: showsOriginal)
        showsMaskOverlay = false
        showsOriginal = false
        requestRender(interactive: false)
    }

    /// The person hid the map: the loupe goes back to what it showed,
    /// with the overlay and Show Original if they were on (design §6).
    func hideSharpeningMap() {
        guard sharpeningMap.isShown else { return }
        let restore = sharpeningMap.hide()
        leaveSharpeningMap()
        if restore.overlay { showsMaskOverlay = true }
        if restore.original { showsOriginal = true }
        requestRender(interactive: false)
    }

    /// Something that needs the photo ended the map: the overlay's
    /// preference comes back, Show Original does not.
    func endSharpeningMap() {
        guard sharpeningMap.isShown else { return }
        let restore = sharpeningMap.end()
        leaveSharpeningMap()
        if restore.overlay { showsMaskOverlay = true }
        requestRender(interactive: false)
    }

    /// Stops refining and frees the full-resolution map's memory. The map
    /// stays on screen until the photo's frame replaces it.
    private func leaveSharpeningMap() {
        stopMapRefinement()
        mapRefiner = nil
        keptMapFrames.reset()
        mapKind = .sharpeningMap
    }

    private func stopMapRefinement() {
        mapRefineTask?.cancel()
        mapRefineTask = nil
        mapRefinement?.cancel()
        mapRefinement = nil
        mapRefineGeneration += 1
        if isRefiningSharpeningMap { isRefiningSharpeningMap = false }
        if isRefiningPickPreview { isRefiningPickPreview = false }
    }

    /// Once input pauses for about 150 ms, renders the map from the
    /// full-resolution master at the loupe's zoom (prd.md R6); the estimate
    /// stays on screen until it is ready. A spinner shows if it is still
    /// running about 0.5 s after the last input.
    /// What a refinement would render now (design §4, §6).
    private var refinementWanted: LoupeRefinement? {
        LoupeRefinement.wanted(content: currentContent, replacesSlot: fringeSlotIsReplaced(pickingFringeSlot), isZoomed: loupeIsZoomed)
    }

    private func scheduleMapRefinement() {
        stopMapRefinement()
        let content = currentContent
        guard let wanted = refinementWanted, let session, let url = sourceURL, let library else { return }
        let refinesPhoto = wanted == .photoWithoutSlot
        let refiner = mapRefiner ?? SharpeningMapRefiner(source: url, generator: library.previews.interactiveGenerator,
                                                         colorSpace: library.previews.displayColorSpace,
                                                         systemDecodesRaw: isRaw)
        mapRefiner = refiner
        let values = refinesPhoto ? valuesOnScreen : (previewValues ?? adjustments)
        let longEdge = loupeIsZoomed ? nil : session.longEdge
        let generation = mapRefineGeneration
        mapRefineTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, content == currentContent, pendingRender == nil else { return }
            let token = RenderCancellation()
            mapRefinement = token
            debugRefinementStarts += 1
            let spinner = Task {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled, generation == mapRefineGeneration {
                    if refinesPhoto { isRefiningPickPreview = true } else { isRefiningSharpeningMap = true }
                }
            }
            defer {
                spinner.cancel()
                if generation == mapRefineGeneration {
                    isRefiningSharpeningMap = false
                    isRefiningPickPreview = false
                }
            }
            do {
                // A photo in HDR refines in HDR (review F5): the loupe never puts SDR over its HDR picture.
                let refined = try await refiner.render(values, longEdge: longEdge, content: content,
                                                       hdrHeadroom: refinesPhoto ? hdrHeadroom(for: values) : nil,
                                                       cancellation: token)
                guard !Task.isCancelled, generation == mapRefineGeneration, content == currentContent,
                      session === self.session,
                      (refinesPhoto ? valuesOnScreen : (previewValues ?? adjustments)) == values else { return }
                show(refined)
            } catch is CancellationError {
                // Newer input; its frame schedules another refinement.
            } catch {
                Self.log.error("Sharpening map refinement failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Puts a frame on screen and updates what follows it.
    private func show(_ rendered: LiveRenderSession.Frame) {
        frame = rendered
        if rendered.adjustments == awaitedMachineLearningValues { stopAwaitingMachineLearning() }
        if let reason = rendered.machineLearning.reason { learnUnavailability(reason) }
        if rendered.machineLearning == .applied, rendered.adjustments == committed {
            dropFallbackPreview()
        }
        // Only a picture of the photo says whether its table was applied: a map
        // (the refiner's full-resolution sharpening map carries no degradations)
        // leaves the caption as the last photo frame set it (code review C2).
        if rendered.content == .photo,
           rendered.adjustments.effective.lookTable.identifier == adjustments.effective.lookTable.identifier {
            let missing = rendered.degradations.missingLookTableName
            if missingLookTableName != missing { missingLookTableName = missing }
        }
        defer { refreshMachineLearning() }
        if rendered.content == .sharpeningMap {
            showsLive = true
            let status = SharpeningMapStatus(rendered.adjustments)
            if shownSharpeningMap != status { shownSharpeningMap = status }
        } else if shownSharpeningMap != nil {
            shownSharpeningMap = nil
        }
        if rendered.content == .fringeMap {
            showsLive = true
            let status = FringeMapStatus(rendered.adjustments)
            if shownFringeMap != status { shownFringeMap = status }
        } else if shownFringeMap != nil {
            shownFringeMap = nil
        }
        frameRevision += 1
    }

    private func commit(_ actionName: String) {
        // Read and cleared before anything returns: a Reset All that changes
        // nothing must not leave it for the next commit (review F1, code review C4).
        let skipsQuestion = commitSkipsLensQuestion
        commitSkipsLensQuestion = false
        guard let item, adjustments != committed else { return }
        if !skipsQuestion, asksLensFrameQuestion(from: committed, to: adjustments) {
            askLensFrameQuestion(actionName, versionID: item.versionID)
            return
        }
        apply(adjustments.editStack, toVersion: item.versionID, undoingTo: committed.editStack, actionName: actionName)
    }

    /// Saves the values on screen after the frame question was answered
    /// Change, or puts the saved ones back after Cancel (design §6).
    func finishLensFrameQuestion(change: Bool, actionName: String, versionID: Int64) {
        isAskingLensFrame = false
        guard item?.versionID == versionID, state == .ready, adjustments != committed else { return }
        if change {
            lensFrameAnswer = masksAndSpots(adjustments)
            apply(adjustments.editStack, toVersion: versionID, undoingTo: committed.editStack, actionName: actionName)
        } else {
            adjustments = committed
            sharpeningMap.valuesChanged()
            showsLive = true
            refreshFringeSwatches()
            syncSamplePixels()
            requestRender(interactive: false)
            if cropSession != nil { renderCropImage() }
        }
    }

    /// Saves `stack` for a version and registers the previous stack for undo.
    /// Works for any version, so undo still reaches a photo that is no longer open.
    func apply(_ stack: EditStack, toVersion versionID: Int64, undoingTo previous: EditStack, actionName: String) {
        guard let library else { return }
        let catalog = library.catalog
        let hash = stack.renderHash
        // The entry carries the undo step's name, or "Undo ..." / "Redo ..." when this write is one.
        let label = HistoryText.label(actionName, undoing: library.undoManager.isUndoing,
                                      redoing: library.undoManager.isRedoing)
        // Landed detections' results this stack names, saved with it.
        let rasters = unsavedRasters(namedBy: stack)
        library.persist { [weak self, weak visit] in
            try await catalog.setEditStack(stack, forVersion: versionID, historyLabel: label, storing: rasters)
            // The visit they were landed in: the photo may have been left since.
            // Held weakly: a visit that has ended frees its session and frames at
            // once, and nothing is left to read its rasters.
            for raster in rasters { visit?.unsavedRasters[raster.digest] = nil }
            self?.showSaved(stack, forVersion: versionID)
            self?.library?.historyChanged()
        }
        if versionID == item?.versionID {
            // Undo or redo replaces values a waiting nudge would save.
            dropSpotNudge()
            let values = Adjustments(stack: stack)
            committed = values
            sessionHashes.insert(hash)
            if adjustments != values {
                // Undo or redo on the open photo.
                adjustments = values
                sharpeningMap.valuesChanged()
                showsLive = true
                refreshMachineLearning()
                fringePixelsUnreadable = false
                refreshFringeSwatches()
                syncSamplePixels()
                endFringeMapWithoutPicks()
                requestRender(interactive: false)
            }
        }

        library.undoManager.registerUndo(withTarget: self) { editor in
            editor.apply(previous, toVersion: versionID, undoingTo: stack, actionName: actionName)
        }
        library.undoManager.setActionName(actionName)
    }

    /// The results in `unsavedRasters` that `stack` names. Taken by digest,
    /// not by order, so an unrelated write in between can't carry them off.
    func unsavedRasters(namedBy stack: EditStack) -> [MaskRaster] {
        guard !unsavedRasters.isEmpty else { return [] }
        return Adjustments(stack: stack).local.maskRasterDigests.sorted().compactMap { unsavedRasters[$0] }
    }

    /// Puts the open photo in the state `entry` recorded, through the same
    /// write as an edit (A5: the current entry, or a state the photo already
    /// has, does nothing). A crop session is not a stack state, so it blocks
    /// the revert (the rows are dimmed).
    func revert(toHistoryEntry entry: EditHistoryEntry, ofVersion versionID: Int64) {
        guard state == .ready, cropSession == nil, item?.versionID == versionID, let library else { return }
        let catalog = library.catalog
        Task { [weak self] in
            let snapshot: EditStack?
            do {
                snapshot = try await catalog.editHistoryStack(entryID: entry.id, forVersion: versionID)
            } catch {
                // A damaged row or a schema this build can't read: say so instead of a dead row.
                let message = String(localized: "Its saved state can't be read. The photo is unchanged.",
                                     comment: "Activity, after choosing a History entry whose saved state is damaged or from a newer version; the row's title is the revert's name")
                self?.library?.report(message, action: HistoryText.revert(toLabel: entry.label), warning: true)
                return
            }
            // Nil: the entry was trimmed meanwhile; nothing to go back to.
            guard let stack = snapshot, let self, state == .ready, cropSession == nil, item?.versionID == versionID,
                  !stack.hasSameContent(as: committed.editStack) else { return }
            showsOriginal = false
            // Reverting clears the spot selection (healing design §10).
            selectedSpotID = nil
            let name = HistoryText.revert(toLabel: entry.label)
            apply(stack, toVersion: versionID, undoingTo: committed.editStack, actionName: name)
            AccessibilityText.announce(String(localized: "Reverted to \(entry.label)",
                                              comment: "VoiceOver, after choosing an earlier state in the History list; the entry's label follows"))
        }
    }

    /// Shows a saved stack's hash, once its write has landed: the grid, film
    /// strip and loupe then ask for renditions of it, which `PreviewService`
    /// renders from the catalog's stack. Shown earlier, they would ask while
    /// the catalog still has the previous stack (stale-preview-after-save);
    /// the live frame stays on screen until then. Runs on the write chain,
    /// so hashes are shown in the order their writes land.
    private func showSaved(_ stack: EditStack, forVersion versionID: Int64) {
        let hash = stack.renderHash
        library?.showSavedEditStack(stack, forVersion: versionID)
        if versionID == item?.versionID {
            item?.editStackHash = hash
            item?.hdr = stack.hdrChoice
            seedPreviewIfRendered()
        }
    }

    /// A stack saved for a version by something else (paste, a preset, their undo).
    func catalogChanged(_ stack: EditStack, forVersion versionID: Int64) {
        guard versionID == item?.versionID, state == .ready else { return }
        dropSpotNudge()
        let values = Adjustments(stack: stack)
        committed = values
        adjustments = values
        item?.editStackHash = stack.renderHash
        item?.hdr = stack.hdrChoice
        noteInput()
        showsOriginal = false
        sharpeningMap.valuesChanged()
        refreshMachineLearning()
        fringePixelsUnreadable = false
        refreshFringeSwatches()
        syncSamplePixels()
        endFringeMapWithoutPicks()
        // The map stays on screen until its next frame; the photo's renditions follow otherwise.
        if !sharpeningMap.isShown { showsLive = false }
        // For the histogram; the loupe loads the new edit's renditions itself.
        requestRender(interactive: false)
    }

    /// The open photo's stack as the catalog holds it, read after a save
    /// failed (issue #399). When the saved values on screen are not the
    /// catalog's (this photo's save is the one that failed), the editor goes
    /// back to the catalog's, as after a write by something else: the live
    /// frame of the unsaved values is replaced, and the item keeps the saved
    /// stack's hash, so no preview of the unsaved edit is ever cached. A
    /// crop being edited stays open over the restored values. Otherwise,
    /// such as a gesture under way over values that were saved, nothing
    /// changes. A stack this build can't read turns editing off, as when the
    /// photo was opened.
    func restoreSaved(_ stored: Result<EditStack, any Error>, forVersion versionID: Int64) {
        guard versionID == item?.versionID, state == .ready else { return }
        switch stored {
        case .success(let stack):
            guard Adjustments(stack: stack) != committed else { return }
            catalogChanged(stack, forVersion: versionID)
            if cropSession != nil { renderCropImage() }
        case .failure(let error):
            endVisit()
            state = .unreadable(EditStack.ReadFailure(error))
        }
    }

    /// Tables the library has just gained, by an import of tables or of
    /// presets (issue #397, QA Q1; `LibraryModel.lookTablesArrived`). When
    /// the open photo's table is one of them, the photo is rendered again
    /// unless the frame of its values on screen already has the table: the
    /// look and the Look-Up Table group's caption follow at once, and the
    /// frame becomes the preview (`seedPreviewIfRendered`). While Show
    /// Original is on, turning it off renders the frame instead (code review
    /// C6). A built-in table needs no call: reading it writes its file again
    /// when it is gone (`LookTableStore.cube(for:)`).
    func lookTablesArrived(_ identifiers: Set<String>) {
        guard state == .ready, let identifier = adjustments.effective.lookTable.identifier,
              identifiers.contains(identifier) else { return }
        // The image under the crop frame is the whole photo with every adjustment (code review C5).
        if cropSession != nil { renderCropImage() }
        guard !(frame?.adjustments == valuesOnScreen && frame?.degradations.missingLookTableName == nil) else { return }
        // At 100% or more the loop renders the region and counts a whole frame of the same values
        // as current: mark both, so both render again with the table. The ones on screen stay
        // until then. A render already under way may land later without the table: it can't
        // clear the marks (`tableArrivals`).
        tableArrivals += 1
        regionFrameIsStale = true
        wholeFrameIsStale = true
        showsLive = true
        requestRender(interactive: false)
    }

    /// Once the frame on screen shows the saved values, it becomes the cached
    /// preview of the new edit hash and the loupe goes back to its renditions.
    /// A frame that left something out of the stack (`RenderDegradation`) is
    /// never cached (issue #397): the loupe's rendition is made again.
    private func seedPreviewIfRendered() {
        guard let library, let item, let frame, !isChanging, !showsOriginal, !wholeFrameIsInteractive, frame.showsPhoto,
              frame.adjustments == committed, adjustments == committed,
              item.editStackHash == committed.editStack.renderHash,
              let request = library.previewRequest(for: item, tier: .preview)
        else { return }
        // A degraded frame is not handed over: the loupe's rendition is made again, and kept nowhere either.
        if frame.degradations.isEmpty {
            if frame.headroom != nil, let fileHeadroom = frame.fileHeadroom, let ceiling = frame.ceiling {
                // An HDR frame (issue #282) is the new edit's HDR version, never its SDR preview.
                library.previews.insertGainMapHDRIntoMemory(frame.image.cgImage, fileHeadroom: fileHeadroom,
                                                            ceiling: ceiling, for: request)
            } else {
                library.previews.insertIntoMemory(frame.image.cgImage, for: request)
            }
        }
        showsLive = false
    }

    // MARK: Machine learning noise reduction

    /// Turns machine learning noise reduction on or off, as one undo step (R9).
    func setMachineLearning(_ isOn: Bool) {
        change(isOn ? String(localized: "Turn On Machine Learning", comment: "Undo action name")
                    : String(localized: "Turn Off Machine Learning", comment: "Undo action name"),
               phase: .committed) { $0.noiseReduction.machineLearning = isOn }
    }

    /// Luminance's default for the values being edited: the machine learning
    /// decoder's while it applies, otherwise the classical decoder's.
    var luminanceNoiseReductionDefault: Double {
        guard isRaw, let defaults = rawDefaults else { return 0 }
        if machineLearning?.isApplied == true, let learned = defaults.machineLearningLuminanceNoiseReduction {
            return learned
        }
        return defaults.luminanceNoiseReduction ?? 0
    }

    /// `values` render through the machine learning decoder here (a failure
    /// is only known once its frame arrives).
    private func decodesWithMachineLearning(_ values: Adjustments) -> Bool {
        isRaw && values.asksForMachineLearning && values.isEnabled(.noiseReduction)
            && rawDefaults?.machineLearning == .available
    }

    private func status(for values: Adjustments) -> MachineLearningNoiseReduction.Status {
        let failed: Bool
        if let frame, frame.adjustments == values {
            failed = frame.machineLearning == .notApplied(.failed)
        } else {
            // Before a frame of these values: the cached fallback shown on arrival.
            failed = frame == nil && arrivedWithFailedFallback && values == committed
        }
        return MachineLearningNoiseReduction.Status(
            asks: values.asksForMachineLearning, groupIsOn: values.isEnabled(.noiseReduction),
            // Machine learning is the system decoder's, which does not read a
            // fallback raw: the camera is the reason on every macOS, never
            // "needs macOS 27" (`MachineLearningNoiseReduction.reasonWithoutSystemDecoder`).
            availability: isRaw ? rawDefaults?.machineLearning : usesFallbackDecoder ? .cameraNotSupported : .notRaw,
            renderFailed: failed)
    }

    /// The saved values rendered with machine learning: a fallback kept for
    /// the session under their key is out of date, so the next arrival
    /// renders (and caches) them again instead of showing it.
    private func dropFallbackPreview() {
        guard let item, let library,
              let key = library.previewRequest(for: item, tier: .preview)?.key,
              library.previews.cache.sessionOnlyReason(for: key) != nil else { return }
        arrivedWithFailedFallback = false
        library.previews.cache.removeSessionOnly(key)
        if let thumbnail = PreviewCacheKey(contentHash: key.contentHash, editStackHash: key.editStackHash, tier: .thumbnail) {
            library.previews.cache.removeSessionOnly(thumbnail)
        }
    }

    /// A render found the decoder unavailable where the photo looked
    /// available (macOS lacks its model, owner ruling 9): the photo takes
    /// that state with the frame, and keeps it while it stays open.
    private func learnUnavailability(_ reason: MachineLearningNoiseReduction.Reason) {
        guard rawDefaults?.machineLearning == .available else { return }
        switch reason {
        case .notOnThisMac: rawDefaults?.machineLearning = .notOnThisMac
        case .cameraNotSupported: rawDefaults?.machineLearning = .cameraNotSupported
        case .failed: break
        }
    }

    /// Recomputes the inspector's status and the badge's reason.
    private func refreshMachineLearning() {
        let edited: MachineLearningNoiseReduction.Status? = state == .ready ? status(for: adjustments) : nil
        if machineLearning != edited { machineLearning = edited }
        let onScreen = previewValues ?? (showsOriginal ? originalValues : adjustments)
        let reason = state == .ready ? status(for: onScreen).notAppliedReason : nil
        if machineLearningNotApplied != reason { machineLearningNotApplied = reason }
    }

    /// Starts waiting for a frame of `values`; the spinner shows if it has
    /// not come 0.5 s after the wait began (design §6). Newer values asked
    /// for during the wait extend it without restarting the delay.
    private func awaitMachineLearning(_ values: Adjustments) {
        awaitedMachineLearningValues = values
        guard machineLearningSpinnerTask == nil, !isAwaitingMachineLearningFrame else { return }
        machineLearningSpinnerTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            machineLearningSpinnerTask = nil
            // On arrival with the preview cached, the right image is already on screen.
            if awaitedMachineLearningValues != nil, showsLive || !previewWasCached {
                isAwaitingMachineLearningFrame = true
            }
        }
    }

    private func stopAwaitingMachineLearning() {
        awaitedMachineLearningValues = nil
        machineLearningSpinnerTask?.cancel()
        machineLearningSpinnerTask = nil
        if isAwaitingMachineLearningFrame { isAwaitingMachineLearningFrame = false }
    }

    /// An offline photo: the badge can still say "this Mac" (design §6),
    /// which needs only the stack.
    private func loadOfflineMachineLearning(_ item: CatalogItem, catalog: Catalog, writes: WriteChain) {
        guard item.fileKind == .raw, !MachineLearningNoiseReduction.systemSupportsMachineLearning else { return }
        let versionID = item.versionID
        loadTask = Task {
            // After pending saves: a paste or preset on this photo can still be queued.
            let values: Adjustments
            do {
                values = try await writes.savedAdjustments(ofVersion: versionID, in: catalog)
            } catch is CancellationError {
                return
            } catch {
                values = Adjustments(stack: .identity)
            }
            guard !Task.isCancelled, self.item?.versionID == versionID, state == .offline else { return }
            offlineAsksMachineLearning = values.asksForMachineLearning && values.isEnabled(.noiseReduction)
            if offlineAsksMachineLearning { machineLearningNotApplied = .notOnThisMac }
        }
    }

    // MARK: Sharp frames at 100%

    /// Whether this frame's content can come from the full-resolution region
    /// renderer: the photo itself, and no crop session or replaced fringe
    /// slot, which keep their shipped frames (PRD A4).
    private func canRenderRegion(content: LiveRenderSession.Content) -> Bool {
        content == .photo && cropSession == nil && cropImageTask == nil && !fringeSlotIsReplaced(pickingFringeSlot)
    }

    /// The region frame on screen covers `viewport` (unit coordinates of the
    /// photo, top left origin).
    private func regionFrameMatches(_ viewport: CGRect) -> Bool {
        guard let regionFrame else { return false }
        let size = regionFrame.outputSize
        let unit = CGRect(x: regionFrame.region.minX / size.width, y: regionFrame.region.minY / size.height,
                          width: regionFrame.region.width / size.width, height: regionFrame.region.height / size.height)
        // A pixel's slack, so rounding never asks for a frame of what is already drawn.
        return unit.insetBy(dx: -1 / size.width, dy: -1 / size.height).contains(viewport)
    }

    /// The loupe's visible area changed: `viewport` is nil below 100% (then
    /// the full-resolution texture is freed), and a pan or zoom during a
    /// change needs a frame of the new area.
    func setLoupeViewport(_ viewport: CGRect?) {
        guard viewport != loupeViewport else { return }
        let wasCovered = loupeViewport != nil
        loupeViewport = viewport
        guard let viewport else {
            regionPrepareTask?.cancel()
            regionPrepareCancellation?.cancel()
            regionPrepareTask = nil
            regionFrame = nil
            if let regions = regionRenderer { Task { await regions.purge() } }
            frameRevision += 1
            refreshSharpFrameWait()
            return
        }
        noteInput()
        if !wasCovered { scheduleRegionPrepare() }
        // A map or the replaced fringe slot's preview renders nothing on a pan, as shipped (A4).
        guard state == .ready, showsLive, canRenderRegion(content: currentContent), !regionFrameMatches(viewport) else {
            refreshSharpFrameWait()
            return
        }
        requestRender(interactive: isChanging)
    }

    /// Keeps the full-resolution texture ready while the loupe is at 100%
    /// or more, so the first frame of a drag can be sharp.
    private func scheduleRegionPrepare() {
        guard loupeViewport != nil, state == .ready, let regions = regionRenderer, regionPrepareTask == nil,
              !loupeLoadsFullRendition else { return }
        let values = adjustments
        let token = RenderCancellation()
        regionPrepareCancellation = token
        regionPrepareTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            // A full rendition that started loading meanwhile asks again when it lands.
            guard !Task.isCancelled, !token.isCancelled, self?.loupeViewport != nil, self?.loupeLoadsFullRendition == false else {
                if self?.regionPrepareCancellation === token { self?.regionPrepareTask = nil }
                return
            }
            await self?.runRegionPrepare(regions: regions, values: values, cancellation: token)
        }
    }

    /// Decodes the master for `values`' settings, then renders a sharp frame.
    private func startRegionDecode(_ values: Adjustments) {
        guard let regions = regionRenderer else { return }
        regionPrepareTask?.cancel()
        let token = RenderCancellation()
        regionPrepareCancellation = token
        regionPrepareTask = Task { [weak self] in
            await self?.runRegionPrepare(regions: regions, values: values, cancellation: token)
        }
    }

    private func runRegionPrepare(regions: LiveRegionRenderer, values: Adjustments, cancellation token: RenderCancellation) async {
        do {
            try await regions.prepare(values, cancellation: token)
            if regionPrepareCancellation === token { regionPrepareTask = nil }
            guard !Task.isCancelled, !token.isCancelled, regionRenderer === regions else { return }
            // The frame the wait was for, unless the values moved on.
            if showsLive, loupeViewport != nil { requestRender(interactive: isChanging) }
            refreshSharpFrameWait()
        } catch is CancellationError {
            if regionPrepareCancellation === token { regionPrepareTask = nil }
            refreshSharpFrameWait()
        } catch {
            // A photo too large for one texture, or a failed decode: the
            // whole-photo frames stay on screen (soft, never blank).
            Self.log.notice("No full-resolution frames for this photo: \(error.localizedDescription, privacy: .public)")
            if regionRenderer === regions { regionRenderer = nil }
            regionPrepareTask = nil
            refreshSharpFrameWait()
        }
    }

    /// Puts a region frame on screen.
    private func showRegionFrame(_ rendered: LiveRegionRenderer.Frame) {
        // The loupe left 100% while this frame rendered.
        guard loupeViewport != nil else { return }
        regionFrame = rendered
        trace(sharp: true, interactive: renderingInteractive, seconds: rendered.seconds, region: rendered.region,
              values: rendered.adjustments)
        if rendered.adjustments == awaitedMachineLearningValues { stopAwaitingMachineLearning() }
        if let reason = rendered.machineLearning.reason { learnUnavailability(reason) }
        refreshMachineLearning()
        frameRevision += 1
        refreshSharpFrameWait()
    }

    /// A value, a hover, Show Original, the overlay, a pan or a zoom: the
    /// spinner's clock restarts (design §2.1).
    private func noteInput() {
        lastInputDate = Date()
        sharpWaitTask?.cancel()
        sharpWaitTask = nil
        if isAwaitingSharpFrame { isAwaitingSharpFrame = false }
        refreshSharpFrameWait()
    }

    /// What the caption's spinner waits for: a sharp frame of `valuesOnScreen`.
    /// Its headroom is left out: following the display is no wait (issue #282,
    /// design §6.3: no spinner), though such a frame is rendered again.
    private var sharpFrameIsOnScreen: Bool {
        guard let viewport = loupeViewport else { return false }
        return regionFrameMatches(viewport)
            && LiveFrameRules.isCurrent(frameValues: regionFrame?.adjustments, frameOverlay: regionFrame?.overlayMask,
                                        wanted: valuesOnScreen, overlay: currentOverlay)
    }

    /// Something that will end in a sharp frame is running.
    private var sharpFrameIsOnItsWay: Bool {
        loupeAwaitsFullRendition || (regionRenderer != nil && (renderTask != nil || pendingRender != nil || regionPrepareTask != nil))
    }

    /// Nothing is loading, measuring or rendering, and nothing is waiting
    /// to: the load has asked for its first frame and that frame is done,
    /// and no full-resolution decode for 100% is under way; while the loupe
    /// shows live frames, the one on screen is a full-quality frame of the
    /// values on screen. The debug script's `await render` (issue #403).
    var isRenderSettled: Bool {
        guard state == .ready else { return state != .loading }
        guard loadAwaitingFirstFrame == nil, renderTask == nil, pendingRender == nil, regionPrepareTask == nil,
              !isMeasuring, !isAwaitingSharpFrame, !loupeAwaitsFullRendition else { return false }
        guard showsLive else { return true }
        guard let frame else { return false }
        return frame.adjustments == valuesOnScreen && !wholeFrameIsInteractive
    }

    /// A change is under way (design §2.1: arriving at a photo at 100%, or
    /// `Z` from fit with nothing changing, loads as today with no spinner).
    private var sharpFrameWaitApplies: Bool {
        state == .ready && loupeViewport != nil && canRenderRegion(content: currentContent)
            && (showsLive || loupeAwaitsFullRendition) && !sharpFrameIsOnScreen && sharpFrameIsOnItsWay
    }

    /// The mask the next frame draws in red, if any.
    private var currentOverlay: UUID? { showsMaskOverlay && !showsOriginal ? selectedMaskID : nil }

    /// A map or the replaced fringe slot's preview is the live frame: they keep
    /// their shipped filtering (A4).
    var liveFrameKeepsShippedFiltering: Bool {
        frame?.content.isMap == true || fringeSlotIsReplaced(pickingFringeSlot)
    }

    /// Re-evaluates the spinner: on once input has been still for 0.5 s,
    /// the picture is not yet a sharp frame of what was asked for, and one
    /// is on its way (design §2.1).
    private func refreshSharpFrameWait() {
        guard sharpFrameWaitApplies else {
            sharpWaitTask?.cancel()
            sharpWaitTask = nil
            if isAwaitingSharpFrame { isAwaitingSharpFrame = false }
            return
        }
        guard sharpWaitTask == nil, !isAwaitingSharpFrame else { return }
        let delay = max(0, Self.sharpWaitDelay - Date().timeIntervalSince(lastInputDate))
        sharpWaitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.sharpWaitTask = nil
            if self.sharpFrameWaitApplies { self.isAwaitingSharpFrame = true }
        }
    }

    /// The caption spinner's delay after the last input (the map's, SMP §5).
    private static let sharpWaitDelay = 0.5

    /// Frames requested and map refinements started, for the debug script.
    @ObservationIgnored private(set) var debugRenderRequests = 0
    @ObservationIgnored private(set) var debugRefinementStarts = 0
    /// A frame is asked for and not yet taken up by a render (tests: leaving a photo leaves none).
    var debugHasPendingRender: Bool { pendingRender != nil }
    /// The token of the last non-interactive render asked for, which a render in flight checks.
    var debugRefinement: RenderCancellation? { refinement }
    /// Times the loupe began waiting for a full rendition after a change, for the debug script.
    @ObservationIgnored private(set) var debugFullRenditionWaits = 0
    /// What each frame shown was, for the debug script (AC2–AC4).
    @ObservationIgnored private(set) var frameTrace: [FrameTraceEntry] = []
    struct FrameTraceEntry {
        var sharp: Bool
        var valuesAreCurrent: Bool
        var interactive: Bool
        var seconds: Double
        var region: CGRect?
        /// For a soft frame at 100% and above: "running" while a decode for its
        /// settings is under way or starts with it, "settling" for the first
        /// frame of new settings (the decode starts with the next frame if they hold).
        var decode: String?
    }

    func resetFrameTrace() { frameTrace.removeAll(keepingCapacity: true) }

    private func trace(sharp: Bool, interactive: Bool, seconds: Double, region: CGRect?, values: Adjustments, decode: String? = nil) {
        guard frameTrace.count < 2000 else { return }
        frameTrace.append(FrameTraceEntry(sharp: sharp, valuesAreCurrent: values == valuesOnScreen, interactive: interactive,
                                          seconds: seconds, region: region, decode: decode))
    }

    // MARK: Previewing

    /// Shows the photo with `body` applied, without changing or saving
    /// anything; nil shows the applied values again while previewing goes on.
    func preview(_ body: ((inout Adjustments) -> Void)?) {
        guard state == .ready else { return }
        if !isPreviewing {
            isPreviewing = true
            previewRestoresCache = !showsLive
        }
        if let body {
            var values = adjustments
            body(&values)
            values.enableModules(changedFrom: adjustments)
            previewValues = values
            showsLive = true
        } else {
            previewValues = nil
        }
        noteInput()
        requestRender(interactive: false)
        refreshMachineLearning()
    }

    /// A hovered preset that carries automatic alignment (chromatic-aberration
    /// design §10): shown at once with the photo's own alignment, then with
    /// the alignment measured on this photo once that is done. Nothing
    /// measured here is saved unless the preset is applied.
    func previewMeasuringAlignment(_ body: @escaping (inout Adjustments) -> Void) {
        guard state == .ready else { return }
        var target = adjustments
        body(&target)
        hoverAlignmentTask?.cancel()
        guard target.needsAlignmentMeasurement, let library, let url = sourceURL else {
            preview(body)
            return
        }
        let current = adjustments.colorAlignment
        preview { values in
            body(&values)
            values.colorAlignment = current
        }
        let generator = library.previews.interactiveGenerator
        let measuring = target
        hoverAlignmentTask = Task {
            let measured = await Task.detached(priority: .utility) {
                try? ColorAlignmentMeasurement.measure(source: url, adjustments: measuring, generator: generator)
            }.value
            guard !Task.isCancelled, isPreviewing, previewValues != nil, let measured else { return }
            preview { values in
                body(&values)
                values = values.measuringAlignment(measured)
            }
        }
    }

    /// Back to the applied values (the menu closed without a pick).
    func endPreview() {
        hoverAlignmentTask?.cancel()
        guard isPreviewing else { return }
        isPreviewing = false
        previewValues = nil
        if previewRestoresCache, adjustments == committed, !showsOriginal {
            // The cached rendition shows the saved values: no need to wait for a frame.
            showsLive = false
        }
        noteInput()
        requestRender(interactive: false)
        refreshMachineLearning()
    }

    // MARK: Rendering

    /// Renders the latest values; requests made while a frame renders collapse
    /// into one.
    private func requestRender(interactive: Bool) {
        debugRenderRequests += 1
        var cancellation: RenderCancellation?
        if !interactive {
            cancellation = RenderCancellation()
            refinement = cancellation
        }
        pendingRender = (valuesOnScreen, interactive, cancellation)
        if let values = pendingRender?.values, decodesWithMachineLearning(values) {
            awaitMachineLearning(values)
        } else {
            stopAwaitingMachineLearning()
        }
        guard renderTask == nil, let session else { return }
        renderTask = Task {
            while let next = pendingRender, !Task.isCancelled {
                pendingRender = nil
                let arrivals = tableArrivals
                renderingInteractive = next.interactive
                defer { renderingInteractive = false }
                do {
                    let overlay = currentOverlay
                    let content = currentContent
                    var regionShown = false
                    var decodeNote: String?
                    // SDR or the display's headroom now: a frame rendered for another is not current (review F1, F11).
                    let headroom = hdrHeadroom(for: next.values)
                    if let viewport = loupeViewport, canRenderRegion(content: content), let regions = regionRenderer {
                        if await regions.isReady(for: next.values) {
                            // A frame already shows these values and this overlay over this region, for this display.
                            let current = regionFrameMatches(viewport) && !regionFrameIsStale
                                && LiveFrameRules.isCurrent(frameValues: regionFrame?.adjustments, frameOverlay: regionFrame?.overlayMask,
                                                            frameHeadroom: regionFrame?.requestedHeadroom,
                                                            wanted: next.values, overlay: overlay, headroom: headroom)
                            if !current {
                                let rendered = try await regions.render(next.values, unit: viewport, overlayMask: overlay,
                                                                        hdrHeadroom: headroom,
                                                                        cancellation: next.cancellation)
                                guard !Task.isCancelled, session === self.session else { break }
                                showRegionFrame(rendered)
                                if tableArrivals == arrivals { regionFrameIsStale = false }
                            } else if next.values == awaitedMachineLearningValues {
                                // The frame the wait was for is already on screen: nothing will land to end it.
                                stopAwaitingMachineLearning()
                            }
                            regionShown = true
                            lastFrameWasInteractive = next.interactive
                        } else {
                            // The master at full resolution for these settings, off this
                            // loop, so soft frames keep following the hand: after a
                            // pause (R4, R5), or as soon as a moving frame's settings
                            // have stopped changing (R1, R2).
                            let decodeNow = next.interactive ? await regions.shouldDecode(whileMoving: next.values)
                                : !LiveFrameRules.decodeWaitsForFullRendition(
                                    valuesAreSaved: next.values == committed, isChanging: isChanging, hasOverlay: overlay != nil,
                                    showsOriginal: showsOriginal, isPreviewing: isPreviewing)
                            if decodeNow { startRegionDecode(next.values) }
                            let decoding = decodeNow ? true : await regions.isDecodingOrHolding(next.values)
                            decodeNote = decoding ? "running" : "settling"
                        }
                    }
                    if regionShown, next.interactive {
                        // No whole frame while the value moves (R9); the pause renders one.
                        scheduleRefinement()
                        continue
                    }
                    // A whole frame already on screen for these values (a pan with nothing changing). One of
                    // the same values rendered SDR, or for another headroom, is rendered again: it gives the
                    // HDR histogram after View ▸ Show HDR at 100% (review F1, design §19.2).
                    if regionShown, !wholeFrameIsInteractive, !wholeFrameIsStale, frame?.content == content,
                       LiveFrameRules.isCurrent(frameValues: frame?.adjustments, frameOverlay: frame?.overlayMask,
                                                frameHeadroom: frame?.requestedHeadroom,
                                                wanted: next.values, overlay: overlay, headroom: headroom) {
                        lastFrameWasInteractive = false
                        seedPreviewIfRendered()
                        continue
                    }
                    // The size a kept-input map frame is asked for: a zoom change while it renders makes it stale.
                    let askedMapLongEdge = mapLongEdge
                    let rendered = if content == .sharpeningMap {
                        // While the refiner keeps the full-resolution input for these values (only
                        // Sharpening changed since), the map is drawn from it, at the refinement's size:
                        // what the release shows (issue #72, owner ruling 2a). Otherwise the estimate.
                        try await SharpeningMapLiveFrame.render(next.values, session: session, refiner: mapRefiner,
                                                                longEdge: askedMapLongEdge,
                                                                usesKeptInput: keptMapFrames.usesKeptInput,
                                                                interactive: next.interactive, allowsDrafts: allowsDrafts,
                                                                cancellation: next.cancellation)
                    } else {
                        try await session.render(next.values, interactive: next.interactive,
                                                 allowsDrafts: allowsDrafts, overlayMask: overlay,
                                                 content: content, hdrHeadroom: headroom,
                                                 cancellation: next.cancellation)
                    }
                    guard !Task.isCancelled, session === self.session else { break }
                    // A frame rendered before the map was hidden or switched: the right one follows.
                    if rendered.content != currentContent { continue }
                    maskFrameSize = rendered.maskFrameSize
                    lastFrameWasInteractive = next.interactive
                    wholeFrameIsInteractive = next.interactive
                    if tableArrivals == arrivals { wholeFrameIsStale = false }
                    // A whole frame that stands in for the region (a map, a raw decode still
                    // on its way) is the newest picture: the tile must not cover it.
                    if !regionShown { regionFrame = nil }
                    // Only frames showing the photo give the histogram (R7).
                    if (!showsOriginal || next.values == originalValues), rendered.showsPhoto, let histogram = rendered.histogram {
                        self.histogram = histogram
                        if let hdrHistogram = rendered.hdrHistogram {
                            self.hdrHistogram = hdrHistogram
                            hdrHistogramValues = rendered.adjustments
                        } else if rendered.adjustments != hdrHistogramValues {
                            // An SDR frame of other values (HDR hidden, then an edit): the HDR counts are
                            // out of date, and none is better than a wrong one (design §19.2, review F1).
                            self.hdrHistogram = nil
                            hdrHistogramValues = nil
                        }
                    }
                    show(rendered)
                    if rendered.content == .photo {
                        trace(sharp: false, interactive: next.interactive, seconds: rendered.seconds, region: nil,
                              values: rendered.adjustments, decode: decodeNote)
                    }
                    seedPreviewIfRendered()
                    let mapLanding = rendered.content == .sharpeningMap
                        ? keptMapFrames.land(rendered, askedLongEdge: askedMapLongEdge, currentLongEdge: mapLongEdge)
                        : .estimate
                    if mapLanding == .fullResolution {
                        debugKeptMapFrames += 1
                        // Already what a refinement would render for these values at this zoom.
                        stopMapRefinement()
                    } else if rendered.content.isMap {
                        // An estimate, or a kept-input frame of the zoom before (code review C2).
                        // The map's refinement is the full-resolution one, not a full-size frame.
                        if pendingRender == nil { scheduleMapRefinement() }
                    } else if fringeSlotIsReplaced(pickingFringeSlot), loupeIsZoomed {
                        // Picking again zoomed in: the photo without the slot, refined to full resolution.
                        if pendingRender == nil { scheduleMapRefinement() }
                    } else if next.interactive {
                        scheduleRefinement()
                    } else {
                        schedulePrefill()
                    }
                } catch is CancellationError {
                    // Superseded by newer input; the draft stays on screen.
                } catch LiveRegionRenderer.Failure.notReady {
                    // The settings changed between the question and the frame: ask again, for a whole frame.
                    if pendingRender == nil { pendingRender = next }
                } catch {
                    Self.log.error("Live render failed: \(error.localizedDescription, privacy: .public)")
                    // No frame will come for these values.
                    if next.values == awaitedMachineLearningValues { stopAwaitingMachineLearning() }
                }
            }
            if session === self.session { renderTask = nil }
            refreshSharpFrameWait()
        }
    }

    /// A full-quality frame once input pauses for about 150 ms; the drag's
    /// last (possibly reduced) frame stays on screen until it is ready.
    private func scheduleRefinement() {
        refineTask?.cancel()
        refineTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, state == .ready, lastFrameWasInteractive, pendingRender == nil else { return }
            requestRender(interactive: false)
        }
    }

    /// After about 150 ms without input, renders into the session's stage cache
    /// what a drag of the selected mask will reuse (the image entering the
    /// mask step, the estimates, the masks before it), so the drag's first
    /// frame is cheap. Cancelled by new input between stages.
    private func schedulePrefill() {
        prefillTask?.cancel()
        prefill?.cancel()
        guard selectedMaskID != nil else { return }
        prefillTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, state == .ready, let session, pendingRender == nil, renderTask == nil else { return }
            let token = RenderCancellation()
            prefill = token
            try? await session.prepare(adjustments, editing: selectedMaskID, allowsDrafts: allowsDrafts,
                                       cancellation: token)
        }
    }

    /// The automatic source of spot `id` of `values` (`LiveRenderSession.spotSource`),
    /// off the main actor. Nil when no source is allowed; throws when the
    /// photo could not be rendered for it.
    func automaticSpotSource(for id: UUID, in values: Adjustments) async throws -> MaskPoint? {
        guard let session else { throw PreviewGenerator.Failure.renderFailed }
        return try await session.spotSource(for: id, in: values)
    }

    /// The photo with its saved adjustments but no effects (look-up table,
    /// vignette, grain), at the loupe's size, for previewing tables on it.
    func lookTablePreviewBase() async -> DecodedImage? {
        guard let session else { return nil }
        return try? await session.render(Self.withoutEffects(committed)).image
    }

    /// Identifies what `lookTablePreviewBase` would render.
    var lookTablePreviewKey: String {
        "\(item?.versionID ?? 0)-\(Self.withoutEffects(adjustments).editStack.renderHash)"
    }

    private static func withoutEffects(_ values: Adjustments) -> Adjustments {
        values.effective.resetting(.effects)
    }

    // MARK: Cropping

    /// Shows the whole photo under the crop frame, starting from its saved crop
    /// (or the camera's).
    func beginCrop() {
        guard state == .ready, cropSession == nil, cropImageTask == nil, let url = sourceURL,
              let versionID = item?.versionID else { return }
        // Crop ends the map; it does not come back after Done (design §6).
        endSharpeningMap()
        pickingFringeSlot = nil
        isEditingSpots = false
        showsOriginal = false
        isPreviewing = false
        previewValues = nil
        let start = adjustments.crop
        cropImageTask?.cancel()
        // Only the system decoder's whole-sensor decode has a camera frame to start from.
        let hasCameraFrame = isRaw
        cropImageTask = Task {
            let cameraRect = hasCameraFrame
                ? await Task.detached(priority: .userInitiated) { CameraFrame.rect(of: url) }.value ?? .full : .full
            guard !Task.isCancelled, item?.versionID == versionID, let image = await renderWholeImage() else { return }
            // A photo without a crop shows its camera's frame; with one, the rectangle
            // is in the whole sensor already.
            let rect = start.rect ?? (start.isIdentity ? cameraRect : .full)
            cropSession = CropSession(crop: Crop(rect: rect, quarterTurns: start.quarterTurns, angle: start.angle),
                                      cameraRect: cameraRect,
                                      sourceSize: CGSize(width: image.width, height: image.height))
            cropImage = image
            cropImageTask = nil
        }
    }

    /// Ends the crop session, saving it as one undo step unless `save` is false.
    func endCrop(save: Bool) {
        cropImageTask?.cancel()
        cropImageTask = nil
        guard let session = cropSession else { return }
        cropSession = nil
        cropImage = nil
        guard save, session.saved != adjustments.crop else { return }
        change(String(localized: "Crop", comment: "Undo action name"), phase: .committed) { $0.crop = session.saved }
    }

    /// Reset Crop can act: the photo has a crop, or the open crop session
    /// has one (the heading's reset button and Adjust ▸ Reset Crop).
    var canResetCrop: Bool {
        cropSession.map { $0.saved != Crop() } ?? !adjustments.crop.isIdentity
    }

    /// The photo's own frame again, without turns or straightening.
    func resetCrop() {
        if var session = cropSession {
            session.crop = Crop(rect: session.cameraRect)
            session.aspect = .free
            cropSession = session
        } else {
            change(String(localized: "Reset Crop", comment: "Undo action name"), phase: .committed) { $0.crop = Crop() }
        }
    }

    /// Moves or resizes the frame (from the loupe's drags).
    func setCropRect(_ rect: CropRect) {
        cropSession?.crop.rect = rect
    }

    /// Straightens, keeping the frame inside the image: each angle fits the
    /// rectangle the straightening started from.
    func straighten(_ angle: Double, phase: EditPhase) {
        guard var session = cropSession else {
            beginCrop(then: { $0.straighten(angle, phase: phase) })
            return
        }
        let start = session.straightenStart ?? session.rect
        let angle = min(max(angle, Crop.angleRange.lowerBound), Crop.angleRange.upperBound)
        session.crop.angle = angle
        session.crop.rect = CropGeometry.fitted(start, angle: angle, size: session.turnedSize)
        session.isStraightening = phase == .changing
        session.straightenStart = phase == .changing ? start : nil
        cropSession = session
    }

    /// Crop (`C`, the grid's Crop): starts cropping `versionID` as soon as
    /// the loupe has loaded it.
    func beginCropWhenReady(versionID: Int64) {
        if item?.versionID == versionID, state == .ready {
            beginCrop()
        } else {
            cropsWhenReady = versionID
        }
    }

    /// `C` and Crop / Finish Cropping: starts the session, or saves it.
    func toggleCrop() {
        if cropSession != nil { endCrop(save: true) } else { beginCrop() }
    }

    /// Turns the photo a quarter turn, frame and all. Outside a crop session
    /// the turn is saved at once as one undo step; inside one, the frame turns.
    func rotate(clockwise: Bool) {
        guard var session = cropSession else {
            guard state == .ready, cropImageTask == nil else { return }
            let camera = cameraRect
            change(String(localized: "Rotate", comment: "Undo action name"), phase: .committed) {
                $0.crop = $0.crop.turned(clockwise: clockwise, cameraRect: camera)
            }
            return
        }
        session.crop.quarterTurns = (session.crop.quarterTurns + (clockwise ? 1 : 3)) % 4
        session.crop.rect = session.rect.turned(clockwise: clockwise)
        cropSession = session
    }

    /// Holds the frame to `aspect`. Picking the aspect already held turns the
    /// frame from landscape to portrait or back.
    func setCropAspect(_ aspect: CropAspect) {
        guard var session = cropSession else {
            beginCrop(then: { $0.setCropAspect(aspect) })
            return
        }
        let size = session.turnedSize
        if aspect == session.aspect, let ratio = aspect.ratio, ratio != 1 {
            session.crop.rect = CropGeometry.flipped(session.rect, angle: session.crop.angle, size: size)
        } else {
            session.aspect = aspect
            if let ratio = session.ratio {
                session.crop.rect = CropGeometry.constrained(session.rect, to: ratio, angle: session.crop.angle, size: size)
            }
        }
        cropSession = session
    }

    /// Starts a session and runs `body` once it is ready.
    private func beginCrop(then body: @escaping @MainActor (AdjustmentEditor) -> Void) {
        beginCrop()
        guard let task = cropImageTask else { return }
        Task {
            await task.value
            if cropSession != nil { body(self) }
        }
    }

    /// Renders the photo with its other adjustments over the whole sensor, at the loupe's size.
    private func renderWholeImage() async -> CGImage? {
        guard let session else { return nil }
        var values = adjustments
        values.crop = Crop(rect: .full)
        // A gain-map photo in HDR: the HDR version under the frame (issue #282, design §8).
        return try? await session.render(values, hdrHeadroom: hdrHeadroom(for: values)).image.cgImage
    }

    /// Renders the image under the crop frame again after another adjustment changed.
    private func renderCropImage() {
        cropImageTask?.cancel()
        cropImageTask = Task {
            guard let image = await renderWholeImage(), !Task.isCancelled, cropSession != nil else { return }
            cropImage = image
        }
    }

    // MARK: Color fringes (chromatic-aberration design §3–§6)

    /// Show Original's values: none of the edits, with the photo's HDR
    /// choice, so a photo in HDR shows its unedited HDR version (issue #282,
    /// R8).
    var originalValues: Adjustments {
        var values = Adjustments.none
        values.hdrIsOn = adjustments.hdrIsOn
        return values
    }

    /// Values a frame should show: a hover preview's, the original, or the
    /// edited values; while a filled slot is picked again, without that
    /// slot's graying (design §4), as a preview never saved.
    var valuesOnScreen: Adjustments {
        var values = previewValues ?? (showsOriginal ? originalValues : adjustments)
        if let slot = pickingFringeSlot, values.colorFringes[slot: slot] != nil {
            values.colorFringes[slot: slot] = nil
        }
        return values
    }

    /// Picking `slot` would replace a color it holds.
    func fringeSlotIsReplaced(_ slot: Int?) -> Bool {
        guard let slot else { return false }
        return adjustments.colorFringes[slot: slot] != nil
    }

    /// Picking from the photo is possible: an editable photo, no crop session.
    var canPickFringe: Bool { state == .ready && cropSession == nil && cropImageTask == nil }

    /// Arms `slot`'s eyedropper, or disarms it when it is armed (the button
    /// and Pick from Photo); nil disarms whichever is armed (Esc).
    func armFringePicker(_ slot: Int?) {
        guard let slot else {
            pickingFringeSlot = nil
            return
        }
        guard canPickFringe else { return }
        pickingFringeSlot = pickingFringeSlot == slot ? nil : slot
    }

    /// A tool is picking with the pixel magnifier.
    var pixelMagnifierIsPicking: Bool { pickingFringeSlot != nil }

    /// The fringe tool for the pixel magnifier and the click, once its pixels are held.
    var pixelMagnifierTool: (any PixelMagnifierTool)? { fringeMagnifierTool }

    /// The fringe tool itself (the click, and the debug script's mask points).
    var fringeMagnifierTool: FringeMagnifierTool? {
        fringeSamplePixels.map {
            // Its pixels are the corrected ones while Distortion or Lens Vignetting applies (design §10, review F4).
            let corrected = !LensCorrectionPlan(adjustments.effective, lens: lensState).isIdentity
            return FringeMagnifierTool(pixels: $0, crop: maskCrop,
                                       note: corrected ? LensCorrectionText.afterLensCorrection : LensText.magnifierNote,
                                       refusal: LensText.almostNoColorState)
        }
    }

    /// Bytes the magnifier holds now (the debug script, photobench's record).
    var samplePixelsByteCount: Int { fringeSamplePixels?.byteCount ?? 0 }

    /// Holds the sampled image while a slot is picking (status.md OQ14): one
    /// render off the main thread when picking starts, and again only when
    /// something that changes that image changes (R30). Released as soon as
    /// picking ends (R36).
    private func syncSamplePixels() {
        guard pickingFringeSlot != nil, state == .ready, let library, let url = sourceURL else {
            samplePixelsTask?.cancel()
            samplePixelsTask = nil
            samplePixelsKey = nil
            if fringeSamplePixels != nil { fringeSamplePixels = nil }
            return
        }
        // What reaches the decode the samples are read from: a LibRaw photo's white balance too.
        var settings = SystemRAWDecoder.settings(adjustments.decodeSettings, reaching: url, systemReads: isRaw)
        settings.fullFrame = isRaw
        let key = SamplePixelsKey(source: url, settings: settings, alignment: adjustments.effective.colorAlignment,
                                  lens: LensCorrectionPlan(adjustments.effective, lens: lensState))
        guard key != samplePixelsKey else { return }
        samplePixelsKey = key
        if fringeSamplePixels != nil { fringeSamplePixels = nil }
        samplePixelsTask?.cancel()
        let values = adjustments
        let generator = library.previews.generator.withEngine(samplePixelsEngine)
        let fails = debugFailsSamplePixels
        samplePixelsTask = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<FringeSamplePixels, any Error> in
                if fails { return .failure(CocoaError(.fileReadUnknown)) }
                return Result { try FringePicker.samplePixels(source: url, values: values, generator: generator) }
            }.value
            guard !Task.isCancelled, samplePixelsKey == key else { return nil }
            switch result {
            case .success(let pixels):
                fringeSamplePixels = pixels
                return pixels
            case .failure(let error):
                Self.log.error("Reading the photo for picking failed: \(error.localizedDescription, privacy: .public)")
                // Picking ends and the caption says why (design §19 DQ-4); a waiting click is dropped.
                pickingFringeSlot = nil
                fringePixelsUnreadable = true
                AccessibilityText.announce(LensText.originalUnreadable)
                return nil
            }
        }
    }

    /// A click while a slot is picking, at `point` (output unit coordinates,
    /// y down: the middle of the pointer's device pixel), with the output
    /// `devicePixelsAcross` wide on screen. Takes the pixel the magnifier
    /// outlines there, the same rule (R22), or refuses a spot with almost
    /// no color (design §4). A click before the pixels are held waits for
    /// them and follows the same rule.
    func pickFringe(at point: CGPoint, devicePixelsAcross: Double) {
        guard let slot = pickingFringeSlot, state == .ready, samplePixelsTask != nil,
              let versionID = item?.versionID else { return }
        let crop = maskCrop
        fringePickTask?.cancel()
        fringePickTask = Task {
            var pixels = fringeSamplePixels
            if pixels == nil { pixels = await samplePixelsTask?.value }
            // A change of the sampled image can have started another render.
            if pixels == nil { pixels = await samplePixelsTask?.value }
            guard !Task.isCancelled, item?.versionID == versionID, pickingFringeSlot == slot, let pixels else { return }
            let tool = FringeMagnifierTool(pixels: pixels, crop: crop)
            guard let result = FringePicker.pick(tool: tool, atOutput: point, devicePixelsAcross: devicePixelsAcross) else { return }
            switch result {
            case .color(let color, let at):
                lastFringeSample = (at, false)
                lastFringePick = Date()
                pickingFringeSlot = nil
                change(LensText.pickUndoName, phase: .committed) {
                    $0.colorFringes[slot: slot] = ColorFringes.Slot(color: color)
                }
                AccessibilityText.announce(LensText.setAnnouncement(slot: slot, color: color))
            case .almostNoColor(let at):
                lastFringeSample = (at, true)
                fringePickRefused = true
                AccessibilityText.announce(LensText.almostNoColorAnnouncement)
            }
        }
    }

    /// Fills `slot` with a listed color at its starting Tolerance, as one
    /// undo step; cancels any picking (design §3 "The slot menu").
    func fillFringe(_ slot: Int, with listed: CommonFringeColor) {
        guard state == .ready else { return }
        pickingFringeSlot = nil
        change(LensText.chooseUndoName, phase: .committed) { $0.colorFringes[slot: slot] = listed.slot }
        AccessibilityText.announce(LensText.setAnnouncement(slot: slot, color: listed.color))
    }

    /// Empties `slot`, as one undo step; the fringe map ends with the last pick.
    func clearFringe(_ slot: Int) {
        guard state == .ready, adjustments.colorFringes[slot: slot] != nil else { return }
        if pickingFringeSlot == slot { pickingFringeSlot = nil }
        change(LensText.clearUndoName, phase: .committed) { $0.colorFringes[slot: slot] = nil }
        AccessibilityText.announce(LensText.clearedAnnouncement(slot: slot))
        endFringeMapWithoutPicks()
    }

    /// With no pick left there is nothing to map: the fringe map ends.
    private func endFringeMapWithoutPicks() {
        guard showsFringeMap, adjustments.colorFringes.isIdentity else { return }
        endSharpeningMap()
        AccessibilityText.announce(String(localized: "Showing the photo.",
                                          comment: "VoiceOver, when the sharpening map is hidden"))
    }

    func setFringeTolerance(_ slot: Int, _ value: Double, phase: EditPhase) {
        change(LensText.toleranceTitle, phase: phase) { $0.colorFringes[slot: slot]?.tolerance = value }
    }

    /// The swatches show the color each slot matches, as a pixel of the
    /// decode: the stored color through the adjustments after the fringe step
    /// (design §14 OQ2, point 3). They follow those adjustments, but not the
    /// decode's own settings (a raw's White Balance, and Exposure below 0 on a
    /// raw the system decoder reads): the slot matches the color as picked
    /// from the decode, so after a later change to those the fringe on screen
    /// differs from its swatch, the cue to pick again (design §19 DQ-5).
    private func refreshFringeSwatches() {
        swatchTask?.cancel()
        guard state == .ready, let library else { return }
        let values = adjustments
        let slots = [1, 2].compactMap { number in values.colorFringes[slot: number].map { (number, $0.color) } }
        guard !slots.isEmpty else {
            if !fringeSwatches.isEmpty { fringeSwatches = [:] }
            return
        }
        let context = renderContextKind
        let generator = library.previews.interactiveGenerator
        swatchTask = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let colors = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: slots.compactMap { number, color in
                    FringePicker.swatch(color, values: values, context: context, generator: generator).map { (number, $0) }
                })
            }.value
            guard !Task.isCancelled, values == adjustments else { return }
            fringeSwatches = colors
        }
    }

    private static let lensKernels = Task.detached(priority: .utility) { AdjustmentRenderer.prepareLensKernels() }

    /// Starts compiling the Lens kernels the first time a photo opens, and
    /// redraws the lens groups when it ends (code review C1).
    func prepareLensKernelsOnce() {
        guard !Self.lensKernelsStarted else { return }
        Self.lensKernelsStarted = true
        Task { [weak self] in
            await Self.lensKernels.value
            self?.lensKernelsRevision += 1
        }
    }

    private static var lensKernelsStarted = false

    // MARK: Color alignment (chromatic-aberration design §7)

    /// Align automatically: on measures the photo and saves the values as one
    /// undo step; off removes the correction. Unchecking while measuring
    /// stops it and saves nothing.
    func setAutomaticAlignment(_ isOn: Bool) {
        guard state == .ready else { return }
        if !isOn {
            if isMeasuringAlignment {
                // Stops what is measuring this photo and saves nothing: the editor's own
                // task, or with none, the paste or preset measuring it. A batch running
                // for other photos goes on.
                if alignmentTask == nil { library?.batchAutoTask?.cancel() }
                alignmentTask?.cancel()
                alignmentTask = nil
                isMeasuringAlignment = false
                return
            }
            change(LensText.turnOffAutomaticUndoName, phase: .committed) { $0.colorAlignment = ColorAlignment() }
            return
        }
        guard !isMeasuringAlignment, let library, let url = sourceURL, let versionID = item?.versionID else { return }
        isMeasuringAlignment = true
        alignmentMeasureFailed = false
        let values = adjustments
        let generator = library.previews.interactiveGenerator
        alignmentTask = Task {
            let measured = await Task.detached(priority: .userInitiated) {
                try? ColorAlignmentMeasurement.measure(source: url, adjustments: values, generator: generator)
            }.value
            guard !Task.isCancelled, item?.versionID == versionID else { return }
            isMeasuringAlignment = false
            alignmentTask = nil
            guard let measured else {
                alignmentMeasureFailed = true
                return
            }
            change(LensText.turnOnAutomaticUndoName, phase: .committed) { $0 = $0.measuringAlignment(measured) }
            AccessibilityText.announce(LensText.alignmentCaption(LensText.alignmentState(of: self)))
        }
    }

    /// A paste or preset measuring the open photo (`changeAdjustmentsMeasuringAlignment`).
    func setMeasuringAlignment(_ isMeasuring: Bool) {
        isMeasuringAlignment = isMeasuring
        if isMeasuring { alignmentMeasureFailed = false }
    }

    /// A paste or preset could not measure the open photo, which it left unchanged.
    func noteAlignmentMeasureFailed() {
        alignmentMeasureFailed = true
    }

    /// A Red/cyan or Blue/yellow slider: the values become hand-set (R10).
    func setAlignment(red: Double? = nil, blue: Double? = nil, title: String, phase: EditPhase) {
        change(title, phase: phase) { $0.colorAlignment.setByHand(red: red, blue: blue) }
    }

    // MARK: Auto

    func autoTone() {
        measure(String(localized: "Auto Tone", comment: "Undo action name")) { adjuster, url, values in
            // Nothing to measure (almost all black or clipped, R14) or no values that pass the
            // check (ruling 17): no change, no undo step.
            guard let tone = try adjuster.tone(source: url, adjustments: values) else { return nil }
            return { tone.apply(to: &$0) }
        }
    }

    func autoWhiteBalance() {
        measure(String(localized: "Auto White Balance", comment: "Undo action name")) { adjuster, url, values in
            let balance = try adjuster.whiteBalance(source: url, adjustments: values)
            return { $0.whiteBalance = balance }
        }
    }

    private func measure(_ actionName: String,
                         _ work: @escaping @Sendable (AutoAdjuster, URL, Adjustments) throws -> (@Sendable (inout Adjustments) -> Void)?) {
        guard state == .ready, !isMeasuring, let library, let url = sourceURL, let versionID = item?.versionID else { return }
        isMeasuring = true
        let adjuster = AutoAdjuster(generator: library.previews.interactiveGenerator)
        let values = adjustments
        autoMeasureTask = Task {
            // The measurement checks for cancellation between its renders (Auto Tone verifies with
            // several); a detached task does not inherit the cancel, so it is passed on.
            let measuring = Task.detached(priority: .userInitiated) { try? work(adjuster, url, values) }
            let result = await withTaskCancellationHandler { await measuring.value } onCancel: { measuring.cancel() }
            // Cancelled with the photo: the state belongs to whatever is open now.
            guard !Task.isCancelled else { return }
            isMeasuring = false
            autoMeasureTask = nil
            guard let result, item?.versionID == versionID else { return }
            change(actionName, phase: .committed, result)
        }
    }
}
