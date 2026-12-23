import PhotoCore
import SwiftUI

/// What the menu bar reads from the library window. SwiftUI does not refresh
/// `Commands` built from a plain model value, so the window publishes this
/// value through `focusedSceneValue`: when it changes, the menus are rebuilt
/// with the new titles and enabled states. It is nil while another window
/// (Import, Settings) is focused.
struct LibraryMenuContext: Equatable {
    let model: LibraryModel
    let state: LibraryMenuState

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.state == rhs.state
    }
}

/// The menu-relevant part of the model, compared to decide when the menus
/// change.
struct LibraryMenuState: Equatable {
    /// The library window is key with no sheet in front.
    var isWindowKey: Bool
    /// The grid, loupe or video loupe has the keyboard: bare keys act on photos.
    var browserHasKeyboard: Bool
    /// The sidebar has the keyboard: File ▸ Show in Finder means its
    /// selected project (library-ops design §5.2).
    var sidebarHasKeyboard: Bool
    var mode: BrowserMode
    var itemCount: Int
    /// Culling and batch commands have photos to act on.
    var hasTargets: Bool
    /// Photos selected in the grid (Edit ▸ Deselect All needs two or more).
    var selectedCount: Int
    var hasFocusedItem: Bool
    /// The focused photo is not a video (Crop from the grid).
    var focusedIsPhoto: Bool
    /// Some of the photos a batch command would change are not videos.
    var targetsIncludePhoto: Bool
    /// The loupe shows a photo, not a video.
    var showsLoupePhoto: Bool
    /// The loupe shows a photo whose adjustments can be edited.
    var canEditLoupePhoto: Bool
    var isCropping: Bool
    /// Adjust ▸ Reset Crop: an editable loupe photo with a crop, or a crop
    /// session that has one.
    var canResetCrop: Bool
    /// Adjust ▸ New Mask ▸: an editable loupe photo, not cropping, under the
    /// mask limit.
    var canAddMask: Bool
    /// Adjust ▸ New Mask ▸ Subject, People, Background (ai-masks design §11):
    /// as the shape items, and no detection under way.
    var canDetectMask: Bool
    /// Adjust ▸ New Mask ▸ From the Camera (portrait-depth-mattes design §8):
    /// the kinds the loupe's photo has, in order; empty in the grid and for
    /// photos without camera data, so the group is absent.
    var cameraMatteKinds: [CameraMatteKind]
    /// Adjust ▸ Update Detection: the selected mask has a detection component
    /// and nothing blocks editing or another detection (design §7).
    var canUpdateDetection: Bool
    /// Adjust ▸ Show / Hide Mask Overlay: a mask is selected in the loupe.
    var hasSelectedMask: Bool
    /// Adjust ▸ Spots ▸ (healing design §6): Edit Spots can act
    /// (`LibraryModel.canEditSpots`), the tool is on, its overlay shown, a
    /// spot selected, the mode the menus check, how many spots the photo has
    /// and how many lie in the crop.
    var canEditSpots: Bool
    var isEditingSpots: Bool
    var showsSpotOverlay: Bool
    var hasSelectedSpot: Bool
    var spotMode: SpotMode
    var spotCount: Int
    var visibleSpotCount: Int
    /// Adjust ▸ Black & White ▸ (bw-module design §8): the loupe photo's
    /// conversion applies, the quick-set in effect, every filter at 0. Shown
    /// only while the photo is editable.
    var blackAndWhiteApplies: Bool
    var blackAndWhiteQuickSet: BlackAndWhite.Filter?
    var blackAndWhiteHasNoFilter: Bool
    /// Adjust ▸ Turn On / Off HDR (issue #282, design §2.2): the loupe photo
    /// has an HDR choice and can change it; whether the choice is on.
    var canSetHDR: Bool
    var hdrIsOn: Bool
    /// Reset All Adjustments has something to reset. In the loupe: the photo's
    /// adjustments are not at their defaults. In the grid the items can't
    /// tell (their hash leaves out turned-off groups), so it is true.
    var canResetAll: Bool
    /// Save Adjustments as Preset… (`LibraryModel.canSaveAdjustmentPreset`).
    var canSaveAsPreset: Bool
    /// RAW+JPEG Pair ▸: which file the targeted pairs show; nil with no pair.
    var pairDisplay: PairDisplay?
    var showsMaskOverlay: Bool
    /// Adjust ▸ Show / Hide Sharpening Map: asked for, and can be shown
    /// (`LibraryModel.canShowSharpeningMap`).
    var showsSharpeningMap: Bool
    var canShowSharpeningMap: Bool
    /// The fringe map (chromatic-aberration design §6), `LibraryModel.canShowFringeMap`.
    var showsFringeMap: Bool
    var canShowFringeMap: Bool
    /// A tool is picking with the pixel magnifier, and its zoom.
    var isPixelMagnifierActive: Bool
    var pixelMagnifierLevel: PixelMagnifierLevel
    /// The map on screen says no sharpening is applied (design §7).
    var sharpeningMapNotApplied: Bool
    /// The loupe shows a video.
    var showsLoupeVideo: Bool
    /// AVKit's trim mode is on in the video loupe (video-editing-export
    /// design §4): bare keys, Duplicate, Export…, Publish… and Remove from
    /// Library… are dimmed, so no key reaches the menu bar mid-trim.
    var isTrimming: Bool
    /// Adjust ▸ Video ▸ Trim… (⌘T): the loupe's video can trim, or in the
    /// grid the focused video is online (it opens in the loupe and trims).
    var canTrim: Bool
    /// Set In Point, Set Out Point (I, O): the loupe's video can change its points.
    var canSetTrimPoints: Bool
    /// Reset Trim: the loupe's video has a trim it can reset.
    var canResetTrim: Bool
    /// The video loupe's player is playing (View ▸ Play / Pause's title).
    var isVideoPlaying: Bool
    /// Adjust ▸ Apply Preset: the targets include a photo or a video
    /// (video-editing-export design §10.2), and there are presets.
    var canApplyPreset: Bool
    /// Adjust ▸ Video ▸ Remove Look (`LibraryModel.canRemoveLookFromTargets`).
    var canRemoveLook: Bool
    /// Adjust ▸ Video ▸ Original Sound (design §11): the loupe's video has
    /// sound and its audio can change; `keepsOriginalSound` is the check.
    var canChangeOriginalSound: Bool
    var keepsOriginalSound: Bool
    /// Add Audio File… (Replace Audio File… while `hasAddedAudio`).
    var canAddAudio: Bool
    var hasAddedAudio: Bool
    /// Remove Audio File: the loupe's video has an added file it can remove.
    var canRemoveAudioFile: Bool
    /// View ▸ Show Original / Show Adjustments (`\`): the loupe's photo can
    /// be compared, or its video has a look (design §10.4).
    var canShowOriginal: Bool
    /// The loupe shows the original: the photo's, or the video's without its look.
    var showsOriginal: Bool
    var loupeZoom: LoupeZoomState
    var showsInspector: Bool
    var isReviewing: Bool
    /// The loupe shows two photos side by side
    /// (docs/features/side-by-side-comparison): nothing edits a photo then,
    /// and nothing takes one out from under the comparison.
    var isComparing: Bool
    /// The comparison's active pane; nil while not comparing.
    var comparisonActive: ComparisonSide?
    var linksComparison: Bool
    /// View ▸ Compare Side by Side / Stop Comparing (`ComparisonRules.canToggle`).
    var canCompare: Bool
    /// The loupe's film strip is on (review hides it without changing this).
    var showsFilmStrip: Bool
    var inspectorTab: InspectorTab
    /// View ▸ Show / Hide History: the panel is shown and expanded, and it can
    /// be (the loupe, not reviewing).
    var historyIsOpen: Bool
    var canShowHistory: Bool
    var showFileInfo: Bool
    var groupPairs: Bool
    var showsHDR: Bool
    var autoAdvance: Bool
    var sort: LibrarySort
    var ratingRule: LibraryFilter.RatingRule
    var flagRule: LibraryFilter.FlagRule
    var isFiltered: Bool
    /// What Copy Adjustments… took, nil with nothing copied: Paste is
    /// enabled by it, and the toolbar's Paste item names it (design §15 DQ-2).
    var copiedSummary: [CopySummaryEntry]?
    var hasCopiedAdjustments: Bool { copiedSummary != nil }
    /// Copy Adjustments… opens its sheet (`LibraryModel.canCopyAdjustments`).
    var canCopyAdjustments: Bool
    var presetCollections: [AdjustmentPresetCollection]
    var albums: [AlbumSummary]
    var isInAlbum: Bool
    var sidebarItem: SidebarItem?
    var isExporting: Bool
    /// File ▸ Stop's job (⌘.), nil when none runs.
    var stoppableJob: StoppableJob?
    /// File ▸ Export…, the toolbar's Export and the context menu's Export….
    var canExport: Bool
    var isCheckingDisk: Bool
    var hiddenSidebarSections: Set<SidebarSection>
    /// The photo context menus' Show in Finder: a target's original is online.
    var canShowTargetsInFinder: Bool
    /// File ▸ Show in Finder (⇧⌘R): the sidebar's project has a folder to
    /// reveal while the sidebar has the keyboard, otherwise as above.
    var canShowInFinder: Bool
    /// A removal from the library may start: no import and no other removal
    /// runs (library-ops design §8).
    var canRemoveFromLibrary: Bool
    /// File ▸ Duplicate and the context menus': the targets include a photo,
    /// no crop is being edited and no Duplicate runs (virtual-copies design §4.1).
    var canDuplicate: Bool
    /// File ▸ Merge to HDR… and the grid's context item: two targets or more,
    /// no merge running, no sheet up (hdr-merge design §4).
    var canMerge: Bool
    /// An HDR merge runs (File ▸ Stop's title).
    var isMerging: Bool
    /// File ▸ Publish…, the toolbar's Publish and the context menu's: the
    /// targets include a photo and no publish runs (issue #28, design §2).
    var canPublish: Bool
    /// File ▸ Publish Results…: a run has ended since launch.
    var hasPublishResults: Bool
    /// File ▸ Copy Share Link: the run Publish Results… opens has a link
    /// (issue #297, design §6.1).
    var hasShareLink: Bool
    /// A stopped publish waits for answers (File ▸ Stop Publishing dimmed).
    var publishIsEnding: Bool
    /// Window ▸ Activity (⌘0): no sheet, alert or preset manager over the window
    /// and not reviewing (activity-item-persistent design §7). Not tied to the log:
    /// it is on with nothing in it.
    var canShowActivity: Bool

