#if DEBUG_SCRIPT
import AppKit
import AVKit
import PhotoCore
import PhotoUI

/// The debug script's video commands (issue #368; see `DebugScript`):
///
///     video print                 (the editor's state, trim, range, menu states, the loupe's item,
///                                  playhead and caption badge, the grid badge and VoiceOver text)
///     video seek <seconds>        (the playhead at a source time, paused)
///     video play                  (plays for a moment, then prints whether it still plays)
///     video in | out | reset      (Set In Point, Set Out Point, Reset Trim: the menu items' actions)
///     video trim                  (Trim…: waits until AVKit's trim mode is on, or says it isn't)
///     video handles <in> <out>    (in trim mode: AVKit's handles at those source seconds, `-` for an end)
///     video press Trim|Cancel     (in trim mode: AVKit's button, through accessibility; waits for the end)
///     video replace               (in trim mode: the player view replaced, as Undo under it does)
///     video look                  (issue #369: the Look section's text, captions and buttons, Show
///                                  Original, the picture, the player's composition, the look menus)
///     video lut <name>            (the look-up table browser's Apply on the loupe's video)
///     video removelook            (Adjust ▸ Video ▸ Remove Look: the menu item's action)
///     video original              (View ▸ Show Original / Show Adjustments: the menu item's action)
///     video frame <png>           (the player's frame at its time through the item's composition, as shown)
///     video items                 (each item: its grid tooltip words and VoiceOver label, and its stack hash)
///     video keyboard              (the first responder's type and whether trim mode is on)
///     video audio                 (issue #370: the Audio section, its menus, and the player's sound: its
///                                  asset, audio tracks and each track's level in its mix)
///     video audio original on|off (Original Sound)
///     video audio volume original|added <percent> [drag]
///                                 (a level, saved as at the end of a drag; `drag` only moves it, as mid-drag)
///     video audio add <path>      (Add Audio File… or Replace… with that file, without the panel; prints
///                                  the reason when it is refused, as the alert says it)
///     video audio addlater <path> (the same, returning while it runs: move away next, so the add
///                                  is left behind; grouped by event until it ends)
///     video audio remove          (Remove Audio File)
///     video format                (issue #381: the focused video's Format and HDR rows as the Info tab
///                                  shows them, read from its original now; each item's size mark and grid
///                                  VoiceOver label; the size marks the grid's cells on screen draw)
///
/// Keys a scripted launch posts go to the window, not through the local event
/// monitor (`.claude/rules/ui-checks.md`): `key` reaches AVKit in trim mode,
/// but I and O outside it are the menu items' actions here.
@MainActor
enum DebugVideoCommands {
    /// The commands that change a video (an undo group each).
    static func changesVideo(_ words: [String]) -> Bool {
        guard words.first == "video" else { return false }
        // `addlater` returns while its add runs, for a script that then moves away: no group to wait on.
        if words.dropFirst().first == "audio" { return words.count > 2 && words[2] != "addlater" }
        return ["in", "out", "reset", "press", "lut", "removelook"].contains(words.dropFirst().first ?? "")
    }

