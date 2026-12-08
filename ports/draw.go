package main

import (
	"embed"
	"image"
	"image/color"
	"image/draw"
	"image/png"
	"strings"
	"time"
)

//go:embed assets/*.png
var assets embed.FS

const (
	frameW, frameH   = 194, 160
	canvasW, canvasH = 300, 264                   // room below for the bubble at the top edge
	petX, petY       = (canvasW - frameW) / 2, 54 // room above for the bubble
	introFrames      = 12
	loopFrames       = 48
	fps              = 12
)

// Painter composes the pet and its speech bubble.
type Painter struct {
	strips map[string]image.Image
	Dark   bool
	scene  string
	start  time.Time

	Quiet    bool // no speech bubble
	Dragging bool
	wasHeld  bool
	heldAt   time.Time
	landedAt time.Time

	heat       float64
	carriedX   int
	carriedY   int
	carriedAt  time.Time
	dizzyUntil time.Time

	BubbleBelow bool // set when there is no room above the pet
	shown       string
	react       reactions
	boxes       map[string]image.Rectangle
}

func NewPainter() (*Painter, error) {
	p := &Painter{strips: map[string]image.Image{}, Dark: true}
	entries, err := assets.ReadDir("assets")
	if err != nil {
		return nil, err
	}
	for _, e := range entries {
		f, err := assets.Open("assets/" + e.Name())
		if err != nil {
			return nil, err
		}
		img, err := png.Decode(f)
		f.Close()
		if err != nil {
			return nil, err
		}
		p.strips[strings.TrimSuffix(e.Name(), ".png")] = img
	}
	return p, nil
}

// Frame renders one picture. gazeX/gazeY are -1, 0 or 1; near says the cursor is close.
func (p *Painter) Frame(v View, now time.Time, near bool, gazeX, gazeY int) *image.RGBA {
	if v.Since != p.scene {
		p.scene, p.start = v.Since, now
	}
	img := image.NewRGBA(image.Rect(0, 0, canvasW, canvasH))
	strip, index := p.strips[v.Scene], 0
	n := int(now.Sub(p.start).Seconds() * fps)
	switch {
	case v.Scene == "idle" && near:
		strip, index = p.strips["gaze"], (gazeY+1)*3+gazeX+1
	case n < introFrames+loopFrames:
		index = n
	case v.Scene == "done" || v.Scene == "error":
		index = introFrames + loopFrames - 1
	default:
		index = introFrames + (n-introFrames)%loopFrames
	}
	if strip == nil {
		strip, index = p.strips["idle"], 0
	}
	p.shown = v.Scene
	if name, since := p.reaction(v, near, now); name != "" {
		strip, index = p.frameAt(name, since)
		p.shown = name
	}
	// Being carried overrides every activity; letting go plays a short landing.
	if p.Dragging {
		if !p.wasHeld {
			p.wasHeld, p.heldAt = true, now
		}
		strip = p.strips["drag"]
		index = int(now.Sub(p.heldAt).Seconds()*fps) % (strip.Bounds().Dy() / frameH)
	} else {
		if p.wasHeld {
			p.wasHeld, p.landedAt = false, now
		}
		if k := int(now.Sub(p.landedAt).Seconds() * fps); k >= 0 && k < 3 {
			strip, index = p.strips["land"], k
		}
	}
	if now.Before(p.dizzyUntil) {
		strip = p.strips["dizzy"]
		index = int(now.Sub(p.start).Seconds()*fps) % (strip.Bounds().Dy() / frameH)
		if index < 0 {
			index = 0
		}
		p.shown = "dizzy"
	}
	if p.Dragging {
		p.shown = "drag"
	}
	draw.Draw(img, image.Rect(petX, petY, petX+frameW, petY+frameH), strip, image.Pt(0, index*frameH), draw.Over)
	if v.Long && !p.Dragging && !now.Before(p.dizzyUntil) {
		sweat(img, now)
	}
	if v.Title != "" && !p.Quiet && !p.Dragging {
		// Thinking dots and badges sit above the head, so the bubble moves up for them.
		edge := petY + 22
		switch v.Scene {
		case "thinking", "permission", "error", "push", "install", "websearch":
			edge = petY + 4
		}
		if p.BubbleBelow {
			edge = p.Box().Max.Y + 2
		}
		p.bubble(img, edge, p.BubbleBelow, v.Title, v.Detail)
	}
	return img
}

func (p *Painter) bubble(img *image.RGBA, edge int, below bool, title, detail string) {
	fill, text, muted := color.RGBA{0x26, 0x21, 0x20, 255}, color.RGBA{0xF4, 0xEC, 0xE2, 255}, color.RGBA{0xB3, 0xA3, 0x98, 255}
	if !p.Dark {
		fill, text, muted = color.RGBA{255, 255, 255, 255}, color.RGBA{0x2A, 0x21, 0x1D, 255}, color.RGBA{0x7D, 0x6C, 0x61, 255}
	}
	const maxChars = 23
	title, detail = fit(title, maxChars), fit(detail, maxChars)
	w := max(len(title), len(detail))*12 + 18
	h := 28
	if detail != "" {
		h = 48
	}
	x, y := (canvasW-w)/2, edge-h
	if below {
		y = edge
	}
	box := func(inset int, c color.RGBA) {
		r := image.Rect(x+inset, y+inset, x+w-inset, y+h-inset)
		draw.Draw(img, r, image.NewUniform(c), image.Point{}, draw.Src)
		// cut the corners so the box reads as rounded
		for _, pt := range []image.Point{r.Min, {r.Max.X - 2, r.Min.Y}, {r.Min.X, r.Max.Y - 2}, {r.Max.X - 2, r.Max.Y - 2}} {
			bg := color.RGBA{}
			if inset > 0 {
				bg = color.RGBA{0, 0, 0, 255}
			}
			draw.Draw(img, image.Rect(pt.X, pt.Y, pt.X+2, pt.Y+2), image.NewUniform(bg), image.Point{}, draw.Src)
		}
	}
	box(0, color.RGBA{0, 0, 0, 255})
	box(2, fill)
	write(img, x+9, y+7, title, text)
	write(img, x+9, y+27, detail, muted)
}

