import Foundation

public enum PetScene: String, CaseIterable {
    case idle, sleep, thinking, read, readCode, compare, write, search, browser, terminal, test, build, mcp, agents
    case permission, error, done, offline, compacting
    case commit, push, install, delete, websearch, todo

    public var prop: Prop {
        switch self {
        case .read: return .book
        case .readCode: return .sheet
        case .compare: return .twoSheets
        case .write, .terminal, .test, .browser: return .laptop
        case .search: return .magnifier
        case .build: return .blocks
        case .mcp: return .packets
        case .compacting: return .stack
        case .commit: return .stamp
        case .push: return .rocket
        case .install: return .parcels
        case .delete: return .bin
        case .websearch: return .telescope
        case .todo: return .clipboard
        default: return .none
        }
    }
    var isWork: Bool { prop != .none || self == .agents }
    var interrupts: Bool { self == .permission || self == .error }

    /// Truthful mapping from the semantic session status to a decorative scene.
    public static func from(status: SessionStatus?, session: SessionState?, codeAsSheet: Bool, idleFor: Double, sleepAfter: Double) -> PetScene {
        let resting: PetScene = idleFor > sleepAfter ? .sleep : .idle
        guard let status = status, let session = session else { return resting }
        switch status {
        case .permission, .asking: return .permission
        case .failed: return .error
        case .replyReady: return .done
        case .compacting: return .compacting
        case .stale: return .offline
        case .idle, .ended: return resting
        case .thinking: return session.agents.isEmpty ? .thinking : .agents
        case .working(let c):
            switch c.classification {
            case .read:
                if session.activeCalls.filter({ $0.classification == .read }).count > 1 { return .compare }
                let code = ["swift", "ts", "tsx", "js", "jsx", "py", "rs", "go", "java", "kt", "c", "h", "cpp", "m", "rb", "sh", "css", "html", "json", "yml", "yaml", "toml", "lua"]
                if codeAsSheet, let t = c.target, code.contains((t as NSString).pathExtension.lowercased()) { return .readCode }
                return .read
            case .write: return .write
            case .search: return .search
            case .terminal: return .terminal
            case .test: return .test
            case .build: return .build
            case .browser: return .browser
            case .mcp: return .mcp
            case .commit: return .commit
            case .push: return .push
            case .install: return .install
            case .delete: return .delete
            case .websearch: return .websearch
            case .todo: return .todo
            case .agent: return .agents
            case .question: return .permission
            case .unknown: return session.agents.isEmpty ? .thinking : .agents
            }
        }
    }
}

public enum Prop: Equatable { case none, book, sheet, twoSheets, laptop, magnifier, blocks, packets, stack, stamp, rocket, parcels, bin, telescope, clipboard, coffee }
public enum IdlePlay: Equatable { case juggle, news, ball }
public enum EyeStyle: Equatable { case normal, happy, cross, dizzy }
public enum ScreenMode: Equatable { case code, terminal, test, browser }
public enum Badge: Equatable { case none, permission, error, offline }

