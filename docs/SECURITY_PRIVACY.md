# Security and privacy

## What the hook passes on
Event type, session/call/agent/task id, tool name, file name without path, web domain, project folder name, task title, duration, error category, model id, effort level.

## What never leaves the hook process
Prompts, replies, file contents, commands, search patterns and queries, error texts, transcript paths, full paths, URL paths and parameters.

Commands are read briefly to guess the kind of work ("test", "build", "commit", "push", "install" or "delete") and then dropped. Suspicious file names (`.env`, key, token, secret, credential …) and files in `.ssh`, `.aws`, `.gnupg` or `secrets` are shown as "protected file". This is a pattern list, not a guarantee: a harmlessly named secret file would be shown.

## Reading the session log (macOS)
Claude Code does not tell hooks the model of a session that is already open. The hook therefore reads the last 512 KB of that session's own log (`transcript_path`) in memory and takes one value from it: the model id of the latest reply. That part of the log contains your prompts and replies. Nothing else from it is passed on, stored or sent.

Notifications are used only to notice that a dialog is waiting; their text is dropped. Context compaction is noticed by its start and end; the summary and your instructions are dropped.

When a reply ends, the hook looks at its last line to see whether it ends in a question mark and passes on only that yes or no, so the pet can show that an answer is expected.

## Protection
- Local sockets only; no network listener and no outgoing network connections in the code.
- Discord status is off by default. When you turn it on, the app hands the Discord app on your computer: the kind of work (for example "Writing"), model, effort and start time. Discord then shows it to others and loads the pet icon from this repository. No file names, project names or prompts. The status stays up while Claude is open, also when nothing is happening; to notice this, the app checks whether the Claude app or a `claude` program is running (names and paths of running programs are compared on your computer and neither stored nor sent).
- 4 KB per message, at most 200 messages per second, control and bidi characters removed.
- Received text is only displayed, never executed.
- No macOS privacy permissions, no sudo, no change to Claude.app, MCP entries or permission modes.
- History is kept in memory only. Start at login is off until you turn it on.

## Hook configuration (macOS)
Changed only when you ask. A backup (mode 0600) is made first under `~/Library/Application Support/ClawdCompanion/backups`; it contains your whole `settings.json`. The file is replaced atomically and nothing is written if it changed meanwhile or is not valid JSON. Disconnecting removes only this app's handlers.

## Windows and Linux
A separate implementation in `ports/` (Go standard library only). It passes on even less: no project folder and no task titles. On Windows, **Connect** adds its own hooks to your `settings.json` after asking, with a backup first and in one atomic replace; **Disconnect** removes only those. Install and autostart write to your user profile only. On Linux it does not edit your Claude settings; it writes its own hook file that you load with `claude --settings`. On Windows the socket is protected by your user profile's permissions and the sender is not checked. Not tested on the target systems.

## Remaining risks
- Any program running as your user can send events to the socket and fake the display. It cannot execute anything through it.
- The hook program lives in a folder you can write to.

## Signing and rights
Ad-hoc signed, no developer certificate, **not notarized**. No third-party libraries. "Claude" is a trademark of Anthropic; the name and figure have not been checked legally.