// fit maps text to the glyphs of the built in font and shortens it.
func fit(s string, n int) string {
	s = strings.NewReplacer("ä", "ae", "ö", "oe", "ü", "ue", "Ä", "AE", "Ö", "OE", "Ü", "UE", "ß", "ss", "é", "e", "á", "a").Replace(s)
	var b strings.Builder
	for _, r := range strings.ToUpper(s) {
		if _, ok := glyphs[r]; !ok {
			r = '?'
		}
		b.WriteRune(r)
	}
	out := b.String()
	if len(out) > n {
		out = out[:n-2] + ".."
	}
	return out
}

func write(img *image.RGBA, x, y int, s string, c color.RGBA) {
	for _, r := range s {
		rows := glyphs[r]
		for gy := 0; gy < 7; gy++ {
			for gx := 0; gx < 5; gx++ {
				if rows[gy]&(16>>gx) != 0 {
					draw.Draw(img, image.Rect(x+gx*2, y+gy*2, x+gx*2+2, y+gy*2+2), image.NewUniform(c), image.Point{}, draw.Src)
				}
			}
		}
		x += 12
	}
}

// toBGRA scales by an integer factor into premultiplied BGRA bytes.
func toBGRA(img *image.RGBA, scale int, dst []byte) []byte {
	w, h := img.Rect.Dx(), img.Rect.Dy()
	need := w * h * scale * scale * 4
	if cap(dst) < need {
		dst = make([]byte, need)
	}
	dst = dst[:need]
	stride := w * scale * 4
	for y := 0; y < h; y++ {
		row := dst[y*scale*stride : y*scale*stride+stride]
		for x := 0; x < w; x++ {
			s := img.Pix[y*img.Stride+x*4:]
			for k := 0; k < scale; k++ {
				o := (x*scale + k) * 4
				row[o], row[o+1], row[o+2], row[o+3] = s[2], s[1], s[0], s[3]
			}
		}
		for k := 1; k < scale; k++ {
			copy(dst[(y*scale+k)*stride:], row)
		}
	}
	return dst
}

// 5×7 pixel font, one byte per row.
var glyphs = map[rune][7]byte{
	' ': {0, 0, 0, 0, 0, 0, 0},
	'A': {14, 17, 17, 31, 17, 17, 17}, 'B': {30, 17, 17, 30, 17, 17, 30}, 'C': {14, 17, 16, 16, 16, 17, 14},
	'D': {30, 17, 17, 17, 17, 17, 30}, 'E': {31, 16, 16, 30, 16, 16, 31}, 'F': {31, 16, 16, 30, 16, 16, 16},
	'G': {14, 17, 16, 23, 17, 17, 15}, 'H': {17, 17, 17, 31, 17, 17, 17}, 'I': {14, 4, 4, 4, 4, 4, 14},
	'J': {7, 2, 2, 2, 2, 18, 12}, 'K': {17, 18, 20, 24, 20, 18, 17}, 'L': {16, 16, 16, 16, 16, 16, 31},
	'M': {17, 27, 21, 21, 17, 17, 17}, 'N': {17, 25, 21, 19, 17, 17, 17}, 'O': {14, 17, 17, 17, 17, 17, 14},
	'P': {30, 17, 17, 30, 16, 16, 16}, 'Q': {14, 17, 17, 17, 21, 18, 13}, 'R': {30, 17, 17, 30, 20, 18, 17},
	'S': {15, 16, 16, 14, 1, 1, 30}, 'T': {31, 4, 4, 4, 4, 4, 4}, 'U': {17, 17, 17, 17, 17, 17, 14},
	'V': {17, 17, 17, 17, 17, 10, 4}, 'W': {17, 17, 17, 21, 21, 21, 10}, 'X': {17, 17, 10, 4, 10, 17, 17},
	'Y': {17, 17, 10, 4, 4, 4, 4}, 'Z': {31, 1, 2, 4, 8, 16, 31},
	'0': {14, 17, 19, 21, 25, 17, 14}, '1': {4, 12, 4, 4, 4, 4, 14}, '2': {14, 17, 1, 2, 4, 8, 31},
	'3': {31, 2, 4, 2, 1, 17, 14}, '4': {2, 6, 10, 18, 31, 2, 2}, '5': {31, 16, 30, 1, 1, 17, 14},
	'6': {6, 8, 16, 30, 17, 17, 14}, '7': {31, 1, 2, 4, 8, 8, 8}, '8': {14, 17, 17, 14, 17, 17, 14},
	'9': {14, 17, 17, 15, 1, 2, 12},
	'.': {0, 0, 0, 0, 0, 12, 12}, ',': {0, 0, 0, 0, 12, 4, 8}, ':': {0, 12, 12, 0, 12, 12, 0},
	'-': {0, 0, 0, 31, 0, 0, 0}, '_': {0, 0, 0, 0, 0, 0, 31}, '/': {0, 1, 2, 4, 8, 16, 0},
	'(': {2, 4, 8, 8, 8, 4, 2}, ')': {8, 4, 2, 2, 2, 4, 8}, '?': {14, 17, 1, 2, 4, 0, 4}, '!': {4, 4, 4, 4, 4, 0, 4},
}
