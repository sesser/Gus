import Foundation
import PhotoCore
import PhotoUI

/// The words of video trimming and export (issue #368; video-editing-export
/// design §2 to §9, §13). "In Point", "Out Point" and "Trim" are the app's terms.
enum VideoText {
    static var trim: String { String(localized: "Trim", comment: "Undo name and History entry: a trim made with the trim handles") }
    static var trimMenu: String { String(localized: "Trim…", comment: "Menu item and inspector button: starts trimming the video in the loupe") }
    static var setInPoint: String { String(localized: "Set In Point", comment: "Menu item, undo name and History entry: the video's in point at the frame on screen") }
    static var setOutPoint: String { String(localized: "Set Out Point", comment: "Menu item, undo name and History entry: the video's out point at the frame on screen") }
    static var resetTrim: String { String(localized: "Reset Trim", comment: "Menu item, undo name and History entry: the whole video again") }
    static var videoMenu: String { String(localized: "Video", comment: "Adjust menu: the submenu of video commands") }

    /// "0:03.00".
    static func time(_ seconds: Double) -> String { VideoTimeText.text(seconds) }

    /// The loupe caption's badge: "Trimmed to 0:04 of 0:10".
    static func trimmedBadge(_ trimmed: Double, of whole: Double) -> String {
        String(localized: "Trimmed to \(FileKindText.duration(trimmed)) of \(FileKindText.duration(whole))",
               comment: "Loupe caption badge for a trimmed video: its trimmed length, then the whole clip's")
    }

    static var trimmedBadgeHelp: String {
        String(localized: "Only the trimmed part plays and is exported. Choose Trim… to widen it.",
               comment: "Help tag of the loupe caption's Trimmed badge")
    }

    /// VoiceOver after I, O or Reset Trim: "In point 0:03.00, duration 0:07.00".
    static func pointsAnnouncement(inPoint: String, duration: String) -> String {
        String(localized: "In point \(inPoint), duration \(duration)",
               comment: "VoiceOver, after setting an in or out point or resetting the trim")
    }

    static var trimmingAnnouncement: String {
        String(localized: "Trimming", comment: "VoiceOver, when the video loupe enters trim mode")
    }

    /// VoiceOver value part: "Trimmed to 4 of 10 seconds".
    static func trimmedValue(_ trimmed: Double, of whole: Double) -> String {
        String(localized: "Trimmed to \(Int(trimmed.rounded())) of \(Int(whole.rounded())) seconds",
               comment: "VoiceOver: part of a trimmed video's value; whole seconds")
    }

    /// The grid badge's tooltip and VoiceOver: what is edited.
    static var editedTrimmed: String { String(localized: "Trimmed", comment: "Grid badge tooltip and VoiceOver: the video is trimmed") }
    static var editedUnknown: String {
        String(localized: "Edited", comment: "Grid badge tooltip and VoiceOver: the video has edits this version can't read")
    }

    /// What is edited, in parts joined with commas (design §17.11): "Trimmed",
    /// "Look applied", "Trimmed, look applied"; "Edited" for edits this
    /// version can't read. Nil for nothing edited.
    static func edited(_ parts: [VideoEditPart]) -> String? {
        guard !parts.isEmpty else { return nil }
        return AccessibilityText.list(parts.enumerated().map { index, part in
            switch part {
            case .trimmed: editedTrimmed
            case .unreadable: editedUnknown
            case .look where index == 0:
                String(localized: "Look applied", comment: "Grid badge tooltip and VoiceOver: the video has a look (a preset's or a look-up table's), first or alone")
            case .look: lookValue
            }
        })
    }

    // MARK: Looks (issue #369, design §10)

    static var lookSection: String { String(localized: "Look", comment: "Inspector, Adjust tab: the video's Look section heading") }
    static var noLook: String { String(localized: "No Look", comment: "Inspector, Look section: the video has no look") }

    /// "Preset: Warm Dusk", "LUT: Name".
    static func lookName(_ look: VideoLook, tableName: String) -> String {
        switch look.source {
        case .preset: String(localized: "Preset: \(look.name)", comment: "Inspector, Look section: the video's look came from this preset")
        case .lookTable: String(localized: "LUT: \(tableName)", comment: "Inspector, Look section: the video's look is this look-up table")
        }
    }