    /// The project, album, smart album or keyword selected in the sidebar,
    /// for File ▸ Rename, Delete, Edit Smart Album and Remove Project from
    /// Library….
    enum SidebarItem: Equatable {
        case project(ProjectSummary)
        case album(AlbumSummary)
        case smartAlbum(SmartAlbum)
        case keyword(KeywordSummary)

        /// How File ▸ Rename renames it (`SidebarRenameRoute`): a project or
        /// an album in its row, a keyword in a sheet. Nil for a smart album,
        /// which is renamed in its editor (Edit Smart Album…).
        var renameRoute: SidebarRenameRoute? {
            switch self {
            case .project: SidebarRenameRoute.route(for: .project)
            case .album: SidebarRenameRoute.route(for: .album)
            case .smartAlbum: SidebarRenameRoute.route(for: .smartAlbum)
            case .keyword: SidebarRenameRoute.route(for: .keyword)
            }
        }

        var isRenamable: Bool { renameRoute != nil }

        /// A project is removed from the library, not deleted: its files stay.
        var isDeletable: Bool {
            if case .project = self { false } else { true }
        }

        var isProject: Bool {
            if case .project = self { true } else { false }
        }

        var name: String {
            switch self {
            case .project(let project): project.project.name
            case .album(let album): album.album.name
            case .smartAlbum(let album): album.name
            case .keyword(let keyword): keyword.name
            }
        }
    }