/// Everything the renderer needs. Equatable so unchanged frames are never redrawn.
public struct Pose: Equatable {
    public var bodyDY = 0.0
    public var leftArm = 0.0
    public var rightArm = 0.0
    public var feet = [0.0, 0.0, 0.0, 0.0]
    public var eyeX = 0.0
    public var eyeY = 0.0
    public var lid = 0.0
    public var eyes = EyeStyle.normal
    public var prop = Prop.none
    public var presence = 0.0
    public var readLine = 0
    public var readX = 0.0
    public var pageTurn: Double?
    public var screen = ScreenMode.code
    public var tick = 0
    public var cursorOn = true
    public var leftKey = 0.0
    public var rightKey = 0.0
    public var magX = 0.0
    public var magY = 0.0
    public var badge = Badge.none
    public var dots: Int?
    public var sleepZ: Int?
    public var confetti: Double?
    public var agents = 0
    public var agentBob = 0
    /// Finger currently pressing a key (0…2), -1 when resting.
    public var leftFinger = -1
    public var rightFinger = -1
    /// Raised arm gestures: waving for attention, hand at the chin, cheering.
    public var wave: Int?
    public var chin = false
    public var cheer = false
    /// Positive squashes the body, negative stretches it (source pixels).
    public var squash = 0.0
    public var chinTap = 0
    /// Spinning spark beside the figure: animation step and centre.
    public var spark: Int?
    public var sparkX = 85.0
    public var sparkY = 26.0
    /// 0 = loose stack of pages, 1 = pressed into a small block.
    public var press = 0.0
    /// Card with a white and a black button; the value is the one lit up.
    public var buttons: Int?
    /// Stars circling the head; the value is the animation step.
    public var stars: Int?
    /// Being petted: hearts rise. The value is the animation step.
    public var hearts: Int?
    public var angry = false
    public var yawn = false
    /// Paws rubbing the eyes after sleeping.
    public var rub: Int?
    public var sweat: Int?
    /// Something to pass the time with.
    public var play: IdlePlay?
    public var playStep = 0
    public init() {}
}

public struct DirectorInput {
    public var scene: PetScene = .idle
    public var reduceMotion = false
    public var gazeX = 0.0          // cursor direction, source pixels
    public var gazeY = 0.0
    public var cursorNear = false
    public var hovering = false
    public var dragging = false
    public var dizzy = false
    public var petting = false
    public var greeting = false
    public var annoyed = false
    /// Seconds since the pet was let go from high up.
    public var fall: Double?
    /// The current work has been going on for a long time.
    public var tired = false
    public var agents = 0
    public var idleMotion = true
    public var props = true
    public var speed = 1.0
    public init() {}
}

private struct Random {
    var state: UInt64
    mutating func next(_ lo: Double, _ hi: Double) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return lo + (hi - lo) * Double(state >> 33) / Double(1 << 31)
    }
}

/// Time based choreography. All motion derives from elapsed monotonic time, never from tick counts.
public struct Director {
    public private(set) var scene: PetScene = .idle
    public private(set) var prop: Prop = .none
    public private(set) var presence = 0.0
    private var sceneStart = 0.0
    private var now = 0.0
    private var started = false
    private var rng: Random

    private var nextBlink = 3.0
    private var blinkStart: Double?

    private var readLine = 0
    private var lineStart = 0.0
    private var lineDuration = 0.7
    private var regression = false
    private var turn: Double?
    public private(set) var pagesTurned = 0

    private var hoverBlend = 0.0
    private var wasHovering = false
    private var hopStart: Double?
    private var wasDragging = false
    private var landStart: Double?
    private var gazeX = 0.0
    private var gazeY = 0.0
    private var wakeStart: Double?
    private var tiredSince: Double?

    public init(seed: UInt64 = 7) { rng = Random(state: seed) }

    static let lineHold = 0.11, saccade = 0.08, turnDuration = 0.75
    /// Seconds a finished tool's prop stays up so consecutive calls do not flap the book shut.
    static let linger = 2.5

    public static func enterDuration(_ p: Prop) -> Double { p == .book ? 0.8 : p == .laptop ? 0.45 : 0.3 }
    public static func exitDuration(_ p: Prop) -> Double { p == .book ? 0.45 : 0.3 }

    private mutating func resolveScene(_ wanted: PetScene, at t: Double) {
        if wanted == scene { lingerStart = nil; return }
        if scene.isWork && wanted == .thinking {
            if lingerStart == nil { lingerStart = t }
            if t - lingerStart! < Self.linger { return }
        } else if scene.isWork && !wanted.interrupts && !wanted.isWork {
            // Very short calls still show a brief hint of the prop.
            if t - sceneStart < 0.7 { return }
        }
        lingerStart = nil
        if scene == .sleep && wanted == .idle { wakeStart = t }
        else if wanted != .idle { wakeStart = nil }
        scene = wanted
        sceneStart = t
        if wanted.prop == .book { startLine(0, at: t + Self.enterDuration(.book)) }
    }
    private var lingerStart: Double?

