import AVKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Plays a video in the loupe. Space plays and pauses; the arrow, culling,
/// Return and Escape keys work as they do for photos, I and O set the in and
/// out points, a double-click on the picture goes back to the grid, and a
/// right-click or Control-click on it shows the context menu.
///
/// AVKit gives keyboard focus to a view of its own, which would take the arrow
/// keys for scrubbing, and takes the mouse in views of its own, so those keys
/// and double-clicks are picked up by a local event monitor while the video is
/// on screen. In trim mode every event is AVKit's (video-editing-export design §4).
///
/// The player holds only the trimmed range (design §3): a composition of the
/// source's tracks over that range, so its timeline, times and duration are
/// the export's. Trim mode swaps in the whole clip with AVKit's handles at the
/// stored points.
struct VideoLoupe: NSViewRepresentable {
    let model: LibraryModel
    let item: CatalogItem
    let url: URL

    func makeCoordinator() -> VideoLoupeCoordinator {
        VideoLoupeCoordinator(model: model, versionID: item.versionID, url: url)
    }

    func makeNSView(context: Context) -> VideoLoupeHostView {
        let host = VideoLoupeHostView(model: model)
        let coordinator = context.coordinator
        coordinator.host = host
        host.coordinator = coordinator
        coordinator.attach(AVPlayer())
        coordinator.session = model.video.open(item, url: url)
        model.video.playhead = { [weak coordinator] in coordinator?.sourceTime }
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) {
            [weak host, weak model, weak coordinator] event in
            guard let host, let model, let coordinator, let window = host.window, event.window === window else { return event }
            // Trim mode: every key, click, double-click and right-click is AVKit's.
            if coordinator.isTrimming || model.video.isTrimming { return event }
            let view = host.playerView
            let isContextClick = event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            if isContextClick {
                // AVKit's views take the click otherwise; its controls keep theirs.
                guard let menu = host.menu(for: event) else { return event }
                NSMenu.popUpContextMenu(menu, with: event, for: host)
                return nil
            }
            if event.type == .leftMouseDown {
                guard event.clickCount == 2, Self.isOnPicture(event, in: view) else { return event }
                model.closeLoupe()
                return nil
            }
            guard !(window.firstResponder is NSText) else { return event }
            return Self.handle(event, model: model) ? nil : event
        }
        return host
    }

    func updateNSView(_ host: VideoLoupeHostView, context: Context) {
        // Reading these registers observation: culling the video, its trim,
        // trim requests and interruptions, and review all land here.
        _ = model.itemsRevision
        context.coordinator.follow()
        host.updateAccessibility()
    }

    static func dismantleNSView(_ host: VideoLoupeHostView, coordinator: VideoLoupeCoordinator) {
        coordinator.tearDown()
    }

    /// A click on the picture or the margins around it (double-clicks and the
    /// context menu). AVKit's playback controls are controls on visual effect
    /// views; clicks on them stay theirs.
    @MainActor
    static func isOnPicture(_ event: NSEvent, in view: AVPlayerView) -> Bool {
        guard let superview = view.superview else { return false }
        var hit = view.hitTest(superview.convert(event.locationInWindow, from: nil))
        guard hit != nil else { return false }
        while let current = hit, current !== view {
            if current is NSControl || current is NSVisualEffectView { return false }
            hit = current.superview
        }
        return true
    }

    /// Returns true when the key was handled.
    @MainActor
    static func handle(_ event: NSEvent, model: LibraryModel) -> Bool {
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        if event.keyCode == 49, plain {
            model.playback.toggle()
            return true
        }
        // I and O (design §5): one press is one step; key repeat is ignored.
        if plain, let key = event.charactersIgnoringModifiers?.lowercased(), key == "i" || key == "o" {
            if !event.isARepeat {
                if key == "i" { model.video.setInPoint() } else { model.video.setOutPoint() }
            }
            return true
        }
        if let action = CullingKeymap.action(for: event) {
            model.perform(action)
            return true
        }
        // S on a video says why it can't be compared (side-by-side-comparison design §3).
        if ComparisonKey.isCompare(event) {
            model.toggleComparison()
            return true
        }
        switch NavigationKey.from(event) {
        case .left, .up: model.moveFocus(by: -1)
        case .right, .down: model.moveFocus(by: 1)
        case .home: model.setFocus(0)
        case .end: model.setFocus(model.items.count - 1)
        case .exitLoupe where model.isReviewing:
            model.exitReview()
            return true
        case .toggleLoupe, .exitLoupe:
            model.closeLoupe()
            return true
        case .toggleReview:
            model.toggleReview()
            return true
        case .toggleZoom, .pageUp, .pageDown, nil: return false
        }
        model.announceLoupePhoto()
        return true
    }
}