    @MainActor
    init(_ model: LibraryModel) {
        isWindowKey = model.isWindowKey
        browserHasKeyboard = model.browserHasKeyboard
        sidebarHasKeyboard = model.sidebarHasKeyboard
        mode = model.mode
        itemCount = model.itemCount
        hasTargets = !model.actionTargets.isEmpty
        selectedCount = model.selectedCount
        hasFocusedItem = model.focusedItem != nil
        focusedIsPhoto = model.focusedItem.map { !$0.isVideo } ?? false
        targetsIncludePhoto = model.actionTargets.contains { !model.items[$0].isVideo }
        showsLoupePhoto = model.mode == .loupe && model.focusedItem?.isVideo == false
        showsLoupeVideo = model.mode == .loupe && model.focusedItem?.isVideo == true
        isVideoPlaying = model.playback.isPlaying
        isTrimming = showsLoupeVideo && model.video.isTrimming
        canTrim = model.mode == .grid
            ? model.focusedItem.map { $0.isVideo && !model.isOffline($0) } ?? false && !model.isReviewing
            : showsLoupeVideo && model.video.canBeginTrimming
        canSetTrimPoints = showsLoupeVideo && model.video.canSetPoints
        canResetTrim = showsLoupeVideo && model.video.canResetTrim
        canEditLoupePhoto = showsLoupePhoto && model.editor.state == .ready
        isCropping = model.editor.cropSession != nil
        canRemoveLook = model.canRemoveLookFromTargets
        canChangeOriginalSound = showsLoupeVideo && model.video.canChangeOriginalSound
        // A video without sound has no original to keep: no check mark (video-audio review F5).
        keepsOriginalSound = showsLoupeVideo && model.video.hasSound && model.video.audio.keepsOriginal
        canAddAudio = showsLoupeVideo && model.video.canChangeAudio
        hasAddedAudio = showsLoupeVideo && model.video.audio.added != nil
        canRemoveAudioFile = showsLoupeVideo && model.video.canRemoveAudioFile
        canShowOriginal = showsLoupeVideo ? model.video.canShowOriginal : canEditLoupePhoto && !isCropping
        canResetCrop = canEditLoupePhoto && model.editor.canResetCrop
        canAddMask = canEditLoupePhoto && !isCropping && MaskLimits.canAddMask(to: model.editor.adjustments.local)
        canDetectMask = canEditLoupePhoto && model.editor.canDetectMask
        cameraMatteKinds = canEditLoupePhoto ? model.editor.availableCameraMattes : []
        canUpdateDetection = canEditLoupePhoto && model.editor.canUpdateDetection(of: model.editor.selectedMask)
        canSaveAsPreset = model.canSaveAdjustmentPreset
        pairDisplay = PairDisplay(model.actionTargets.lazy.map { model.items[$0] })
        hasSelectedMask = canEditLoupePhoto && model.editor.selectedMaskID != nil
        canEditSpots = model.canEditSpots
        isEditingSpots = model.editor.isEditingSpots
        showsSpotOverlay = model.editor.showsSpotOverlay
        hasSelectedSpot = canEditSpots && model.editor.selectedSpotID != nil
        spotMode = model.editor.shownSpotMode
        spotCount = canEditLoupePhoto ? model.editor.adjustments.spots.spots.count : 0
        visibleSpotCount = isEditingSpots ? model.editor.visibleSpots.count : 0
        blackAndWhiteApplies = canEditLoupePhoto && model.editor.adjustments.blackAndWhiteApplies
        blackAndWhiteQuickSet = canEditLoupePhoto ? model.editor.blackAndWhiteQuickSet : nil
        blackAndWhiteHasNoFilter = canEditLoupePhoto && model.editor.blackAndWhiteHasNoFilter
        canSetHDR = canEditLoupePhoto && !isCropping && !model.isComparing && model.editor.canSetHDR
        hdrIsOn = canSetHDR && model.editor.adjustments.hdrIsOn
        canResetAll = model.mode == .grid ? targetsIncludePhoto
            : canEditLoupePhoto && !isCropping && !model.editor.adjustments.isDefault
        showsMaskOverlay = model.editor.showsMaskOverlay
        showsSharpeningMap = model.editor.showsSharpeningMap
        canShowSharpeningMap = model.canShowSharpeningMap
        showsFringeMap = model.editor.showsFringeMap
        canShowFringeMap = model.canShowFringeMap
        isPixelMagnifierActive = model.isPixelMagnifierActive
        pixelMagnifierLevel = model.pixelMagnifierLevel
        sharpeningMapNotApplied = model.editor.shownSharpeningMap?.isNotApplied ?? false
        showsOriginal = showsLoupeVideo ? model.video.showsOriginal : model.editor.showsOriginal
        loupeZoom = model.loupeDisplay.zoom
        showsInspector = model.showsInspector
        isReviewing = model.isReviewing
        isComparing = model.isComparing
        comparisonActive = model.comparison?.active
        linksComparison = model.linksComparison
        canCompare = model.canToggleComparison
        showsFilmStrip = model.showsFilmStrip
        inspectorTab = model.inspectorTab
        historyIsOpen = model.history.isOpen
        canShowHistory = model.history.canShow
        showFileInfo = model.showFileInfo
        groupPairs = model.groupPairs
        showsHDR = model.showsHDR
        autoAdvance = model.autoAdvance
        sort = model.sort
        ratingRule = model.ratingRule
        flagRule = model.flagRule
        isFiltered = model.isFiltered
        copiedSummary = model.copiedAdjustments?.summary
        canCopyAdjustments = model.canCopyAdjustments
        presetCollections = model.presetLibrary.collections
        canApplyPreset = !presetCollections.isEmpty && !model.actionTargets.isEmpty && !model.isComparing
        albums = model.albums
        isInAlbum = model.currentAlbumID != nil
        sidebarItem = switch model.sidebarSelection {
        case .project: model.selectedProject.map(SidebarItem.project)
        case .album(let id): model.albums.first { $0.id == id }.map(SidebarItem.album)
        case .smartAlbum(let id): model.smartAlbums.first { $0.id == id }.map(SidebarItem.smartAlbum)
        case .keyword(let id): model.keywords.first { $0.id == id }.map(SidebarItem.keyword)
        default: nil
        }
        isExporting = model.export.isExporting
        stoppableJob = model.newestStoppableJob
        // Photos or videos (issue #368, design §7); never mid-trim.
        canExport = ExportTargets.canExport(model.actionTargets.lazy.map { model.items[$0] }, isExporting: isExporting,
                                            includingVideos: true) && !isTrimming
        isCheckingDisk = model.sidecarSync.isCheckingDisk
        hiddenSidebarSections = model.hiddenSidebarSections
        canShowTargetsInFinder = model.canShowTargetsInFinder
        canShowInFinder = model.sidebarHasKeyboard
            ? model.selectedProject.map { model.canShowProjectInFinder($0.id) } ?? false
            : canShowTargetsInFinder
        canRemoveFromLibrary = model.canRemoveFromLibrary
        canDuplicate = model.canDuplicateTargets && !isTrimming
        canMerge = model.canMerge
        isMerging = model.merge.isMerging
        canPublish = ExportTargets.canExport(model.actionTargets.lazy.map { model.items[$0] },
                                             isExporting: model.publish.isPublishing)
            && !model.otherModalIsUp && !isTrimming
        hasPublishResults = !model.publish.endedRuns.isEmpty
        hasShareLink = model.publish.newestShareLink != nil
        publishIsEnding = model.publish.isEnding
        canShowActivity = !model.otherModalIsUp && !model.showsPresetSheet && !model.isReviewing
    }

    /// Items with a bare key: only while the grid, loupe or video loupe has
    /// the keyboard, so a letter typed anywhere else never culls.
    var bareKeysActive: Bool { isWindowKey && browserHasKeyboard && !isTrimming }
    /// Culling items (bare keys) with photos to act on.
    var canCull: Bool { bareKeysActive && hasTargets }
}

extension FocusedValues {
    @Entry var libraryMenu: LibraryMenuContext?
}

/// Publishes the menu context from a view of its own, so a change in the
/// menu state re-renders this view only.
struct LibraryMenuPublisher: View {
    let model: LibraryModel

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .focusedSceneValue(\.libraryMenu, LibraryMenuContext(model: model, state: LibraryMenuState(model)))
    }
}
