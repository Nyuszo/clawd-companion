import Foundation

/// Stroking the pet: the pointer moves to and fro over it without a button.
public struct Petting {
    private var turns: [Double] = []
    private var direction = 0.0
    private var extreme: Double?
    private var until = 0.0
    public init() {}

    public mutating func pointer(x: Double, over: Bool, at t: Double) {
        guard over else { extreme = nil; direction = 0; return }
        guard let e = extreme else { extreme = x; return }
        let moved = x - e
        if direction == 0 {
            if abs(moved) > 8 { direction = moved > 0 ? 1 : -1; extreme = x }
        } else if moved * direction > 0 {
            extreme = x
        } else if abs(moved) > 8 {
            direction = -direction
            extreme = x
            turns = turns.filter { t - $0 < 1.5 } + [t]
            if turns.count >= 3 { until = t + 1.5 }
        }
    }

    public func active(at t: Double) -> Bool { t < until }
}

/// One click is a greeting, many in a row are annoying.
public struct ClickMood {
    private var clicks: [Double] = []
    private var greetUntil = 0.0
    private var annoyedUntil = 0.0
    public init() {}

    public mutating func click(at t: Double) {
        clicks = clicks.filter { t - $0 < 3 } + [t]
        greetUntil = t + 1.2
        if clicks.count >= 5 { annoyedUntil = t + 3 }
    }

    public func greeting(at t: Double) -> Bool { t < greetUntil && !annoyed(at: t) }
    public func annoyed(at t: Double) -> Bool { t < annoyedUntil }
}
