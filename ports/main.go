// Command clawdpet is the Windows and Linux build of the desktop pet.
package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"time"
)

const version = "3.7.0"

// App is what a platform window needs: events in, pictures out.
type App struct {
	Painter *Painter
	Store   *Store
	events  chan Event
	buf     []byte
	Show    bool   // a second start asks for the settings window
	Restart string // program to start after this one has closed
}

// Picture drains pending events and returns premultiplied BGRA pixels.
func (a *App) Picture(scale int, near bool, gazeX, gazeY int) []byte {
	now := time.Now()
	for {
		select {
		case e := <-a.events:
			if e.Kind == "show" {
				a.Show = true
			} else {
				a.Store.Apply(e, now)
			}
			continue
		default:
		}
		break
	}
	if a.Painter.react.touched {
		a.Painter.react.touched = false
		a.Store.lastSeen = now // a touch wakes it
	}
	a.buf = toBGRA(a.Painter.Frame(a.Store.View(now), now, near, gazeX, gazeY), scale, a.buf)
	return a.buf
}

// gaze turns a cursor offset from the face into one of nine directions.
func gaze(dx, dy, scale int) (near bool, x, y int) {
	dx, dy = dx/scale, dy/scale
	if dx*dx+dy*dy > 420*420 {
		return false, 0, 0
	}
	step := func(v int) int {
		switch {
		case v > 45:
			return 1
		case v < -45:
			return -1
		}
		return 0
	}
	return true, step(dx), step(dy)
}

func dataDir() string {
	if d := os.Getenv("CLAWD_HOME"); d != "" {
		return d
	}
	if runtime.GOOS == "linux" {
		if d := os.Getenv("XDG_RUNTIME_DIR"); d != "" {
			return filepath.Join(d, "clawdpet")
		}
	}
	d, err := os.UserCacheDir()
	if err != nil {
		d = os.TempDir()
	}
	return filepath.Join(d, "clawdpet")
}

func socketPath() string { return filepath.Join(dataDir(), "pet.sock") }

// listen accepts one small JSON record per connection on a local socket.
func listen(out chan<- Event) (net.Listener, error) {
	if err := os.MkdirAll(dataDir(), 0o700); err != nil {
		return nil, err
	}
	if err := os.Chmod(dataDir(), 0o700); err != nil {
		return nil, err
	}
	path := socketPath()
	if c, err := net.DialTimeout("unix", path, 200*time.Millisecond); err == nil {
		c.Close()
		return nil, fmt.Errorf("the pet is already running")
	}
	os.Remove(path)
	l, err := net.Listen("unix", path)
	if err != nil {
		return nil, err
	}
	os.Chmod(path, 0o600)
	go func() {
		window, count := time.Now(), 0
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			if time.Since(window) > time.Second {
				window, count = time.Now(), 0
			}
			if count++; count > 200 {
				c.Close()
				continue
			}
			c.SetDeadline(time.Now().Add(100 * time.Millisecond))
			line, _ := bufio.NewReader(io.LimitReader(c, maxWire)).ReadBytes('\n')
			c.Close()
			var e Event
			if json.Unmarshal(line, &e) != nil || e.Session == "" {
				continue
			}
			e.Tool, e.Target = clean(e.Tool, 80), clean(e.Target, 60)
			select {
			case out <- e:
			default:
			}
		}
	}()
	return l, nil
}

// observe is the hook: it reads the payload, forwards the reduced record and stays silent.
func observe() {
	data, err := io.ReadAll(io.LimitReader(os.Stdin, maxHookInput+1))
	if err != nil {
		return
	}
	e, ok := Normalize(data)
	if !ok {
		return
	}
	send(e)
}

// send hands one record to the running pet.
func send(e Event) bool {
	line, err := json.Marshal(e)
	if err != nil || len(line) >= maxWire {
		return false
	}
	c, err := net.DialTimeout("unix", socketPath(), 200*time.Millisecond)
	if err != nil {
		return false
	}
	defer c.Close()
	c.SetDeadline(time.Now().Add(200 * time.Millisecond))
	_, err = c.Write(append(line, '\n'))
	return err == nil
}

func hookSettings(exe string) ([]byte, error) {
	hooks := map[string]any{}
	for name := range kinds {
		h := map[string]any{"type": "command", "command": exe, "args": []string{"hook"}, "timeout": 2}
		if name != "SessionEnd" {
			h["async"] = true
		}
		hooks[name] = []any{map[string]any{"hooks": []any{h}}}
	}
	return json.MarshalIndent(map[string]any{"hooks": hooks}, "", "  ")
}

// writeHooksFile writes a separate settings file. The user's own settings are never touched.
func writeHooksFile() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	data, err := hookSettings(exe)
	if err != nil {
		return "", err
	}
	dir, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	if d := os.Getenv("CLAWD_HOME"); d != "" {
		dir = d
	}
	dir = filepath.Join(dir, "clawdpet")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	path := filepath.Join(dir, "claude-hooks.json")
	return path, os.WriteFile(path, append(data, '\n'), 0o600)
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "hook" {
		observe()
		return
	}
	if len(os.Args) > 1 && os.Args[1] == "hooks-file" {
		path, err := writeHooksFile()
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		fmt.Printf("Written: %s\nStart Claude Code with: claude --settings %q\n", path, path)
		return
	}
	scale := flag.Int("scale", 0, "size factor 1-4 (0 = automatic)")
	light := flag.Bool("light", false, "light speech bubble")
	showVersion := flag.Bool("version", false, "print version")
	flag.Parse()
	if *showVersion {
		fmt.Println(version)
		return
	}
	if *scale < 0 || *scale > 4 {
		*scale = 0
	}
	painter, err := NewPainter()
	if err != nil {
		fail(err)
	}
	painter.Dark = !*light
	app := &App{Painter: painter, Store: NewStore(time.Now()), events: make(chan Event, 256)}
	l, err := listen(app.events)
	if err != nil {
		// Starting it again, for example from the Start menu, opens the settings of the running pet.
		if runtime.GOOS == "windows" && send(Event{Session: "ui", Kind: "show"}) {
			return
		}
		fail(err)
	}
	err = runWindow(app, *scale)
	l.Close()
	os.Remove(socketPath())
	if err != nil {
		fail(err)
	}
	if app.Restart != "" {
		exec.Command(app.Restart).Start()
	}
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, "clawdpet:", err)
	os.Exit(1)
}