/// Holds the player. To VoiceOver it is a group describing the video, with
/// the culling actions, Play / Pause and Show Grid; the player's own
/// controls stay inside it as its children.
final class VideoLoupeHostView: NSView {
    private(set) var playerView = AVPlayerView()
    private(set) weak var model: LibraryModel?
    /// The loupe's player (the debug script's video commands).
    weak var coordinator: VideoLoupeCoordinator?
    private var describedValue: String?

    init(model: LibraryModel) {
        self.model = model
        super.init(frame: .zero)
        install(playerView)
        NotificationCenter.default.addObserver(self, selector: #selector(takeFocus(_:)),
                                               name: .browserShouldTakeFocus, object: nil)
    }

    private func install(_ view: AVPlayerView) {
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        addSubview(view)
    }

    /// Ends AVKit's trim mode, which has no public call to cancel it
    /// (design §4): a new player view takes the old one's place and its
    /// player; AVKit reports Cancel for the old one.
    func replacePlayerView() {
        let player = playerView.player
        let old = playerView
        playerView = AVPlayerView()
        install(playerView)
        playerView.player = player
        old.player = nil
        old.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // Takes the keyboard like the photo canvas, so culling keys reach the
    // event monitor rather than a text field AppKit would pick instead.
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    /// From the model, or from a view in this window (an inspector value field).
    @objc private func takeFocus(_ notification: Notification) {
        let sender = notification.object as AnyObject?
        guard let window, sender === model || sender === window, model?.mode == .loupe else { return }
        window.makeFirstResponder(self)
    }

    private var item: CatalogItem? { model?.focusedItem }

    /// The photo items, Play / Pause and Show Grid, over the picture only.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, VideoLoupe.isOnPicture(event, in: playerView) else { return nil }
        return PhotoContextMenu.videoLoupe(model: model)
    }

