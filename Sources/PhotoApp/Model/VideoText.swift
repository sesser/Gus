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
