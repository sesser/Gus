import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

// Side by side comparison (docs/features/side-by-side-comparison/design.md):
// the loupe showing two photos. Two panes, each a loupe canvas of its own
// (the single loupe's scroll view and image view), in equal columns on the
// loupe's surround. Nothing is edited here, so a pane only loads the saved
// renditions the single loupe loads (preview, HDR, full resolution when
// zoomed) and never talks to the editor.
//
// Linked zoom and position (§5): a person's scroll, drag or pinch on one
// pane is followed by the other through its clip view's bounds changes.
// Whatever the code itself does to a pane (a refit, a new photo, a
// rendition of another size) runs inside `performWithoutFollowing`, and the
// controller then says explicitly what the other pane does.

struct ComparisonCanvas: NSViewRepresentable {
    let model: LibraryModel

    func makeCoordinator() -> ComparisonController {
        ComparisonController(model: model)
    }

    func makeNSView(context: Context) -> ComparisonHostView {
        context.coordinator.hostView
    }

    func updateNSView(_ view: ComparisonHostView, context: Context) {
        // Reading these registers observation: culling, a walked side, the
        // active side, the link, HDR and the key window all land here.
        _ = (model.itemsRevision, model.comparison, model.comparisonLeaving, model.linksComparison, model.showsHDR,
             model.isWindowKey)
        context.coordinator.update()
    }

    static func dismantleNSView(_ view: ComparisonHostView, coordinator: ComparisonController) {
        coordinator.tearDown()
    }
}

/// Lays out the two panes, keeps them linked, runs the entering and leaving
/// animations and handles the comparison's keys.
@MainActor
final class ComparisonController: NSObject {
    let model: LibraryModel
    let hostView = ComparisonHostView()
    let panes: [ComparisonPane]
    private let ringLayer = CAShapeLayer()
    /// The comparison on screen: the model's, or the one being left.
    private(set) var shown: ComparisonState?
    private var isLeaving = false
    /// The pane the loupe's photo refits into while entering (design §2,
    /// §16 D3): left, or right when a remembered pair comes back that way.
    private var enteringSide = ComparisonSide.left
    private var linked: Bool
    /// 0: one pane fills the loupe, as the single loupe's canvas does; 1:
    /// both panes sit in their columns.
    private var progress = 1.0
    private var animation: FilmStripAnimation?
    /// Started once the view is in a window (the display link needs one).
    private var pendingAnimation: FilmStripAnimation?
    private var displayLink: CADisplayLink?
    /// Above zero while the code itself moves a pane: the other does not follow.
    private var followSuspensions = 0
    /// A refit before this time animates (the film strip changed the frame).
    private var animatesFitUntil = Date.distantPast
    private var fittedSize = NSSize.zero
    private var neighborTasks: [Task<Void, Never>] = []
    private var screenObserver: (any NSObjectProtocol)?
    /// The debug script's `compare animate off`: zoom, refits, entering and
    /// leaving happen at once, so a scripted check reads the settled state
    /// without waiting, and works while the display sleeps (animations and
    /// display links do not run then). Never changed by the app itself.
    static var debugAnimates = true
    private var describedValues: [ComparisonSide: String] = [:]

    init(model: LibraryModel) {
        self.model = model
        linked = model.linksComparison
        panes = ComparisonSide.allCases.map { ComparisonPane(side: $0, model: model) }
        super.init()
        hostView.controller = self
        hostView.wantsLayer = true
        for pane in panes {
            pane.controller = self
            hostView.addSubview(pane.view)
        }
        ringLayer.fillColor = nil
        ringLayer.actions = ["path": NSNull(), "hidden": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull()]
        ringLayer.isHidden = true
        hostView.layer?.addSublayer(ringLayer)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(takeFocus(_:)), name: .browserShouldTakeFocus, object: nil)
        center.addObserver(self, selector: #selector(zoomRequested(_:)), name: .loupeShouldToggleZoom, object: model)
        center.addObserver(self, selector: #selector(zoomStepRequested(_:)), name: .loupeShouldStepZoom, object: model)
        center.addObserver(self, selector: #selector(zoomSetRequested(_:)), name: .loupeShouldSetZoom, object: model)
        center.addObserver(self, selector: #selector(animateNextFit(_:)), name: .loupeShouldAnimateNextFit, object: model)
        center.addObserver(self, selector: #selector(colorsChanged(_:)), name: NSColor.systemColorsDidChangeNotification,
                           object: nil)
    }

    func tearDown() {
        headroomTimer?.invalidate()
        headroomTimer = nil
        histogramTask?.cancel()
        if model.loupeDisplay.comparisonHDRHistogram != nil { model.loupeDisplay.comparisonHDRHistogram = nil }
        stopAnimation()
        neighborTasks.forEach { $0.cancel() }
        panes.forEach { $0.tearDown() }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        NotificationCenter.default.removeObserver(self)
    }

    private func pane(_ side: ComparisonSide) -> ComparisonPane { panes[side.rawValue] }

    /// The pane commands act on; nil once the comparison has been left.
    var activePane: ComparisonPane? {
        model.comparison.map { pane($0.active) }
    }

    // MARK: Following the model

    func update() {
        let wasLinked = linked
        linked = model.linksComparison
        for pane in panes { pane.hdrSetting = model.showsHDR && !model.loupeDisplay.debugNoExtendedRange }
        if let state = model.comparison {
            let previous = shown
            if isLeaving {
                // Compared again before the leaving animation ended.
                stopAnimation()
                isLeaving = false
                progress = 1
            }
            shown = state
            if previous == nil, let side = model.comparisonEntersFrom, Self.debugAnimates {
                beginEntering(into: side)
            }
            model.comparisonEntersFrom = nil
            layoutPanes()
            for pane in panes {
                let item = model.item(versionID: state[pane.side])
                let isNewPhoto = pane.item?.versionID != item?.versionID
                performWithoutFollowing { pane.show(item) }
                // A side walked to another photo: it opens where the other
                // pane is, so walking a burst at 100% stays on the face (§5).
                if isNewPhoto, previous != nil, linked, let leader = panes.first(where: { $0 !== pane }) {
                    follow(leader, pane)
                }
            }
            if !wasLinked, linked { relink() }
            if previous?.activeVersionID != state.activeVersionID || previous?.active != state.active {
                publishZoom()
                preloadNeighbors()
                if previous != nil { NSAccessibility.post(element: hostView, notification: .selectedChildrenChanged) }
            }
        } else if let leaving = model.comparisonLeaving, shown != nil, !isLeaving, Self.debugAnimates {
            beginLeaving(leaving)
        } else if model.comparisonLeaving != nil, shown == nil || !Self.debugAnimates {
            // A view made only for a comparison already left has nothing to animate.
            model.comparisonLeaving = nil
        }
        updateRing()
        updateAccessibility()
    }

    // MARK: Layout

    func layoutPanes() {
        let size = hostView.bounds.size
        guard size.width > 0, size.height > 0, let shown else { return }
        let animatesFit = size != fittedSize && Date() < animatesFitUntil && Self.debugAnimates
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if size != fittedSize {
            fittedSize = size
            animatesFitUntil = .distantPast
            // One refit per change of the canvas's frame (the film strip's rule).
            model.loupeDisplay.fitCount += 1
        }
        // The pane that grows from, or to, the whole loupe: the one the
        // loupe's photo goes into, or the active one when leaving.
        let movingSide = isLeaving ? shown.active : enteringSide
        let place = {
            for pane in self.panes {
                let isMoving = pane.side == movingSide
                let frame = isMoving && self.progress < 1
                    ? ComparisonGeometry.canvas(of: pane.side, in: size, progress: self.progress)
                    : ComparisonGeometry.canvases(in: size)[pane.side.rawValue]
                pane.view.isHidden = self.isLeaving && !isMoving
                // Entering: the other pane's photo fades in.
                pane.view.alphaValue = !self.isLeaving && !isMoving ? CGFloat(self.progress) : 1
                pane.setFrame(frame, animatesFit: animatesFit)
            }
        }
        if animatesFit {
            // One animation for both refits; nothing follows until it has
            // ended, or each pane would chase the other's magnification on
            // its way to the new fit.
            followSuspensions += 1
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = ComparisonGeometry.animationDuration
                place()
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.followSuspensions -= 1
                    self.publishZoom()
                }
            })
        } else {
            performWithoutFollowing(place)
        }
        updateRing()
    }