    static var chooseLookTable: String {
        String(localized: "Choose Look-Up Table…", comment: "Inspector, Look section: opens the look-up table browser for the video")
    }
    static var removeLook: String {
        String(localized: "Remove Look", comment: "Inspector button, look-up table browser button, menu item and undo name: removes a video's look")
    }
    /// Undo name and History entry of a table applied to a video, as on a photo.
    static var lookTableUndo: String { String(localized: "Look-Up Table") }
    static var showOriginal: String { String(localized: "Show Original") }
    static var showAdjustments: String { String(localized: "Show Adjustments") }
    static var showOriginalHelp: String {
        String(localized: "Compare with the original (\\)")
    }
    /// The Look section's button while it reads Show Adjustments (design review N4).
    static var showAdjustmentsHelp: String {
        String(localized: "Show the video with its look again (\\)",
               comment: "Help tag of the Look section's Show Adjustments button, while a video shows its original")
    }
    static var hdrCaption: String {
        String(localized: "Shown and exported in SDR while it has a look.",
               comment: "Inspector, Look section, under an HDR video's look: why the picture dims")
    }
    /// VoiceOver value parts of the video loupe (design §14): the look, or
    /// the original while Show Original is on.
    static var lookValue: String {
        String(localized: "look applied", comment: "Grid badge tooltip and VoiceOver (grid and video loupe): the video has a look, after another part (“Trimmed, look applied”)")
    }
    static var showingOriginalValue: String {
        String(localized: "showing original",
               comment: "VoiceOver: part of the video loupe's value, after the position, while Show Original is on")
    }
    /// The caption badge's word.
    static var originalValue: String { String(localized: "Original") }

    /// The loupe caption's badge while Show Original is on.
    static var originalBadgeHelp: String {
        String(localized: "Showing the video without its look. Press \\ to show it again.",
               comment: "Help tag of the loupe caption's Original badge for a video")
    }

    /// A preset part that does not reach a video, by the inspector's names
    /// (design §10.3, §17.10).
    static func title(_ part: VideoLook.SkippedPart) -> String {
        switch part {
        case .whiteBalanceKelvin:
            String(localized: "White Balance (Kelvin)", comment: "Skipped preset part for a video: Kelvin or named-light white balance")
        case .whiteBalanceAuto:
            String(localized: "White Balance (Auto)", comment: "Skipped preset part for a video: Auto white balance")
        case .sharpening: AdjustText.title(Adjustments.Group.sharpening)
        case .noiseReduction: AdjustText.title(Adjustments.Group.noiseReduction)
        case .lens: AdjustText.title(Adjustments.Section.lens)
        case .vignette: AdjustText.title(Adjustments.Group.vignette)
        case .grain: AdjustText.title(Adjustments.Group.grain)
        }
    }

    /// Activity's row and the Look section's caption after a preset
    /// (design §10.3): "Videos skipped: Sharpening, Grain." or "“Name” has
    /// nothing that applies to video."
    static func note(_ note: VideoLook.Note) -> String {
        switch note {
        case .skipped(let parts):
            String(localized: "Videos skipped: \(parts.map(title).joined(separator: ", ")).",
                   comment: "Activity and the Look section, after a preset on videos: the preset's parts that don't reach video, by the inspector's names")
        case .nothingApplies(let presetName):
            String(localized: "“\(presetName)” has nothing that applies to video.",
                   comment: "Activity and the Look section: a preset with no color or tone part left a video unchanged")
        }
    }

    /// Activity, after a look change: videos whose stored edits this version can't change.
    static func unreadableLeftAlone(_ count: Int) -> String {
        String(localized: "\(count) videos were left unchanged: their edits can't be changed in this version.",
               comment: "Activity, after a preset or Remove Look: video stacks this build cannot read")
    }

    // MARK: Inspector

    static var inPoint: String { String(localized: "In", comment: "Inspector, Trim section: the in point's row") }
    static var outPoint: String { String(localized: "Out", comment: "Inspector, Trim section: the out point's row") }
    static var duration: String { String(localized: "Duration", comment: "Inspector, Trim section: the trimmed length's row") }
    static var trimSection: String { String(localized: "Trim", comment: "Inspector, Adjust tab: the video's Trim section heading") }
    static var reset: String { String(localized: "Reset", comment: "Inspector, Trim section: back to the whole clip") }
    static var openToEdit: String { String(localized: "Open a Video to Edit It", comment: "Inspector, Adjust tab, for a focused video in the grid") }
    static var openInLoupe: String { String(localized: "Open in Loupe", comment: "Inspector button: opens the focused video in the loupe") }
    static var offlineTitle: String { String(localized: "Original Offline", comment: "Inspector, Adjust tab: the video's original is not connected") }
    static var offlineMessage: String { String(localized: "Connect its volume to edit this video.", comment: "Inspector, Adjust tab: the video's original is not connected") }
    static var unreadableTitle: String { String(localized: "Can't Edit This Video", comment: "Inspector, Adjust tab: the video's stored edits can't be read by this version") }
}
