package main

import (
	"encoding/json"
	"image/png"
	"io"
	"net"
	"os"
	"strings"
	"testing"
	"time"
)

func hook(t *testing.T, payload string) Event {
	e, ok := Normalize([]byte(payload))
	if !ok {
		t.Fatalf("not accepted: %s", payload)
	}
	return e
}

func TestNothingPrivateLeavesTheHook(t *testing.T) {
	e := hook(t, `{"hook_event_name":"PreToolUse","session_id":"s","cwd":"/home/x/Secret Project","transcript_path":"/home/x/t.jsonl",
		"tool_name":"Bash","tool_input":{"command":"curl -H 'Authorization: SECRET123' https://x"}}`)
	e2 := hook(t, `{"hook_event_name":"PreToolUse","session_id":"s","tool_name":"Write","tool_input":{"file_path":"C:\\Users\\x\\notes.md","content":"SECRET456"}}`)
	e3 := hook(t, `{"hook_event_name":"PreToolUse","session_id":"s","tool_name":"WebFetch","tool_input":{"url":"https://u:p@example.com/a?k=SECRET789"}}`)
	e4 := hook(t, `{"hook_event_name":"UserPromptSubmit","session_id":"s","prompt":"SECRETPROMPT"}`)
	for _, ev := range []Event{e, e2, e3, e4} {
		b, _ := json.Marshal(ev)
		for _, bad := range []string{"SECRET", "/home/", "Users", "jsonl", "curl", "u:p"} {
			if strings.Contains(string(b), bad) {
				t.Errorf("leaked %q in %s", bad, b)
			}
		}
	}
	if e2.Target != "notes.md" || e3.Target != "example.com" {
		t.Errorf("targets: %q %q", e2.Target, e3.Target)
	}
	if got := safeName("/x/.ssh/config"); got != "geschuetzte Datei" {
		t.Errorf("ssh file shown as %q", got)
	}
	if _, ok := Normalize([]byte(`{"hook_event_name":"Nope","session_id":"s"}`)); ok {
		t.Error("unknown event accepted")
	}
}

func TestClassifyCommands(t *testing.T) {
	for cmd, want := range map[string]string{
		"npm test": "test", "cargo build --release": "build", "grep -r test src": "terminal",
		"CI=1 pytest -q": "test", "ls": "terminal", "make && go test ./...": "test",
	} {
		if got := classifyCommand(cmd); got != want {
			t.Errorf("%q = %s, want %s", cmd, got, want)
		}
	}
}

func TestStates(t *testing.T) {
	now := time.Now()
	s := NewStore(now)
	step := func(k, class, id, want string) {
		s.Apply(Event{Session: "s", Kind: k, Class: class, Tool: "T", CallID: id}, now)
		if got := s.View(now).Scene; got != want {
			t.Errorf("after %s: %s, want %s", k, got, want)
		}
	}
	step("prompt", "", "", "thinking")
	step("tool_start", "write", "1", "write")
	step("permission", "write", "", "permission")
	step("tool_done", "write", "1", "thinking")
	step("tool_start", "search", "2", "search")
	step("tool_failed", "search", "2", "error")
	now = now.Add(5 * time.Second)
	step("reply", "", "", "done")
	step("session_end", "", "", "idle")
	if got := s.View(now.Add(6 * time.Minute)).Scene; got != "sleep" {
		t.Errorf("quiet pet: %s", got)
	}
}

func TestEverySceneHasFrames(t *testing.T) {
	p, err := NewPainter()
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"idle", "sleep", "thinking", "read", "readCode", "write", "search", "browser",
		"terminal", "test", "build", "mcp", "agents", "permission", "error", "done"} {
		strip := p.strips[name]
		if strip == nil || strip.Bounds().Dy() != (introFrames+loopFrames)*frameH || strip.Bounds().Dx() != frameW {
			t.Errorf("bad strip %s", name)
		}
	}
	if g := p.strips["gaze"]; g == nil || g.Bounds().Dy() != 9*frameH {
		t.Error("bad gaze strip")
	}
	// optional picture for visual review
	if out := os.Getenv("PET_PREVIEW"); out != "" {
		start := time.Now()
		v := View{Scene: "write", Since: "write", Title: "Schreibt", Detail: "Edit: Einstellungen.swift"}
		p.Frame(v, start, false, 0, 0)
		f, _ := os.Create(out)
		defer f.Close()
		png.Encode(f, p.Frame(v, start.Add(2*time.Second), false, 0, 0))
	}
}

