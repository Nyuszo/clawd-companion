package main

import (
	"math"
	"time"
)

// Being flung or shaken around makes the pet dizzy for a moment. Gentle moving does not.
const (
	calmSpeed = 1200.0 // pixels per second at size 1
	tooMuch   = 600.0
	dizzyFor  = 3 * time.Second
)

// Carried takes the window position while the pet is dragged.
func (p *Painter) Carried(x, y int, now time.Time) {
	dt := now.Sub(p.carriedAt).Seconds()
	if dt > 0 && dt < 0.25 { // longer gaps mean it was picked up again
		distance := math.Hypot(float64(x-p.carriedX), float64(y-p.carriedY))
		p.heat = p.heat*math.Exp(-dt/0.8) + math.Max(0, distance-calmSpeed*dt)
		if p.heat > tooMuch {
			p.dizzyUntil = now.Add(dizzyFor)
		}
	} else if dt >= 0.25 {
		p.heat = 0
	}
	p.carriedX, p.carriedY, p.carriedAt = x, y, now
}
