package main

import "image"

// Box is the part of the window the pet currently draws on, without the bubble.
// Resting and carried it is the figure alone, so that it can touch every edge.
func (p *Painter) Box() image.Rectangle {
	name := p.shown
	if name == "" || name == "idle" || name == "sleep" || p.Dragging || p.strips[name] == nil {
		return p.measure("rest", "idle", 1)
	}
	return p.measure(name, name, p.strips[name].Bounds().Dy()/frameH)
}

func (p *Painter) measure(key, strip string, frames int) image.Rectangle {
	if r, ok := p.boxes[key]; ok {
		return r
	}
	var box image.Rectangle
	src := p.strips[strip]
	for y := 0; y < frames*frameH; y++ {
		for x := 0; x < frameW; x++ {
			if _, _, _, a := src.At(x, y).RGBA(); a > 0x7fff {
				px, py := petX+x, petY+y%frameH
				box = box.Union(image.Rect(px, py, px+1, py+1))
			}
		}
	}
	if p.boxes == nil {
		p.boxes = map[string]image.Rectangle{}
	}
	p.boxes[key] = box
	return box
}

// place moves a wanted window position so that box stays on screen.
// The transparent rest of the window may leave it.
func place(want image.Point, scale int, box, screen image.Rectangle) image.Point {
	return image.Pt(
		max(min(want.X, screen.Max.X-box.Max.X*scale), screen.Min.X-box.Min.X*scale),
		max(min(want.Y, screen.Max.Y-box.Max.Y*scale), screen.Min.Y-box.Min.Y*scale),
	)
}

// noRoomAbove says whether a bubble above the pet would be cut off.
func noRoomAbove(windowY, scale int, screen image.Rectangle) bool {
	return windowY+10*scale < screen.Min.Y
}
