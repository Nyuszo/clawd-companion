package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const foreign = `{
  "model": "opus",
  "permissions": {"allow": ["Bash(ls:*)"]},
  "hooks": {
    "Stop": [{"hooks": [{"type": "command", "command": "other.sh <x> && y"}]}],
    "Custom": [{"matcher": "a", "hooks": [{"type": "command", "command": "keep.exe", "args": ["hook"]}]}]
  },
  "zeta": 1
}`

func squash(s []byte) string {
	var v any
	json.Unmarshal(s, &v)
	return string(encode(v))
}

func TestConnectKeepsForeignSettings(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("CLAWD_HOME", dir)
	path := filepath.Join(dir, "settings.json")
	os.WriteFile(path, []byte(foreign), 0o600)
	exe := `C:\Users\x\AppData\Local\Programs\ClawdCompanion\clawdpet.exe`
	for i := 0; i < 2; i++ { // connecting twice must not duplicate
		if err := setHooks(path, exe); err != nil {
			t.Fatal(err)
		}
	}
	data, _ := os.ReadFile(path)
	text := string(data)
	if !connected(path) || strings.Count(text, "clawdpet.exe") != len(kinds) {
		t.Fatalf("expected %d handlers:\n%s", len(kinds), text)
	}
	if !(strings.Index(text, `"model"`) < strings.Index(text, `"permissions"`) && strings.Index(text, `"hooks"`) < strings.Index(text, `"zeta"`)) {
		t.Error("key order changed")
	}
	if !strings.Contains(text, "other.sh <x> && y") || !strings.Contains(text, "keep.exe") {
		t.Error("foreign hook lost or rewritten")
	}
	if err := setHooks(path, ""); err != nil {
		t.Fatal(err)
	}
	data, _ = os.ReadFile(path)
	if connected(path) || squash(data) != squash([]byte(foreign)) {
		t.Errorf("disconnect did not restore:\n%s", data)
	}
	if b, _ := os.ReadDir(filepath.Join(dir, "clawdpet", "backups")); len(b) != 3 {
		t.Errorf("%d backups", len(b))
	}
}

func TestBrokenSettingsAreLeftAlone(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("CLAWD_HOME", dir)
	path := filepath.Join(dir, "settings.json")
	os.WriteFile(path, []byte("{broken"), 0o600)
	if setHooks(path, "clawdpet.exe") == nil {
		t.Error("invalid JSON accepted")
	}
	if data, _ := os.ReadFile(path); string(data) != "{broken" {
		t.Error("file was changed")
	}
	fresh := filepath.Join(dir, "new", "settings.json")
	if err := setHooks(fresh, "/opt/clawdpet"); err != nil || !connected(fresh) {
		t.Error("missing file not created", err)
	}
}

func TestCarriedAndThinking(t *testing.T) {
	p, err := NewPainter()
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	v := View{Scene: "thinking", Since: "thinking", Title: "Thinking"}
	img := p.Frame(v, now, false, 0, 0)
	img = p.Frame(v, now.Add(2*time.Second), false, 0, 0)
	dots := 0
	for y := petY + 6; y < petY+22; y++ {
		for x := petX + 60; x < petX+135; x++ {
			c := img.RGBAAt(x, y)
			if c.R > 200 && c.G > 170 && c.B < 200 {
				dots++
			}
		}
	}
	if dots < 20 {
		t.Errorf("thinking dots are covered (%d pixels)", dots)
	}
	p.Dragging = true
	a := append([]byte(nil), p.Frame(v, now.Add(3*time.Second), false, 0, 0).Pix...)
	b := p.Frame(v, now.Add(3*time.Second+250*time.Millisecond), false, 0, 0).Pix
	if string(a) == string(b) {
		t.Error("carried pet does not move")
	}
}
