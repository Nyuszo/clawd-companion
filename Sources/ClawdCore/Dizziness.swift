import Foundation

/// Being flung or shaken around makes the pet dizzy for a moment. Gentle moving does not.
public struct Dizziness {
    /// Speed in points per second that is still comfortable.
    static let calm = 1200.0
    static let tooMuch = 600.0
    public static let lasts = 3.0

    private var heat = 0.0
    private var last: (point: CGPoint, time: Double)?
    private var until = 0.0
    public init() {}

    /// Call when the pet is picked up.
    public mutating func pickUp() { last = nil }

    public mutating func carried(to point: CGPoint, at t: Double) {
        defer { last = (point, t) }
        guard let from = last, t > from.time else { return }
        let dt = t - from.time
        let distance = Double(hypot(point.x - from.point.x, point.y - from.point.y))
        heat = heat * exp(-dt / 0.8) + max(0, distance - Self.calm * dt)
        if heat > Self.tooMuch { until = t + Self.lasts }
    }

    public func active(at t: Double) -> Bool { t < until }
}
