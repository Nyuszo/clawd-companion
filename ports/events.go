package main

import (
	"encoding/json"
	"net/url"
	"path"
	"strings"
	"unicode"
)

// Event is the only record that leaves the hook process.
type Event struct {
	Session string `json:"s"`
	Kind    string `json:"k"`
	Tool    string `json:"t,omitempty"`
	Class   string `json:"c,omitempty"`
	Target  string `json:"n,omitempty"`
	CallID  string `json:"id,omitempty"`
	Agent   string `json:"a,omitempty"`
}

const maxHookInput = 16 << 20
const maxWire = 4096

var kinds = map[string]string{
	"SessionStart": "session_start", "SessionEnd": "session_end", "UserPromptSubmit": "prompt",
	"PreToolUse": "tool_start", "PermissionRequest": "permission", "PermissionDenied": "denied",
	"PostToolUse": "tool_done", "PostToolUseFailure": "tool_failed", "SubagentStart": "agent_start",
	"SubagentStop": "agent_stop", "TaskCreated": "task", "TaskCompleted": "task",
	"Stop": "reply", "StopFailure": "reply_failed",
}

var sensitive = []string{
	".env", "secret", "credential", "password", "passwd", "passwort", "token", "apikey", "api_key", "api-key",
	"id_rsa", "id_ed25519", "id_ecdsa", ".pem", ".key", ".p12", ".pfx", ".keystore", ".jks", "keychain",
	".netrc", ".npmrc", ".pypirc", "cookie", "private", "wallet", "seed", "auth.json", ".kdbx",
}

// clean removes control and bidi characters and bounds the length.
func clean(s string, max int) string {
	r := []rune(strings.Map(func(r rune) rune {
		if unicode.IsControl(r) || (r >= 0x202A && r <= 0x202E) || (r >= 0x2066 && r <= 0x2069) {
			return -1
		}
		return r
	}, s))
	if len(r) > max {
		r = r[:max]
	}
	return string(r)
}

// safeName returns the file name only, or a neutral label for sensitive looking files.
func safeName(p string) string {
	p = strings.ReplaceAll(p, "\\", "/")
	if p == "" {
		return ""
	}
	base, parent := path.Base(p), strings.ToLower(path.Base(path.Dir(p)))
	if base == "/" || base == "." {
		return ""
	}
	switch parent {
	case ".ssh", ".aws", ".gnupg", "secrets", "credentials":
		return "protected file"
	}
	low := strings.ToLower(base)
	for _, s := range sensitive {
		if strings.Contains(low, s) {
			return "protected file"
		}
	}
	return clean(base, 60)
}

func classifyCommand(cmd string) string {
	if len(cmd) > 4000 {
		cmd = cmd[:4000]
	}
	result := "terminal"
	// A line often does several things; the most telling one wins.
	order := map[string]int{"terminal": 0, "build": 1, "delete": 2, "install": 3, "commit": 4, "push": 5}
	found := func(c string) {
		if order[c] > order[result] {
			result = c
		}
	}
	for _, seg := range strings.FieldsFunc(strings.ToLower(cmd), func(r rune) bool { return strings.ContainsRune(";&|\n", r) }) {
		words := strings.Fields(seg)
		for len(words) > 0 && (strings.Contains(words[0], "=") || oneOf(words[0], "env sudo time nice npx bunx")) {
			words = words[1:]
		}
		if len(words) == 0 {
			continue
		}
		program := path.Base(words[0])
		var sub []string
		if oneOf(program, "npm pnpm yarn bun cargo go swift make gradle gradlew mvn dotnet python python3 deno bundle mix rake") {
			for i := 1; i < len(words) && i <= 4 && len(sub) < 2; i++ {
				if !strings.HasPrefix(words[i], "-") {
					sub = append(sub, words[i])
				}
			}
		}
		if oneOf(program, "pytest jest vitest mocha rspec phpunit ctest playwright") {
			return "test"
		}
		for _, a := range sub {
			if a == "test" || a == "pytest" || a == "unittest" || strings.HasPrefix(a, "test:") {
				return "test"
			}
		}
		rest := words[1:]
		// "git -C folder -c a=b commit": step over git's own options.
		for program == "git" && len(rest) > 0 && strings.HasPrefix(rest[0], "-") {
			if rest[0] == "-c" && len(rest) > 1 { // lower case also stands for -C
				rest = rest[1:]
			}
			rest = rest[1:]
		}
		verb := ""
		for _, w := range rest {
			if program == "git" || !strings.HasPrefix(w, "-") {
				verb = w
				break
			}
		}
		installers := map[string]string{
			"npm": "install i ci add", "pnpm": "install i add", "yarn": "install add", "bun": "install i add",
			"pip": "install", "pip3": "install", "brew": "install upgrade", "apt": "install", "apt-get": "install",
			"cargo": "add install", "go": "get install", "bundle": "install", "gem": "install",
			"poetry": "add install", "uv": "add sync", "winget": "install", "winget.exe": "install",
		}
		if program == "git" && verb == "push" {
			found("push")
		}
		if program == "git" && verb == "commit" {
			found("commit")
		}
		if verb != "" && oneOf(verb, installers[program]) || program == "uv" && len(rest) > 1 && rest[0] == "pip" && rest[1] == "install" {
			found("install")
		}
		if oneOf(program, "rm rmdir del trash remove-item") || program == "git" && verb == "rm" {
			found("delete")
		}
		if oneOf(program, "make xcodebuild swiftc tsc webpack gradle gradlew mvn cmake ninja msbuild") {
			found("build")
		}
		for _, a := range sub {
			if a == "build" || strings.HasPrefix(a, "build:") {
				found("build")
			}
		}
	}
	return result
}

