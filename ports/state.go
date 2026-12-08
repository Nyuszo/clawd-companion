package main

import (
	"strings"
	"time"
)

type session struct {
	open      map[string]Event // running tool calls
	agents    map[string]bool
	waiting   bool
	thinking  bool
	flash     string // "done" or "error"
	flashAt   time.Time
	last      Event
	updatedAt time.Time
	turnAt    time.Time // when the running turn began
}

// Store turns events into one displayed scene. It only reflects what was received.
type Store struct {
	sessions map[string]*session
	lastSeen time.Time
}

func NewStore(now time.Time) *Store { return &Store{sessions: map[string]*session{}, lastSeen: now} }

func (s *Store) Apply(e Event, now time.Time) {
	s.lastSeen = now
	if e.Kind == "session_end" {
		delete(s.sessions, e.Session)
		return
	}
	x := s.sessions[e.Session]
	if x == nil {
		if len(s.sessions) >= 32 {
			return
		}
		x = &session{open: map[string]Event{}, agents: map[string]bool{}}
		s.sessions[e.Session] = x
	}
	x.updatedAt = now
	defer func() {
		switch {
		case !x.thinking:
			x.turnAt = time.Time{}
		case x.turnAt.IsZero() || e.Kind == "prompt":
			x.turnAt = now
		}
	}()
	key := e.CallID
	if key == "" {
		key = e.Tool
	}
	switch e.Kind {
	case "prompt":
		x.thinking, x.waiting, x.flash = true, false, ""
		x.open = map[string]Event{}
	case "tool_start":
		x.thinking, x.waiting, x.flash = true, e.Class == "question", ""
		if len(x.open) < 64 {
			x.open[key] = e
		}
		x.last = e
	case "permission":
		x.waiting, x.last = true, e
	case "tool_done", "tool_failed", "denied":
		x.waiting = false
		delete(x.open, key)
		if e.Kind == "tool_failed" {
			x.flash, x.flashAt, x.last = "error", now, e
		}
	case "agent_start":
		x.agents[e.Agent] = true
	case "agent_stop":
		delete(x.agents, e.Agent)
	case "reply", "reply_failed":
		x.thinking, x.waiting = false, false
		x.open, x.agents = map[string]Event{}, map[string]bool{}
		x.flash, x.flashAt = "done", now
		if e.Kind == "reply_failed" {
			x.flash = "error"
		}
	}
}

// View is what the pet shows: a sprite name and two lines of text.
type View struct {
	Scene, Title, Detail string
	Since                string // changes when the transition animation should restart
	Long                 bool   // the work has been going on for a long time
}

var titles = map[string]string{
	"read": "Reading", "write": "Writing", "search": "Searching", "terminal": "Running a command", "test": "Testing",
	"build": "Building", "commit": "Committing", "push": "Pushing", "install": "Installing packages",
	"delete": "Deleting files", "websearch": "Searching the web", "todo": "Updating the task list", "browser": "Browsing", "mcp": "Using a tool", "agents": "Using agents", "unknown": "Working",
}

// detail is the file or domain if there is one, otherwise the tool name.
func detail(e Event) string {
	if e.Target != "" {
		return e.Target
	}
	if strings.HasPrefix(e.Tool, "mcp__") {
		p := strings.Split(e.Tool, "__")
		return p[len(p)-1]
	}
	return e.Tool
}

func rank(scene string) int {
	switch scene {
	case "permission":
		return 5
	case "error":
		return 4
	case "idle", "sleep":
		return 0
	case "done":
		return 1
	case "thinking":
		return 2
	}
	return 3
}

func (s *Store) View(now time.Time) View {
	best := View{Scene: "idle", Since: "idle"}
	var bestAt time.Time
	for id, x := range s.sessions {
		if now.Sub(x.updatedAt) > 10*time.Minute {
			delete(s.sessions, id) // stale: nothing is claimed any more
			continue
		}
		v := View{Scene: "idle"}
		switch {
		case x.waiting:
			v = View{Scene: "permission", Title: "Needs your OK", Detail: detail(x.last)}
		case x.flash == "error" && now.Sub(x.flashAt) < 4*time.Second:
			v = View{Scene: "error", Title: "Tool failed", Detail: detail(x.last)}
		case len(x.open) > 0:
			e := x.last
			if _, running := x.open[e.CallID]; !running {
				for _, other := range x.open {
					e = other
					break
				}
			}
			scene := e.Class
			if scene == "unknown" || scene == "question" || scene == "" {
				scene = "thinking"
			}
			if scene == "read" && !strings.HasSuffix(e.Target, ".md") && !strings.HasSuffix(e.Target, ".txt") && !strings.HasSuffix(e.Target, ".pdf") {
				scene = "readCode"
			}
			v = View{Scene: scene, Title: titles[e.Class], Detail: detail(e)}
		case len(x.agents) > 0:
			v = View{Scene: "agents", Title: titles["agents"]}
		case x.flash == "done" && now.Sub(x.flashAt) < 5*time.Second:
			v = View{Scene: "done", Title: "Done"}
		case x.thinking:
			v = View{Scene: "thinking", Title: "Thinking"}
		}
		v.Since = v.Scene
		v.Long = !x.turnAt.IsZero() && now.Sub(x.turnAt) > longWork && v.Scene != "permission"
		if rank(v.Scene) > rank(best.Scene) || (rank(v.Scene) == rank(best.Scene) && x.updatedAt.After(bestAt)) {
			best, bestAt = v, x.updatedAt
		}
	}
	if best.Scene == "idle" && now.Sub(s.lastSeen) > 5*time.Minute {
		best = View{Scene: "sleep", Since: "sleep"}
	}
	return best
}
