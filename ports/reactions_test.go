package main

import (
	"testing"
	"time"
)

func TestReactions(t *testing.T) {
	p, err := NewPainter()
	if err != nil {
		t.Fatal(err)
	}
	now := time.Unix(1000, 0)
	idle := View{Scene: "idle", Since: "idle"}
	shows := func(v View, at time.Time, want string) {
		t.Helper()
		p.Frame(v, at, false, 0, 0)
		if p.shown != want {
			t.Errorf("shown %q, want %q", p.shown, want)
		}
	}
	for i, x := range []int{0, 30, 0, 30, 0, 30} {
		p.Pointer(x, true, now.Add(time.Duration(i)*200*time.Millisecond))
	}
	shows(idle, now.Add(1100*time.Millisecond), "pet")
	now = now.Add(10 * time.Second)
	if p.Click(now) != 1 || p.Click(now.Add(100*time.Millisecond)) != 2 {
		t.Error("click streak")
	}
	shows(idle, now.Add(200*time.Millisecond), "greet")
	for i := 2; i < 5; i++ {
		p.Click(now.Add(time.Duration(i) * 100 * time.Millisecond))
	}
	shows(idle, now.Add(time.Second), "annoyed")
	now = now.Add(20 * time.Second)
	p.PickUp(600)
	p.PutDown(100, now)
	shows(idle, now, "fall")
	now = now.Add(20 * time.Second)
	shows(View{Scene: "sleep", Since: "sleep"}, now, "sleep")
	shows(idle, now.Add(time.Second), "wake")
	long := View{Scene: "write", Since: "write", Long: true}
	shows(long, now.Add(10*time.Second), "coffee")
	shows(long, now.Add(20*time.Second), "write")
	work := View{Scene: "thinking", Since: "t"}
	shows(work, now.Add(30*time.Second), "thinking")
	start := now.Add(time.Minute)
	shows(idle, start, "idle")
	for i, name := range []string{"spark", "juggle", "news", "ball"} {
		shows(idle, start.Add(time.Duration(i*34+25)*time.Second), name)
	}
}

func TestNewActivities(t *testing.T) {
	for cmd, want := range map[string]string{
		"git commit -m x": "commit", "git add . && git commit -m x && git push": "push", "git -C /a/b commit": "commit",
		"npm install": "install", "pip install requests": "install", "rm -rf build": "delete", "git rm a": "delete",
		"npm test && git push": "test", "git log": "terminal", "echo git push": "terminal",
	} {
		if got := classifyCommand(cmd); got != want {
			t.Errorf("%q = %s, want %s", cmd, got, want)
		}
	}
	if classify("WebSearch", "") != "websearch" || classify("TodoWrite", "") != "todo" || classify("mcp__x__update_plan", "") != "todo" {
		t.Error("tool classes")
	}
	now := time.Now()
	s := NewStore(now)
	s.Apply(Event{Session: "s", Kind: "prompt"}, now)
	later := now.Add(11 * time.Minute)
	s.Apply(Event{Session: "s", Kind: "tool_start", Class: "push", Tool: "Bash", CallID: "1"}, later)
	if v := s.View(later); v.Scene != "push" || v.Title != "Pushing" || !v.Long {
		t.Errorf("view %+v", v)
	}
}
