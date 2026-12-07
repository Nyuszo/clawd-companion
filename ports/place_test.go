package main

import (
	"image"
	"testing"
)

func TestFigureReachesEveryEdge(t *testing.T) {
	p, err := NewPainter()
	if err != nil {
		t.Fatal(err)
	}
	box, screen := p.Box(), image.Rect(0, 0, 1920, 1080)
	if box.Empty() || box.Min.Y <= petY || box.Max.Y >= petY+frameH {
		t.Fatalf("box %v", box)
	}
	for _, s := range []int{1, 2, 3} {
		top := place(image.Pt(-9999, -9999), s, box, screen)
		if top.X+box.Min.X*s != 0 || top.Y+box.Min.Y*s != 0 {
			t.Errorf("scale %d: top left stops at %v", s, top)
		}
		low := place(image.Pt(9999, 9999), s, box, screen)
		if low.X+box.Max.X*s != 1920 || low.Y+box.Max.Y*s != 1080 {
			t.Errorf("scale %d: bottom right stops at %v", s, low)
		}
		if !noRoomAbove(top.Y, s, screen) || noRoomAbove(low.Y, s, screen) {
			t.Errorf("scale %d: bubble side wrong", s)
		}
	}
	for name := range p.strips {
		p.shown = name
		if name != "gaze" && name != "drag" && name != "land" && p.Box().Max.Y+2+48 > canvasH {
			t.Errorf("%s: bubble below does not fit: %v", name, p.Box())
		}
	}
}
