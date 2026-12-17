import Observation
import PhotoCore

/// What the loupe and the comparison panes show of the photos on screen
/// (issue #404, L3): the zoom the menus read, the HDR version, its badge,
/// spinner and histogram, what is known of files' gain maps, what each
/// screen allows, and the debug script's display settings and readings.
/// The views write it as they render; nothing here is saved, written to the
/// catalog or undone.
@MainActor
@Observable
final class LoupeDisplayModel {
    /// What the menus need of the loupe's zoom (its controller owns the zoom).
    var zoom = LoupeZoomState()

    // MARK: The single loupe

    /// Headroom of the HDR image the loupe is showing (brightest value relative to
    /// SDR white), or nil while it shows an SDR image.
    var hdrHeadroom: Float?
    /// The version badge of the photo in the single loupe and review (issue
    /// #282, design §4): which version of a gain-map photo is on screen, and why.
    var hdrStatus = HDRVersionBadge.none
    /// The HDR version has been loading for more than 0.5 s: the caption's spinner (design §4).
    var hdrSpinner = false
    /// The loupe's visit shows a gain-map photo's HDR version, a map over it
    /// included: the inspector's histogram is the HDR one (design §7.2).
    var histogramIsHDR = false
    /// Times the loupe canvas refitted to a new frame (debug scripts check a
    /// film strip change refits it once).
    @ObservationIgnored var fitCount = 0

    // MARK: Comparison

    /// Headroom of the HDR image each pane shows, for its caption's badge.
    var comparisonHDRHeadroom: [ComparisonSide: Float] = [:]
    /// Each comparison pane's version badge for a gain-map photo (issue #282, design §9).
    var comparisonHDRStatus: [ComparisonSide: HDRVersionBadge] = [:]
    /// Panes whose HDR version has been loading for more than 0.5 s: their caption's spinner (design §4, review F4).
    var comparisonHDRSpinner: Set<ComparisonSide> = []
    /// The HDR histogram of the active comparison pane's photo while it shows
    /// its HDR version (issue #282, design §7.2); nil otherwise.
    var comparisonHDRHistogram: HDRHistogram?

    /// A comparison began or ended: no pane shows an HDR version yet. (The
    /// histogram is left for the next frame to replace, as before.)
    func comparisonEnded() {
        comparisonHDRHeadroom = [:]
        comparisonHDRStatus = [:]
        comparisonHDRSpinner = []
    }

    /// `side` shows another photo now: its HDR state goes, the other pane's stays.
    func forgetComparisonPane(_ side: ComparisonSide) {
        comparisonHDRHeadroom[side] = nil
        comparisonHDRStatus[side] = nil
        comparisonHDRSpinner.remove(side)
    }

    // MARK: Gain maps and displays

    /// Files known to have a gain map or not (issue #282), by content hash,
    /// learned when the editor reads a file's header: an offline photo with
    /// the HDR choice off shows the SDR badge only when its file is known to
    /// have one (RI-3).
    @ObservationIgnored private var gainMapFiles: [String: Bool] = [:]

    /// Whether `item`'s file has a gain map, nil while its header hasn't been read.
    func gainMapKnown(_ item: CatalogItem) -> Bool? {
        item.hdr ? true : gainMapFiles[item.contentHash]
    }

    func noteGainMap(_ hasGainMap: Bool, for item: CatalogItem) {
        if gainMapFiles.count > 50_000 { gainMapFiles.removeAll(keepingCapacity: true) }
        gainMapFiles[item.contentHash] = hasGainMap
    }

    /// Whether `item`'s file is known to have a gain map: its HDR choice is
    /// on (only such a file can have it), or its header was read.
    func knowsGainMap(_ item: CatalogItem) -> Bool {
        item.hdr || gainMapFiles[item.contentHash] == true
    }

    /// What each screen allows (issue #282, design §18.1): kept here, outside
    /// the loupe, for as long as the app runs.
    @ObservationIgnored var displayHeadrooms = DisplayHeadroomMemory()

    // MARK: The debug script

    /// The debug script's `hdr display`: the display headroom the loupe
    /// takes in place of the screen's reading, nil for the screen's.
    var debugDisplayHeadroom: Float?
    /// The debug script's `hdr display sdr`: the display reports no extended range.
    var debugNoExtendedRange = false
    /// The debug script's `hdr display flat`: the screen stops reporting
    /// extended range in place, with no screen change or View setting
    /// change to reload the loupe (review F6); read only where the screen's
    /// potential is (`@ObservationIgnored`, as the screen's own is).
    @ObservationIgnored var debugFlatScreen = false
    /// The debug script's `hdr fail on`: the next HDR versions of gain-map photos fail.
    @ObservationIgnored var debugFailsGainMapHDR = false
    /// What the loupe shows of a gain-map photo in HDR, for the debug
    /// script's `print hdr` (issue #282).
    @ObservationIgnored var gainMapReport = LoupeGainMapReport()
}
