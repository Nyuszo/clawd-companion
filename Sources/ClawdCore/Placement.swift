import Foundation

/// Keeps the drawn figure on screen. The transparent rest of the pet window may leave it.
public enum Placement {
    /// Rows of the sprite canvas where the drawn figure starts and ends.
    public static func rows(effectAbove: Bool, propShown: Bool) -> (top: Double, bottom: Double) {
        (effectAbove ? 2 : 12, propShown ? 72 : 57)
    }

    /// `origin` is the lower left corner of the window, y grows upwards, `scale` is points per sprite pixel.
    public static func clamp(_ origin: CGPoint, window: CGSize, scale: CGFloat, area: CGRect,
                             effectAbove: Bool = false, propShown: Bool = false) -> CGPoint {
        let r = rows(effectAbove: effectAbove, propShown: propShown)
        let side = 14 * scale
        let below = window.height - CGFloat(r.bottom) * scale, above = CGFloat(r.top) * scale
        return CGPoint(x: min(max(origin.x, area.minX - side), area.maxX - window.width + side),
                       y: min(max(origin.y, area.minY - below), area.maxY - window.height + above))
    }
}
