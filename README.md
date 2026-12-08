# Clawd Companion

A small desktop pet that shows what Claude Code is doing.

> **Made with AI.** The code, graphics and documentation of this project were written by an AI (Claude, using Claude Code) following the owner's instructions. It has not been reviewed independently.
>
> **Unofficial fan project.** Not made, reviewed or supported by Anthropic. "Claude" is a trademark of Anthropic.

<p align="center"><img src="docs/animations/demo.gif" width="388" alt="The pet going through its activities"></p>

## Animations
<table>
<tr>
<td align="center"><img src="docs/animations/reading.gif" width="194" alt="Reading"><br>Reading</td>
<td align="center"><img src="docs/animations/writing.gif" width="194" alt="Writing"><br>Writing</td>
<td align="center"><img src="docs/animations/searching.gif" width="194" alt="Searching"><br>Searching</td>
<td align="center"><img src="docs/animations/terminal.gif" width="194" alt="Running a command"><br>Running a command</td>
</tr>
<tr>
<td align="center"><img src="docs/animations/building.gif" width="194" alt="Building"><br>Building</td>
<td align="center"><img src="docs/animations/thinking.gif" width="194" alt="Thinking"><br>Thinking</td>
<td align="center"><img src="docs/animations/agents.gif" width="194" alt="Agents at work"><br>Agents at work</td>
<td align="center"><img src="docs/animations/waiting.gif" width="194" alt="Waiting for you"><br>Waiting for you</td>
</tr>
<tr>
<td align="center"><img src="docs/animations/compacting.gif" width="194" alt="Compacting context"><br>Compacting context</td>
<td align="center"><img src="docs/animations/done.gif" width="194" alt="Done"><br>Done</td>
<td align="center"><img src="docs/animations/playing.gif" width="194" alt="Playing while idle"><br>Playing while idle</td>
<td align="center"><img src="docs/animations/sleeping.gif" width="194" alt="Sleeping"><br>Sleeping</td>
</tr>
<tr>
<td align="center"><img src="docs/animations/committing.gif" width="194" alt="Committing"><br>Committing</td>
<td align="center"><img src="docs/animations/pushing.gif" width="194" alt="Pushing"><br>Pushing</td>
<td align="center"><img src="docs/animations/installing.gif" width="194" alt="Installing packages"><br>Installing packages</td>
<td align="center"><img src="docs/animations/deleting.gif" width="194" alt="Deleting files"><br>Deleting files</td>
</tr>
<tr>
<td align="center"><img src="docs/animations/websearch.gif" width="194" alt="Searching the web"><br>Searching the web</td>
<td align="center"><img src="docs/animations/tasks.gif" width="194" alt="Task list"><br>Task list</td>
<td align="center"><img src="docs/animations/juggling.gif" width="194" alt="Juggling"><br>Juggling</td>
<td align="center"><img src="docs/animations/newspaper.gif" width="194" alt="Newspaper"><br>Newspaper</td>
</tr>
</table>

It also reacts to you: stroke it with the mouse (hearts), click it (it waves), click it again and again (it gets annoyed), let go of it well above where you picked it up (it drops onto its feet), fling it around (dizzy). Woken up it rubs its eyes and yawns, and during work longer than ten minutes it sweats and takes coffee breaks.

## Download
Get the files from the [latest release](https://github.com/Nyuszo/clawd-companion/releases/latest).

| System | File | Status |
|---|---|---|
| macOS 14+ (Apple Silicon) | `Clawd-Companion-3.7.0.dmg` | built and tested on one Mac |
| Windows 10/11 (x86-64) | `ClawdCompanion-windows-amd64.zip` | **untested**, fewer features |
| Linux X11/XWayland | `ClawdCompanion-linux-amd64.tar.gz` / `-arm64` | **untested**, fewer features |

For Windows and Linux see [ports/README.md](ports/README.md).

## Use it on macOS
1. Drag the app into Applications and start it. A paw appears in the menu bar.
2. Open **Settings** and click **Connect** (it shows the exact change first and makes a backup).
3. Use Claude Code as usual.

The pet shows reading, writing, searching, commands and agents, holds up two buttons while Claude waits for you, and presses a pile of pages together while the context is compacted.

**Updating from an older version:** replace the app, then in Settings click **Disconnect** and **Connect** once so that the new hooks are added.

Hover over the pet for Activity, Open Claude and Settings. Drag it anywhere; fling it around and it gets dizzy. Double-click opens Claude.

## Show it on Discord (macOS only, off by default)
Your Discord profile can show what Claude Code is doing, with the model and effort, for example *Writing · Sonnet 5.5-medium*. It stays up as long as Claude is open, also while it waits.

1. Open the [Discord Developer Portal](https://discord.com/developers/applications), click **New Application** and name it (the name is shown as "Playing …"). Do not name it as if it were an official Anthropic app.
2. Copy its **Application ID**.
3. In the pet's Settings turn on **Show activity on Discord** and paste the ID. Keep the Discord desktop app running.

Everyone who can see your Discord activity can see this. File and project names are never sent. For sessions that were already open, the hook reads the model id from the session log (see docs/SECURITY_PRIVACY.md). It appears with the first tool call or reply.

## Uninstall
```bash
"$HOME/Library/Application Support/ClawdCompanion/uninstall.sh"
```
Add `--purge` to also delete settings and backups.

## Why Windows, macOS or antivirus may warn you
The downloads are **not signed with a developer certificate** and not notarized by Apple, so SmartScreen, Gatekeeper and some scanners warn about unknown unsigned programs. The warning means the publisher is not verified. It is not a malware finding, and it is not a clean bill of health either. Nobody independent has audited this project, so check for yourself:

- **Read the source.** It is all here: no third-party libraries and no network connections in the code, only a local socket. See [docs/SECURITY_PRIVACY.md](docs/SECURITY_PRIVACY.md).
- **Compare checksums** with `SHA256SUMS.txt` from the release: `shasum -a 256 <file>` (macOS), `sha256sum <file>` (Linux), `Get-FileHash <file>` (Windows). This only shows the file is unchanged.
- **Build it yourself:** `scripts/build.sh` (macOS) or `ports/build.sh` (Windows/Linux).

To run it anyway: on macOS use System Settings → Privacy & Security → "Open Anyway", on Windows "More info" → "Run anyway". Do not switch off your antivirus or Gatekeeper. If a scanner names a specific threat, do not run the file and open an issue.

## Bugs, ideas and questions
Found a bug or have a suggestion? [**Write to me on GitHub**](https://github.com/Nyuszo/clawd-companion/issues/new/choose) and pick *Bug report*, *Suggestion* or *Question or message*. English or German. You need a free GitHub account, and everything you write there is public, so leave out private data.

## Limits
- Only local Claude Code sessions (terminal, desktop Code tab, IDE). Normal chat and cloud sessions are not connected.
- The animations are symbols. The pet does not know which line Claude is reading.
- No license has been chosen yet.