    override func isAccessibilityElement() -> Bool { item != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { item.map(PhotoAccessibility.label) }

    override func accessibilityValue() -> Any? { currentValue }

    private var currentValue: String? {
        guard let model, let item, let index = model.focusIndex else { return nil }
        let value = PhotoAccessibility.loupeValue(for: item, offline: model.isOffline(item), index: index,
                                                  count: model.items.count)
        // "Trimmed to 4 of 10 seconds" (design §14).
        guard item.videoTrim != nil, let whole = item.duration, let shown = item.shownDuration else { return value }
        return [value, VideoText.trimmedValue(shown, of: whole)].joined(separator: ", ")
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let model, let item else { return nil }
        let playTitle = model.playback.isPlaying ? String(localized: "Pause", comment: "VoiceOver action on a video")
                                                 : String(localized: "Play", comment: "VoiceOver action on a video")
        // Trim, Set In Point, Set Out Point, and Reset Trim when trimmed (design §14).
        var trimActions: [NSAccessibilityCustomAction] = []
        let video = model.video
        if video.canBeginTrimming {
            trimActions.append(PhotoAccessibility.action(VideoText.trim) { [weak model] in model?.video.beginTrimming() })
        }
        if video.canSetPoints {
            trimActions.append(PhotoAccessibility.action(VideoText.setInPoint) { [weak model] in model?.video.setInPoint() })
            trimActions.append(PhotoAccessibility.action(VideoText.setOutPoint) { [weak model] in model?.video.setOutPoint() })
        }
        if video.canResetTrim {
            trimActions.append(PhotoAccessibility.action(VideoText.resetTrim) { [weak model] in model?.video.resetTrim() })
        }
        return PhotoAccessibility.cullingActions(forVersion: item.versionID, model: model) + trimActions + [
            PhotoAccessibility.action(playTitle) { [weak model] in model?.playback.toggle() },
            PhotoAccessibility.showGrid(model),
        ]
    }

    /// Culling the video changes the value; VoiceOver is told.
    func updateAccessibility() {
        let value = currentValue
        defer { describedValue = value }
        if describedValue != nil, value != nil, describedValue != value {
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
}

/// The video loupe's player: the trimmed range outside trim mode, the whole
/// clip with AVKit's handles in it (video-editing-export design §3, §4).
@MainActor
final class VideoLoupeCoordinator {
    private weak var model: LibraryModel?
    weak var host: VideoLoupeHostView?
    var monitor: Any?
    /// What `VideoEditor.open` returned, for `close`.
    var session: Int?
    let versionID: Int64
    private let asset: AVURLAsset
    /// AVKit's trim mode is on for this view, or about to be.
    private(set) var isTrimming = false
    /// AVKit has been asked to trim and has not answered yet.
    private(set) var isAVKitTrimming = false
    /// The trim the player's item holds; `hasShown` false before the first.
    private var shownTrim: VideoTrim?
    private var hasShown = false
    /// Where the player's item starts in the source: the in point.
    private var rangeStart = CMTime.zero
    private var building: Task<Void, Never>?
    private var trimRequestSeen: Int
    private var interruptionSeen: Int
    /// Bumped when trim mode starts or is abandoned: a late completion is ignored.
    private var trimToken = 0

    init(model: LibraryModel, versionID: Int64, url: URL) {
        self.model = model
        self.versionID = versionID
        asset = AVURLAsset(url: url)
        trimRequestSeen = model.video.trimRequest
        interruptionSeen = model.video.trimInterruption
    }

    func attach(_ player: AVPlayer) {
        host?.playerView.player = player
        model?.playback.attach(player)
    }

    /// The source time of the frame on screen.
    var sourceTime: CMTime? {
        guard let player = host?.playerView.player, player.currentItem != nil, !isTrimming else { return nil }
        let time = player.currentTime()
        return time.isNumeric ? time + rangeStart : nil
    }

    /// Follows the editor: the stored trim, trim requests, interruptions and review.
    func follow() {
        guard let model else { return }
        let video = model.video
        let trim = video.trim
        let request = video.trimRequest
        let interruption = video.trimInterruption
        let reviewing = model.isReviewing
        guard video.versionID == versionID else { return }
        if interruption != interruptionSeen {
            interruptionSeen = interruption
            if isTrimming { abandonTrimming() }
        }
        if reviewing, isTrimming {
            video.cancelTrimming()
            abandonTrimming()
        }
        if request != trimRequestSeen {
            trimRequestSeen = request
            beginTrimming()
        }
        guard !isTrimming, !hasShown || trim != shownTrim else { return }
        let player = host?.playerView.player
        show(trim, keeping: hasShown ? sourceTime : nil, playing: player?.timeControlStatus == .playing)
    }

    // MARK: The trimmed range

    /// Puts the range of `trim` in the player, at `sourceTime` when it is
    /// inside (else at the in point), playing when it was.
    private func show(_ trim: VideoTrim?, keeping sourceTime: CMTime? = nil, playing: Bool = false) {
        building?.cancel()
        shownTrim = trim
        hasShown = true
        let asset = self.asset
        building = Task { [weak self] in
            guard let built = try? await Self.playerItem(asset: asset, trim: trim), !Task.isCancelled,
                  let self, let player = host?.playerView.player else { return }
            rangeStart = built.start
            player.replaceCurrentItem(with: built.item)
            var time = CMTime.zero
            if let sourceTime, sourceTime >= built.start, sourceTime < built.start + built.duration {
                time = sourceTime - built.start
            }
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
            if playing { player.play() }
        }
    }

    /// The whole clip, or a composition of the source's tracks over the trim.
    private static func playerItem(asset: AVURLAsset, trim: VideoTrim?) async throws
        -> (item: AVPlayerItem, start: CMTime, duration: CMTime) {
        let duration = try await asset.load(.duration)
        guard let trim else { return (AVPlayerItem(asset: asset), .zero, duration) }
        let range = trim.range(in: duration)
        var sources: [(AVAssetTrack, CGAffineTransform)] = []
        for track in try await asset.loadTracks(withMediaType: .video) {
            sources.append((track, try await track.load(.preferredTransform)))
        }
        for track in try await asset.loadTracks(withMediaType: .audio) where try await track.load(.isEnabled) {
            sources.append((track, .identity))
        }
        let composition = AVMutableComposition()
        for (track, transform) in sources {
            guard let part = composition.addMutableTrack(withMediaType: track.mediaType,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try part.insertTimeRange(range, of: track, at: .zero)
            part.preferredTransform = transform
        }
        return (AVPlayerItem(asset: composition), range.start, range.duration)
    }

    /// The playhead at a source time, paused (the debug script).
    func seek(toSource seconds: Double) async {
        guard let player = host?.playerView.player, !isTrimming else { return }
        player.pause()
        let time = CMTime(seconds: seconds, preferredTimescale: 600) - rangeStart
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.seek(to: max(time, .zero), toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                continuation.resume()
            }
        }
    }

    // MARK: Trim mode

    /// The whole clip with AVKit's handles at the stored points (§15 probe 1),
    /// once the item is ready (probe 3).
    private func beginTrimming() {
        guard let model, let host, let player = host.playerView.player, model.video.canBeginTrimming else { return }
        building?.cancel()
        player.pause()
        let trim = model.video.trim
        let item = AVPlayerItem(asset: asset)
        item.reversePlaybackEndTime = trim?.startTime ?? .invalid
        item.forwardPlaybackEndTime = trim?.endTime ?? .invalid
        player.replaceCurrentItem(with: item)
        rangeStart = .zero
        if let start = trim?.startTime {
            player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
        }
        isTrimming = true
        model.video.isTrimming = true
        trimToken += 1
        let token = trimToken
        Task { [weak self] in
            // AVKit has no callback for either: the item loads in well under a
            // second, and the view can trim from the next turn after that.
            for _ in 0..<250 where item.status == .unknown {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard let self, token == trimToken, let view = self.host?.playerView else { return }
            for _ in 0..<50 where item.status == .readyToPlay && !view.canBeginTrimming {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard token == trimToken else { return }
            guard view.canBeginTrimming else {
                self.endTrimming(.cancelButton, token: token)
                return
            }
            // AVKit's view has the keyboard: Space, Return and Escape are its (§4).
            view.window?.makeFirstResponder(view)
            AccessibilityText.announce(VideoText.trimmingAnnouncement)
            isAVKitTrimming = true
            let result = await view.beginTrimming()
            isAVKitTrimming = false
            self.endTrimming(result, token: token)
        }
    }

    /// Trim saves both points as one step; anything else changes nothing.
    /// Then the (new) range shows, paused at its first frame.
    private func endTrimming(_ result: AVPlayerViewTrimResult, token: Int) {
        guard token == trimToken, isTrimming, let model else { return }
        isTrimming = false
        let video = model.video
        if result == .okButton, let item = host?.playerView.player?.currentItem {
            video.finishTrimming(reverse: item.reversePlaybackEndTime, forward: item.forwardPlaybackEndTime)
        } else {
            video.cancelTrimming()
        }
        if let host { host.window?.makeFirstResponder(host) }
        show(video.trim)
    }

    /// The stored trim changed under trim mode, or review began: trim mode
    /// ends as Cancel by replacing the player view (§15 probe 4).
    private func abandonTrimming() {
        trimToken += 1
        isTrimming = false
        host?.replacePlayerView()
        show(model?.video.trim)
    }

    func tearDown() {
        trimToken += 1
        building?.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let host, let player = host.playerView.player {
            player.pause()
            model?.playback.detach(player)
            host.playerView.player = nil
        }
        if let model {
            if let session { model.video.close(session: session) }
            if isTrimming { model.video.cancelTrimming() }
        }
        isTrimming = false
    }
}
