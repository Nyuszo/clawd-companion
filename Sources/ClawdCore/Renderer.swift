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
        func slab(_ half: Double, _ top: Double, _ bottom: Double, _ col: UInt32) {
            pen.rect(cx - half, y + top, half * 2, bottom - top, col)
        }
        slab(17.5, -18, 18, c.shade)
        slab(21.5, -16, 16, c.shade)
        slab(23.5, -12, 12, c.shade)
        slab(17.5, -18, 16, c.body)
        slab(21.5, -16, 14, c.body)
        slab(23.5, -12, 10, c.body)
        pen.rect(cx - 16.5, y - 17, 33, 1.5, c.light)
        pen.rect(cx - 19.5, y - 15.5, 2.5, 1.5, c.light)
        pen.rect(cx + 17, y - 15.5, 2.5, 1.5, c.light)
        pen.rect(cx - 19.5, y + 6, 4, 2, c.light)
        pen.rect(cx + 15.5, y + 6, 4, 2, c.light)

        if p.chin && p.prop == .none && !reaching(p) {
            // Thinking: the right arm bends up and a small fist rests under the face.
            let shape = [(cx + 22, y + 1), (cx + 29, y + 5), (cx + 28, y + 12), (cx + 14, y + 12), (cx + 13, y + 7), (cx + 22, y + 7)]
            pen.poly(shape, c.body)
            pen.line(shape + [shape[0]], C.outline, 1)
            pen.rect(cx + 8, y + 5, 8, 8, C.outline)
            pen.rect(cx + 9, y + 6, 6, 6, c.body)
            pen.rect(cx + 9, y + 6, 6, 1, c.light)
            for i in 1..<3 { pen.rect(cx + 9, y + 6 + Double(i) * 2, 3.5, 0.5, c.shade) }
        }

        // Eyes with an independent eyelid.
        for dx in [-10.0, 10.0] {
            let ex = cx + dx + p.eyeX
            let ey = y - 9 + p.eyeY
            if p.eyes == .happy {
                pen.rect(ex - 3, ey + 2, 6, 2, C.eye)
                pen.rect(ex - 3, ey + 4, 2, 3, C.eye)
                pen.rect(ex + 1, ey + 4, 2, 3, C.eye)
            } else if p.eyes == .cross {
                pen.line([(ex - 3, ey + 1), (ex + 3, ey + 7)], C.eye, 2)
                pen.line([(ex + 3, ey + 1), (ex - 3, ey + 7)], C.eye, 2)
            } else if p.lid >= 1 {
                pen.rect(ex - 3, ey + 5, 6, 1.5, C.eye)
            } else {
                let cut = (8 * p.lid).rounded()
                pen.rect(ex - 2.5, ey + cut, 5, 8 - cut, C.eye)
            }
        }
    }

    // MARK: - Props (centred in front of the body)

    /// True while both arms are bent forward to hold or operate something.
    private func reaching(_ p: Pose) -> Bool {
        p.presence > 0.2 && [.book, .sheet, .twoSheets, .laptop, .blocks].contains(p.prop)
    }

    private func raisedArm(_ pen: Pen, side: Double, y: Double, tilt: Int) {
        let c = Palette.of(theme)
        let cx = Self.cx
        func m(_ from: Double, _ w: Double, _ yy: Double, _ h: Double, _ col: UInt32) {
            pen.rect(side < 0 ? cx - from - w : cx + from, yy, w, h, col)
        }
        let out = Double(tilt) * 2
        m(23.5, 5, y - 8, 11, c.body)
        m(25 + out / 2, 5, y - 14, 8, c.body)
        m(25 + out, 6, y - 19, 6, c.body)
        for finger in 0..<3 { m(25 + out + Double(finger) * 2.5, 1.5, y - 21, 2.5, c.body) }
        m(23.5, 5, y + 2, 1.5, c.shade)
    }

    /// Short, stubby bent arm that sits low on the side of the body and ends at the wrist. Mirrored.
    private func arm(_ pen: Pen, side: Double, wristX: Double, wristY: Double) {
        let c = Palette.of(theme)
        let cx = Self.cx
        let top = wristY - 13
        let inner = abs(wristX - cx)
        let elbow = max(25.5, inner + 4)
        func x(_ d: Double) -> Double { cx + side * d }
        let shape = [(x(19), top), (x(elbow - 1), top + 1), (x(elbow + 0.5), top + 5), (x(elbow), wristY + 1), (x(elbow - 3), wristY + 4),
                     (x(inner - 1), wristY + 3), (x(inner), wristY - 1), (x(elbow - 5), wristY - 3), (x(19), top + 7)]
        pen.poly(shape, c.body)
        pen.line([(x(elbow), wristY + 1), (x(elbow - 3), wristY + 3), (x(inner), wristY + 3)], c.shade, 1.5)
        pen.line(shape + [shape[0]], C.outline, 1)
        pen.line([(x(20), top + 1), (x(elbow - 1.5), top + 2)], c.light, 1)
    }

    /// Typing hand seen from the front: rounded palm and three separate fingers that strike the keys.
    private func typingHand(_ pen: Pen, x: Double, y: Double, mirrored: Bool, pressed: Int) {
        let c = Palette.of(theme)
        pen.rect(x - 5, y - 1, 10, 6, C.outline)
        pen.rect(x - 4, y, 8, 4, c.body)
        pen.rect(x - 3, y, 6, 1, c.light)
        for i in 0..<3 {
            let finger = mirrored ? 2 - i : i
            let down = finger == pressed
            let fx = x - 4.5 + Double(i) * 3.25
            let len = down ? 4.0 : 2.5
            pen.rect(fx - 0.5, y + 3.5, 3.5, len + 0.5, C.outline)
            pen.rect(fx, y + 3, 2.5, len, down ? c.light : c.body)
        }
        // Thumb points inward.
        pen.rect(mirrored ? x - 6.5 : x + 4, y + 1, 2.5, 2.5, c.body)
    }

    /// Hand gripping an edge: fingers behind, thumb on top of the page.
    private func hand(_ pen: Pen, _ x: Double, _ y: Double) {
        let c = Palette.of(theme)
        pen.rect(x - 1, y - 1, 7, 8, C.outline)
        pen.rect(x, y, 5, 6, c.body)
        pen.rect(x, y, 5, 1, c.light)
        let thumbX = x + 2.5 < Self.cx ? x + 3.5 : x - 1.5
        pen.rect(thumbX, y + 1.5, 3, 2.5, c.body)
        pen.rect(x, y + 3.5, 3.5, 0.5, c.shade)
        pen.rect(x, y + 5, 5, 1, c.shade)
    }

    private func drawProp(_ pen: Pen, _ p: Pose) {
        guard p.prop != .none, p.presence > 0 else { return }
        // Arms for held items are drawn behind the item; the hands come on top.
        if reaching(p) && p.prop != .laptop {
            let half: Double = p.prop == .twoSheets ? 25 : p.prop == .blocks ? 23 : p.prop == .sheet ? 14 : 20
            for side in [-1.0, 1.0] { arm(pen, side: side, wristX: Self.cx + side * half, wristY: 58) }
        }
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
        case .none: break
        }
    }

    private func sheetHands(_ pen: Pen, _ p: Pose, half: Double) {
        let y = 58 + (1 - p.presence) * 10
        hand(pen, Self.cx - half - 3, y)
        hand(pen, Self.cx + half - 2, y)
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
            hand(pen, cx - 13, top + 10); hand(pen, cx + 8, top + 10)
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

        // Hands hold the lower outer corners; the right one lifts the page while turning.
        let left = hinge - w * o
        hand(pen, o > 0.9 ? left - 3 : min(tip, hinge) - 2, top + 10 - dip * 0.5)
        if let u = p.pageTurn, u < 0.45 {
            let reachUp = min(1, u / 0.2)
            let follow = max(0, (u - 0.2) / 0.25)
            hand(pen, hinge + w - 3 - follow * 8, top + 10 - dip * 0.5 - reachUp * 13 - follow * 3)
        } else {
            hand(pen, hinge + w - 2, top + 10 - dip * 0.5)
        }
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

    private func drawLaptop(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        let rise = p.presence
        let base = 63.0 + (1 - min(1, rise * 2)) * 6
        let height = (2 + 22 * max(0, rise - 0.15) / 0.85).rounded()
        let top = base - height
        pen.rect(cx - 23, top - 1, 46, height + 1, C.outline)
        pen.rect(cx - 22, top, 44, height, C.laptop)
        if height > 8 {
            let sy = top + 2, sh = height - 4
            pen.rect(cx - 20, sy, 40, sh, C.screen)
            let x = cx - 17
            func row(_ k: Int, _ offset: Double, _ len: Double, _ col: UInt32) {
                let ry = sy + 3 + Double(k) * 4
                if ry + 1.5 < sy + sh { pen.rect(x + offset, ry, min(len, 34 - offset), 1.5, col) }
            }
            switch p.screen {
            case .code:
                // Lines grow as the symbolic typing goes on, then scroll up.
                let typed = p.tick % 60
                let widths = [18.0, 24, 12, 21, 15, 26, 10, 19]
                let current = typed / 8
                for k in 0..<4 {
                    let line = current - 3 + k + (current < 3 ? 3 - current : 0)
                    if line > current || line < 0 { continue }
                    let full = widths[line % 8]
                    let indent = Double(line % 3) * 3
                    let len = line == current ? min(full, Double(typed % 8 + 1) * full / 8) : full
                    row(k, indent, len, line % 4 == 1 ? C.gold : C.blue)
                    if line == current && p.cursorOn { pen.rect(x + indent + len + 1, sy + 2 + Double(k) * 4, 2, 3, C.paper) }
                }
            case .terminal:
                for k in 0..<4 {
                    let n = (p.tick + k) % 7
                    pen.rect(x, sy + 3 + Double(k) * 4, 2, 1.5, C.paper2)
                    row(k, 4, [12.0, 22, 9, 18, 26, 14, 7][n], C.green)
                }
                if p.cursorOn { pen.rect(x + 4, sy + sh - 4, 3, 2.5, C.paper) }
            case .test:
                for k in 0..<3 { row(k, 0, [20.0, 13, 24][k], C.green) }
                // Indeterminate indicator, deliberately not a percentage.
                let travel = Double(p.tick % 40) / 40
                let pos = travel < 0.5 ? travel * 2 : 2 - travel * 2
                pen.rect(x, sy + sh - 4, 34, 2, C.ink)
                pen.rect(x + pos * 24, sy + sh - 4, 10, 2, C.green)
            case .browser:
                pen.rect(cx - 20, sy, 40, 4, C.paper2)
                pen.rect(cx - 18, sy + 1, 2, 2, C.red); pen.rect(cx - 15, sy + 1, 2, 2, C.gold)
                pen.rect(cx - 9, sy + 1, 24, 2, C.paper)
                let shift = Double(p.tick % 3) * 2
                pen.rect(x, sy + 7, 12, 9 - shift, C.blue)
                for k in 0..<3 {
                    let ry = sy + 8 + Double(k) * 4 - shift / 2
                    pen.rect(x + 15, ry, [18.0, 14, 17][(k + p.tick) % 3], 1.5, k == 0 ? C.paper : C.paper2)
                }
            }
        }
        // Keyboard deck.
        pen.rect(cx - 27, base - 0.5, 54, 10, C.outline)
        pen.rect(cx - 26, base, 52, 7, C.paper2)
        pen.rect(cx - 26, base + 7, 52, 1.5, C.laptopLight)
        for row in 0..<2 {
            for key in 0..<14 {
                pen.rect(cx - 23.25 + Double(key) * 3.5, base + 1.5 + Double(row) * 2.5, 1.5, 1, C.laptopLight)
            }
        }
        guard rise > 0.2 else { return }
        for (side, lift, finger) in [(-1.0, p.leftKey, p.leftFinger), (1.0, p.rightKey, p.rightFinger)] {
            let hx = cx + side * 13
            let hy = base - 0.5 - lift * 2
            arm(pen, side: side, wristX: cx + side * 17, wristY: hy)
            typingHand(pen, x: hx, y: hy, mirrored: side > 0, pressed: finger)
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
        hand(pen, mx + 9, my + 8)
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
        hand(pen, cx - 25, 62 + lift)
        hand(pen, cx + 20, 62 + lift)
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

    // MARK: - Effects (click-through)

    private func drawEffects(_ pen: Pen, _ p: Pose) {
        let cx = Self.cx
        if p.badge != .none {
            let color = p.badge == .error ? C.red : p.badge == .permission ? C.gold : C.paper2
            pen.ellipse(72, 3, 18, 18, C.outline)
            pen.ellipse(73, 4, 16, 16, color)
            pen.glyph(p.badge == .offline ? "?" : "!", 78, 7, 2, C.eye)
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
