import AppKit
import SwiftUI
import ClawdCore

/// Borderless panel that never steals focus.
final class OverlayPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class PetView: NSView {
    var onDragStart: (() -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onClick: ((Int) -> Void)?
    var onMenu: ((NSEvent) -> Void)?
    private var downAt: NSPoint?
    private var windowAt: NSPoint = .zero
    private var dragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
        layer?.contentsGravity = .resize
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onMenu?(event); return }
        downAt = NSEvent.mouseLocation
        windowAt = window?.frame.origin ?? .zero
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt else { return }
        let now = NSEvent.mouseLocation
        // A movement threshold keeps clicks and drags apart.
        if !dragging && hypot(now.x - start.x, now.y - start.y) < 4 { return }
        if !dragging { dragging = true; onDragStart?() }
        onDrag?(NSPoint(x: windowAt.x + now.x - start.x, y: windowAt.y + now.y - start.y))
    }
    override func mouseUp(with event: NSEvent) {
        if dragging { onDragEnd?() } else if downAt != nil { onClick?(event.clickCount) }
        downAt = nil
        dragging = false
    }
    override func rightMouseDown(with event: NSEvent) { onMenu?(event) }
}

/// Owns the overlay windows, the frame clock, hit testing and hover behaviour.
@MainActor
final class PetController: NSObject {
    private let model: AppModel
    private var prefs: Preferences { model.prefs }
    private let petPanel = OverlayPanel(size: NSSize(width: 194, height: 160))
    private let bubblePanel = OverlayPanel(size: NSSize(width: 280, height: 60))
    private let barPanel = OverlayPanel(size: NSSize(width: 160, height: 36))
    private let petView = PetView(frame: NSRect(x: 0, y: 0, width: 194, height: 160))
    private let bubble = BubbleState()
    private var bubbleHost: NSHostingView<BubbleView>!
    private var barHost: NSHostingView<QuickBar>!

    private var director = Director(seed: UInt64.random(in: 1...UInt64.max))
    private var renderer = PetRenderer()
    private var lastPose: Pose?
    private var frameData: ClawdCore.Frame?
    private var timer: Timer?
    private var interval = 0.0
    private var sector: Int?
    private var dragging = false
    private var hoverSince: Double?
    private var leftSince: Double?
    private var barShown = false
    private var clickUntil = 0.0
    private var suspended = false
    private(set) var visible = true
    /// Resting position, independent of the mini mode slide.
    private var home = NSPoint.zero

    var onOpenActivity: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var makeMenu: (() -> NSMenu)?

    init(model: AppModel) {
        self.model = model
        super.init()
        petPanel.contentView = petView
        bubbleHost = ClickThroughHostingView(rootView: BubbleView(state: bubble))
        bubblePanel.contentView = bubbleHost
        barHost = ClickThroughHostingView(rootView: makeBar())
        barPanel.contentView = barHost
        bubble.onTap = { [weak self] in self?.bubble.expanded.toggle(); self?.layoutPanels() }

        petView.onDragStart = { [weak self] in self?.dragging = true; self?.model.wake(); self?.schedule(1.0 / 30) }
        petView.onDrag = { [weak self] origin in
            guard let self = self else { return }
            self.home = origin
            self.petPanel.setFrameOrigin(origin)
            self.layoutPanels()
        }
        petView.onDragEnd = { [weak self] in self?.finishDrag() }
        petView.onClick = { [weak self] count in
            guard let self = self else { return }
            if count >= 2 { AppModel.openClaude() }
            else { self.clickUntil = self.model.now + 0.35; self.model.markSeen(); self.model.wake() }
        }
        petView.onMenu = { [weak self] event in
            guard let self = self, let menu = self.makeMenu?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self.petView)
        }

        applyPreferences()
        restorePosition()

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(self, selector: #selector(resume), name: name, object: nil)
        }
        let dist = DistributedNotificationCenter.default()
        dist.addObserver(self, selector: #selector(suspend), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dist.addObserver(self, selector: #selector(resume), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func makeBar() -> QuickBar {
        QuickBar(prefs: prefs,
                 activity: { [weak self] in self?.onOpenActivity?() },
                 settings: { [weak self] in self?.onOpenSettings?() })
    }

