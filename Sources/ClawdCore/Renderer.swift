import Foundation
import CoreGraphics

public enum Theme: String, CaseIterable, Codable { case terracotta, moss, slate, plum }

struct Palette {
    var body: UInt32, light: UInt32, shade: UInt32
    static func of(_ t: Theme) -> Palette {
        switch t {
        case .terracotta: return Palette(body: 0xD97757, light: 0xE9A080, shade: 0xAA523E)
        case .moss: return Palette(body: 0x7FA36B, light: 0xA9C596, shade: 0x55754A)
        case .slate: return Palette(body: 0x7B8FA8, light: 0xA5B6CB, shade: 0x536680)
        case .plum: return Palette(body: 0xA67497, light: 0xC79DBA, shade: 0x7A4F6E)
        }
    }
}

private enum C {
    static let eye: UInt32 = 0x302321, paper: UInt32 = 0xFFF2D8, paper2: UInt32 = 0xE9CFAE, ink: UInt32 = 0x806A58
    static let laptop: UInt32 = 0x5C514B, laptopLight: UInt32 = 0x7A6C63, screen: UInt32 = 0x28292C
    static let green: UInt32 = 0xA8C9A0, blue: UInt32 = 0x92B9C9, gold: UInt32 = 0xF5CB79, red: UInt32 = 0xE68172
    static let cover: UInt32 = 0x7C3F33, coverLight: UInt32 = 0x98554A, outline: UInt32 = 0x4A2C24, folder: UInt32 = 0xC9985F
}

public struct Frame {
    public var image: CGImage
    /// Alpha of figure and props only (effects excluded), row 0 = top. Used for click-through hit tests.
    public var mask: [UInt8]
    public func isSolid(x: Int, y: Int, margin: Int = 3) -> Bool {
        let w = PetRenderer.pixelWidth, h = PetRenderer.pixelHeight
        for yy in stride(from: y - margin, through: y + margin, by: max(1, margin)) {
            for xx in stride(from: x - margin, through: x + margin, by: max(1, margin)) where xx >= 0 && yy >= 0 && xx < w && yy < h {
                if mask[yy * w + xx] > 128 { return true }
            }
        }
        return false
    }
}

/// Draws the rig as separate layers on a 97 x 80 source grid at 2 bitmap pixels per source pixel.
/// The figure is strictly frontal: every body part is mirrored around the centre axis.
public struct PetRenderer {
    public static let sourceWidth = 97.0, sourceHeight = 80.0
    public static let pixelWidth = 194, pixelHeight = 160
    static let cx = 48.5, cy = 31.0

    public var theme: Theme
    public var outline: Bool
    public init(theme: Theme = .terracotta, outline: Bool = true) { self.theme = theme; self.outline = outline }