    /// The film strip changes the canvas's frame next: that refit animates,
    /// as long as it comes soon (as in the single loupe).
    @objc private func animateNextFit(_ notification: Notification) {
        animatesFitUntil = Date().addingTimeInterval(0.5)
    }

    // MARK: Entering and leaving (design §2)

    /// The single loupe's photo refits into its pane while the other
    /// pane's photo fades in.
    private func beginEntering(into side: ComparisonSide) {
        enteringSide = side
        progress = 0
        start(FilmStripAnimation(kind: .slide, from: 0, to: 1, duration: ComparisonGeometry.animationDuration,
                                 curve: .easeOut) { [weak self] value in
            self?.progress = Double(value)
            self?.layoutPanes()
        } completion: { [weak self] in
            self?.progress = 1
            self?.layoutPanes()
        })
    }

    /// The active photo refits to the whole loupe; the other pane is gone
    /// at once. The single loupe is already underneath.
    private func beginLeaving(_ state: ComparisonState) {
        isLeaving = true
        shown = state
        performWithoutFollowing { pane(state.active).applyZoom(.fit, unit: nil, animated: false) }
        start(FilmStripAnimation(kind: .slide, from: CGFloat(progress), to: 0,
                                 duration: ComparisonGeometry.animationDuration, curve: .easeOut) { [weak self] value in
            self?.progress = Double(value)
            self?.layoutPanes()
        } completion: { [weak self] in
            // The view goes away with this.
            self?.model.comparisonLeaving = nil
        })
        layoutPanes()
    }