func oneOf(s, list string) bool {
	for _, w := range strings.Fields(list) {
		if s == w {
			return true
		}
	}
	return false
}

func classify(tool, command string) string {
	switch {
	case oneOf(tool, "Read NotebookRead"):
		return "read"
	case oneOf(tool, "Write Edit MultiEdit NotebookEdit"):
		return "write"
	case oneOf(tool, "Grep Glob LS ToolSearch"):
		return "search"
	case oneOf(tool, "Bash PowerShell Monitor"):
		return classifyCommand(command)
	case tool == "WebSearch":
		return "websearch"
	case tool == "WebFetch":
		return "browser"
	case oneOf(tool, "TodoWrite TaskCreate TaskUpdate TaskList TaskGet") || strings.HasSuffix(tool, "__update_plan"):
		return "todo"
	case oneOf(tool, "Agent Task Workflow SendMessage"):
		return "agents"
	case oneOf(tool, "AskUserQuestion ExitPlanMode"):
		return "question"
	case strings.HasPrefix(tool, "mcp__"):
		return "mcp"
	}
	return "unknown"
}

// Normalize reduces a Claude Code hook payload. Unknown events yield false.
func Normalize(data []byte) (Event, bool) {
	var in struct {
		Name    string `json:"hook_event_name"`
		Session string `json:"session_id"`
		Tool    string `json:"tool_name"`
		CallID  string `json:"tool_use_id"`
		Agent   string `json:"agent_id"`
		Input   struct {
			Command  any `json:"command"`
			FilePath any `json:"file_path"`
			Notebook any `json:"notebook_path"`
			URL      any `json:"url"`
		} `json:"tool_input"`
	}
	if len(data) > maxHookInput {
		return Event{}, false
	}
	// A type mismatch in an optional field must not drop the whole event.
	if err := json.Unmarshal(data, &in); err != nil {
		if _, ok := err.(*json.UnmarshalTypeError); !ok {
			return Event{}, false
		}
	}
	kind, ok := kinds[in.Name]
	if !ok || in.Session == "" || len(in.Session) > 128 {
		return Event{}, false
	}
	e := Event{Session: clean(in.Session, 128), Kind: kind, CallID: clean(in.CallID, 128), Agent: clean(in.Agent, 128)}
	if in.Tool != "" {
		str := func(v any) string { s, _ := v.(string); return s }
		e.Tool = clean(in.Tool, 80)
		e.Class = classify(in.Tool, str(in.Input.Command))
		switch {
		case e.Class == "read" || e.Class == "write":
			p := str(in.Input.FilePath)
			if p == "" {
				p = str(in.Input.Notebook)
			}
			e.Target = safeName(p)
		case in.Tool == "WebFetch":
			if u, err := url.Parse(str(in.Input.URL)); err == nil && (u.Scheme == "http" || u.Scheme == "https") {
				e.Target = clean(u.Hostname(), 60)
			}
		}
	}
	return e, true
}