    private mutating func startLine(_ line: Int, at t: Double) {
        readLine = line
        lineStart = t
        lineDuration = rng.next(0.5, 0.85)
        regression = rng.next(0, 1) < 0.18
    }

    public mutating func update(_ input: DirectorInput, at t: Double) -> Pose {
        let dt = started ? min(max(t - now, 0), 0.25) * input.speed : 0
        if !started { started = true; sceneStart = t; nextBlink = t + 2.5 }
        now = t
        resolveScene(input.scene, at: t)

        // Prop presence is one value moving toward 0 or 1, so any interruption reverses cleanly.
        // Long work: sweat, and every so often a break with a cup of coffee.
        let working = input.tired && (scene.isWork || scene == .thinking)
        if !working { tiredSince = nil } else if tiredSince == nil { tiredSince = t }
        let coffee = tiredSince.map { (t - $0).truncatingRemainder(dividingBy: 45) < 6 } ?? false
        let wantedProp: Prop = !input.props ? .none : coffee ? .coffee : scene.prop
        if input.reduceMotion {
            prop = wantedProp; presence = wantedProp == .none ? 0 : 1; turn = nil
        } else if prop != wantedProp {
            if turn != nil {
                turn! += dt / 0.15
                if turn! >= 1 { turn = nil }
            }
            let exit = scene.interrupts ? 0.15 : Self.exitDuration(prop)
            presence = prop == .none ? 0 : max(0, presence - dt / exit)
            if presence == 0 {
                prop = wantedProp
                turn = nil
                if prop == .book { startLine(0, at: t + Self.enterDuration(.book)) }
            }
        } else if prop != .none {
            presence = min(1, presence + dt / Self.enterDuration(prop))
        }

        var p = Pose()
        p.prop = prop
        p.presence = presence
        p.agents = scene == .agents || input.agents > 0 ? input.agents : 0
        let still = input.reduceMotion
        let age = t - sceneStart

        // Blink runs independently of every other motion.
        if !still {
            if blinkStart == nil && t >= nextBlink { blinkStart = t }
            if let b = blinkStart {
                let e = t - b
                // Sometimes a quick second blink follows.
                if e >= 0.12 { blinkStart = nil; nextBlink = t + (rng.next(0, 1) < 0.2 ? 0.14 : rng.next(2.4, 6.0)) }
                else { p.lid = e < 0.03 || e > 0.09 ? 0.5 : 1 }
            }
        }

        // Hover: curious look up plus one small hop.
        if input.hovering && !wasHovering && !still { hopStart = t }
        wasHovering = input.hovering
        hoverBlend = input.hovering ? min(1, hoverBlend + dt / 0.15) : max(0, hoverBlend - dt / 0.4)
        if still { hoverBlend = input.hovering ? 1 : 0 }

        // Cursor gaze, exponentially smoothed (time constant 120 ms).
        let k = still ? 1 : 1 - exp(-dt / 0.12)
        gazeX += (input.gazeX - gazeX) * k
        gazeY += (input.gazeY - gazeY) * k

        var workX = 0.0, workY = 0.0
        var cursorFollows = false

        switch scene {
        case .idle:
            cursorFollows = input.cursorNear
            if !still && input.idleMotion {
                p.squash = sin(t * 1.9) > 0.35 ? 1 : 0
                // A long stretch every once in a while.
                let long = t.truncatingRemainder(dividingBy: 21)
                if long > 17 && long < 17.9 { p.squash = long < 17.2 ? 2 : -2; p.leftArm = -2; p.rightArm = -2 }
                // Now and then: a glance to each side, or a tapping foot.
                let phase = t.truncatingRemainder(dividingBy: 13)
                if !input.cursorNear && phase > 6 && phase < 7.6 { workX = phase < 6.8 ? -3 : 3 }
                if phase > 10 && phase < 11.2 { p.feet[3] = Int(t / 0.15) % 2 == 0 ? -2 : 0 }
                // Every half minute something to pass the time: spark, juggling, newspaper, ball in turn.
                let period = 34.0
                let play = t.truncatingRemainder(dividingBy: period)
                if play > 24 && play < 30 {
                    let u = (play - 24) / 6
                    switch Int(t / period) % 4 {
                    case 0:
                        let hop = abs(sin(u * .pi * 4))
                        p.spark = Int(t / 0.1) % 8
                        p.sparkY = (46 - hop * 28).rounded()
                        if !input.cursorNear { workX = 4; workY = hop > 0.5 ? -2 : 2 }
                        p.rightArm = hop < 0.3 ? -4 : 0
                    case 1:
                        p.play = .juggle
                        p.playStep = Int(t / 0.1)
                        let left = Int(t / 0.3) % 2 == 0
                        p.leftArm = left ? -5 : -1
                        p.rightArm = left ? -1 : -5
                        workX = left ? -2 : 2; workY = -2
                    case 2:
                        p.play = .news
                        p.playStep = Int(u * 12)
                        workX = -3 + 6 * (u * 5).truncatingRemainder(dividingBy: 1); workY = 3
                    default:
                        p.play = .ball
                        p.playStep = Int(t / 0.1)
                        let hop = abs(sin(t * 5))
                        p.rightArm = hop < 0.35 ? -4 : 1
                        workX = 4; workY = hop > 0.5 ? 0 : 3
                    }
                    cursorFollows = false
                    if u > 0.9 { p.eyes = .happy }
                }
            }
        case .sleep:
            p.lid = 1
            p.bodyDY = 4
            p.squash = still || sin(t * 1.1) < 0 ? 0 : 2
            p.sleepZ = still ? 0 : Int(t / 0.6) % 4
        case .thinking:
            workX = still ? 0 : sin(t * 0.9) * 2
            workY = -2
            p.dots = still ? 1 : Int(t / 0.35) % 3
            p.chin = true
            if !still {
                p.squash = sin(t * 1.6) > 0.5 ? 1 : 0
                let beat = t.truncatingRemainder(dividingBy: 2.4)
                p.chinTap = (beat < 0.15 || (beat > 0.3 && beat < 0.45)) ? 2 : 0
            }
        case .read:
            updateReading(&p, input: input, t: t, dt: dt, x: &workX, y: &workY)
        case .readCode:
            let cycle = still ? 0.3 : (t / 0.9).truncatingRemainder(dividingBy: 1)
            workX = -3 + 6 * min(1, cycle / 0.8)
            workY = 3
            p.tick = still ? 0 : Int(t / 0.9)
            p.readLine = still ? 0 : Int(t / 0.9) % 4
        case .compare:
            let c = still ? 0 : sin(t * 2.1)
            workX = c > 0.25 ? 4 : c < -0.25 ? -4 : workX
            if still { workX = -4 }
            workY = 3
            p.readLine = still ? 0 : Int(t / 0.8) % 4
        case .write:
            p.screen = .code
            let typing = still ? false : (t.truncatingRemainder(dividingBy: 3.4) < 2.6)
            if typing {
                // Paws drum alternately: down, up, down, with a short rest now and then.
                let beat = Int(t / 0.16)
                let hit = [1, 0, 2, 0, 1, 0, 2, 0, 0, 2, 0, 1][beat % 12]
                p.leftKey = hit == 1 ? 1 : 0
                p.rightKey = hit == 2 ? 1 : 0
                p.squash = hit != 0 && beat % 4 == 0 ? 1 : 0
            }
            workX = typing ? sin(t * 2.3) * 1.5 : 1
            workY = typing && t.truncatingRemainder(dividingBy: 1.7) > 1.2 ? 4 : 2.5
            p.tick = still ? 6 : Int(age / 0.22)
            p.cursorOn = still || Int(t / 0.5) % 2 == 0
        case .terminal, .test:
            p.screen = scene == .test ? .test : .terminal
            if !still && t.truncatingRemainder(dividingBy: 2.8) < 0.65 {
                p.leftKey = Int(t / 0.16) % 2 == 0 ? 1 : 0
                p.rightKey = 1 - p.leftKey
            }
            workX = still ? 0 : sin(t * 1.3) * 2
            workY = 3
            p.tick = still ? 3 : Int(t / (scene == .test ? 0.12 : 0.4))
            p.cursorOn = still || Int(t / 0.5) % 2 == 0
        case .browser:
            p.screen = .browser
            if !still && t.truncatingRemainder(dividingBy: 1.2) < 0.2 { p.rightKey = 1 }
            let c = still ? 0 : (t / 2.4).truncatingRemainder(dividingBy: 1)
            workX = -3 + 6 * ((c * 3).truncatingRemainder(dividingBy: 1))
            workY = 2 + (c * 3).rounded(.down) * 0.8
            p.tick = still ? 0 : Int(t / 1.2)
        case .search:
            p.magX = still ? 0 : sin(t * 1.8) * 13
            p.magY = still ? 0 : sin(t * 3.6) * 2.5
            workX = p.magX / 13 * 4
            workY = 3 + p.magY / 3
        case .build:
            p.tick = still ? 2 : Int(t / 0.45) % 5
            workX = still ? 2 : Double(p.tick % 3) * 2
            workY = 3
        case .mcp:
            p.tick = still ? 3 : Int(t / 0.09)
            workX = still ? 3 : 2 + 2 * sin(t * 2.5)
            workY = 1
        case .agents:
            p.agentBob = still ? 0 : Int(t / 0.4) % 2
            workX = still ? 0 : (sin(t * 1.2) > 0 ? 4 : -4)
            workY = 2
        case .permission:
            p.badge = .permission
            // A short wave every few seconds, otherwise calm.
            if !still && age.truncatingRemainder(dividingBy: 3.2) < 1.1 { p.wave = Int(age / 0.18) % 2 }
            else if still { p.wave = 0 }
            // Holds up the two buttons and looks from one to the other.
            p.buttons = still ? 0 : Int(age / 0.7) % 2
            workX = p.buttons == 0 ? -3 : 3
            workY = 3
            if !still && age.truncatingRemainder(dividingBy: 3.2) > 1.1 && age.truncatingRemainder(dividingBy: 3.2) < 1.4 {
                p.bodyDY = -2; p.squash = -1
            }
        case .error:
            p.badge = .error
            // One short reaction, then a calm pose with the symbol.
            if age < 0.9 { p.eyes = .cross }
            if !still && age < 0.25 { p.squash = 3 }
            if !still && age >= 0.25 && age < 0.9 { p.feet[0] = Int(age / 0.1) % 2 == 0 ? -1 : 0 }
            workY = 2
            p.leftArm = 3; p.rightArm = 3
        case .done:
            if age < 1.8 {
                p.eyes = .happy
                if !still {
                    // Crouch, leap, land softly, small second hop.
                    if age < 0.14 { p.squash = 3 }
                    else if age < 0.7 {
                        let u = (age - 0.14) / 0.56
                        p.bodyDY = -(sin(u * .pi) * 9).rounded()
                        p.squash = u < 0.4 ? -3 : -1
                        p.feet = [2, 0, 0, 2]
                    } else if age < 0.86 { p.squash = 3 }
                    else if age < 1.25 { p.bodyDY = -(sin((age - 0.86) / 0.39 * .pi) * 3).rounded() }
                    else if age < 1.37 { p.squash = 1 }
                    p.confetti = min(1, age / 1.8)
                    p.cheer = age >= 0.14
                }
            }
        case .offline:
            p.badge = .offline
            workY = 1
        case .commit, .push, .install, .delete, .websearch, .todo:
            let beat = still ? 6 : Int(age / 0.1)
            p.tick = beat
            switch scene {
            case .commit:
                workX = 0; workY = 4
                if !still && beat % 12 >= 6 && beat % 12 < 8 { p.squash = 2 }
            case .push:
                let u = Double(beat % 22) / 22
                workX = 4; workY = u < 0.25 ? 2 : -3
                if u > 0.8 { p.eyes = .happy }
                p.rightArm = u > 0.5 ? -5 : 0
            case .install:
                workX = (beat / 11) % 2 == 0 ? -4 : 4
                workY = Double(beat % 11) / 11 * 5 - 2
            case .delete:
                let u = Double(beat % 12) / 12
                workX = -3 + 7 * u; workY = 2
                p.leftArm = u < 0.3 ? -5 : 1
            case .websearch:
                workX = 3; workY = -2
                p.squash = !still && sin(t * 1.6) > 0.6 ? 1 : 0
            default:
                workX = still ? 0 : Double(beat % 6) - 3
                workY = 2 + Double(min(3, (beat / 8) % 5))
                if (beat / 8) % 5 == 4 { p.eyes = .happy }
            }
        case .compacting:
            // Press the pages flat, hold, let go; the spark keeps turning.
            let u = still ? 0.75 : (age / 2.0).truncatingRemainder(dividingBy: 1)
            p.press = u < 0.55 ? (u / 0.55) * (u / 0.55) : u < 0.82 ? 1 : max(0, 1 - (u - 0.82) / 0.12)
            p.tick = still ? 0 : Int(age / 0.1)
            p.spark = still ? 0 : Int(age / 0.1) % 8
            p.squash = (p.press * 3).rounded()
            if !still && u >= 0.55 && u < 0.82 { p.eyes = .happy }
            workY = 3
        }

        // Compose the gaze: work target, cursor when idle, hover glance on top.
        var x = workX, y = workY
        if cursorFollows { x = gazeX; y = gazeY }
        let hx = input.gazeX == 0 && input.gazeY == 0 ? 0 : gazeX
        let hy = min(gazeY, -1)
        x += (hx - x) * hoverBlend
        y += (hy - y) * hoverBlend
        if scene == .sleep { x = 0; y = 0 }
        p.eyeX = (x * 2).rounded() / 2
        p.eyeY = (y * 2).rounded() / 2

        if let h = hopStart {
            let e = (t - h) / 0.32
            if e >= 1 || still { hopStart = nil }
            else if prop == .none {
                p.bodyDY -= (sin(e * .pi) * 4).rounded()
                p.squash = e < 0.15 || e > 0.85 ? 2 : -2
                p.leftArm -= 1; p.rightArm -= 1
            }
        }

        // Drag tucks the legs; release plays a tiny landing. Both overlay the work state.
        if input.dragging {
            // Dangles while carried: legs pedal and the arms flap in turn.
            let kick = still ? 0 : Int(t / 0.12) % 4
            p.feet = [[-2.0, -3, -3, -2], [0, -4, -2, -4], [-3, -2, -4, -1], [-4, -1, -1, -3]][kick]
            p.leftArm = kick < 2 ? -5 : -2
            p.rightArm = kick < 2 ? -2 : -5
            p.dots = nil; p.sleepZ = nil; p.spark = nil; p.play = nil; p.yawn = false; p.rub = nil
            p.bodyDY = -2
            p.squash = -2
            p.eyes = .normal
            p.chin = false; p.cheer = false; p.wave = nil; p.buttons = nil
            wasDragging = true
        } else if wasDragging {
            wasDragging = false
            if !still { landStart = t }
        }
        if let l = landStart {
            if t - l >= 0.22 { landStart = nil }
            else { p.squash = t - l < 0.08 ? 4 : t - l < 0.15 ? -1 : 2 }
        }

        // Break and sweat during long work.
        if tiredSince != nil {
            p.sweat = still ? 0 : Int(t / 0.15) % 8
            if prop == .coffee {
                let sip = !still && t.truncatingRemainder(dividingBy: 2.4) > 1.4
                p.tick = Int(t / 0.2)
                p.dots = nil; p.chin = false; p.leftKey = 0; p.rightKey = 0; p.buttons = nil
                p.eyes = sip ? .happy : .normal
                p.eyeX = 0; p.eyeY = 2
                p.readLine = sip ? 1 : 0
            }
        }

        // Just woken: rubs the eyes, then yawns.
        if let w = wakeStart {
            let e = t - w
            if e >= 2.2 || still || scene != .idle { wakeStart = nil }
            else if !input.dragging {
                p.play = nil; p.spark = nil
                if e < 1.1 { p.rub = Int(e / 0.14) % 2; p.lid = 1 }
                else {
                    p.yawn = true; p.lid = 1
                    p.squash = -2; p.leftArm = -6; p.rightArm = -6
                }
            }
        }

        // Reactions to the mouse; being carried or dizzy wins over them.
        if !input.dragging {
            if let f = input.fall, f < 1.5, !still {
                p.prop = .none; p.presence = 0; p.play = nil; p.spark = nil
                if f < 0.35 {
                    let u = f / 0.35
                    p.bodyDY = -(12 * (1 - u * u)).rounded()
                    p.squash = -3; p.leftArm = -6; p.rightArm = -6; p.feet = [-2, -3, -3, -2]; p.lid = 0
                } else if f < 0.5 { p.squash = 5 }
                else if f < 0.75 { p.bodyDY = -(sin((f - 0.5) / 0.25 * .pi) * 5).rounded(); p.squash = -1 }
                else if f < 1.3 {
                    // Shakes it off.
                    let side = Int(f / 0.08) % 2
                    p.eyeX = side == 0 ? -3 : 3; p.eyeY = 0; p.lid = 1
                    p.leftArm = side == 0 ? -4 : 2; p.rightArm = side == 0 ? 2 : -4
                }
            } else if input.annoyed {
                p.angry = true; p.play = nil; p.spark = nil; p.cheer = false; p.wave = nil
                p.eyes = .normal; p.lid = 0.45; p.eyeX = -4; p.eyeY = 0
                p.leftArm = 3; p.rightArm = 3
                p.feet[3] = !still && Int(t / 0.18) % 2 == 0 ? -2 : 0
            } else if input.petting {
                p.hearts = still ? 4 : Int(t / 0.12) % 12
                p.eyes = .happy; p.play = nil; p.spark = nil; p.sleepZ = nil; p.lid = 0
                p.squash = !still && Int(t / 0.25) % 2 == 0 ? 1 : 0
            } else if input.greeting {
                p.play = nil; p.spark = nil
                p.eyes = .happy
                if prop == .none { p.wave = still ? 0 : Int(t / 0.15) % 2 }
            }
        }

        // Dizzy from being flung around: spinning eyes, stars, wobbly legs. Everything else waits.
        if input.dizzy {
            let step = still ? 0 : Int(t / 0.11) % 12
            p.eyes = .dizzy
            p.stars = step
            p.eyeX = 0; p.eyeY = 0; p.lid = 0
            p.prop = .none; p.presence = 0
            p.dots = nil; p.sleepZ = nil; p.spark = nil; p.confetti = nil; p.badge = .none
            p.chin = false; p.cheer = false; p.wave = nil; p.buttons = nil
            p.hearts = nil; p.angry = false; p.yawn = false; p.rub = nil; p.sweat = nil; p.play = nil
            if !input.dragging {
                let sway = still ? 0 : (step / 3) % 4
                p.leftArm = [3.0, 0, -3, 0][sway]
                p.rightArm = [-3.0, 0, 3, 0][sway]
                p.feet = [[0.0, -2, 0, 0], [0, 0, 0, 0], [0, 0, -2, 0], [0, 0, 0, 0]][sway]
                p.squash = sway % 2 == 0 ? 2 : 0
            }
        }

        // Pixel alignment.
        p.presence = (p.presence * 40).rounded() / 40
        p.press = (p.press * 20).rounded() / 20
        p.magX = p.magX.rounded()
        p.magY = p.magY.rounded()
        p.readX = (p.readX * 24).rounded() / 24
        p.pageTurn = p.pageTurn.map { ($0 * 30).rounded() / 30 }
        p.confetti = p.confetti.map { ($0 * 30).rounded() / 30 }
        return p
    }