    private var scale: CGFloat { CGFloat(prefs.size / 100) * 2 }
    private var petSize: NSSize { NSSize(width: PetRenderer.sourceWidth * scale, height: PetRenderer.sourceHeight * scale) }

    func applyPreferences() {
        renderer.theme = prefs.theme
        renderer.outline = prefs.outline
        lastPose = nil
        let size = petSize
        petPanel.setContentSize(size)
        petView.frame = NSRect(origin: .zero, size: size)
        petPanel.alphaValue = prefs.opacity
        let level: NSWindow.Level = prefs.alwaysOnTop ? .floating : .normal
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if prefs.showOverFullscreen { behavior.insert(.fullScreenAuxiliary) } else { behavior.insert(.fullScreenNone) }
        for p in [petPanel, bubblePanel, barPanel] {
            p.level = level
            p.collectionBehavior = behavior
        }
        barHost.rootView = makeBar()
        home = clamp(home)
        petPanel.setFrameOrigin(home)
        if visible { tick() }
    }

    // MARK: Position

    private func screen(for point: NSPoint) -> NSScreen {
        let center = NSPoint(x: point.x + petSize.width / 2, y: point.y + petSize.height / 2)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func clamp(_ p: NSPoint) -> NSPoint {
        let area = screen(for: p).visibleFrame
        // The transparent margin of the canvas may leave the screen, the figure may not.
        let mx = 14 * scale, my = 6 * scale
        return NSPoint(x: min(max(p.x, area.minX - mx), area.maxX - petSize.width + mx),
                       y: min(max(p.y, area.minY - my), area.maxY - petSize.height + my))
    }

    private func defaultPosition() -> NSPoint {
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: area.maxX - petSize.width - 24, y: area.minY + 36)
    }

    private func restorePosition() {
        if let saved = UserDefaults.standard.array(forKey: "position") as? [Double], saved.count == 2 {
            let p = NSPoint(x: saved[0], y: saved[1])
            let onScreen = NSScreen.screens.contains { $0.frame.intersects(NSRect(origin: p, size: petSize)) }
            home = onScreen ? clamp(p) : defaultPosition()
        } else {
            home = defaultPosition()
        }
        petPanel.setFrameOrigin(home)
    }

    func resetPosition() {
        home = defaultPosition()
        UserDefaults.standard.removeObject(forKey: "position")
        petPanel.setFrameOrigin(home)
        layoutPanels()
    }

    private func finishDrag() {
        dragging = false
        var p = petPanel.frame.origin
        let area = screen(for: p).visibleFrame
        let snap: CGFloat = 24, mx = 14 * scale, my = 6 * scale
        if abs(p.x + mx - area.minX) < snap { p.x = area.minX - mx }
        if abs(p.x + petSize.width - mx - area.maxX) < snap { p.x = area.maxX - petSize.width + mx }
        if abs(p.y + my - area.minY) < snap { p.y = area.minY - my }
        home = clamp(p)
        petPanel.setFrameOrigin(home)
        UserDefaults.standard.set([Double(home.x), Double(home.y)], forKey: "position")
        layoutPanels()
    }

    @objc private func screensChanged() {
        home = clamp(home)
        petPanel.setFrameOrigin(home)
        layoutPanels()
    }

    // MARK: Visibility and clock

    func setVisible(_ v: Bool) {
        visible = v
        if v {
            lastPose = nil
            petPanel.orderFrontRegardless()
            tick()
            schedule(1.0 / 30)
        } else {
            timer?.invalidate(); timer = nil; interval = 0
            barShown = false
            for p in [petPanel, bubblePanel, barPanel] { p.orderOut(nil) }
        }
    }