    static func run(_ words: [String], model: LibraryModel) async {
        let video = model.video
        let host = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(Self.host(in:)) }.first
        switch words.first {
        case "seek":
            guard let seconds = words.dropFirst().first.flatMap(Double.init), let coordinator = host?.coordinator else {
                print("debug-script: video seek needs a number and the video loupe")
                return
            }
            await coordinator.seek(toSource: seconds)
        case "play":
            model.playback.toggle()
            try? await Task.sleep(for: .milliseconds(800))
            print("debug-script: video playing \(model.playback.isPlaying)")
        case "in":
            video.setInPoint()
            await settle(model)
        case "out":
            video.setOutPoint()
            await settle(model)
        case "reset":
            video.resetTrim()
            await settle(model)
        case "trim":
            model.trimVideo()
            for _ in 0..<300 where !(host?.coordinator?.isTrimming == true && host?.coordinator?.isAVKitTrimming == true) {
                try? await Task.sleep(for: .milliseconds(20))
                // From the grid the loupe's view is made after the command.
                if host == nil, let made = NSApp.windows.lazy.compactMap({ $0.contentView.flatMap(Self.host(in:)) }).first,
                   made.coordinator?.isAVKitTrimming == true { break }
            }
            let current = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(Self.host(in:)) }.first
            print("debug-script: video trim mode \(current?.coordinator?.isAVKitTrimming == true)"
                  + " editor \(video.isTrimming) responder \(current?.window?.firstResponder.map { "\(type(of: $0))" } ?? "nil")"
                  + " announcement '\(AccessibilityText.lastAnnouncement ?? "")'")
        case "keyboard":
            // Who has the keyboard, and whether trim mode is on (video-audio review F2).
            let current = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(Self.host(in:)) }.first
            print("debug-script: video keyboard \(current?.window?.firstResponder.map { "\(type(of: $0))" } ?? "nil")"
                  + " trim mode \(current?.coordinator?.isTrimming == true)")
        case "handles":
            let times = words.dropFirst().map { Double($0).map { CMTime(seconds: $0, preferredTimescale: 600) } ?? .invalid }
            guard times.count == 2, let item = host?.playerView.player?.currentItem, video.isTrimming else {
                print("debug-script: video handles needs trim mode and two times")
                return
            }
            item.reversePlaybackEndTime = times[0]
            item.forwardPlaybackEndTime = times[1]
            try? await Task.sleep(for: .milliseconds(300))
        case "press":
            let title = words.dropFirst().first ?? ""
            guard let view = host?.playerView, let button = Self.button(titled: title, in: view) else {
                print("debug-script: video press: no \(title) button")
                return
            }
            _ = button.accessibilityPerformPress()
            for _ in 0..<200 where video.isTrimming { try? await Task.sleep(for: .milliseconds(20)) }
            await settle(model)
            print("debug-script: video pressed \(title): trim mode \(video.isTrimming)")
        case "replace":
            host?.replacePlayerView()
            try? await Task.sleep(for: .milliseconds(300))
        case "lut":
            let name = words.dropFirst().joined(separator: " ")
            await model.lookTableLibrary.reload()
            guard let entry = model.lookTableLibrary.collections.lazy.flatMap(\.entries).first(where: { $0.name == name }) else {
                print("debug-script: video lut: no look-up table named \(name)")
                return
            }
            model.lookTableLibrary.apply(entry, to: LookTableTarget(model))
            await settle(model)
        case "removelook":
            model.removeLookFromTargets()
            await settle(model)
        case "original":
            model.video.toggleOriginal()
            await settle(model)
        case "look":
            await settle(model)
            print(describeLook(model, host: host))
        case "frame":
            await writeFrame(words.dropFirst().joined(separator: " "), host: host)
        case "audio":
            await runAudio(Array(words.dropFirst()), model: model)
            await settle(model)
            print(await describeAudio(model, host: host))
        case "format":
            await settle(model)
            print(await describeFormat(model))
        case "items":
            await settle(model)
            for item in model.items {
                print("debug-script: video item \(item.baseName) edited '\(VideoText.edited(item.videoEditParts) ?? "")'"
                      + " voiceover '\(PhotoAccessibility.label(for: item))' hash \(item.editStackHash.prefix(8))")
            }
        default:
            await settle(model)
            print(describe(model, host: host))
        }
    }

    /// The Info tab's Format and HDR rows for the focused item, from a read
    /// made now through the same calls, then the grid's size marks.
    static func describeFormat(_ model: LibraryModel) async -> String {
        var lines: [String] = []
        if let item = model.focusedItem {
            let online = !model.isOffline(item)
            let url = item.isVideo ? model.sourceURL(for: item) : nil
            let format = if let url { await VideoFormat.read(url) } else { nil as VideoFormat? }
            let read = url == nil ? nil : VideoFormatRows.Read(versionID: item.versionID, format: format)
            let rows = VideoFormatRows.rows(shownVersionID: item.versionID, shownIsVideo: item.isVideo,
                                            focusedVersionID: item.versionID, focusedIsOnline: online, read: read,
                                            words: VideoText.formatWords)
            let shown = switch rows {
            case .hidden: "hidden"
            case .reading: "reading"
            case .shown(let line, let hdr): "line '\(line ?? "-")' hdr '\(hdr ?? "-")'"
            }
            lines.append("debug-script: video format \(item.baseName) online \(online) rows \(shown)")
        } else {
            lines.append("debug-script: video format no focus")
        }
        for item in model.items.prefix(20) {
            lines.append("debug-script: video size \(item.baseName) \(item.pixelWidth)x\(item.pixelHeight)"
                         + " mark '\(item.videoSizeClass.map(VideoText.sizeLabel) ?? "")'"
                         + " voiceover '\(PhotoAccessibility.gridLabel(for: item))'")
        }
        if let window = NSApp.windows.first(where: { $0.contentView.flatMap(gridView(in:)) != nil }),
           let grid = window.contentView.flatMap(gridView(in:)) {
            let marks = grid.indexPathsForVisibleItems().sorted().compactMap { path -> String? in
                guard let view = grid.item(at: path)?.view as? PhotoCellView, let mark = view.sizeMark else { return nil }
                let frame = mark.frame, bounds = view.bounds
                return "\(path.item):\(mark.text)@\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
                    + " in \(Int(bounds.width))x\(Int(bounds.height))"
            }
            lines.append("debug-script: video grid marks [" + marks.joined(separator: " ") + "]")
        }
        return lines.joined(separator: "\n")
    }

    private static func gridView(in view: NSView) -> PhotoCollectionView? {
        if let grid = view as? PhotoCollectionView { return grid }
        for subview in view.subviews {
            if let grid = gridView(in: subview) { return grid }
        }
        return nil
    }

    /// Waits for the write chain and the player's new item.
    private static func settle(_ model: LibraryModel) async {
        try? await model.writes.read({ () }, apply: { _ in })
        try? await Task.sleep(for: .milliseconds(400))
    }

    static func describe(_ model: LibraryModel, host: VideoLoupeHostView?) -> String {
        let video = model.video
        let state = LibraryMenuState(model)
        var lines: [String] = []
        let trim = video.trim.map { "\($0.start.map(String.init) ?? "-")…\($0.end.map(String.init) ?? "-")/\($0.timescale)" } ?? "none"
        let range = video.range.map { "\(VideoText.time($0.start))–\(VideoText.time($0.end))" } ?? "-"
        lines.append("debug-script: video state \(video.state) version \(video.versionID.map(String.init) ?? "-") trim \(trim)"
                     + " range \(range) trimming \(video.isTrimming) frames \(video.frames?.frameCount ?? 0)")
        lines.append("debug-script: video menus trim \(state.canTrim) points \(state.canSetTrimPoints)"
                     + " resetTrim \(state.canResetTrim) bareKeys \(state.bareKeysActive) export \(state.canExport)"
                     + " duplicate \(state.canDuplicate) publish \(state.canPublish) history \(model.history.state)")
        if let coordinator = host?.coordinator, let player = host?.playerView.player, let item = player.currentItem {
            lines.append("debug-script: video player duration \(String(format: "%.3f", item.duration.seconds))"
                         + " at \(String(format: "%.3f", player.currentTime().seconds))"
                         + " source \(coordinator.sourceTime.map { String(format: "%.3f", $0.seconds) } ?? "-")"
                         + " playing \(model.playback.isPlaying)")
        } else {
            lines.append("debug-script: video player none")
        }
        if let item = model.focusedItem {
            let badge = item.videoTrim != nil ? item.duration.flatMap { whole in
                item.shownDuration.map { VideoText.trimmedBadge($0, of: whole) }
            } ?? "" : ""
            lines.append("debug-script: video item badge '\(FileKindText.badge(for: item) ?? "")'"
                         + " edited \(item.videoIsEdited) '\(VideoText.edited(item.videoEditParts) ?? "")' caption '\(badge)'")
            lines.append("debug-script: video voiceover '\(PhotoAccessibility.label(for: item))'"
                         + " value '\((host?.accessibilityValue() as? String) ?? "")'")
            let actions = (host?.accessibilityCustomActions() ?? []).map(\.name)
            lines.append("debug-script: video actions \(actions.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    /// The Look section, Show Original, the player's picture and the look menus.
    static func describeLook(_ model: LibraryModel, host: VideoLoupeHostView?) -> String {
        let video = model.video
        let state = LibraryMenuState(model)
        let name = video.look.map { VideoText.lookName($0, tableName: model.lookTableLibrary.displayName(for: $0.adjustments.lookTable)) }
            ?? VideoText.noLook
        let picture = switch video.picture {
        case .source: "source"
        case .look: "look"
        case .original: "original"
        }
        var lines = ["debug-script: video look '\(name)' hdr \(video.isHDR) hdrCaption \(video.look != nil && video.isHDR)"
                     + " note '\(video.note.map(VideoText.note) ?? "")' announced '\(AccessibilityText.lastAnnouncement ?? "")'"]
        lines.append("debug-script: video look buttons choose \(video.canChangeLook) remove \(video.canRemoveLook)"
                     + " original '\(video.showsOriginal ? VideoText.showAdjustments : VideoText.showOriginal)' \(video.canShowOriginal)"
                     + " picture \(picture)")
        lines.append("debug-script: video look menus applyPreset \(state.canApplyPreset) removeLook \(state.canRemoveLook)"
                     + " showOriginal '\(state.showsOriginal ? "Show Adjustments" : "Show Original")' \(state.canShowOriginal)")
        // The compositor's class, and the transfer function AVFoundation converts to (none: the app converts).
        let composition = host?.playerView.player?.currentItem?.videoComposition
        let kind = composition.map { composition in
            (composition.customVideoCompositorClass.map { NSStringFromClass($0) } ?? "AVFoundation")
                + " transfer \(composition.colorTransferFunction ?? "none")"
        } ?? "none"
        lines.append("debug-script: video player composition \(kind) shown \(host?.coordinator?.shownPictureDescription ?? "-")")
        if let item = model.focusedItem {
            lines.append("debug-script: video item edited '\(VideoText.edited(item.videoEditParts) ?? "")'"
                         + " caption '\(state.showsOriginal && item.isVideo ? "Original" : "")'")
        }
        return lines.joined(separator: "\n")
    }

    /// `video audio …` (issue #370): the Audio section's actions.
    private static func runAudio(_ words: [String], model: LibraryModel) async {
        let video = model.video
        switch words.first {
        case nil, "print":
            return
        case "original":
            video.setKeepsOriginal(words.dropFirst().first == "on")
        case "volume":
            let rest = Array(words.dropFirst())
            guard rest.count >= 2, let percent = Int(rest[1]) else {
                print("debug-script: video audio volume needs original|added and a percent")
                return
            }
            let phase: EditPhase = rest.dropFirst(2).first == "drag" ? .changing : .committed
            if rest[0] == "added" {
                video.setAddedVolume(percent, phase: phase)
            } else {
                video.setOriginalVolume(percent, phase: phase)
            }
        case "add":
            let path = (words.dropFirst().joined(separator: " ") as NSString).expandingTildeInPath
            if let failure = await video.addAudioFile(at: URL(fileURLWithPath: path), alerts: false) {
                print("debug-script: video audio refused '\(VideoText.cantAdd((path as NSString).lastPathComponent))'"
                      + " '\(VideoText.reason(failure))'")
            }
        case "addlater":
            // Starts the add and returns at once, so a script can move away while it runs (review F6, F7).
            let path = (words.dropFirst().joined(separator: " ") as NSString).expandingTildeInPath
            // Its save, if it lands on this video, comes outside the script's undo groups: group by event meanwhile.
            model.undoManager.groupsByEvent = true
            Task {
                await video.addAudioFile(at: URL(fileURLWithPath: path), alerts: false)
                model.undoManager.groupsByEvent = false
            }
        case "remove":
            video.removeAudioFile()
        default:
            print("debug-script: video audio: unknown \(words.joined(separator: " "))")
        }
    }

    /// The Audio section, its menus and the player's sound.
    static func describeAudio(_ model: LibraryModel, host: VideoLoupeHostView?) async -> String {
        let video = model.video
        let state = LibraryMenuState(model)
        let audio = video.audio
        var lines = ["debug-script: video audio hasSound \(video.hasSound) original \(audio.keepsOriginal)"
                     + " \(audio.originalVolume)% added '\(audio.added?.name ?? "-")' \(audio.added.map { "\($0.volume)%" } ?? "-")"
                     + " file \(audio.added.flatMap { model.audioFiles.url(for: $0.identifier)?.lastPathComponent } ?? "-")"
                     + " result \(audio.result.rawValue) dragging \(video.draggedAudio != nil)" + " missing \(video.addedFileIsMissing) adding \(video.isAddingAudio)"]
        lines.append("debug-script: video audio buttons original \(video.canChangeOriginalSound) add \(video.canChangeAudio)"
                     + " remove \(video.canRemoveAudioFile)")
        lines.append("debug-script: video audio menus original \(state.canChangeOriginalSound) checked \(state.keepsOriginalSound)"
                     + " '\(state.hasAddedAudio ? VideoText.replaceAudioFile : VideoText.addAudioFile)' \(state.canAddAudio)"
                     + " remove \(state.canRemoveAudioFile)")
        if let item = host?.playerView.player?.currentItem {
            let kind = item.asset is AVURLAsset ? "clip" : "composition"
            let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
            var levels: [String] = []
            for input in item.audioMix?.inputParameters ?? [] {
                var volume: Float = 1
                _ = input.getVolumeRamp(for: .zero, startVolume: &volume, endVolume: nil, timeRange: nil)
                let track = tracks.first { $0.trackID == input.trackID }
                let length = await (try? track?.load(.timeRange)).map { String(format: "%.2f", $0.duration.seconds) } ?? "-"
                levels.append("\(input.trackID):\(Int((volume * 100).rounded()))%/\(length)s")
            }
            lines.append("debug-script: video audio player \(kind) duration \(String(format: "%.2f", item.duration.seconds))"
                         + " tracks \(tracks.count) mix [\(levels.joined(separator: " "))]")
        } else {
            lines.append("debug-script: video audio player none")
        }
        if let item = model.focusedItem {
            lines.append("debug-script: video audio item edited '\(VideoText.edited(item.videoEditParts) ?? "")'"
                         + " value '\((host?.accessibilityValue() as? String) ?? "")'")
        }
        return lines.joined(separator: "\n")
    }

    /// The frame on screen as the player's composition draws it.
    private static func writeFrame(_ path: String, host: VideoLoupeHostView?) async {
        guard let player = host?.playerView.player, let item = player.currentItem else {
            print("debug-script: video frame needs the video loupe")
            return
        }
        let generator = AVAssetImageGenerator(asset: item.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.videoComposition = item.videoComposition
        do {
            let image = try await generator.image(at: player.currentTime()).image
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
            print("debug-script: video frame \(image.width)x\(image.height) to \(url.lastPathComponent)")
        } catch {
            print("debug-script: video frame failed: \(error.localizedDescription)")
        }
    }

    static func host(in view: NSView) -> VideoLoupeHostView? {
        if let host = view as? VideoLoupeHostView { return host }
        for subview in view.subviews {
            if let host = host(in: subview) { return host }
        }
        return nil
    }

    /// AVKit's Trim or Cancel button: SwiftUI-hosted, so pressed through
    /// accessibility (`performClick` does nothing; §15 probe 2).
    static func button(titled title: String, in element: Any, depth: Int = 0) -> NSAccessibilityProtocol? {
        guard depth < 14, let object = element as? NSAccessibilityProtocol else { return nil }
        if object.accessibilityRole() == .button, object.accessibilityLabel() == title { return object }
        for child in object.accessibilityChildren() ?? [] {
            if let hit = button(titled: title, in: child, depth: depth + 1) { return hit }
        }
        return nil
    }
}
#endif