    private mutating func updateReading(_ p: inout Pose, input: DirectorInput, t: Double, dt: Double, x: inout Double, y: inout Double) {
        guard input.props else { x = 0; y = 3; return }
        if input.reduceMotion { p.readLine = 0; p.readX = 0.5; x = -2; y = 2.5; return }
        if prop != .book || presence < 1 {
            // Orient, reach and open: the eyes follow the cover's edge.
            let o = prop == .book ? presence : 0
            x = o < 0.35 ? 0 : 4 - 8 * (o - 0.35) / 0.65
            y = 3
            lineStart = t
            return
        }
        // Resting arms and the hand that turns the page.
        if var u = turn {
            u += dt / Self.turnDuration
            if u >= 1 {
                turn = nil
                pagesTurned += 1
                startLine(0, at: t + 0.12)
            } else {
                turn = u
                p.pageTurn = u
                p.readLine = -1
                x = 4 * cos(.pi * u)
                y = 3 - 2 * sin(.pi * u)
                return
            }
        }
        var elapsed = max(0, t - lineStart)
        if elapsed >= lineDuration + Self.lineHold + Self.saccade {
            if readLine >= 5 {
                turn = 0
                p.pageTurn = 0
                p.readLine = -1
                x = 4; y = 3
                return
            }
            startLine(readLine + 1, at: t)
            elapsed = 0
        }
        var u = min(1, elapsed / lineDuration)
        if regression && u > 0.55 && u < 0.7 { u -= 0.25 }
        let left = readLine < 3
        let from = left ? -4.0 : 0.5
        var gx = from + 3.5 * u
        var gy = 2.0 + Double(readLine % 3)
        if elapsed > lineDuration + Self.lineHold {
            // Saccade back to the start of the next line.
            let s = min(1, (elapsed - lineDuration - Self.lineHold) / Self.saccade)
            let next = (readLine + 1) % 6
            let nx = next < 3 ? -4.0 : 0.5
            gx += (nx - gx) * s
            gy += (2.0 + Double(next % 3) - gy) * s
        }
        p.readLine = readLine
        p.readX = u
        x = gx
        y = gy
    }
}

public enum Gaze {
    /// Cursor direction in source pixels from screen-space offset (y pointing down), with dead zone,
    /// eight directions and angular hysteresis.
    public static func direction(dx: Double, dy: Double, previousSector: inout Int?, deadZone: Double = 10, proximity: Double = 200) -> (x: Double, y: Double) {
        let d = (dx * dx + dy * dy).squareRoot()
        if d < deadZone || d > proximity { previousSector = nil; return (0, 0) }
        let angle = atan2(dy, dx)
        let step = Double.pi / 4
        var sector = Int((angle / step).rounded())
        sector = (sector + 8) % 8
        if let prev = previousSector, prev != sector {
            var diff = angle - Double(prev) * step
            while diff > .pi { diff -= 2 * .pi }
            while diff < -.pi { diff += 2 * .pi }
            if abs(diff) < step / 2 + 0.2 { sector = prev }
        }
        previousSector = sector
        let strength = min(1, (d - deadZone) / 60)
        return (cos(Double(sector) * step) * 3.5 * max(0.5, strength), sin(Double(sector) * step) * 3 * max(0.5, strength))
    }
}
