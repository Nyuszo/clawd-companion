package main

// Preferences of the pet and the careful editing of Claude Code's settings file.

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// Prefs is what the settings window can change.
type Prefs struct {
	Dark    bool `json:"dark"`
	Bubble  bool `json:"bubble"`
	Topmost bool `json:"topmost"`
	Scale   int  `json:"scale"`
	Placed  bool `json:"placed"`
	X       int  `json:"x"`
	Y       int  `json:"y"`
}

func configDir() string {
	if d := os.Getenv("CLAWD_HOME"); d != "" {
		return filepath.Join(d, "clawdpet")
	}
	d, err := os.UserConfigDir()
	if err != nil {
		d = os.TempDir()
	}
	return filepath.Join(d, "clawdpet")
}

func loadPrefs() Prefs {
	p := Prefs{Dark: true, Bubble: true, Topmost: true}
	if data, err := os.ReadFile(filepath.Join(configDir(), "prefs.json")); err == nil {
		json.Unmarshal(data, &p)
	}
	if p.Scale < 0 || p.Scale > 4 {
		p.Scale = 0
	}
	return p
}

func savePrefs(p Prefs) {
	data, err := json.Marshal(p)
	if err == nil && os.MkdirAll(configDir(), 0o700) == nil {
		os.WriteFile(filepath.Join(configDir(), "prefs.json"), data, 0o600)
	}
}

func claudeSettings() string {
	if d := os.Getenv("CLAUDE_CONFIG_DIR"); d != "" {
		return filepath.Join(d, "settings.json")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".claude", "settings.json")
}

// object is a JSON object that keeps the order of its keys.
type object []member

type member struct {
	Key   string
	Value json.RawMessage
}

var errShape = errors.New("settings.json has an unexpected structure; nothing was changed")