    @objc private func suspend() { suspended = true; timer?.invalidate(); timer = nil; interval = 0 }
    @objc private func resume() { suspended = false; if visible { lastPose = nil; schedule(1.0 / 30) } }

    private func schedule(_ wanted: Double) {
        guard visible, !suspended, wanted != interval || timer == nil else { return }
        timer?.invalidate()
        interval = wanted
        let t = Timer(timeInterval: wanted, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = wanted * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func tick() {
        guard visible, !suspended else { return }
        let now = model.now
        let mouse = NSEvent.mouseLocation
        let frame = petPanel.frame

        // Hit test against what is actually drawn; transparent pixels let clicks pass through.
        var overFigure = false
        if frame.contains(mouse), let f = frameData {
            let x = Int((mouse.x - frame.minX) / frame.width * CGFloat(PetRenderer.pixelWidth))
            let y = Int((frame.maxY - mouse.y) / frame.height * CGFloat(PetRenderer.pixelHeight))
            overFigure = f.isSolid(x: x, y: y)
        }
        let ignore = !(overFigure || dragging)
        if petPanel.ignoresMouseEvents != ignore { petPanel.ignoresMouseEvents = ignore }

        var union = false
        if barShown {
            // Figure, bar and card form one hover area including the gaps between them.
            var area = barPanel.frame.union(frame.insetBy(dx: 20 * scale, dy: 8 * scale))
            union = area.insetBy(dx: -6, dy: -6).contains(mouse)
        }
        let hovering = overFigure || union

        if hovering {
            leftSince = nil
            if hoverSince == nil { hoverSince = now; model.wake() }
            if !dragging && now - hoverSince! >= prefs.hoverDelayMS / 1000 { barShown = true }
        } else {
            if leftSince == nil { leftSince = now }
            if now - leftSince! > 0.45 { barShown = false; hoverSince = nil; bubble.expanded = false }
        }
        if dragging { barShown = false }

        // Gaze: direction from the eye anchor to the cursor.
        let anchor = NSPoint(x: frame.midX, y: frame.maxY - 26 * scale)
        var gx = 0.0, gy = 0.0, near = false
        if prefs.cursorTracking {
            let g = Gaze.direction(dx: Double(mouse.x - anchor.x), dy: Double(anchor.y - mouse.y), previousSector: &sector, proximity: prefs.proximity)
            gx = g.x; gy = g.y
            near = hypot(mouse.x - anchor.x, mouse.y - anchor.y) <= CGFloat(prefs.proximity)
        }

        let focus = model.focus()
        var input = DirectorInput()
        input.scene = focus.scene
        input.reduceMotion = prefs.motionReduced
        input.gazeX = gx
        input.gazeY = gy
        input.cursorNear = near
        input.hovering = hovering || now < clickUntil
        input.dragging = dragging
        input.agents = focus.session?.agents.count ?? 0
        input.idleMotion = prefs.idleMotion
        input.props = prefs.props
        input.speed = prefs.speed
        let pose = director.update(input, at: now)
        if pose != lastPose, let f = renderer.render(pose) {
            lastPose = pose
            frameData = f
            petView.layer?.contents = f.image
        }
        if !petPanel.isVisible { petPanel.orderFrontRegardless() }

        slideForMiniMode(hovering: hovering || barShown || focus.scene == .permission)
        updateBubble(focus, hovering: hovering, now: now)
        updateBar()

        let busy = dragging || hovering || barShown || near || (focus.scene != .idle && focus.scene != .sleep) || director.presence > 0
        let moving = abs(petPanel.frame.minX - miniTargetX) > 1 && prefs.miniMode
        schedule(busy || moving ? 1.0 / 30 : focus.scene == .sleep ? 0.2 : 0.1)
    }

    private var miniTargetX: CGFloat = 0

    private func slideForMiniMode(hovering: Bool) {
        guard !dragging else { return }
        var target = home.x
        if prefs.miniMode && !hovering {
            let area = screen(for: home).visibleFrame
            // Leave roughly 40 % of the figure peeking in from the nearest edge.
            if home.x + petSize.width / 2 > area.midX { target = area.maxX - 44 * scale }
            else { target = area.minX - petSize.width + 44 * scale }
        }
        miniTargetX = target
        let current = petPanel.frame.origin.x
        if abs(current - target) < 0.5 { return }
        let next = prefs.motionReduced || abs(current - target) < 2 ? target : current + (target - current) * 0.3
        petPanel.setFrameOrigin(NSPoint(x: next, y: home.y))
    }

    // MARK: Bubble and quick bar

    private func updateBubble(_ focus: AppModel.Focus, hovering: Bool, now: Double) {
        var show = false
        if let n = focus.narration {
            switch prefs.bubbleMode {
            case .always: show = true
            case .work: show = n.isWork || n.important
            case .hover: show = hovering || barShown
            case .important: show = n.important
            case .off: show = false
            }
            if prefs.quiet && !n.important { show = false }
            if prefs.miniMode && !barShown && !n.important { show = false }
        }
        if dragging { show = false }

        let n = focus.narration
        var age: String?
        if let s = focus.session { age = prefs.narrator.age(now - s.lastSeen) }
        if n == nil { show = false }
        let title = n?.title ?? ""
        let changed = bubble.update(title: title, detail: n?.detail, age: age, important: n?.important ?? false)
        if show {
            let wasHidden = !bubblePanel.isVisible
            if changed || wasHidden { layoutPanels() }
            if wasHidden { bubblePanel.orderFrontRegardless() }
            if changed || wasHidden { petView.setAccessibilityLabel([title, n?.detail].compactMap { $0 }.joined(separator: ", ")) }
        } else if bubblePanel.isVisible {
            bubblePanel.orderOut(nil)
        }
    }

    private func updateBar() {
        if barShown {
            if !barPanel.isVisible {
                layoutPanels()
                barPanel.alphaValue = 0
                barPanel.orderFrontRegardless()
                barPanel.animator().alphaValue = 1
            }
        } else if barPanel.isVisible {
            barPanel.orderOut(nil)
        }
    }

    private func layoutPanels() {
        let pet = petPanel.frame
        let area = screen(for: pet.origin).visibleFrame
        let barSize = barHost.fittingSize
        barPanel.setContentSize(barSize)
        let bubbleSize = bubbleHost.fittingSize
        bubblePanel.setContentSize(bubbleSize)

        let figureBottom = pet.minY + (80 - 78) * scale
        let barBelow = figureBottom - barSize.height - 2 >= area.minY
        let barY = barBelow ? figureBottom - barSize.height - 2 : pet.maxY - 8 * scale
        barPanel.setFrameOrigin(NSPoint(x: fit(pet.midX - barSize.width / 2, barSize.width, area), y: barY))

        let aboveY = barBelow ? pet.maxY - 6 * scale : barY + barSize.height + 4
        let belowY = (barBelow ? barY : figureBottom) - bubbleSize.height - 4
        var above: Bool
        switch prefs.bubblePlacement {
        case .above: above = true
        case .below: above = false
        case .auto: above = aboveY + bubbleSize.height <= area.maxY
        }
        let y = min(max(above ? aboveY : belowY, area.minY), area.maxY - bubbleSize.height)
        bubble.pointsDown = above
        var x = fit(pet.midX - bubbleSize.width / 2, bubbleSize.width, area)
        // If clamping would cover the figure, move the bubble to the side.
        let frame = NSRect(x: x, y: y, width: bubbleSize.width, height: bubbleSize.height)
        if frame.intersects(pet.insetBy(dx: 18 * scale, dy: 14 * scale)) {
            x = pet.midX > area.midX ? pet.minX - bubbleSize.width : pet.maxX
        }
        bubblePanel.setFrameOrigin(NSPoint(x: fit(x, bubbleSize.width, area), y: y))
    }

    private func fit(_ x: CGFloat, _ width: CGFloat, _ area: NSRect) -> CGFloat {
        min(max(x, area.minX + 4), area.maxX - width - 4)
    }
}
