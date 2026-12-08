package main

import (
	"testing"
	"time"
)

func TestFlingingMakesDizzy(t *testing.T) {
	for _, c := range []struct {
		step  int // pixels every 10 ms
		dizzy bool
	}{{8, false}, {50, true}} {
		p, err := NewPainter()
		if err != nil {
			t.Fatal(err)
		}
		now := time.Unix(1000, 0)
		for i := 0; i < 30; i++ {
			now = now.Add(10 * time.Millisecond)
			p.Carried(i*c.step, 0, now)
		}
		p.Frame(View{Scene: "idle", Since: "i"}, now, false, 0, 0)
		if (p.shown == "dizzy") != c.dizzy {
			t.Errorf("step %d: shown %q", c.step, p.shown)
		}
		p.Frame(View{Scene: "idle", Since: "i"}, now.Add(dizzyFor+time.Second), false, 0, 0)
		if p.shown == "dizzy" {
			t.Error("does not pass")
		}
	}
}