    private struct Pen {
        let ctx: CGContext
        func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
        }
        func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ hex: UInt32, _ a: CGFloat = 1) {
            guard w > 0, h > 0 else { return }
            ctx.setFillColor(color(hex, a))
            ctx.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        func poly(_ pts: [(Double, Double)], _ hex: UInt32, _ a: CGFloat = 1) {
            ctx.setFillColor(color(hex, a))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
            for p in pts.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
            ctx.closePath()
            ctx.fillPath()
        }
        func ellipse(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ hex: UInt32, _ a: CGFloat = 1) {
            ctx.setFillColor(color(hex, a))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        }
        func line(_ pts: [(Double, Double)], _ hex: UInt32, _ width: Double = 1, _ a: CGFloat = 1) {
            ctx.setStrokeColor(color(hex, a))
            ctx.setLineWidth(width)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
            for p in pts.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
            ctx.strokePath()
        }
        /// 3x5 pixel glyphs for the few symbols the effects need.
        func glyph(_ ch: Character, _ x: Double, _ y: Double, _ s: Double, _ hex: UInt32) {
            let font: [Character: [Int]] = [
                "0": [7, 5, 5, 5, 7], "1": [2, 6, 2, 2, 7], "2": [7, 1, 7, 4, 7], "3": [7, 1, 7, 1, 7], "4": [5, 5, 7, 1, 1],
                "5": [7, 4, 7, 1, 7], "6": [7, 4, 7, 5, 7], "7": [7, 1, 2, 2, 2], "8": [7, 5, 7, 5, 7], "9": [7, 5, 7, 1, 7],
                "+": [0, 2, 7, 2, 0], "!": [2, 2, 2, 0, 2], "?": [7, 1, 2, 0, 2], "Z": [7, 1, 2, 4, 7],
            ]
            for (row, bits) in (font[ch] ?? []).enumerated() {
                for col in 0..<3 where bits & (4 >> col) != 0 { rect(x + Double(col) * s, y + Double(row) * s, s, s, hex) }
            }
        }
    }

    public func render(_ pose: Pose) -> Frame? {
        let w = Self.pixelWidth, h = Self.pixelHeight
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setShouldAntialias(false)
        ctx.interpolationQuality = .none
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 2, y: -2)
        let pen = Pen(ctx: ctx)

        drawFigure(pen, pose)
        drawProp(pen, pose)
        if outline, let data = ctx.data { addOutline(data.bindMemory(to: UInt8.self, capacity: w * h * 4), w, h) }
        var mask = [UInt8](repeating: 0, count: w * h)
        if let data = ctx.data {
            let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
            for i in 0..<(w * h) { mask[i] = bytes[i * 4 + 3] }
        }
        // The ground shadow goes underneath what is already drawn.
        ctx.setBlendMode(.destinationOver)
        drawShadow(pen, pose)
        ctx.setBlendMode(.normal)
        drawEffects(pen, pose)
        guard let image = ctx.makeImage() else { return nil }
        return Frame(image: image, mask: mask)
    }

    /// Near-black contour, one source pixel wide, so the figure stands out on any wallpaper.
    private func addOutline(_ px: UnsafeMutablePointer<UInt8>, _ w: Int, _ h: Int) {
        var solid = [Bool](repeating: false, count: w * h)
        for i in 0..<(w * h) { solid[i] = px[i * 4 + 3] > 128 }
        for y in 0..<h {
            for x in 0..<w where !solid[y * w + x] {
                var touching = false
                search: for dy in -2...2 {
                    for dx in -2...2 where abs(dx) + abs(dy) < 4 {
                        let xx = x + dx, yy = y + dy
                        if xx >= 0, yy >= 0, xx < w, yy < h, solid[yy * w + xx] { touching = true; break search }
                    }
                }
                if touching {
                    let i = (y * w + x) * 4
                    px[i] = 14; px[i + 1] = 10; px[i + 2] = 9; px[i + 3] = 255
                }
            }
        }
    }

    private func drawShadow(_ pen: Pen, _ p: Pose) {
        // Fixed to the ground; only shrinks while the figure is in the air.
        let shrink = max(0, -p.bodyDY)
        pen.ellipse(Self.cx - 21 + shrink, 54, 42 - shrink * 2, 4, 0x000000, 0.22)
    }

    private func drawFigure(_ pen: Pen, _ p: Pose) {
        let c = Palette.of(theme)
        let cx = Self.cx, y = Self.cy + p.bodyDY

        // Legs: four, evenly spaced and mirrored.
        for (i, dx) in [-16.0, -6, 6, 16].enumerated() {
            let len = 11 + p.feet[i]
            let x = cx + dx - 3.5
            pen.rect(x, y + 13, 7, len, c.body)
            pen.rect(x, y + 13 + len - 2, 7, 2, c.shade)
        }

        // Arms: separate layers.
        for (side, offset) in [(-1.0, p.leftArm), (1.0, p.rightArm)] {
            if reaching(p) { continue }
            if p.cheer || (side > 0 && p.wave != nil) {
                raisedArm(pen, side: side, y: y, tilt: p.wave ?? 0)
                continue
            }
            if side > 0 && p.chin && p.prop == .none { continue }
            let ay = y - 3 + offset
            func mirrored(_ from: Double, _ to: Double, _ yy: Double, _ hh: Double, _ col: UInt32) {
                let x = side < 0 ? cx - to : cx + from
                pen.rect(x, yy, to - from, hh, col)
            }
            mirrored(23.5, 27.5, ay, 9, c.body)
            mirrored(27.5, 30.5, ay + 4, 6, c.body)
            mirrored(23.5, 27.5, ay + 8, 2, c.shade)
            mirrored(27.5, 30.5, ay + 9, 2, c.shade)
            mirrored(23.5, 27.5, ay, 1, c.light)
        }

        // Body: stepped symmetrical corners, 47 x 36 source pixels.
        // Squash widens and lowers the body, stretch does the opposite; the feet stay put.
        let q = p.squash
        func slab(_ half: Double, _ top: Double, _ bottom: Double, _ col: UInt32) {
            pen.rect(cx - half - q, y + top + q, (half + q) * 2, bottom - top - q, col)
        }
        slab(17.5, -18, 18, c.shade)
        slab(21.5, -16, 16, c.shade)
        slab(23.5, -12, 12, c.shade)
        slab(17.5, -18, 16, c.body)
        slab(21.5, -16, 14, c.body)
        slab(23.5, -12, 10, c.body)
        pen.rect(cx - 16.5, y - 17 + q, 33, 1.5, c.light)
        pen.rect(cx - 19.5, y - 15.5 + q, 2.5, 1.5, c.light)
        pen.rect(cx + 17, y - 15.5 + q, 2.5, 1.5, c.light)
        pen.rect(cx - 19.5, y + 6, 4, 2, c.light)
        pen.rect(cx + 15.5, y + 6, 4, 2, c.light)

        // Eyes with an independent eyelid.
        for dx in [-10.0, 10.0] {
            let ex = cx + dx + p.eyeX
            let ey = y - 9 + p.eyeY + p.squash
            if p.eyes == .happy {
                pen.rect(ex - 3, ey + 2, 6, 2, C.eye)
                pen.rect(ex - 3, ey + 4, 2, 3, C.eye)
                pen.rect(ex + 1, ey + 4, 2, 3, C.eye)
            } else if p.eyes == .cross {
                pen.line([(ex - 3, ey + 1), (ex + 3, ey + 7)], C.eye, 2)
                pen.line([(ex + 3, ey + 1), (ex - 3, ey + 7)], C.eye, 2)
            } else if p.eyes == .dizzy {
                // A small spiral that turns; the two eyes turn against each other.
                let turn = (p.stars ?? 0) % 4
                let way = dx < 0 ? turn : (4 - turn) % 4
                let spiral = ["1111111", "0000001", "1111101", "1000101", "1011101", "1000001", "1111111"]
                for (row, line) in spiral.enumerated() {
                    for (column, mark) in line.enumerated() where mark == "1" {
                        var (a, b) = (Double(column - 3), Double(row - 3))
                        for _ in 0..<way { (a, b) = (-b, a) }
                        pen.rect(ex + a - 0.5, ey + 4 + b - 0.5, 1, 1, C.eye)
                    }
                }
            } else if p.lid >= 1 {
                pen.rect(ex - 3, ey + 5, 6, 1.5, C.eye)
            } else {
                let cut = (8 * p.lid).rounded()
                pen.rect(ex - 2.5, ey + cut, 5, 8 - cut, C.eye)
            }
        }

        if let lit = p.buttons { drawButtons(pen, p, lit: lit) }

        // Thinking: one paw rests under the face and taps now and then.
        if p.chin && p.prop == .none {
            paw(pen, x: cx + 11, y: y + 7 - Double(p.chinTap))
        }
    }

    // MARK: - Props (centred in front of the body)

    /// True while both paws are busy holding or operating something.
    private func reaching(_ p: Pose) -> Bool {
        p.presence > 0 && [.book, .sheet, .twoSheets, .laptop, .blocks, .stack, .stamp, .parcels, .clipboard, .coffee].contains(p.prop)
    }

    /// Raised arm: one stubby nub with a rounded paw on top.
    private func raisedArm(_ pen: Pen, side: Double, y: Double, tilt: Int) {
        let c = Palette.of(theme)
        let cx = Self.cx
        let out = Double(tilt) * 2
        func m(_ from: Double, _ w: Double, _ yy: Double, _ h: Double, _ col: UInt32) {
            pen.rect(side < 0 ? cx - from - w : cx + from, yy, w, h, col)
        }
        m(22, 7, y - 6, 8, c.body)
        m(24 + out / 2, 6, y - 11, 7, c.body)
        paw(pen, x: cx + side * (28 + out), y: y - 13)
    }

    /// The only hand shape: a soft rounded paw, the same everywhere. `x`, `y` is its centre.
    private func paw(_ pen: Pen, x: Double, y: Double, squash: Double = 0) {
        let c = Palette.of(theme)
        let w = 10 + squash, h = 8 - squash
        let left = x - w / 2, top = y - h / 2 + squash / 2
        pen.rect(left + 1, top - 1, w - 2, h + 2, C.outline)
        pen.rect(left - 1, top + 1, w + 2, h - 2, C.outline)
        pen.rect(left, top, w, h, C.outline)
        pen.rect(left + 1, top, w - 2, h, c.body)
        pen.rect(left, top + 1, w, h - 2, c.body)
        pen.rect(left + 2, top, w - 4, 1, c.light)
        pen.rect(left + 1, top + h - 1.5, w - 2, 1.5, c.shade)
    }

    /// A paw that travels from the side of the body to its target as the item comes up.
    private func reachingPaw(_ pen: Pen, _ p: Pose, side: Double, x: Double, y: Double, squash: Double = 0) {
        let t = min(1, p.presence / 0.55)
        let k = t * t * (3 - 2 * t)
        let fromX = Self.cx + side * 26, fromY = Self.cy + p.bodyDY + 3
        // The small arc keeps the movement from looking like a slide.
        paw(pen, x: fromX + (x - fromX) * k, y: fromY + (y - fromY) * k - sin(.pi * k) * 3, squash: squash)
    }

    private func drawProp(_ pen: Pen, _ p: Pose) {
        guard p.prop != .none, p.presence > 0 else { return }
        switch p.prop {
        case .book: drawBook(pen, p)
        case .sheet: drawSheet(pen, p, x: Self.cx - 13, y: 43, active: p.readLine, scroll: p.tick); sheetHands(pen, p, half: 13)
        case .twoSheets:
            drawSheet(pen, p, x: Self.cx - 25, y: 44, active: p.eyeX < 0 ? p.readLine : -1, scroll: 0)
            drawSheet(pen, p, x: Self.cx + 1, y: 44, active: p.eyeX > 0 ? p.readLine : -1, scroll: 1)
            sheetHands(pen, p, half: 25)
        case .laptop: drawLaptop(pen, p)
        case .magnifier: drawSearch(pen, p)
        case .blocks: drawBlocks(pen, p)
        case .packets: drawPackets(pen, p)
        case .stack: drawStack(pen, p)
        case .stamp: drawStamp(pen, p)
        case .rocket: drawRocket(pen, p)
        case .parcels: drawParcels(pen, p)
        case .bin: drawBin(pen, p)
        case .telescope: drawTelescope(pen, p)
        case .clipboard: drawClipboard(pen, p)
        case .coffee: drawCoffee(pen, p)
        case .none: break
        }
    }

    private func sheetHands(_ pen: Pen, _ p: Pose, half: Double) {
        let y = 60 + (1 - p.presence) * 10
        for side in [-1.0, 1.0] { reachingPaw(pen, p, side: side, x: Self.cx + side * half, y: y) }
    }

    private func drawBook(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        // First the closed book is brought up, then the cover swings around the spine.
        let reach = min(1, p.presence / 0.35)
        let raw = max(0, (p.presence - 0.35) / 0.65)
        let o = raw * raw * (3 - 2 * raw)
        let top = 47 + (1 - reach) * 9
        let hinge = cx - 9 * (1 - o)
        let wide = 19.0, h = 20.0

        if o <= 0 {
            // Closed.
            pen.rect(cx - 10, top - 3, 20, h + 3, C.outline)
            pen.rect(cx - 9, top - 2, 18, h, C.cover)
            pen.rect(cx - 9, top - 2, 3, h, C.coverLight)
            pen.rect(cx + 7.5, top - 1, 1.5, h - 2, C.paper2)
            pen.rect(cx - 2, top + 5, 7, 1.5, C.gold)
            pen.rect(cx - 2, top + 8, 5, 1, C.gold)
            reachingPaw(pen, p, side: -1, x: cx - 10, y: top + 11)
            reachingPaw(pen, p, side: 1, x: cx + 10, y: top + 11)
            return
        }

        let dip = 4 * o           // outer corners rise as the book lies open
        let w = 18 + (wide - 18) * o
        // Right half: the back cover with the first page.
        pen.poly([(hinge, top - 1), (hinge + w + 1.5, top - dip - 2), (hinge + w + 1.5, top - dip + h), (hinge, top + h + 2)], C.cover)
        pen.poly([(hinge, top), (hinge + w, top - dip - 1), (hinge + w, top - dip + h - 2), (hinge, top + h)], C.paper2)
        pageLines(pen, p, hinge: hinge, w: w, top: top, dip: dip, side: 1, visible: o > 0.3)

        // Left half: the cover rotating from the right side over to the left.
        let angle = Double.pi * o
        let tip = hinge + w * cos(angle)
        let lift = 7 * sin(angle)
        if abs(tip - hinge) < 1 {
            pen.rect(hinge - 1, top - 8, 2, h + 8, C.coverLight)
        } else if tip > hinge {
            pen.poly([(hinge, top - 1), (tip, top - dip - 2 - lift), (tip, top - dip + h - lift), (hinge, top + h + 2)], C.cover)
            pen.line([(hinge + 2, top + 5), (tip - 2, top + 5 - dip - lift)], C.gold, 1.5)
        } else {
            pen.poly([(hinge, top - 1), (tip - 1.5, top - dip - 2 - lift), (tip - 1.5, top - dip + h - lift), (hinge, top + h + 2)], C.cover)
            pen.poly([(hinge, top), (tip, top - dip - 1 - lift), (tip, top - dip + h - 2 - lift), (hinge, top + h)], C.paper)
            pageLines(pen, p, hinge: hinge, w: hinge - tip, top: top, dip: dip + lift, side: -1, visible: o > 0.85)
        }
        pen.line([(hinge, top), (hinge, top + h)], C.ink, 1, 0.7)

        // Turning page: fixed spine, curved free edge.
        if let u = p.pageTurn {
            let k = cos(.pi * u)
            let up = 9 * sin(.pi * u)
            let bounce = u > 0.9 ? -1.0 : 0
            let tx = hinge + w * k
            let ty = top - dip - 1 - up + bounce
            let mid = hinge + w * k * 0.55
            let curl = 3 * sin(.pi * u)
            let shape = [(hinge, top), (mid, top - dip * 0.55 - up * 0.8 - curl), (tx, ty), (tx, ty + h - 1), (mid, top + h - dip * 0.55 - up * 0.8 - curl), (hinge, top + h)]
            pen.poly(shape.map { ($0.0 + 1, $0.1 + 1.5) }, C.ink, 0.25)
            pen.poly(shape, u < 0.5 ? C.paper : C.paper2)
            pen.line([shape[0], shape[1], shape[2], shape[3]], C.ink, 0.5, 0.8)
            if abs(k) > 0.4 {
                for i in 0..<3 {
                    let yy = top + 4 + Double(i) * 4.5
                    pen.line([(hinge + w * k * 0.2, yy - dip * 0.2 - up * 0.3), (hinge + w * k * 0.75, yy - dip * 0.75 - up * 0.85)], C.ink, 1, 0.5)
                }
            }
        }

        // Paws hold the lower outer corners; the right one follows the page while it turns.
        let left = hinge - w * o
        let holdY = top + 13 - dip * 0.5
        reachingPaw(pen, p, side: -1, x: o > 0.9 ? left + 1 : min(tip, hinge) + 1, y: holdY)
        var rightX = hinge + w - 1, rightY = holdY
        if let u = p.pageTurn, u < 0.6 {
            let lift = sin(.pi * u / 0.6)
            rightX -= lift * 9
            rightY -= lift * 13
        }
        reachingPaw(pen, p, side: 1, x: rightX, y: rightY)
    }

    private func pageLines(_ pen: Pen, _ p: Pose, hinge: Double, w: Double, top: Double, dip: Double, side: Double, visible: Bool) {
        guard visible, w > 8 else { return }
        let lengths = side < 0 ? [1.0, 0.82, 0.93] : [0.9, 1.0, 0.72]
        for i in 0..<3 {
            let yy = top + 4 + Double(i) * 4.5
            // Reading order runs outer→spine on the left page and spine→outer on the right page.
            let inner = hinge + side * 2.5
            let outer = hinge + side * (2.5 + (w - 5) * lengths[i])
            let start = side < 0 ? outer : inner
            let end = side < 0 ? inner : outer
            func y(_ x: Double) -> Double { yy - dip * abs(x - hinge) / w }
            let third = (end - start) / 3
            for s in 0..<3 {
                let a = start + third * Double(s)
                let b = a + third - side * 0 - (third > 0 ? 1 : -1)
                pen.line([(a, y(a)), (b, y(b))], C.ink, 1, 0.85)
            }
            let current = (side < 0 ? 0 : 3) + i
            if p.readLine == current {
                let m = start + (end - start - 4) * p.readX
                pen.line([(m, y(m) + 1.5), (m + 4, y(m + 4) + 1.5)], C.gold, 1.5)
            }
        }
    }

    private func drawSheet(_ pen: Pen, _ p: Pose, x: Double, y: Double, active: Int, scroll: Int) {
        let yy = y + (1 - p.presence) * 16
        pen.rect(x - 1, yy - 1, 26, 29, C.outline)
        pen.rect(x, yy, 24, 27, C.paper)
        pen.poly([(x + 18, yy), (x + 24, yy + 6), (x + 18, yy + 6)], C.paper2)
        for k in 0..<4 {
            let n = (k + scroll) % 5
            let indent = Double(n % 3) * 2
            let len = [14.0, 11, 16, 9, 13][n] - indent
            pen.rect(x + 3 + indent, yy + 8 + Double(k) * 4.5, len, 1.5, k == active ? C.blue : C.ink)
        }
    }

    /// Seen from the front, so the lid's back faces the viewer and the pet looks at the screen behind it.
    private func drawLaptop(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let rise = p.presence
        let base = 66.0 + (1 - min(1, rise * 2)) * 6
        let height = (2 + 20 * max(0, rise - 0.15) / 0.85).rounded()
        let top = base - height
        pen.rect(cx - 19, top - 1, 38, height + 1, C.outline)
        pen.rect(cx - 20, top, 40, height, C.outline)
        pen.rect(cx - 19, top, 38, height, C.laptop)
        pen.rect(cx - 18, top + 1, 36, 1, C.laptopLight)
        if height > 14 { lidSymbol(pen, p, top: top + height / 2 - 5) }
        // Flat base in front of the lid.
        pen.rect(cx - 25, base - 0.5, 50, 6, C.outline)
        pen.rect(cx - 24, base, 48, 3, C.laptopLight)
        pen.rect(cx - 24, base + 3, 48, 1.5, C.laptop)
        pen.rect(cx - 5, base, 10, 1, C.laptop)
        for (side, down) in [(-1.0, p.leftKey), (1.0, p.rightKey)] {
            let x = cx + side * 25
            reachingPaw(pen, p, side: side, x: x, y: base - 5 + down * 4, squash: down * 2)
            if down > 0 && rise >= 1 {
                // Two little sparks where the paw hits the keys.
                pen.rect(x + side * 8, base - 3, 2, 2, C.gold)
                pen.rect(x + side * 6, base - 7, 2, 2, C.paper)
            }
        }
    }

    /// Small glowing sign on the lid that tells the kind of work apart.
    private func lidSymbol(_ pen: Pen, _ p: Pose, top: Double) {
        let cx = Self.cx
        switch p.screen {
        case .code:
            // Three short lines that fill up while typing.
            let step = p.tick % 12
            for k in 0..<3 {
                let full = [14.0, 10, 12][k]
                let len = min(full, max(0, Double(step - k * 3) + 1) * full / 3)
                pen.rect(cx - 7, top + 1 + Double(k) * 4, len, 2, k == 1 ? C.gold : C.blue)
            }
        case .terminal:
            pen.line([(cx - 8, top + 1), (cx - 3, top + 5), (cx - 8, top + 9)], C.green, 2)
            if p.cursorOn { pen.rect(cx, top + 8, 8, 2, C.green) }
        case .test:
            // Indeterminate bar, deliberately not a percentage.
            let travel = Double(p.tick % 40) / 40
            let pos = travel < 0.5 ? travel * 2 : 2 - travel * 2
            pen.line([(cx - 4, top + 1), (cx - 1, top + 4), (cx + 5, top - 1)], C.green, 2)
            pen.rect(cx - 10, top + 7, 20, 3, C.screen)
            pen.rect(cx - 10 + pos * 13, top + 7, 7, 3, C.green)
        case .browser:
            pen.ellipse(cx - 6, top - 1, 12, 12, C.blue)
            pen.rect(cx - 6, top + 4.5, 12, 1, C.paper)
            let spin = [0.0, 2, 4, 2][p.tick % 4]
            pen.rect(cx - spin - 0.5, top - 1, 1, 12, C.paper)
            pen.rect(cx + spin - 0.5, top - 1, 1, 12, C.paper)
        }
    }

    private func drawSearch(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let lift = (1 - p.presence) * 14
        // Folder
        let fy = 55 + lift
        pen.rect(cx - 21, fy - 3, 16, 4, C.folder)
        pen.rect(cx - 22, fy, 44, 17, C.outline)
        pen.rect(cx - 21, fy + 1, 42, 15, C.folder)
        pen.rect(cx - 17, fy + 3, 34, 3, C.paper)
        pen.rect(cx - 21, fy + 6, 42, 10, C.folder)
        pen.rect(cx - 21, fy + 6, 42, 1.5, C.paper2)
        // Magnifier
        let mx = cx + p.magX, my = 56 + p.magY + lift
        pen.line([(mx + 5, my + 5), (mx + 13, my + 13)], C.outline, 5)
        pen.line([(mx + 5, my + 5), (mx + 12, my + 12)], C.paper2, 3)
        pen.ellipse(mx - 9, my - 9, 18, 18, C.outline)
        pen.ellipse(mx - 8, my - 8, 16, 16, C.paper)
        pen.ellipse(mx - 6, my - 6, 12, 12, C.blue, 0.92)
        pen.rect(mx - 4, my - 3, 2, 4, C.paper)
        paw(pen, x: mx + 12.5, y: my + 12.5)
    }

    private func drawBlocks(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let lift = (1 - p.presence) * 14
        pen.rect(cx - 24, 70 + lift, 48, 2, C.laptopLight)
        let slots: [(Double, Double, UInt32)] = [(-18, 61, C.paper2), (-6, 61, C.blue), (6, 61, C.paper2), (-12, 52, C.gold), (0, 52, C.green)]
        for (i, s) in slots.enumerated() where i <= p.tick {
            let drop = i == p.tick ? -2.0 : 0
            pen.rect(cx + s.0, s.1 + lift + drop, 12, 9, C.outline)
            pen.rect(cx + s.0 + 1, s.1 + 1 + lift + drop, 10, 7, s.2)
            pen.rect(cx + s.0 + 3, s.1 - 1 + lift + drop, 2.5, 2, s.2)
            pen.rect(cx + s.0 + 7, s.1 - 1 + lift + drop, 2.5, 2, s.2)
        }
        // The right paw sets each new block down.
        reachingPaw(pen, p, side: -1, x: cx - 23, y: 66 + lift)
        reachingPaw(pen, p, side: 1, x: cx + 23, y: 66 + lift - (p.tick % 2 == 0 ? 6 : 0))
    }

    private func drawPackets(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let a = (cx - 28, 64.0), b = (cx + 28, 64.0)
        let width = (b.0 - a.0) * p.presence
        pen.rect(a.0, a.1, width, 1.5, C.laptopLight)
        for node in [a.0, b.0] where p.presence > 0.9 || node == a.0 {
            pen.rect(node - 4, 60, 9, 9, C.outline)
            pen.rect(node - 3, 61, 7, 7, C.blue)
        }
        guard p.presence >= 1 else { return }
        for j in 0..<3 {
            let u = Double((p.tick + j * 13) % 40) / 40
            let x = a.0 + 6 + u * (width - 14)
            pen.rect(x, 62, 5, 5, j == 1 ? C.gold : C.paper)
        }
    }

    /// The two choices of a permission dialog on a card held in the left paw.
    private func drawButtons(_ pen: Pen, _ p: Pose, lit: Int) {
        let cx = Self.cx, top = Self.cy + p.bodyDY + 8
        pen.rect(cx - 22, top - 1, 44, 17, C.outline)
        pen.rect(cx - 21, top, 42, 15, C.paper2)
        for (i, fill) in [UInt32(0xFFFFFF), 0x161312].enumerated() {
            let x = cx - 19 + Double(i) * 20
            let lift = lit == i ? -1.0 : 0
            pen.rect(x - 1, top + 2 + lift, 20, 11, lit == i ? C.gold : C.ink)
            pen.rect(x, top + 3 + lift, 18, 9, fill)
            pen.rect(x + 4, top + 7 + lift, 10, 1.5, i == 0 ? C.eye : C.paper)
        }
        paw(pen, x: cx - 23, y: top + 11)
    }

    /// Both paws squeeze a pile of pages into one small block.
    private func drawStack(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let base = 70.0 + (1 - p.presence) * 10
        let height = (24 - 17 * p.press).rounded()
        let half = (17 - 7 * p.press).rounded()
        let top = base - height
        pen.rect(cx - half - 1, top - 1, half * 2 + 2, height + 2, C.outline)
        pen.rect(cx - half, top, half * 2, height, C.paper)
        // The page edges move closer together and finally become one gold block.
        let pages = 6
        for i in 1..<pages {
            let y = top + height * Double(i) / Double(pages)
            let shift = Double((i * 3) % 4) - 1.5
            pen.rect(cx - half + 1 + shift * (1 - p.press), y, half * 2 - 2, 1, C.ink)
        }
        if p.press >= 1 {
            pen.rect(cx - half, top, half * 2, height, C.gold)
            pen.rect(cx - half, top, half * 2, 1.5, C.paper)
            for side in [-1.0, 1.0] {
                pen.rect(cx + side * (half + 12), top - 2, 2, 2, C.gold)
                pen.rect(cx + side * (half + 9), top - 6, 2, 2, C.paper)
            }
        }
        for side in [-1.0, 1.0] { reachingPaw(pen, p, side: side, x: cx + side * (half - 2 + 7 * p.press), y: top - 1 + 3 * p.press, squash: p.press * 2) }
    }

    private func box(_ pen: Pen, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ hex: UInt32) {
        pen.rect(x - 1, y - 1, w + 2, h + 2, C.outline)
        pen.rect(x, y, w, h, hex)
    }

    /// A parcel gets its stamp.
    private func drawStamp(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, lift = (1 - p.presence) * 14
        let beat = p.tick % 12
        box(pen, cx - 17, 57 + lift, 34, 14, C.folder)
        pen.rect(cx - 17, 57 + lift, 34, 2, C.paper2)
        pen.rect(cx - 3, 57 + lift, 6, 14, C.paper2)
        if p.tick >= 7 {
            pen.line([(cx + 5, 65 + lift), (cx + 8, 68 + lift), (cx + 14, 61 + lift)], C.outline, 4)
            pen.line([(cx + 5, 65 + lift), (cx + 8, 68 + lift), (cx + 14, 61 + lift)], C.green, 2)
        }
        let down = beat >= 6 && beat < 8
        let y = (down ? 54.0 : 51 - Double(min(beat, 5)) * 0.5) + lift
        box(pen, cx + 6, y, 10, 3, C.laptopLight)
        box(pen, cx + 8, y - 6, 6, 5, C.red)
        reachingPaw(pen, p, side: 1, x: cx + 14, y: y - 6)
        reachingPaw(pen, p, side: -1, x: cx - 19, y: 64 + lift)
    }

    /// A little rocket takes off beside the pet.
    private func drawRocket(_ pen: Pen, _ p: Pose) {
        let u = Double(p.tick % 22) / 22
        let fly = max(0, u - 0.25) / 0.75
        let x = 85.0 + (u < 0.25 ? Double(p.tick % 2) - 0.5 : 0)
        let y = 56 - fly * fly * 48 + (1 - p.presence) * 14
        pen.rect(x - 8, 71, 16, 2, C.laptopLight)
        if u > 0.12 {
            for j in 0..<4 {
                let s = 3 + Double((p.tick + j) % 3)
                pen.ellipse(x - 10 + Double(j) * 5, 68 - Double((p.tick + j) % 2), s, s, C.paper2, CGFloat(max(0, 1 - fly)))
            }
            box(pen, x - 2, y + 15, 4, 3 + Double(p.tick % 3), C.gold)
        }
        box(pen, x - 4, y, 8, 14, C.paper)
        pen.poly([(x - 4, y), (x, y - 6), (x + 4, y)], C.red)
        pen.ellipse(x - 2.5, y + 3, 5, 5, C.blue)
        pen.poly([(x - 4, y + 9), (x - 8, y + 15), (x - 4, y + 14)], C.red)
        pen.poly([(x + 4, y + 9), (x + 8, y + 15), (x + 4, y + 14)], C.red)
    }

    /// Parcels drop in from above and are caught and stacked.
    private func drawParcels(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, lift = (1 - p.presence) * 14
        let round = p.tick / 11, u = Double(p.tick % 11) / 11
        let side = round % 2 == 0 ? -1.0 : 1
        for i in 0..<min(round % 4, 3) {
            let y = 63 - Double(i) * 8 + lift
            box(pen, cx - 8 + Double(i % 2) * 2, y, 14, 7, i == 1 ? C.paper2 : C.folder)
            pen.rect(cx - 2 + Double(i % 2) * 2, y, 2, 7, C.gold)
        }
        let x = cx + side * 31, y = 2 + min(1, u * 1.3) * 48
        if p.presence >= 1 {
            box(pen, x - 6, y, 12, 10, C.folder)
            pen.rect(x - 1, y, 2, 10, C.gold)
        }
        for s in [-1.0, 1.0] {
            reachingPaw(pen, p, side: s, x: cx + s * 27, y: s == side && u > 0.45 ? 61 : 64)
        }
    }

    /// Crumpled paper flies into the bin.
    private func drawBin(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, lift = (1 - p.presence) * 14
        let x = 81.0, top = 56 + lift
        box(pen, x - 8, top, 16, 15, C.laptopLight)
        for i in 0..<3 { pen.rect(x - 5 + Double(i) * 4, top + 3, 2, 10, C.laptop) }
        box(pen, x - 10, top - 3, 20, 2, C.paper2)
        guard p.presence >= 1 else { return }
        let u = Double(p.tick % 12) / 12
        if u < 0.25 { paw(pen, x: cx - 30, y: 46) }
        let t = max(0, u - 0.25) / 0.75
        let bx = cx - 30 + (x - cx + 30) * t
        // The throw passes below the face.
        let by = 44 + (top - 48) * t - sin(t * .pi) * 8
        if t < 0.97 {
            pen.ellipse(bx - 4, by - 4, 9, 9, C.outline)
            pen.ellipse(bx - 3, by - 3, 7, 7, C.paper)
            pen.rect(bx - 1, by - 1, 2, 2, C.paper2)
        }
    }

    /// Looking far away through a telescope.
    private func drawTelescope(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, y = Self.cy + p.bodyDY
        let swing = sin(Double(p.tick) / 9) * 3 + (1 - p.presence) * 16
        let a = (cx + 9, y - 4), b = (cx + 42, y - 18 + swing)
        pen.line([a, b], C.outline, 11)
        pen.line([a, b], C.laptopLight, 8)
        let mid = ((a.0 + b.0) / 2, (a.1 + b.1) / 2)
        pen.line([mid, b], C.blue, 11)
        pen.line([(b.0 - 3, b.1 + 1.5), b], C.paper, 12)
        paw(pen, x: mid.0 - 3, y: mid.1 + 7)
        if p.tick % 14 < 7 {
            pen.rect(87, 3, 2, 8, C.gold); pen.rect(84, 6, 8, 2, C.gold)
        } else {
            pen.rect(87, 5, 2, 4, C.paper); pen.rect(86, 6, 4, 2, C.paper)
        }
    }

    /// Ticking off a list, one line after the other.
    private func drawClipboard(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, lift = (1 - p.presence) * 16
        let top = 46 + lift
        box(pen, cx - 15, top, 30, 25, C.folder)
        pen.rect(cx - 12, top + 3, 24, 20, C.paper)
        box(pen, cx - 5, top - 2, 10, 4, C.laptopLight)
        let done = (p.tick / 8) % 5
        for i in 0..<4 {
            let y = top + 5 + Double(i) * 4.5
            pen.rect(cx - 10, y, 3, 3, C.ink)
            if i < done { pen.line([(cx - 10, y + 1), (cx - 8.5, y + 3), (cx - 5, y - 1)], C.green, 1.5) }
            pen.rect(cx - 3, y + 1, i % 2 == 0 ? 12 : 9, 1.5, C.ink)
        }
        let row = Double(min(done, 3))
        let px = cx + 12 + Double(p.tick % 3), py = top + 6 + row * 4.5
        pen.line([(px, py), (px + 6, py - 7)], C.outline, 4)
        pen.line([(px, py), (px + 6, py - 7)], C.gold, 2)
        reachingPaw(pen, p, side: 1, x: px + 7, y: py - 6)
        reachingPaw(pen, p, side: -1, x: cx - 17, y: top + 16)
    }

    /// A break: the cup goes up for a sip now and then.
    private func drawCoffee(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx, lift = (1 - p.presence) * 16
        let sip = p.readLine == 1
        let top = (sip ? 38.0 : 54) + lift
        box(pen, cx - 8, top, 16, 14, C.paper)
        box(pen, cx + 9, top + 3, 3, 7, C.paper)
        pen.rect(cx - 8, top + 4, 16, 3, C.red)
        if !sip {
            pen.rect(cx - 6, top, 12, 2, 0x5A3A28)
            for j in 0..<2 {
                let rise = Double((p.tick + j * 3) % 6)
                pen.rect(cx - 4 + Double(j) * 7 + Double((p.tick + j) % 2), top - 4 - rise, 2, 3, C.paper2, CGFloat(1 - rise / 7))
            }
        }
        reachingPaw(pen, p, side: -1, x: cx - 11, y: top + 9)
        reachingPaw(pen, p, side: 1, x: cx + 13, y: top + 9)
    }

    private func drawPlay(_ pen: Pen, _ p: Pose, _ play: IdlePlay) {
        let cx = Self.cx
        func ball(_ x: Double, _ y: Double, _ r: Double, _ hex: UInt32) {
            pen.ellipse(x - r - 1, y - r - 1, r * 2 + 2, r * 2 + 2, C.outline)
            pen.ellipse(x - r, y - r, r * 2, r * 2, hex)
            pen.rect(x - r / 2, y - r / 2, 2, 2, C.paper)
        }
        switch play {
        case .juggle:
            for j in 0..<3 {
                let u = (Double(p.playStep) / 18 + Double(j) / 3).truncatingRemainder(dividingBy: 1)
                let side = u < 0.5 ? u * 2 : 2 - u * 2
                // Up and over the head, back in front of the belly, never across the face.
                ball(cx - 30 + side * 60, 34 + sin(side * .pi) * (u < 0.5 ? -28 : 12), 3.5, [C.gold, C.blue, C.green][j])
            }
        case .news:
            box(pen, cx - 26, 40, 52, 28, C.paper)
            pen.rect(cx - 0.5, 40, 1, 28, C.ink)
            pen.rect(cx - 22, 43, 18, 4, C.ink)
            for i in 0..<4 {
                pen.rect(cx - 22, 50 + Double(i) * 4, 18 - Double((i + p.playStep / 6) % 3) * 2, 1.5, C.paper2)
                pen.rect(cx + 4, 45 + Double(i) * 5, 18 - Double((i + p.playStep / 6) % 2) * 4, 1.5, C.paper2)
            }
            paw(pen, x: cx - 26, y: 56)
            paw(pen, x: cx + 26, y: 56)
        case .ball:
            let hop = abs(sin(Double(p.playStep) * 0.5))
            ball(84, 66 - hop * 24, 6, C.red)
        }
    }

    // MARK: - Effects (click-through)

    private func drawEffects(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        if p.badge != .none {
            let color = p.badge == .error ? C.red : p.badge == .permission ? C.gold : C.paper2
            pen.ellipse(72, 3, 18, 18, C.outline)
            pen.ellipse(73, 4, 16, 16, color)
            pen.glyph(p.badge == .offline ? "?" : "!", 78, 7, 2, C.eye)
        }
        if let step = p.spark {
            // Eight rays of two lengths, turning; the long ones swap every other step.
            let x = p.sparkX, y = p.sparkY
            for ray in 0..<8 {
                let angle = Double(ray) * .pi / 4 + Double(step) * .pi / 16
                let length = (ray + step / 2) % 2 == 0 ? 8.0 : 5.0
                let end = (x + cos(angle) * length, y + sin(angle) * length)
                pen.line([(x, y), end], C.outline, 3.5)
            }
            for ray in 0..<8 {
                let angle = Double(ray) * .pi / 4 + Double(step) * .pi / 16
                let length = (ray + step / 2) % 2 == 0 ? 7.0 : 4.0
                pen.line([(x, y), (x + cos(angle) * length, y + sin(angle) * length)], Palette.of(theme).light, 1.5)
            }
            pen.rect(x - 1.5, y - 1.5, 3, 3, C.gold)
        }
        if let h = p.hearts {
            for j in 0..<3 {
                let rise = Double((h + j * 4) % 12)
                let x = [14.0, 45, 78][j] + Double((h / 3 + j) % 2) * 2, y = 14 - rise
                let a = CGFloat(1 - rise / 16)
                for (dx, dy, w) in [(0.0, 0.0, 3.0), (4, 0, 3), (0, 1, 7), (1, 3, 5), (2, 4, 3), (3, 5, 1)] {
                    pen.rect(x + dx, y + dy, w, w > 3 || dy == 1 ? 2 : 1.5, 0xF0637A, a)
                }
            }
        }
        if p.angry {
            // Frowning brows and the little cross of annoyance.
            let y = Self.cy + p.bodyDY - 11 + p.squash
            pen.line([(cx - 15 + p.eyeX, y), (cx - 6 + p.eyeX, y + 4)], C.eye, 2)
            pen.line([(cx + 15 + p.eyeX, y), (cx + 6 + p.eyeX, y + 4)], C.eye, 2)
            for (x1, y1, x2, y2) in [(76.0, 8.0, 80.0, 12.0), (88, 8, 84, 12), (76, 20, 80, 16), (88, 20, 84, 16)] {
                pen.line([(x1, y1), (x2, y2)], C.red, 2.5)
            }
        }
        if p.yawn {
            let y = Self.cy + p.bodyDY + 1
            pen.ellipse(cx - 6, y, 12, 11, C.outline)
            pen.ellipse(cx - 4, y + 4, 8, 6, C.red)
        }
        if let r = p.rub {
            for s in [-1.0, 1.0] { paw(pen, x: cx + s * 11, y: Self.cy + p.bodyDY - 5 + Double(r) * 2 * s) }
        }
        if let w = p.sweat {
            let y = 14 + Double(w) * 2
            let a = CGFloat(w > 5 ? 0.5 : 1)
            pen.poly([(76, y), (72.5, y + 6), (79.5, y + 6)], C.blue, a)
            pen.ellipse(72.5, y + 3.5, 7, 6, C.blue, a)
            pen.rect(74, y + 5, 2, 2, C.paper, a)
        }
        if let play = p.play { drawPlay(pen, p, play) }
        if let s = p.stars {
            for j in 0..<3 {
                let a = (Double(s) / 12 + Double(j) / 3) * 2 * .pi
                let x = (cx + cos(a) * 19).rounded(), y = (9 + sin(a) * 4).rounded()
                pen.rect(x - 3, y - 1, 6, 2, C.gold)
                pen.rect(x - 1, y - 3, 2, 6, C.gold)
                pen.rect(x - 1, y - 1, 2, 2, C.paper)
            }
        }
        if let d = p.dots {
            for j in 0..<3 {
                pen.ellipse(cx - 13 + Double(j) * 10, j == d ? 4 : 6, 5, 5, j == d ? C.gold : C.paper2)
            }
        }
        if let z = p.sleepZ {
            pen.glyph("Z", 72, 14 - Double(z), 1, C.paper2)
            if z > 1 { pen.glyph("Z", 78, 8 - Double(z), 1.5, C.paper2) }
        }
        if let u = p.confetti, u < 1 {
            for j in 0..<10 {
                // Confetti falls beside the figure so it never covers the face.
                let x = (j % 2 == 0 ? 3.0 : 82.0) + Double((j * 5) % 12)
                let y = 3 + Double((j * 7) % 14) + u * 24
                pen.rect(x, y, 2, 3, [C.gold, C.paper, C.blue, C.green, Palette.of(theme).light][j % 5], CGFloat(1 - u * u))
            }
        }
        if p.agents > 0 {
            let c = Palette.of(theme)
            let spots = [(11.0, 66.0), (86.0, 66.0), (11.0, 46.0)]
            for j in 0..<min(3, p.agents) {
                let (x, base) = spots[j]
                let y = base - ((p.agentBob + j) % 2 == 0 ? 0 : 1)
                pen.rect(x - 8, y - 5, 16, 12, 0x0E0A09)
                pen.rect(x - 7, y - 4, 14, 10, c.light)
                pen.rect(x - 9, y - 1, 2, 4, c.light); pen.rect(x + 7, y - 1, 2, 4, c.light)
                pen.rect(x - 4, y - 1, 2, 3, C.eye); pen.rect(x + 2, y - 1, 2, 3, C.eye)
                pen.rect(x - 5, y + 6, 3, 3, c.body); pen.rect(x + 2, y + 6, 3, 3, c.body)
            }
            if p.agents > 3 {
                var x = 74.0
                for ch in "+\(min(99, p.agents - 3))" { pen.glyph(ch, x, 40, 1.5, C.paper); x += 6 }
            }
        }
    }
}