func parseObject(data []byte) (object, error) {
	if !json.Valid(data) {
		return nil, errors.New("settings.json is not valid JSON; nothing was changed")
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	if t, err := dec.Token(); err != nil || t != json.Delim('{') {
		return nil, errShape
	}
	out := object{}
	for dec.More() {
		t, err := dec.Token()
		if err != nil {
			return nil, err
		}
		var v json.RawMessage
		if err := dec.Decode(&v); err != nil {
			return nil, err
		}
		out = append(out, member{t.(string), v})
	}
	return out, nil
}

func encode(v any) json.RawMessage {
	var b bytes.Buffer
	e := json.NewEncoder(&b)
	e.SetEscapeHTML(false)
	e.Encode(v)
	return bytes.TrimSpace(b.Bytes())
}

func (o object) bytes() json.RawMessage {
	var b bytes.Buffer
	b.WriteByte('{')
	for i, m := range o {
		if i > 0 {
			b.WriteByte(',')
		}
		b.Write(encode(m.Key))
		b.WriteByte(':')
		b.Write(m.Value)
	}
	b.WriteByte('}')
	return b.Bytes()
}

func list(items []json.RawMessage) json.RawMessage {
	parts := make([]string, len(items))
	for i, it := range items {
		parts[i] = string(it)
	}
	return json.RawMessage("[" + strings.Join(parts, ",") + "]")
}

// ours recognises a handler this program added, wherever the program lived then.
func ours(handler json.RawMessage) bool {
	var h struct {
		Command string   `json:"command"`
		Args    []string `json:"args"`
	}
	if json.Unmarshal(handler, &h) != nil || len(h.Args) != 1 || h.Args[0] != "hook" {
		return false
	}
	name := strings.ToLower(h.Command[strings.LastIndexAny(h.Command, `/\`)+1:])
	return name == "clawdpet" || name == "clawdpet.exe"
}

// without removes our handlers from the groups of one event. Foreign entries stay as they are.
func without(groups []json.RawMessage) (kept []json.RawMessage, removed bool) {
	for _, raw := range groups {
		group, err := parseObject(raw)
		if err != nil {
			kept = append(kept, raw)
			continue
		}
		touched, empty := false, false
		for i, m := range group {
			var handlers []json.RawMessage
			if m.Key != "hooks" || json.Unmarshal(m.Value, &handlers) != nil {
				continue
			}
			var rest []json.RawMessage
			for _, h := range handlers {
				if ours(h) {
					touched = true
				} else {
					rest = append(rest, h)
				}
			}
			group[i].Value, empty = list(rest), len(rest) == 0
		}
		switch {
		case !touched:
			kept = append(kept, raw)
		case !empty:
			kept = append(kept, group.bytes())
		}
		removed = removed || touched
	}
	return kept, removed
}

// editHooks returns the settings with our hooks removed and, if exe is not empty, added again.
func editHooks(data []byte, exe string) ([]byte, error) {
	if len(bytes.TrimSpace(data)) == 0 {
		data = []byte("{}")
	}
	root, err := parseObject(data)
	if err != nil {
		return nil, err
	}
	at, hooks := -1, object{}
	for i, m := range root {
		if m.Key == "hooks" {
			at = i
			if hooks, err = parseObject(m.Value); err != nil {
				return nil, errShape
			}
		}
	}
	var next object
	for _, m := range hooks {
		var groups []json.RawMessage
		if json.Unmarshal(m.Value, &groups) != nil {
			next = append(next, m)
			continue
		}
		kept, removed := without(groups)
		if !removed {
			next = append(next, m)
		} else if len(kept) > 0 {
			next = append(next, member{m.Key, list(kept)})
		}
	}
	if exe != "" {
		names := make([]string, 0, len(kinds))
		for name := range kinds {
			names = append(names, name)
		}
		sort.Strings(names)
		for _, name := range names {
			handler := map[string]any{"type": "command", "command": exe, "args": []string{"hook"}, "timeout": 2}
			if name != "SessionEnd" {
				handler["async"] = true
			}
			group := encode(map[string]any{"hooks": []any{handler}})
			found := false
			for i, m := range next {
				if m.Key == name {
					var groups []json.RawMessage
					if json.Unmarshal(m.Value, &groups) != nil {
						return nil, errShape
					}
					next[i].Value, found = list(append(groups, group)), true
				}
			}
			if !found {
				next = append(next, member{name, list([]json.RawMessage{group})})
			}
		}
	}
	switch {
	case at >= 0 && len(next) > 0:
		root[at].Value = next.bytes()
	case at >= 0:
		root = append(root[:at], root[at+1:]...)
	case len(next) > 0:
		root = append(root, member{"hooks", next.bytes()})
	}
	var out bytes.Buffer
	if err := json.Indent(&out, root.bytes(), "", "  "); err != nil {
		return nil, err
	}
	out.WriteByte('\n')
	return out.Bytes(), nil
}

// connected reports whether the settings contain one of our hooks.
func connected(path string) bool {
	data, err := os.ReadFile(path)
	if err != nil {
		return false
	}
	var s struct {
		Hooks map[string][]struct {
			Hooks []json.RawMessage `json:"hooks"`
		} `json:"hooks"`
	}
	json.Unmarshal(data, &s)
	for _, groups := range s.Hooks {
		for _, g := range groups {
			for _, h := range g.Hooks {
				if ours(h) {
					return true
				}
			}
		}
	}
	return false
}

// setHooks connects (exe given) or disconnects (exe empty). A backup is written first
// and the file is replaced in one step.
func setHooks(path, exe string) error {
	original, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	output, err := editHooks(original, exe)
	if err != nil {
		return err
	}
	if original != nil {
		backups := filepath.Join(configDir(), "backups")
		if err := os.MkdirAll(backups, 0o700); err != nil {
			return err
		}
		name := fmt.Sprintf("settings-%d.json", time.Now().UnixNano())
		if err := os.WriteFile(filepath.Join(backups, name), original, 0o600); err != nil {
			return err
		}
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp := path + ".clawdpet-tmp"
	if err := os.WriteFile(tmp, output, 0o600); err != nil {
		return err
	}
	if now, _ := os.ReadFile(path); !bytes.Equal(now, original) {
		os.Remove(tmp)
		return errors.New("settings.json changed while editing; nothing was changed, please retry")
	}
	return os.Rename(tmp, path)
}
