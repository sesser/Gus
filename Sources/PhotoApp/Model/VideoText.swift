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
            case .audio where index == 0: editedAudio
            case .audio: audioValue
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

    // MARK: Audio (issue #370, design §11)

    static var audioSection: String { String(localized: "Audio", comment: "Inspector, Adjust tab: the video's Audio section heading") }
    /// The check box, the Adjust ▸ Video ▸ item and the undo name.
    static var originalSound: String {
        String(localized: "Original Sound", comment: "Inspector check box, Adjust ▸ Video ▸ item and undo name: the video's own sound plays and is exported")
    }
    static var volume: String { String(localized: "Volume") }
    static var noSound: String {
        String(localized: "This video has no sound.", comment: "Inspector, Audio section: the video has no audio track")
    }
    static var addedAudio: String {
        String(localized: "Added Audio", comment: "Inspector, Audio section: the heading of the added audio file's rows")
    }
    static var addAudioFile: String {
        String(localized: "Add Audio File…", comment: "Inspector button and Adjust ▸ Video ▸ item: adds an audio file to the video")
    }
    static var replaceAudioFile: String {
        String(localized: "Replace Audio File…", comment: "Adjust ▸ Video ▸ item while the video has an added audio file")
    }
    static var removeAudioFile: String {
        String(localized: "Remove Audio File", comment: "Adjust ▸ Video ▸ item: removes the video's added audio file")
    }
    static var replace: String {
        String(localized: "Replace…", comment: "Inspector, Audio section: chooses another audio file in place of the added one")
    }
    static var remove: String { String(localized: "Remove") }
    static var addedAudioCaption: String {
        String(localized: "Starts at the in point and stops at the out point.",
               comment: "Inspector, Audio section: under the added audio file")
    }
    /// Undo names and History entries (design §11).
    static var addAudioUndo: String { String(localized: "Add Audio", comment: "Undo name and History entry: an audio file added to a video") }
    static var replaceAudioUndo: String { String(localized: "Replace Audio", comment: "Undo name and History entry: a video's added audio file replaced") }
    static var removeAudioUndo: String { String(localized: "Remove Audio", comment: "Undo name and History entry: a video's added audio file removed") }
    static var originalVolumeUndo: String { String(localized: "Original Volume", comment: "Undo name and History entry: the level of a video's own sound") }
    static var addedVolumeUndo: String { String(localized: "Added Volume", comment: "Undo name and History entry: the level of a video's added audio file") }
    /// VoiceOver names of the two sliders (design §14).
    static var originalVolumeLabel: String {
        String(localized: "Original sound volume", comment: "VoiceOver: the slider of a video's own sound level")
    }
    static var addedVolumeLabel: String {
        String(localized: "Added audio volume", comment: "VoiceOver: the slider of a video's added audio level")
    }
    static var originalSoundHelp: String {
        String(localized: "Play and export the video's own sound", comment: "Help tag of the Audio section's Original Sound check box")
    }
    static var addAudioHelp: String {
        String(localized: "Add an audio file that plays with this video", comment: "Help tag of the Audio section's Add Audio File… button")
    }
    static var replaceAudioHelp: String {
        String(localized: "Choose another audio file in place of this one", comment: "Help tag of the Audio section's Replace… button")
    }
    static var removeAudioHelp: String {
        String(localized: "Play and export the video without the added audio", comment: "Help tag of the Audio section's Remove button")
    }
    /// The open panel's button (design §11).
    static var addPrompt: String { String(localized: "Add") }
    static var replacePrompt: String {
        String(localized: "Replace", comment: "Open panel button: the chosen audio file replaces the video's added one")
    }
    /// The grid's tooltip and VoiceOver, and the video loupe's VoiceOver
    /// value: the sound is changed (design §17.11's pattern).
    static var editedAudio: String {
        String(localized: "Audio changed", comment: "Grid badge tooltip and VoiceOver: the video's sound is changed (original off or at another level, or a file added), first or alone")
    }
    static var audioValue: String {
        String(localized: "audio changed", comment: "Grid badge tooltip and VoiceOver (grid and video loupe): the video's sound is changed, after another part (“Trimmed, audio changed”)")
    }

    /// A volume slider's number field to VoiceOver: "Original sound volume value"
    /// (the adjustment fields' "%@ value" key; video-audio review F3).
    static func volumeFieldLabel(_ sliderLabel: String) -> String {
        String(localized: "\(sliderLabel) value", comment: "VoiceOver: an adjustment slider's number field")
    }

    /// Under the added file's name when its library copy is gone (video-audio review F1).
    static var addedFileMissing: String {
        String(localized: "This file is missing from the library. Replace or remove it to export the video.",
               comment: "Inspector, Audio section: the added audio file's copy in the library is gone")
    }

    /// Activity, when an add finished after the person left the video (video-audio review F7).
    static func addDropped(file: String, video: String) -> String {
        String(localized: "“\(file)” wasn't added to “\(video)” because you left the video before the file was ready. Add it again.",
               comment: "Activity warning: an audio file finished copying after the person moved away from the video; the file's name, then the video's")
    }

    /// The alert after a file was refused (design §11): "“name” can't be added."
    static func cantAdd(_ name: String) -> String {
        String(localized: "“\(name)” can't be added.", comment: "Alert title: an audio file could not be added to a video")
    }

    /// Why a file was refused (R6), the alert's message.
    static func reason(_ failure: AudioFileStore.AddFailure) -> String {
        switch failure {
        case .notAFile:
            String(localized: "It isn't a file.", comment: "Why an audio file can't be added: a folder or package, or it is gone")
        case .tooLarge(let limit):
            String(localized: "It is larger than \(ByteCountFormatter.string(fromByteCount: limit, countStyle: .file)).",
                   comment: "Why an audio file can't be added; the size limit")
        case .unreadable:
            String(localized: "\(AppBranding.displayName) can't read it as audio.",
                   comment: "Why an audio file can't be added: not a sound file the system reads; %@ is the app's name")
        case .readFailed(let reason):
            String(localized: "It couldn't be read. \(reason)",
                   comment: "Why an audio file can't be added: opening or reading it failed; the system's reason")
        case .refersToOtherFiles:
            String(localized: "Its sound is kept in other files, so the library can't keep a copy of it.",
                   comment: "Why an audio file can't be added: a reference movie whose samples are in other files")
        case .noSound:
            String(localized: "It has no sound.", comment: "Why an audio file can't be added: it holds no audio track")
        case .damaged:
            String(localized: "It is damaged or incomplete: its sound stops before its end.",
                   comment: "Why an audio file can't be added: decoding fails or stops early")
        case .copyFailed(let reason):
            String(localized: "It couldn't be copied into the library. \(reason)",
                   comment: "Why an audio file can't be added: writing the library's copy failed; the system's reason")
        case .cancelled:
            String(localized: "Adding it was stopped.", comment: "Why an audio file can't be added: the add was stopped")
        }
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

    // MARK: Format and size (issue #381, video-format-info design §3, §4, §6, §8)

    static var formatRow: String { String(localized: "Format", comment: "Export window: file format picker. Info tab: a video's row of resolution, frame rate and codecs") }
    static var hdrRow: String { String(localized: "HDR", comment: "Loupe info bar badge: the photo is shown in high dynamic range. Info tab: the row naming a video's HDR kind") }

    /// The grid's size mark and its VoiceOver word: "4K", "HD", "SD".
    static func sizeLabel(_ size: VideoSizeClass) -> String {
        switch size {
        case .fourK: String(localized: "4K", comment: "Grid mark, VoiceOver and the Info tab's Format line: a 4K video (3840 or 4096 pixels wide)")
        case .hd: String(localized: "HD", comment: "Grid mark and VoiceOver: a high-definition video (720p to below 4K)")
        case .sd: String(localized: "SD", comment: "Grid mark and VoiceOver: a standard-definition video (below 720p)")
        }
    }

    /// The translated words of the Format line.
    static var formatWords: VideoFormatText.Words {
        VideoFormatText.Words(
            fourK: sizeLabel(.fourK),
            noAudio: String(localized: "no audio", comment: "Info tab Format line, after the other parts: the video has no audio track (“4K/60p H.264, no audio”)"),
            noAudioAlone: String(localized: "No audio", comment: "Info tab Format line, alone: the video has no audio track and nothing else could be read"),
            moreTracks: { String(localized: "+\($0) audio tracks", comment: "Info tab Format line: how many audio tracks there are after the first, whose codec is shown (“+1 audio track”); plural variations") },
            tracks: { String(localized: "\($0) audio tracks", comment: "Info tab Format line: how many audio tracks there are when the first one's codec can't be read; only 2 or more; plural variations") })
    }
}
