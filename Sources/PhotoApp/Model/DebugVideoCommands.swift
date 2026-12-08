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
///
/// Keys a scripted launch posts go to the window, not through the local event
/// monitor (`.claude/rules/ui-checks.md`): `key` reaches AVKit in trim mode,
/// but I and O outside it are the menu items' actions here.
@MainActor
enum DebugVideoCommands {
    /// The commands that change a video (an undo group each).
    static func changesVideo(_ words: [String]) -> Bool {
        words.first == "video" && ["in", "out", "reset", "press"].contains(words.dropFirst().first ?? "")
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
        default:
            await settle(model)
            print(describe(model, host: host))
        }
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
                     + " duplicate \(state.canDuplicate) publish \(state.canPublish) history \(model.historyPanelState)")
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
                         + " edited \(item.videoIsEdited) caption '\(badge)'")
            lines.append("debug-script: video voiceover '\(PhotoAccessibility.label(for: item))'"
                         + " value '\((host?.accessibilityValue() as? String) ?? "")'")
            let actions = (host?.accessibilityCustomActions() ?? []).map(\.name)
            lines.append("debug-script: video actions \(actions.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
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