    private func start(_ animation: FilmStripAnimation) {
        stopAnimation()
        guard hostView.window != nil else {
            pendingAnimation = animation
            return
        }
        self.animation = animation
        let link = hostView.displayLink(target: self, selector: #selector(displayLinkFired(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopAnimation() {
        displayLink?.invalidate()
        displayLink = nil
        animation = nil
        pendingAnimation = nil
    }

    @objc private func displayLinkFired(_ link: CADisplayLink) {
        guard let animation else { return stopAnimation() }
        let now = CACurrentMediaTime()
        if animation.startTime == nil { animation.startTime = now }
        animation.step(animation.value(at: now))
        if animation.isFinished(at: now) {
            stopAnimation()
            animation.completion()
        }
    }

    /// The view joined a window: whether HDR can be shown depends on its
    /// screen, so the photos are loaded again then and after every move to
    /// another screen (as in the single loupe).
    func windowDidChange() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        guard let window = hostView.window else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadPanes() }
        }
        if let pending = pendingAnimation {
            pendingAnimation = nil
            start(pending)
        }
        if headroomTimer == nil {
            headroomTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.followHeadroom() }
            }
        }
        reloadPanes()
        updateRing()
    }

    // MARK: Gain-map photos in HDR (issue #282, design §9)

    private var headroomTimer: Timer?
    private var histogramTask: Task<Void, Never>?
    private var histogramKey: String?

    /// Reads the screen while a pane asks for extended range (R6), into the
    /// per-screen memory the single loupe shares (design §18.1), and lets
    /// each pane follow what it allows.
    private func followHeadroom() {
        guard let screen = hostView.window?.screen else { return }
        let number = HDRScreens.number(screen)
        let request = panes.compactMap { $0.gainMapTag != nil ? $0.gainMapCeiling : nil }.max()
        model.loupeDisplay.displayHeadrooms[number].setRequest(request, at: ProcessInfo.processInfo.systemUptime)
        model.loupeDisplay.displayHeadrooms[number].read(Float(screen.maximumExtendedDynamicRangeColorComponentValue),
                                            at: ProcessInfo.processInfo.systemUptime, remembers: NSApp?.isActive ?? true)
        for pane in panes {
            if pane.reloadIfHDRPossibilityChanged() { continue }
            pane.followHeadroom()
            pane.publishHDRStatus()
        }
    }

    /// The inspector's HDR histogram follows the active pane while it shows
    /// its HDR version (design §7.2); nil otherwise.
    func updateHistogram() {
        guard let active = activePane, case .hdr = model.loupeDisplay.comparisonHDRStatus[active.side], let item = active.item,
              let request = model.previewRequest(for: item, tier: .preview) else {
            histogramTask?.cancel()
            histogramKey = nil
            if model.loupeDisplay.comparisonHDRHistogram != nil { model.loupeDisplay.comparisonHDRHistogram = nil }
            return
        }
        let key = "\(item.versionID)|\(item.editStackHash)"
        guard key != histogramKey else { return }
        histogramKey = key
        histogramTask?.cancel()
        // Another photo's counts never stand in while these are made (design §19.2, review F2).
        if model.loupeDisplay.comparisonHDRHistogram != nil { model.loupeDisplay.comparisonHDRHistogram = nil }
        let previews = model.previews
        histogramTask = Task { [weak self] in
            let histogram = try? await previews.gainMapHDRHistogram(for: request)
            guard !Task.isCancelled, let self, self.histogramKey == key else { return }
            self.model.loupeDisplay.comparisonHDRHistogram = histogram
        }
    }

    private func reloadPanes() {
        performWithoutFollowing {
            for pane in panes { pane.reload() }
        }
    }

    // MARK: The ring (design §6)

    /// A rounded rectangle in the active pane's gutter, in the accent color
    /// the grid and the film strip use for "this photo"; neutral while the
    /// window is not key. It moves at once, with no animation.
    func updateRing() {
        guard let state = model.comparison, progress >= 1, !isLeaving else {
            ringLayer.isHidden = true
            return
        }
        let appearance = hostView.effectiveAppearance
        let width = PaletteSpec.selectedBorderWidth(in: PaletteAppearance(appearance))
        let ring = ComparisonGeometry.ring(around: pane(state.active).view.frame, width: width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringLayer.frame = hostView.bounds
        ringLayer.path = CGPath(roundedRect: ring.rect, cornerWidth: ring.cornerRadius, cornerHeight: ring.cornerRadius,
                                transform: nil)
        ringLayer.lineWidth = width
        ringLayer.strokeColor = ringColor.resolved(for: appearance).cgColor
        ringLayer.isHidden = false
        CATransaction.commit()
    }

    private var ringColor: NSColor {
        model.isWindowKey ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func colorsChanged(_ notification: Notification) {
        updateRing()
    }

    // MARK: Linked zoom and position (design §5)

    /// Runs `body` without the other pane following the bounds changes it causes.
    func performWithoutFollowing(_ body: () -> Void) {
        followSuspensions += 1
        defer { followSuspensions -= 1 }
        body()
    }

    /// A pane's visible part changed. When a person did that, the other
    /// pane goes to the same unit point at the same magnification, frame by
    /// frame, with no animation (direct manipulation).
    func paneDidScroll(_ leader: ComparisonPane) {
        guard followSuspensions == 0 else { return }
        if linked, model.comparison != nil {
            for follower in panes where follower !== leader { follow(leader, follower) }
        }
        if leader === activePane || linked { publishZoom() }
    }

    private func follow(_ leader: ComparisonPane, _ follower: ComparisonPane) {
        performWithoutFollowing {
            // Linked panes share the zoom: fitted or zoomed in, as the leader
            // is by the one rule (`ComparisonLink.isZoomedIn`).
            let zoomedIn = leader.isZoomedIn
            let magnification = ComparisonLink.magnification(
                following: Double(leader.magnification), leaderFit: Double(leader.fitMagnification),
                leaderIsZoomedIn: zoomedIn, followerFit: Double(follower.fitMagnification),
                maximum: Double(follower.scrollView.maxMagnification))
            follower.show(magnification: CGFloat(magnification), unitCenter: leader.unitCenter,
                          zoom: zoomedIn ? .actualSize : .fit)
        }
    }

    /// The link was turned on: the inactive pane jumps to the active pane's
    /// magnification and unit center, which is the one being worked in.
    private func relink() {
        guard let leader = activePane else { return }
        let unit = leader.unitCenter
        let zoom = leader.zoom
        let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && Self.debugAnimates
        animate(animated, leader: leader) {
            for follower in self.panes where follower !== leader {
                if zoom == .fit {
                    follower.applyZoom(.fit, unit: nil, animated: animated)
                } else {
                    let magnification = ComparisonLink.magnification(
                        following: Double(leader.magnification), leaderFit: Double(leader.fitMagnification),
                        leaderIsZoomedIn: true, followerFit: Double(follower.fitMagnification),
                        maximum: Double(follower.scrollView.maxMagnification))
                    follower.setZoom(.actualSize)
                    follower.setMagnification(CGFloat(magnification), unit: unit, animated: animated)
                }
            }
        }
    }

    /// Runs zoom changes on one or both panes as one animation (the
    /// loupe's 0.15 s); nothing follows until it has ended. Each pane keeps
    /// the zoom the command gave it, as the single loupe does (a photo
    /// about the size of its pane is at 100% and at fit at once, so the
    /// magnification can't say which was asked for). Then linked panes are
    /// put exactly where `leader` ended (photos of different sizes can end
    /// a little apart, since each zooms about its own point on screen);
    /// a zoom step passes no leader, since each pane then has the
    /// magnification the step gave it, which is not always the leader's.
    private func animate(_ animated: Bool, leader: ComparisonPane?, _ changes: @escaping @MainActor () -> Void) {
        followSuspensions += 1
        let finish: @MainActor () -> Void = { [weak self, weak leader] in
            guard let self else { return }
            self.followSuspensions -= 1
            if let leader, self.linked, self.model.comparison != nil {
                for follower in self.panes where follower !== leader { self.follow(leader, follower) }
            }
            self.publishZoom()
        }
        guard animated else {
            changes()
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = ComparisonGeometry.animationDuration
            changes()
        }, completionHandler: {
            MainActor.assumeIsolated { finish() }
        })
    }

    /// The panes a command on `pane` reaches: both while linked.
    private func reached(by pane: ComparisonPane) -> [ComparisonPane] {
        linked ? panes : [pane]
    }

    /// A click on the active pane, `Z`, the menus: 100% about the same unit
    /// point (the clicked point, which stays under the pointer as in the
    /// single loupe; the pane's center for keys), or fit.
    func toggleZoom(on pane: ComparisonPane, atDocumentPoint point: NSPoint? = nil) {
        setZoom(pane.zoom == .fit ? .actualSize : .fit, on: pane, unit: point.map(pane.unit(ofDocumentPoint:)))
    }

    func setZoom(_ zoom: LoupeController.Zoom, on pane: ComparisonPane, unit: CGPoint? = nil) {
        let unit = unit ?? pane.unitCenter
        let targets = reached(by: pane)
        let animated = Self.debugAnimates
        animate(animated, leader: pane) {
            for target in targets { target.applyZoom(zoom, unit: unit, animated: animated) }
        }
        publishZoom(magnification: zoom == .fit ? pane.fitMagnification : 1, zoom: zoom)
    }

    /// What a zoom step sees of `pane`; `magnification` when an animation
    /// toward it has just started.
    private func stepState(of pane: ComparisonPane, magnification: CGFloat? = nil) -> ComparisonLink.PaneZoom {
        ComparisonLink.PaneZoom(magnification: Double(magnification ?? pane.magnification),
                                fit: Double(pane.fitMagnification), isZoomedIn: pane.zoom == .actualSize)
    }

    /// ⌘= / ⌘− and the menus' Zoom In / Zoom Out: a step is a
    /// magnification (design §16 D10). Every pane it reaches takes the
    /// magnification it lands on, stopping at its own fit only below it,
    /// and keeps its visible center (`ComparisonLink.step`).
    func stepZoom(in zoomIn: Bool) {
        guard let pane = activePane else { return }
        let targets = reached(by: pane)
        guard let active = targets.firstIndex(where: { $0 === pane }),
              let steps = ComparisonLink.step(zoomIn: zoomIn, active: active, panes: targets.map { stepState(of: $0) },
                                              maximum: Double(pane.scrollView.maxMagnification)) else { return }
        let animated = Self.debugAnimates
        animate(animated, leader: nil) {
            for (other, step) in zip(targets, steps) {
                other.setZoom(step.isZoomedIn ? .actualSize : .fit)
                other.setMagnification(CGFloat(step.magnification), unit: other.unitCenter, animated: animated)
            }
        }
        publishZoom(magnifications: Dictionary(uniqueKeysWithValues: zip(targets, steps).map {
            (ObjectIdentifier($0), CGFloat($1.magnification))
        }))
    }

    /// Tells the menus and the toolbar the zoom: the active pane's, and
    /// whether a step can still go in or out for any pane it reaches (while
    /// linked, Zoom Out stays on as long as either pane is above its fit).
    /// `magnification` and `zoom`: the active pane's, and `magnifications`
    /// each pane's, when an animation toward them has just started.
    func publishZoom(magnification: CGFloat? = nil, zoom: LoupeController.Zoom? = nil,
                     magnifications: [ObjectIdentifier: CGFloat] = [:]) {
        guard let pane = activePane else { return }
        let current = magnification ?? magnifications[ObjectIdentifier(pane)] ?? pane.magnification
        let zoom = zoom ?? pane.zoom
        let targets = reached(by: pane)
        let states = targets.map { other -> ComparisonLink.PaneZoom in
            var state = stepState(of: other, magnification: magnifications[ObjectIdentifier(other)])
            if other === pane {
                state.magnification = Double(current)
                state.isZoomedIn = zoom != .fit
            }
            return state
        }
        let active = targets.firstIndex { $0 === pane } ?? 0
        let maximum = Double(pane.scrollView.maxMagnification)
        let state = LoupeZoomState(isZoomed: zoom != .fit,
                                   canZoomIn: ComparisonLink.step(zoomIn: true, active: active, panes: states, maximum: maximum) != nil,
                                   canZoomOut: ComparisonLink.step(zoomIn: false, active: active, panes: states, maximum: maximum) != nil,
                                   isActualSize: zoom != .fit && abs(current - 1) < 0.01)
        if model.loupeDisplay.zoom != state { model.loupeDisplay.zoom = state }
    }

    @objc private func zoomRequested(_ notification: Notification) {
        if let pane = activePane { toggleZoom(on: pane) }
    }

    @objc private func zoomStepRequested(_ notification: Notification) {
        guard model.comparison != nil, let zoomIn = notification.userInfo?[LoupeZoomStep.zoomInKey] as? Bool else { return }
        stepZoom(in: zoomIn)
    }

    /// The toolbar's Fit / 100%.
    @objc private func zoomSetRequested(_ notification: Notification) {
        guard let pane = activePane, let fit = notification.userInfo?[LoupeZoomStep.fitKey] as? Bool else { return }
        setZoom(fit ? .fit : .actualSize, on: pane)
    }

    // MARK: Pointer (design §5)

    /// A mouse-down on a pane: an inactive one becomes active, and that
    /// click does nothing more (true), as a first click in an inactive
    /// window only brings it forward.
    func activate(_ pane: ComparisonPane) -> Bool {
        guard let state = model.comparison, state.active != pane.side else { return false }
        model.setComparisonActive(pane.side)
        return true
    }

    // MARK: Keys

    /// From the model, or from a view in this window (an inspector value field).
    @objc private func takeFocus(_ notification: Notification) {
        guard notification.object as AnyObject? === model || notification.object as AnyObject? === hostView.window else { return }
        if model.comparison != nil { hostView.window?.makeFirstResponder(hostView) }
    }

    func handle(_ event: NSEvent) -> Bool {
        guard model.comparison != nil else { return false }
        if let action = CullingKeymap.action(for: event) {
            model.perform(action)
            return true
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        if modifiers.isEmpty {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case ComparisonKey.compare:
                model.toggleComparison()
                return true
            case ComparisonKey.switchSide:
                model.switchComparisonSide()
                return true
            default:
                break
            }
        }
        switch NavigationKey.from(event) {
        case .left, .up: model.walkComparison(.previous)
        case .right, .down: model.walkComparison(.next)
        case .home: model.walkComparison(.first)
        case .end: model.walkComparison(.last)
        case .exitLoupe:
            // Esc backs out one level as in the loupe: review first, then the loupe.
            switch ComparisonRules.escape(isReviewing: model.isReviewing) {
            case .exitReview: model.exitReview()
            case .showGrid: model.closeLoupe()
            }
        case .toggleLoupe: model.closeLoupe()
        case .toggleReview: model.toggleReview()
        case .toggleZoom:
            if let pane = activePane { toggleZoom(on: pane) }
        case .pageUp, .pageDown, nil: return false
        }
        return true
    }

    // MARK: Neighbors

    /// The photos the active side walks to next, so stepping through a
    /// burst does not wait on decoding (as the single loupe preloads).
    private func preloadNeighbors() {
        neighborTasks.forEach { $0.cancel() }
        neighborTasks = []
        guard let index = model.focusIndex else { return }
        let previews = model.previews
        let hdr = model.showsHDR && (hostView.window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1
        for neighbor in [index + 1, index - 1, index + 2] where model.items.indices.contains(neighbor) {
            guard let request = model.previewRequest(for: model.items[neighbor], tier: .preview) else { continue }
            let rendersHDR = hdr && neighbor != index + 2
            neighborTasks.append(Task {
                _ = try? await previews.image(for: request, priority: .prefetch)
                if rendersHDR { _ = try? await previews.hdrImage(for: request, priority: .prefetch) }
            })
        }
    }

    // MARK: Accessibility (design §10)

    /// "Left photo, active, 3 stars, Picked, Showing the HDR version, 12 of 87".
    /// `withVersion`: with a gain-map photo's version phrase, as the single
    /// loupe's canvas (issue #282, design §12; review F9), which never by
    /// itself makes VoiceOver announce a change (`updateAccessibility`).
    func accessibilityValue(of pane: ComparisonPane, withVersion: Bool = true) -> String? {
        guard let state = model.comparison ?? shown, let item = pane.item,
              let index = model.indexOfVersion(item.versionID) else { return nil }
        let version = withVersion ? model.loupeDisplay.comparisonHDRStatus[pane.side].flatMap(HDRText.accessibilityLabel) : nil
        return AccessibilityText.list([
            ComparisonText.paneValue(pane.side, isActive: state.active == pane.side),
            PhotoAccessibility.loupeValue(for: item, offline: model.isOffline(item), notes: version.map { [$0] } ?? [],
                                          index: index, count: model.items.count),
        ])
    }

    func isActive(_ pane: ComparisonPane) -> Bool {
        model.comparison?.active == pane.side
    }

    /// The canvas's culling actions (performing one makes the pane active
    /// first), Make Active, zoom, the link, Stop Comparing and Show Grid.
    func accessibilityActions(of pane: ComparisonPane) -> [NSAccessibilityCustomAction]? {
        guard let item = pane.item, model.comparison != nil else { return nil }
        var actions = PhotoAccessibility.cullingActions(forVersion: item.versionID, model: model)
        if !isActive(pane) {
            actions.append(PhotoAccessibility.action(String(localized: "Make Active", comment: "VoiceOver action on the comparison's inactive pane")) {
                [weak self] in self?.model.setComparisonActive(pane.side)
            })
        }
        let zoomTitle = pane.zoom == .fit ? String(localized: "Zoom to 100%") : String(localized: "Zoom to Fit")
        actions += [
            PhotoAccessibility.action(zoomTitle) { [weak self] in self?.toggleZoom(on: pane) },
            PhotoAccessibility.action(model.linksComparison ? ComparisonText.unlink : ComparisonText.link) { [weak self] in
                guard let model = self?.model else { return }
                model.setComparisonLinked(!model.linksComparison)
            },
            PhotoAccessibility.action(ComparisonText.stop) { [weak self] in self?.model.stopComparing() },
            PhotoAccessibility.showGrid(model),
        ]
        return actions
    }

    /// Culling a compared photo, or a change of the active side, changes a
    /// pane's value; VoiceOver is told.
    private func updateAccessibility() {
        for pane in panes {
            let value = accessibilityValue(of: pane, withVersion: false)
            if let old = describedValues[pane.side], let value, old != value {
                NSAccessibility.post(element: pane.view, notification: .valueChanged)
            }
            describedValues[pane.side] = value
        }
    }

    // MARK: Debug scripts

    /// For `print compare`.
    var debugState: [String] {
        guard let state = model.comparison else { return ["compare off"] }
        let color = ringLayer.isHidden ? "none" : (model.isWindowKey ? "accent" : "neutral")
        var lines = ["compare left \(state.left) right \(state.right) active \(state.active) linked \(model.linksComparison)"
            + " ring \(ringLayer.isHidden ? "hidden" : "drawn") \(color) width \(ringLayer.lineWidth)"
            + " around \(panes.first { $0.side == state.active }.map { NSStringFromRect($0.view.frame) } ?? "-")"]
        for pane in panes {
            let unit = pane.visibleUnitRect
            lines.append(String(format: "compare pane %@ %@ frame %@ magnification %.3f fit %.3f zoom %@ rendition %@ visible %.4f,%.4f %.4fx%.4f",
                                "\(pane.side)", pane.item?.fileName ?? "-", NSStringFromRect(pane.view.frame),
                                pane.magnification, pane.fitMagnification, "\(pane.zoom)", "\(pane.rendition)",
                                unit.minX, unit.minY, unit.width, unit.height))
        }
        return lines
    }
}

/// The comparison's bare keys (design §4), shown in the View menu and
/// handled by the grid, the loupe and the comparison.
enum ComparisonKey {
    /// Compare Side by Side / Stop Comparing.
    static let compare = "s"
    /// Switch to Right Photo / Switch to Left Photo.
    static let switchSide = "a"

    /// `S` with no modifier: the grid's, the loupe's and the video loupe's
    /// way into comparison.
    @MainActor
    static func isCompare(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        return modifiers.isEmpty && event.charactersIgnoringModifiers?.lowercased() == compare
    }
}

/// One pane: a loupe canvas showing one version's saved renditions, at fit
/// or zoomed.
@MainActor
final class ComparisonPane: NSObject {
    let side: ComparisonSide
    let model: LibraryModel
    weak var controller: ComparisonController?
    let view = ComparisonPaneView()
    let scrollView = LoupeScrollView()
    let imageView = LoupeImageView()
    private(set) var item: CatalogItem?
    /// The version and edit shown; a new edit hash loads new renditions.
    private var shownKey: ShownKey?
    private struct ShownKey: Equatable {
        var versionID: Int64
        var editStackHash: String
        /// The photo's HDR choice (issue #282): the render hash leaves it out.
        var hdrChoice = false
    }
    private(set) var zoom = LoupeController.Zoom.fit
    /// A gain-map photo's HDR version is on screen in this pane: no SDR
    /// picture replaces it until another photo or choice (issue #282, R8).
    private var showsGainMapHDR = false
    /// Its HDR version failed: SDR for the rest of this showing (design §5).
    private var gainMapFailed = false
    /// The next `show` reloads SDR after a failure and keeps it (review F7).
    private var keepsFailure = false
    /// HDR was possible for the shown photo when it was loaded (`possibleHeadroom`).
    private var loadedHDRPossible = false
    /// The headroom the gain-map HDR picture on screen was rendered for.
    private(set) var gainMapTag: Float?
    private var refitTask: Task<Void, Never>?
    private var headerTask: Task<Void, Never>?
    /// Shows the caption's spinner when the HDR version takes longer than 0.5 s (design §4, review F4).
    private var spinnerTask: Task<Void, Never>?
    private(set) var rendition = LoupeRendition.placeholder
    private var loadTask: Task<Void, Never>?
    private var hdrTask: Task<Void, Never>?
    private var fullTask: Task<Void, Never>?
    /// Learns the full rendition's size when it wasn't known on arrival.
    private var sizeTask: Task<Void, Never>?
    /// The model's HDR setting as last applied; changing it reloads the photo.
    var hdrSetting = true {
        didSet { if hdrSetting != oldValue { reload() } }
    }

    init(side: ComparisonSide, model: LibraryModel) {
        self.side = side
        self.model = model
        super.init()
        scrollView.contentView = CenteringClipView()
        scrollView.documentView = imageView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.02
        scrollView.maxMagnification = 8
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Palette.loupeBackground
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.width, .height]
        view.pane = self
        view.wantsLayer = true
        view.layer?.cornerRadius = ComparisonGeometry.canvasCornerRadius
        view.layer?.masksToBounds = true
        view.addSubview(scrollView)

        scrollView.onActivate = { [weak self] in
            guard let self else { return false }
            return self.controller?.activate(self) ?? false
        }
        scrollView.onClick = { [weak self] point in
            guard let self else { return }
            self.controller?.toggleZoom(on: self, atDocumentPoint: point)
        }
        scrollView.onDoubleClick = { [weak self] in self?.model.closeLoupe() }
        scrollView.onZoomScroll = { [weak self] factor, point in self?.zoom(by: factor, at: point) }
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(visibleRectChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(didEndMagnify(_:)),
                                               name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    }

    func tearDown() {
        scrollView.cancelPendingClick()
        refitTask?.cancel()
        headerTask?.cancel()
        spinnerTask?.cancel()
        loadTask?.cancel()
        hdrTask?.cancel()
        fullTask?.cancel()
        sizeTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Showing a version

    /// Loads the shown photo's renditions again (another screen, the HDR setting).
    func reload() {
        guard item != nil else { return }
        shownKey = nil
        show(item)
    }

    func show(_ newItem: CatalogItem?) {
        guard let newItem else {
            item = nil
            shownKey = nil
            rendition = .placeholder
            imageView.setImage(nil)
            setHeadroom(nil)
            showsGainMapHDR = false
            publishHDRStatus()
            return
        }
        let reloads = shownKey == nil && item?.versionID == newItem.versionID
        item = newItem
        let key = ShownKey(versionID: newItem.versionID, editStackHash: newItem.editStackHash, hdrChoice: newItem.hdr)
        guard key != shownKey else {
            if reloadIfHDRPossibilityChanged() { return }
            publishHDRStatus()
            return
        }
        let sameVersion = key.versionID == shownKey?.versionID || reloads
        if !sameVersion || key.hdrChoice != shownKey?.hdrChoice {
            // Another photo or choice: the pane's version may change once more (issue #282).
            showsGainMapHDR = false
            if !keepsFailure { gainMapFailed = false }
            gainMapTag = nil
            refitTask?.cancel()
            refitTask = nil
        }
        keepsFailure = false
        shownKey = key
        loadedHDRPossible = possibleHeadroom != nil
        restartSpinnerWait()
        learnWhetherItHasAGainMap(newItem)
        loadTask?.cancel()
        hdrTask?.cancel()
        fullTask?.cancel()

        sizeTask?.cancel()
        let backing = view.window?.backingScaleFactor ?? 2
        // The full rendition's size when known, as in the single loupe: the
        // catalog's size leaves out the decoder's frame and the crop.
        let sizeRequest = model.previewRequest(for: newItem, tier: .preview)
        let knownSize = sizeRequest.flatMap { model.previews.memoryCachedOutputSize(for: $0) }
        if let size = LoupeArrivalSize.size(knownOutput: knownSize, catalog: newItem.orientedSize), !sameVersion {
            imageView.setFrameSize(NSSize(width: size.width / backing, height: size.height / backing))
        }
        if !sameVersion, knownSize == nil, let sizeRequest, sizeRequest.sourceURL != nil {
            let previews = model.previews
            sizeTask = Task { [weak self] in
                guard let size = await previews.outputSize(for: sizeRequest), !Task.isCancelled,
                      let self, self.shownKey == key, self.rendition < .full else { return }
                self.resizeDocument(to: NSSize(width: size.width / backing, height: size.height / backing))
            }
        }
        rendition = .placeholder
        let immediate = immediateImage(for: newItem)
        // After an edit (an undo), the old rendition stays until the new one is there.
        if immediate != nil || !sameVersion {
            display(immediate?.image, as: immediate?.rendition ?? .placeholder)
        }
        if !sameVersion {
            scrollView.cancelPendingClick()
            // A newly shown photo opens at fit; a linked pane is then put
            // where the other one is (`ComparisonController.update`).
            applyZoom(.fit, unit: nil, animated: false)
        }

        if let request = model.previewRequest(for: newItem, tier: .preview) {
            let previews = model.previews
            loadTask = Task { [weak self] in
                guard let image = try? await previews.image(for: request, priority: .visible),
                      let self, self.shownKey == key, self.rendition <= .preview else { return }
                if newItem.orientedSize == nil, previews.memoryCachedOutputSize(for: request) == nil {
                    self.resizeDocument(to: NSSize(width: CGFloat(image.width) / backing, height: CGFloat(image.height) / backing))
                }
                self.display(image, as: .preview)
            }
            if hdrAllowed {
                let gainMapHeadroom = self.gainMapHeadroom
                let failsOnPurpose = model.loupeDisplay.debugFailsGainMapHDR
                hdrTask = Task { [weak self] in
                    // A gain-map photo with its HDR choice on: its HDR version or a failure (issue #282).
                    if let gainMapHeadroom {
                        let outcome = failsOnPurpose ? .failed
                            : await previews.gainMapHDROutcome(for: request, displayHeadroom: gainMapHeadroom,
                                                               priority: .visible)
                        guard !Task.isCancelled, let self, self.shownKey == key else { return }
                        switch outcome {
                        case .image(let image): self.display(image, as: .hdrPreview, gainMap: true)
                        // Only a real error is a failure (code review C1, C3).
                        case .failed: self.failGainMap()
                        case .superseded: break
                        }
                        return
                    }
                    guard let image = try? await previews.hdrImage(for: request, priority: .visible),
                          let self, self.shownKey == key else { return }
                    self.display(image, as: .hdrPreview)
                }
            }
        }
        if zoom == .actualSize { loadFullResolution() }
        publishHDRStatus()
    }

    // MARK: Gain-map photos in HDR (issue #282, design §9)

    /// The headroom this pane's gain-map photo is fitted to, nil when it is
    /// shown SDR: its choice off, the View setting, a display without
    /// extended range, a failure. What the screen allows, remembered per
    /// screen and shared with the single loupe (design §18.1).
    var gainMapHeadroom: Float? {
        gainMapFailed ? nil : possibleHeadroom
    }

    /// `gainMapHeadroom` before a failure: nil while the choice is off, the
    /// original is offline (code review C1), or the screen or View setting
    /// allows no HDR.
    private var possibleHeadroom: Float? {
        guard let item, item.hdr, !model.isOffline(item), hdrAllowed, let screen = view.window?.screen else { return nil }
        if let override = model.loupeDisplay.debugDisplayHeadroom { return override }
        return model.loupeDisplay.displayHeadrooms[HDRScreens.number(screen)]
            .headroom(potential: Float(screen.maximumPotentialExtendedDynamicRangeColorComponentValue))
    }

    /// Loads the photo again when HDR became possible or impossible for it
    /// without anything else reloading the pane: its original went offline
    /// or came back, or its screen started or stopped reporting extended
    /// range in place (review F6, as the single loupe). True when it reloaded.
    @discardableResult
    func reloadIfHDRPossibilityChanged() -> Bool {
        guard shownKey != nil, view.window != nil, (possibleHeadroom != nil) != loadedHDRPossible else { return false }
        if let controller {
            controller.performWithoutFollowing { reload() }
        } else {
            reload()
        }
        return true
    }

    /// The ceiling of the shown gain-map photo once rendered (`GainMap.ceiling`).
    var gainMapCeiling: Float? {
        guard let item, let request = model.previewRequest(for: item, tier: .preview) else { return nil }
        return model.previews.gainMapHeadroom(for: request)?.ceiling
    }

    /// The HDR version can't be made: SDR for the rest of this showing. An
    /// HDR picture already on screen gives way to the SDR renditions, so the
    /// badge never names a version that isn't shown (review F7).
    private func failGainMap() {
        guard !gainMapFailed else { return }
        gainMapFailed = true
        if showsGainMapHDR, let item {
            keepsFailure = true
            shownKey = nil
            if let controller {
                controller.performWithoutFollowing { show(item) }
            } else {
                show(item)
            }
        }
        publishHDRStatus()
    }

    /// Whether a photo with its choice off has a gain map, read from its
    /// header once, so the pane can say SDR (R4).
    private func learnWhetherItHasAGainMap(_ item: CatalogItem) {
        headerTask?.cancel()
        guard model.loupeDisplay.gainMapKnown(item) == nil, !item.isVideo, let url = model.sourceURL(for: item) else { return }
        headerTask = Task { [weak self] in
            let has = await Task.detached(priority: .utility) { GainMap.exists(url) }.value
            guard !Task.isCancelled, let self else { return }
            self.model.loupeDisplay.noteGainMap(has, for: item)
            self.publishHDRStatus()
        }
    }

    /// The pane's version badge, published for its caption (design §4, §9).
    func publishHDRStatus() {
        guard let item else {
            if model.loupeDisplay.comparisonHDRStatus[side] != nil { model.loupeDisplay.comparisonHDRStatus[side] = nil }
            if model.loupeDisplay.comparisonHDRSpinner.contains(side) { model.loupeDisplay.comparisonHDRSpinner.remove(side) }
            return
        }
        let ceiling = item.hdr ? model.previewRequest(for: item, tier: .preview)
            .flatMap { model.previews.gainMapHeadroom(for: $0) } : nil
        let screen = view.window?.screen
        let allowed = model.loupeDisplay.debugDisplayHeadroom ?? screen.flatMap { model.loupeDisplay.displayHeadrooms[HDRScreens.number($0)].allowedNow }
        let status = HDRVersionBadge(
            hasGainMap: model.loupeDisplay.knowsGainMap(item), choice: item.hdr, offline: model.isOffline(item),
            viewSetting: model.showsHDR,
            extendedRange: !model.loupeDisplay.debugNoExtendedRange && !model.loupeDisplay.debugFlatScreen && (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1,
            failed: gainMapFailed, shown: showsGainMapHDR ? .hdr : .sdr, isMap: false,
            fileHeadroom: ceiling?.file, allowedNow: allowed)
        if model.loupeDisplay.comparisonHDRStatus[side] != status { model.loupeDisplay.comparisonHDRStatus[side] = status }
        if status != .loading, model.loupeDisplay.comparisonHDRSpinner.contains(side) { model.loupeDisplay.comparisonHDRSpinner.remove(side) }
        controller?.updateHistogram()
    }

    /// The spinner shows once the pane's HDR version has been loading for 0.5 s (design §4).
    private func restartSpinnerWait() {
        spinnerTask?.cancel()
        if model.loupeDisplay.comparisonHDRSpinner.contains(side) { model.loupeDisplay.comparisonHDRSpinner.remove(side) }
        spinnerTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.model.loupeDisplay.comparisonHDRStatus[self.side] == .loading else { return }
            self.model.loupeDisplay.comparisonHDRSpinner.insert(self.side)
        }
    }

    /// Renders the HDR version again for what the screen allows now, when
    /// that moved (R6); not a change of version.
    func followHeadroom() {
        guard showsGainMapHDR, refitTask == nil, let wanted = gainMapHeadroom, let ceiling = gainMapCeiling,
              let rendered = gainMapTag, GainMapHeadroom.needsRender(rendered: rendered, display: wanted, ceiling: ceiling),
              let item, let request = model.previewRequest(for: item, tier: .preview) else { return }
        let previews = model.previews
        let full = rendition == .hdrFull
        let key = shownKey
        refitTask = Task { [weak self] in
            let image = try? await previews.gainMapHDRImage(for: request, displayHeadroom: wanted, fullResolution: full)
            guard !Task.isCancelled, let self else { return }
            self.refitTask = nil
            guard let image, self.shownKey == key, self.rendition == (full ? .hdrFull : .hdrPreview) else { return }
            self.display(image, as: full ? .hdrFull : .hdrPreview, gainMap: true)
        }
    }

    /// Whatever is already decoded: the HDR or SDR preview, or an enlarged thumbnail.
    private func immediateImage(for item: CatalogItem) -> (image: CGImage, rendition: LoupeRendition)? {
        if let request = model.previewRequest(for: item, tier: .preview) {
            if let headroom = gainMapHeadroom, !model.loupeDisplay.debugFailsGainMapHDR,
               let image = model.previews.memoryCachedGainMapHDRImage(for: request, displayHeadroom: headroom) {
                showsGainMapHDR = true
                gainMapTag = image.contentHeadroom
                return (image, .hdrPreview)
            }
            if hdrAllowed, let image = model.previews.memoryCachedHDRImage(for: request) {
                return (image, .hdrPreview)
            }
            if let image = model.previews.memoryCachedImage(for: request) {
                return (image, .preview)
            }
        }
        guard let request = model.previewRequest(for: item, tier: .thumbnail) else { return nil }
        for size in [512, 384, 256, 128] {
            if let image = model.previews.memoryCachedImage(for: request, maxPixelSize: size) { return (image, .placeholder) }
        }
        return nil
    }

    /// HDR is shown when the setting is on and the window's display has
    /// extended dynamic range, as in the single loupe.
    private var hdrAllowed: Bool {
        guard model.showsHDR, !model.loupeDisplay.debugNoExtendedRange, !model.loupeDisplay.debugFlatScreen,
              let screen = view.window?.screen else { return false }
        return screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
    }

    /// Shows `image` unless something more detailed is already showing, or
    /// it is SDR and the pane shows a gain-map photo's HDR version (issue
    /// #282, R8). `gainMap`: `image` is a gain-map photo's HDR version.
    private func display(_ image: CGImage?, as kind: LoupeRendition, gainMap: Bool = false) {
        guard kind >= rendition else { return }
        if image != nil, showsGainMapHDR, !kind.isHDR, gainMapHeadroom != nil { return }
        rendition = kind
        if gainMap {
            showsGainMapHDR = true
            gainMapTag = image?.contentHeadroom
        }
        matchFrame(to: image, exact: kind.isFullResolution)
        // The layer asks the screen for the photo's ceiling while it shows a gain-map HDR picture (as the loupe's).
        imageView.setImage(image, extendedRange: kind.isHDR,
                           contentsHeadroom: showsGainMapHDR && kind.isHDR ? gainMapCeiling : nil)
        setHeadroom(kind.isHDR && !showsGainMapHDR ? image?.contentHeadroom : nil)
        updateFiltering()
        publishHDRStatus()
    }

    private func setHeadroom(_ headroom: Float?) {
        if model.loupeDisplay.comparisonHDRHeadroom[side] != headroom { model.loupeDisplay.comparisonHDRHeadroom[side] = headroom }
    }

    /// Keeps the image view in the proportions of what it shows, which a
    /// crop or a quarter turn changes. A full-resolution rendition sets its
    /// size exactly; others keep the current long edge.
    private func matchFrame(to image: CGImage?, exact: Bool) {
        guard let image, image.width > 0, image.height > 0 else { return }
        let backing = view.window?.backingScaleFactor ?? 2
        let current = imageView.frame.size
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        var size: NSSize
        if exact {
            size = NSSize(width: CGFloat(image.width) / backing, height: CGFloat(image.height) / backing)
        } else {
            guard current.width > 0, current.height > 0,
                  abs(current.width / current.height - aspect) > 0.01 * aspect else { return }
            let long = max(current.width, current.height)
            size = aspect >= 1 ? NSSize(width: long, height: long / aspect) : NSSize(width: long * aspect, height: long)
        }
        guard abs(size.width - current.width) > 0.5 || abs(size.height - current.height) > 0.5 else { return }
        resizeDocument(to: size)
    }

    /// A rendition of another size: the same place stays in the middle at
    /// the same zoom, and the other pane does not move.
    private func resizeDocument(to size: NSSize) {
        let change = {
            let unit = self.unitCenter
            self.imageView.setFrameSize(size)
            let target = self.zoom == .fit ? self.fitMagnification : self.scrollView.magnification
            self.scrollView.setMagnification(target, centeredAt: self.documentPoint(ofUnit: unit))
        }
        if let controller { controller.performWithoutFollowing(change) } else { change() }
    }

    /// Nearest-neighbor only for real pixels above 100%, as in the single loupe.
    private func updateFiltering(magnification known: CGFloat? = nil) {
        imageView.usesNearestFiltering = LiveFrameRules.usesNearestFiltering(
            magnification: Double(known ?? scrollView.magnification), showsRealPixels: rendition.isFullResolution,
            keepsShippedFiltering: false)
    }

    /// The saved edit at full resolution, rendered off the main thread by
    /// the preview service, as the single loupe's 100% is. The pane keeps
    /// the image while it shows the photo; an offline original has none.
    private func loadFullResolution() {
        guard let item, rendition < .full,
              let request = model.previewRequest(for: item, tier: .preview), request.sourceURL != nil else { return }
        let previews = model.previews
        let hdr = hdrAllowed
        let key = shownKey
        fullTask?.cancel()
        let gainMapHeadroom = self.gainMapHeadroom
        fullTask = Task { [weak self] in
            if let gainMapHeadroom {
                let outcome = await previews.gainMapHDROutcome(for: request, displayHeadroom: gainMapHeadroom,
                                                               fullResolution: true)
                guard !Task.isCancelled, let self, self.shownKey == key else { return }
                switch outcome {
                case .image(let image):
                    self.display(image, as: .hdrFull, gainMap: true)
                    return
                case .failed:
                    self.failGainMap()
                case .superseded:
                    return
                }
            }
            if hdr, let image = try? await previews.hdrImage(for: request, fullResolution: true) {
                guard let self, self.shownKey == key else { return }
                self.display(image, as: .hdrFull)
                return
            }
            guard let image = try? await previews.fullResolutionImage(for: request),
                  let self, self.shownKey == key else { return }
            self.display(image, as: .full)
        }
    }

    // MARK: Geometry

    var magnification: CGFloat { scrollView.magnification }

    /// Fitted within a margin of the neutral surround, as in the single loupe.
    var fitMagnification: CGFloat {
        let document = imageView.frame.size
        let clipSize = scrollView.frame.size
        guard document.width > 0, document.height > 0, clipSize.width > 0 else { return 1 }
        let margin: CGFloat = 24
        let width = max(clipSize.width - margin * 2, 1)
        let height = max(clipSize.height - margin * 2, 1)
        return min(width / document.width, height / document.height, 1)
    }

    /// The middle of what is on screen, as fractions of the photo.
    var unitCenter: CGPoint {
        ComparisonLink.unitCenter(visible: scrollView.documentVisibleRect, document: imageView.frame.size)
    }

    func unit(ofDocumentPoint point: NSPoint) -> CGPoint {
        let size = imageView.bounds.size
        guard size.width > 0, size.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(max(point.x / size.width, 0), 1), y: min(max(point.y / size.height, 0), 1))
    }

    func documentPoint(ofUnit unit: CGPoint) -> NSPoint {
        let size = imageView.bounds.size
        return NSPoint(x: unit.x * size.width, y: unit.y * size.height)
    }

    /// The part of the photo on screen in unit coordinates from the top
    /// left, for the debug script.
    var visibleUnitRect: CGRect {
        let bounds = imageView.bounds
        let visible = scrollView.documentVisibleRect.intersection(bounds)
        guard bounds.width > 0, bounds.height > 0, !visible.isEmpty else { return .zero }
        return CGRect(x: visible.minX / bounds.width, y: 1 - visible.maxY / bounds.height,
                      width: visible.width / bounds.width, height: visible.height / bounds.height)
    }

    /// The pane's place in the comparison; a fitted photo refits (inside
    /// the caller's animation group when `animatesFit`).
    func setFrame(_ frame: NSRect, animatesFit: Bool) {
        guard view.frame != frame else { return }
        view.frame = frame
        guard zoom == .fit else { return }
        applyZoom(.fit, unit: nil, animated: animatesFit)
    }

    /// Zoomed in rather than at fit, by the one rule
    /// (`ComparisonLink.isZoomedIn`): what a command or an ended gesture
    /// left, or a gesture still under way that has taken a fitted pane past fit.
    var isZoomedIn: Bool {
        ComparisonLink.isZoomedIn(wasZoomedIn: zoom == .actualSize, magnification: Double(scrollView.magnification),
                                  fit: Double(fitMagnification))
    }

    /// The zoom a command or the linked pane gives this one; zoomed in
    /// shows the full-resolution render.
    func setZoom(_ newZoom: LoupeController.Zoom) {
        guard zoom != newZoom else { return }
        zoom = newZoom
        if newZoom == .actualSize { loadFullResolution() }
    }

    // MARK: Zoom

    /// Fit, or 100% with `unit` in the middle (the photo's center when nil).
    func applyZoom(_ zoom: LoupeController.Zoom, unit: CGPoint?, animated: Bool) {
        setZoom(zoom)
        setMagnification(zoom == .fit ? fitMagnification : 1, unit: unit ?? CGPoint(x: 0.5, y: 0.5), animated: animated)
    }

    /// Inside the caller's animation group when `animated`.
    func setMagnification(_ target: CGFloat, unit: CGPoint, animated: Bool) {
        let center = documentPoint(ofUnit: unit)
        updateFiltering(magnification: target)
        if animated {
            scrollView.animator().setMagnification(target, centeredAt: center)
        } else {
            scrollView.setMagnification(target, centeredAt: center)
        }
    }

    /// Follows the other pane: its magnification, `unitCenter` in the
    /// middle, clamped to this photo's bounds, and its zoom.
    func show(magnification target: CGFloat, unitCenter: CGPoint, zoom newZoom: LoupeController.Zoom) {
        if abs(scrollView.magnification - target) > 0.0001 { scrollView.magnification = target }
        let clip = scrollView.contentView
        let origin = ComparisonLink.visibleOrigin(centering: unitCenter, document: imageView.frame.size,
                                                  visible: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
        updateFiltering()
        setZoom(newZoom)
    }

    /// Takes the zoom from the magnification a pinch or an Option-scroll on
    /// this pane left, as the single loupe does: zoomed in past fit shows
    /// the full resolution render.
    func adoptMagnification() {
        updateFiltering()
        // The gesture's magnification decides, whatever the zoom was before.
        setZoom(ComparisonLink.isZoomedIn(wasZoomedIn: false, magnification: Double(scrollView.magnification),
                                          fit: Double(fitMagnification)) ? .actualSize : .fit)
    }

    /// Option-scroll zooms between fit and the largest magnification,
    /// keeping the image point under the pointer where it is.
    func zoom(by factor: CGFloat, at windowPoint: NSPoint) {
        let old = scrollView.magnification
        let target = ScrollZoom.magnification(old, factor: factor, minimum: fitMagnification,
                                              maximum: scrollView.maxMagnification)
        guard abs(target - old) > 0.0001 else { return }
        let clip = scrollView.contentView
        let anchor = imageView.convert(windowPoint, from: nil)
        let origin = ScrollZoom.visibleOrigin(keeping: anchor, visibleOrigin: clip.bounds.origin, from: old, to: target)
        // One step for the other pane to follow, not two.
        controller?.performWithoutFollowing {
            scrollView.magnification = target
            clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
            scrollView.reflectScrolledClipView(clip)
        }
        adoptMagnification()
        controller?.paneDidScroll(self)
    }

    @objc private func visibleRectChanged(_ notification: Notification) {
        controller?.paneDidScroll(self)
    }

    @objc private func didEndMagnify(_ notification: Notification) {
        adoptMagnification()
        controller?.paneDidScroll(self)
    }
}

/// A pane's canvas, clipped to its corner radius. To VoiceOver it is an
/// image element as the loupe's canvas is: the scroll view inside it is hidden.
final class ComparisonPaneView: NSView {
    weak var pane: ComparisonPane?

    /// Right-click first makes the pane active, as a grid right-click selects.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane, let controller = pane.controller, controller.model.comparison != nil, pane.item != nil else { return nil }
        _ = controller.activate(pane)
        return PhotoContextMenu.comparison(model: controller.model)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { pane?.item != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .image }
    override func accessibilityLabel() -> String? { pane?.item.map(PhotoAccessibility.label) }
    override func accessibilityValue() -> Any? { pane.flatMap { $0.controller?.accessibilityValue(of: $0) } }
    override func isAccessibilitySelected() -> Bool { pane.map { $0.controller?.isActive($0) == true } ?? false }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        pane.flatMap { $0.controller?.accessibilityActions(of: $0) }
    }
    override func accessibilityChildren() -> [Any]? { [] }

    // Declared nonisolated, but AppKit asks accessibility questions on the main thread.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        super.accessibilityHitTest(point) == nil ? nil : self
    }
}

/// Holds the two panes and the active pane's ring, and takes the keyboard
/// as the loupe's canvas does: one key view where the canvas is. To
/// VoiceOver it is a group, "Comparison", with the panes in reading order.
final class ComparisonHostView: NSView {
    weak var controller: ComparisonController?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if controller?.handle(event) != true { super.keyDown(with: event) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The single loupe takes the keyboard back while this view only
        // shows the comparison being left.
        if controller?.model.comparison != nil { window?.makeFirstResponder(self) }
        controller?.windowDidChange()
    }

    override func layout() {
        super.layout()
        controller?.layoutPanes()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        controller?.updateRing()
    }

    override func isAccessibilityElement() -> Bool { controller?.model.comparison != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        String(localized: "Comparison", comment: "VoiceOver: the group holding the two photos being compared")
    }
    override func accessibilityChildren() -> [Any]? { controller?.panes.map(\.view) }
    override func accessibilitySelectedChildren() -> [Any]? {
        controller?.activePane.map { [$0.view] }
    }
}