func TestHooksFileAndSocket(t *testing.T) {
	dir, err := os.MkdirTemp("/tmp", "cp") // unix socket paths must stay short
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir)
	t.Setenv("CLAWD_HOME", dir)
	events := make(chan Event, 1)
	l, err := listen(events)
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	if _, err := listen(events); err == nil {
		t.Error("second instance was allowed")
	}
	old := os.Stdin
	defer func() { os.Stdin = old }()
	r, w, _ := os.Pipe()
	os.Stdin = r
	io.WriteString(w, `{"hook_event_name":"Stop","session_id":"abc"}`)
	w.Close()
	observe()
	select {
	case e := <-events:
		if e.Kind != "reply" || e.Session != "abc" {
			t.Errorf("got %+v", e)
		}
	case <-time.After(time.Second):
		t.Error("event did not arrive")
	}
	path, err := writeHooksFile()
	if err != nil {
		t.Fatal(err)
	}
	var parsed struct {
		Hooks map[string][]any `json:"hooks"`
	}
	data, _ := os.ReadFile(path)
	if json.Unmarshal(data, &parsed) != nil || len(parsed.Hooks) != 14 {
		t.Errorf("hooks file has %d events", len(parsed.Hooks))
	}
}

// A stand-in X server checks that the client's requests are well formed.
// It is no substitute for a test on a real Linux desktop.
func TestX11Protocol(t *testing.T) {
	client, server := net.Pipe()
	seen := map[byte]int{}
	done := make(chan string, 1)
	go func() {
		defer server.Close()
		head := make([]byte, 12)
		io.ReadFull(server, head)
		io.ReadFull(server, make([]byte, pad(int(le.Uint16(head[6:])))+pad(int(le.Uint16(head[8:])))))
		body := make([]byte, 32+40)
		le.PutUint32(body[4:], 0x200000)
		le.PutUint16(body[18:], 65535)
		body[20] = 1
		le.PutUint32(body[32:], 0x123)
		le.PutUint16(body[52:], 1920)
		le.PutUint16(body[54:], 1080)
		body[70] = 24
		setup := make([]byte, 8)
		setup[0] = 1
		le.PutUint16(setup[6:], uint16(len(body)/4))
		server.Write(append(setup, body...))
		images := 0
		for {
			h := make([]byte, 4)
			if _, err := io.ReadFull(server, h); err != nil {
				done <- "closed early"
				return
			}
			n := int(le.Uint16(h[2:]))*4 - 4
			b := make([]byte, n)
			io.ReadFull(server, b)
			seen[h[0]]++
			switch h[0] {
			case 98:
				reply := make([]byte, 32)
				reply[0], reply[8], reply[9] = 1, 1, 129
				server.Write(reply)
			case 1:
				if n != 28+8 {
					done <- "bad CreateWindow length"
					return
				}
			case 72:
				w, rows := int(le.Uint16(b[8:])), int(le.Uint16(b[10:]))
				if n != 20+w*rows*4 || w != canvasW {
					done <- "bad PutImage length"
					return
				}
				if images++; images == 1 {
					// middle click ends the client
					ev := make([]byte, 32)
					ev[0], ev[1] = 4, 2
					go server.Write(ev)
				}
			}
		}
	}()
	x, err := handshake(client, []byte("MIT-MAGIC-COOKIE-1"), make([]byte, 16))
	if err != nil {
		t.Fatal(err)
	}
	if x.root != 0x123 || x.screenW != 1920 || x.depth != 24 {
		t.Fatalf("setup parsed wrong: %+v", x)
	}
	p, _ := NewPainter()
	app := &App{Painter: p, Store: NewStore(time.Now()), events: make(chan Event, 1)}
	result := make(chan error, 1)
	go func() { result <- runX11(x, app, 1) }()
	select {
	case err := <-result:
		if err != nil {
			t.Fatal(err)
		}
	case msg := <-done:
		t.Fatal(msg)
	case <-time.After(3 * time.Second):
		t.Fatal("timeout")
	}
	client.Close()
	<-done
	for _, op := range []byte{1, 8, 55, 72, 98, 129} {
		if seen[op] == 0 {
			t.Errorf("request %d never sent", op)
		}
	}
}
