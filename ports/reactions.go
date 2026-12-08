package main

import (
	"image"
	"image/color"
	"image/draw"
	"math"
	"time"
)

const (
	fallHeight = 200 // pixels at size 1: let go this far above the start and the pet drops
	longWork   = 10 * time.Minute
)

type reactions struct {
	turns        []time.Time
	direction    int
	extreme      int
	tracking     bool
	petUntil     time.Time
	clicks       []time.Time
	greetAt      time.Time
	greetUntil   time.Time
	annoyedUntil time.Time
	liftedFrom   int
	fellAt       time.Time
	wokeAt       time.Time
	longAt       time.Time
	idleAt       time.Time
	asleep       bool
	touched      bool // the user did something: wake up
}

// Pointer takes the mouse position over the pet while no button is held.
// Moving to and fro is petting.
func (p *Painter) Pointer(x int, over bool, now time.Time) {
	r := &p.react
	if !over {
		r.tracking, r.direction = false, 0
		return
	}
	if !r.tracking {
		r.tracking, r.extreme = true, x
		return
	}
	moved := x - r.extreme
	switch {
	case r.direction == 0:
		if moved > 8 || moved < -8 {
			r.direction, r.extreme = 1, x
			if moved < 0 {
				r.direction = -1
			}
		}
	case moved*r.direction > 0:
		r.extreme = x
	case moved > 8 || moved < -8:
		r.direction, r.extreme = -r.direction, x
		r.turns = append(recent(r.turns, now, 1500*time.Millisecond), now)
		if len(r.turns) >= 3 {
			r.petUntil, r.touched = now.Add(1500*time.Millisecond), true
		}
	}
}

func recent(list []time.Time, now time.Time, age time.Duration) []time.Time {
	var out []time.Time
	for _, t := range list {
		if now.Sub(t) < age {
			out = append(out, t)
		}
	}
	return out
}

// Click greets; five in three seconds annoy. It returns how many quick clicks came in a row.
func (p *Painter) Click(now time.Time) int {
	r := &p.react
	r.clicks = append(recent(r.clicks, now, 3*time.Second), now)
	r.greetAt, r.greetUntil, r.touched = now, now.Add(1200*time.Millisecond), true
	if len(r.clicks) >= 5 {
		r.annoyedUntil = now.Add(3 * time.Second)
	}
	n := 1
	for i := len(r.clicks) - 1; i > 0 && r.clicks[i].Sub(r.clicks[i-1]) < 400*time.Millisecond; i-- {
		n++
	}
	return n
}

// PickUp and PutDown take the window's height on screen, y growing downwards.
func (p *Painter) PickUp(y int) { p.react.liftedFrom, p.react.fellAt = y, time.Time{} }

func (p *Painter) PutDown(y int, now time.Time) {
	if p.react.liftedFrom-y > fallHeight {
		p.react.fellAt = now
	}
}

// frameAt picks a frame of a strip, repeating it when it is over.
func (p *Painter) frameAt(name string, since time.Duration) (image.Image, int) {
	strip := p.strips[name]
	n := int(since.Seconds() * fps)
	if n < 0 {
		n = 0
	}
	return strip, n % (strip.Bounds().Dy() / frameH)
}

// reaction says which strip replaces the activity, if any.
func (p *Painter) reaction(v View, near bool, now time.Time) (string, time.Duration) {
	r := &p.react
	// Remember what started when.
	if r.asleep && v.Scene == "idle" {
		r.wokeAt = now
	}
	r.asleep = v.Scene == "sleep"
	if v.Scene != "idle" {
		r.idleAt, r.wokeAt = time.Time{}, time.Time{}
	} else if r.idleAt.IsZero() {
		r.idleAt = now
	}
	if !v.Long {
		r.longAt = time.Time{}
	} else if r.longAt.IsZero() {
		r.longAt = now
	}

	switch {
	case !r.fellAt.IsZero() && now.Sub(r.fellAt) < 1400*time.Millisecond:
		return "fall", now.Sub(r.fellAt)
	case now.Before(r.annoyedUntil):
		return "annoyed", r.annoyedUntil.Sub(now)
	case now.Before(r.petUntil):
		return "pet", r.petUntil.Sub(now)
	case now.Before(r.greetUntil):
		return "greet", now.Sub(r.greetAt)
	case !r.wokeAt.IsZero() && now.Sub(r.wokeAt) < 2100*time.Millisecond:
		return "wake", now.Sub(r.wokeAt)
	case !r.longAt.IsZero() && now.Sub(r.longAt)%(45*time.Second) < 6*time.Second:
		return "coffee", now.Sub(r.longAt) % (45 * time.Second)
	}
	// Every half minute something to pass the time.
	if v.Scene == "idle" && !near {
		since := now.Sub(r.idleAt)
		if in := since % (34 * time.Second); in >= 24*time.Second && in < 30*time.Second {
			return []string{"spark", "juggle", "news", "ball"}[int(since/(34*time.Second))%4], in - 24*time.Second
		}
	}
	return "", 0
}

// sweat draws the drop beside the head during long work.
func sweat(img *image.RGBA, now time.Time) {
	step := int(math.Mod(float64(now.UnixMilli())/150, 8))
	blue := image.NewUniform(color.RGBA{0x92, 0xB8, 0xCC, 255})
	x, y := petX+150, petY+28+step*4
	for i, w := range []int{2, 4, 6, 10, 14, 14, 10} {
		draw.Draw(img, image.Rect(x-w/2, y+i*2, x+w/2, y+i*2+2), blue, image.Point{}, draw.Src)
	}
}
