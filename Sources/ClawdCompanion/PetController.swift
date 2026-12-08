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
    /// The pet may be put anywhere on the screen, also over the menu bar and the Dock.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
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
    private var dizziness = Dizziness()
    private var hoverSince: Double?
    private var leftSince: Double?
    private var barShown = false
    private var propShown = false
    /// Dots or a badge are drawn above the head; the bubble must not cover them.
    private var effectAbove = false
    /// Bubble width the current position was computed for.
    private var laidOutWidth: CGFloat = 0
    private var mood = ClickMood()
    private var petting = Petting()
    private var openClaudeLater: DispatchWorkItem?
    private var dragStartY: CGFloat = 0
    private var fellAt: Double?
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
        bubblePanel.ignoresMouseEvents = true

        petView.onDragStart = { [weak self] in self?.dragStartY = self?.petPanel.frame.origin.y ?? 0; self?.fellAt = nil; self?.dragging = true; self?.dizziness.pickUp(); self?.model.wake(); self?.schedule(1.0 / 30) }
        petView.onDrag = { [weak self] origin in
            guard let self = self else { return }
            self.home = origin
            self.dizziness.carried(to: origin, at: self.model.now)
            self.petPanel.setFrameOrigin(origin)
            self.layoutPanels()
        }
        petView.onDragEnd = { [weak self] in self?.finishDrag() }
        petView.onClick = { [weak self] count in
            guard let self = self else { return }
            self.mood.click(at: self.model.now)
            self.model.markSeen(); self.model.wake()
            self.schedule(1.0 / 30)
            // A double click opens Claude, but not while someone keeps on clicking.
            self.openClaudeLater?.cancel()
            if count == 2 {
                let open = DispatchWorkItem { AppModel.openClaude() }
                self.openClaudeLater = open
                DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: open)
            }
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
        QuickBar(activity: { [weak self] in self?.onOpenActivity?() },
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
        let level: NSWindow.Level = prefs.alwaysOnTop ? .statusBar : .normal
        let behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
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

    private func clamp(_ p: NSPoint, effectAbove: Bool = false, propShown: Bool = false) -> NSPoint {
        Placement.clamp(p, window: petSize, scale: scale, area: screen(for: p).frame, effectAbove: effectAbove, propShown: propShown)
    }

    /// At an edge the pet makes room for what it holds or shows, and returns afterwards.
    private func settle() {
        guard !dragging else { return }
        let p = clamp(home, effectAbove: effectAbove, propShown: propShown)
        if p != petPanel.frame.origin { petPanel.setFrameOrigin(p) }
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
        // Let go well above where it was picked up: it drops onto its feet.
        if petPanel.frame.origin.y - dragStartY > 200 { fellAt = model.now }
        var p = petPanel.frame.origin
        let full = screen(for: p).frame, free = screen(for: p).visibleFrame
        let snap: CGFloat = 24, mx = 14 * scale
        let rows = Placement.rows(effectAbove: false, propShown: false)
        let below = petSize.height - CGFloat(rows.bottom) * scale, above = CGFloat(rows.top) * scale
        if abs(p.x + mx - free.minX) < snap { p.x = free.minX - mx }
        if abs(p.x + petSize.width - mx - free.maxX) < snap { p.x = free.maxX - petSize.width + mx }
        // Stand on the Dock or on the bottom edge of the screen, or hang at the top.
        if abs(p.y + below - free.minY) < snap { p.y = free.minY - below }
        else if abs(p.y + below - full.minY) < snap { p.y = full.minY - below }
        if abs(p.y + petSize.height - above - full.maxY) < snap { p.y = full.maxY - petSize.height + above }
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
            let area = barPanel.frame.union(frame.insetBy(dx: 20 * scale, dy: 8 * scale))
            union = area.insetBy(dx: -6, dy: -6).contains(mouse)
        }
        let hovering = overFigure || union

        if hovering {
            leftSince = nil
            if hoverSince == nil { hoverSince = now; model.wake() }
            if !dragging && now - hoverSince! >= 0.15 { barShown = true }
        } else {
            if leftSince == nil { leftSince = now }
            if now - leftSince! > 0.45 { barShown = false; hoverSince = nil }
        }
        if dragging { barShown = false }

        // Gaze: direction from the eye anchor to the cursor.
        let anchor = NSPoint(x: frame.midX, y: frame.maxY - 26 * scale)
        let g = Gaze.direction(dx: Double(mouse.x - anchor.x), dy: Double(anchor.y - mouse.y), previousSector: &sector, proximity: 220)
        let near = hypot(mouse.x - anchor.x, mouse.y - anchor.y) <= 220

        let focus = model.focus()
        var input = DirectorInput()
        input.scene = focus.scene
        input.reduceMotion = prefs.motionReduced
        input.gazeX = g.x
        input.gazeY = g.y
        input.cursorNear = near
        input.hovering = hovering
        petting.pointer(x: Double(mouse.x), over: overFigure && !dragging && NSEvent.pressedMouseButtons == 0, at: now)
        input.petting = petting.active(at: now)
        input.greeting = mood.greeting(at: now)
        input.annoyed = mood.annoyed(at: now)
        input.fall = fellAt.map { now - $0 }
        if let s = focus.session, let began = s.turnStartedAt, focus.scene != .permission { input.tired = now - began > 600 }
        input.dragging = dragging
        input.dizzy = dizziness.active(at: now)
        input.agents = focus.session?.agents.count ?? 0
        let pose = director.update(input, at: now)
        if pose != lastPose, let f = renderer.render(pose) {
            lastPose = pose
            frameData = f
            petView.layer?.contents = f.image
        }
        if !petPanel.isVisible { petPanel.orderFrontRegardless() }

        // Re-place the bubble when a prop comes up or goes away, so it stays close.
        let above = pose.dots != nil || pose.badge != .none || pose.stars != nil || pose.hearts != nil
            || pose.play == .juggle || pose.prop == .rocket || pose.prop == .telescope || pose.prop == .parcels
        let moved = above != effectAbove
        effectAbove = above
        if moved || (director.prop != .none) != propShown {
            propShown = director.prop != .none
            settle()
            layoutPanels()
        }
        updateBubble(focus)
        updateBar()

        let busy = input.dizzy || input.petting || input.greeting || input.annoyed || (input.fall ?? 9) < 1.5 || pose.play != nil || dragging || hovering || barShown || near || (focus.scene != .idle && focus.scene != .sleep) || director.presence > 0
        schedule(busy ? 1.0 / 30 : focus.scene == .sleep ? 0.2 : 0.1)
    }

    // MARK: Bubble and quick bar

    private func updateBubble(_ focus: AppModel.Focus) {
        let n = focus.narration
        let show = !dragging && prefs.showBubble && (n.map { $0.isWork || $0.important } ?? false)
        let changed = bubble.update(title: n?.title ?? "", detail: n?.detail, important: n?.important ?? false)
        if show {
            let wasHidden = !bubblePanel.isVisible
            if changed || wasHidden {
                layoutPanels()
                petView.setAccessibilityLabel([n?.title, n?.detail].compactMap { $0 }.joined(separator: ", "))
            }
            if wasHidden { bubblePanel.orderFrontRegardless() }
            // SwiftUI settles its size a moment later; centre again once it has.
            if abs(bubblePanel.frame.width - laidOutWidth) > 0.5 || abs(bubbleHost.fittingSize.width - laidOutWidth) > 0.5 { layoutPanels() }
        } else if bubblePanel.isVisible {
            bubblePanel.orderOut(nil)
        }
    }

    private func updateBar() {
        if barShown {
            if !barPanel.isVisible {
                barPanel.alphaValue = 0
                barPanel.orderFrontRegardless()
                barPanel.animator().alphaValue = 1
                layoutPanels()
            }
        } else if barPanel.isVisible {
            barPanel.orderOut(nil)
            layoutPanels()
        }
    }

    private func layoutPanels() {
        let pet = petPanel.frame
        let area = screen(for: pet.origin).frame
        let barSize = barHost.fittingSize
        barPanel.setContentSize(barSize)
        bubbleHost.layoutSubtreeIfNeeded()
        let bubbleSize = bubbleHost.fittingSize
        laidOutWidth = bubbleSize.width
        bubblePanel.setContentSize(bubbleSize)

        // Measured from what is drawn, not from the transparent window: head at row 12,
        // feet at row 57, or row 72 while something is held in front.
        let figureTop = pet.maxY - (effectAbove ? 2 : 12) * scale
        let figureBottom = pet.maxY - (propShown ? 72 : 57) * scale
        let barBelow = figureBottom - barSize.height - 2 >= area.minY
        let barY = barBelow ? figureBottom - barSize.height - 2 : figureTop + 2
        barPanel.setFrameOrigin(NSPoint(x: fit(pet.midX - barSize.width / 2, barSize.width, area), y: barY))

        // The bar only takes up room while it is actually visible.
        let aboveY = !barBelow && barShown ? barY + barSize.height : figureTop
        let belowY = (barBelow && barShown ? barY : figureBottom) - bubbleSize.height
        let above = aboveY + bubbleSize.height <= area.maxY
        bubble.pointsDown = above
        bubblePanel.setContentSize(bubbleSize)
        let y = min(max(above ? aboveY : belowY, area.minY), area.maxY - bubbleSize.height)
        bubblePanel.setFrameOrigin(NSPoint(x: fit(pet.midX - bubbleSize.width / 2, bubbleSize.width, area), y: y))
    }

    private func fit(_ x: CGFloat, _ width: CGFloat, _ area: NSRect) -> CGFloat {
        min(max(x, area.minX + 4), area.maxX - width - 4)
    }
}
