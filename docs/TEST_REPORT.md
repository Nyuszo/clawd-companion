# Test report, version 3.7.0 (8 December 2026)

Test system: one Apple Silicon Mac, macOS 27.2, Command Line Tools only.

## Run and passed
| Check | Result |
|---|---|
| macOS tests (events, states, privacy filter, socket, configuration, choreography) | 137 of 137 |
| Discord status against the real Discord app (version 3.3.0) | shown on the profile with icon, activity and effort |
| Go tests for Windows/Linux (privacy filter, command detection, states, frame strips, socket and hook file, X11 protocol against a stand-in server) | passed |
| `go vet` for macOS, Windows and Linux | clean |
| Real Claude Code session with hooks from a temporary `--settings` file (version 3.1.0) | events arrived; no file contents or full paths |
| Adding hooks to the real `settings.json` | other keys and existing hooks unchanged |
| Search for local paths, account name and email in the 3.7.0 files (byte search) | no matches |
| Scenes and windows | reviewed as offline renders |

## Idle load
About 2 % CPU and 70 MB RSS over five minutes (version 3.1.0). The target of under 1 % was **not met**.

## Not tested
- Compaction animation, permission notification and the "waiting for your answer" display with real Claude Code events (tested with sample events)
- The model name as shown on a real Discord profile since 3.4.0 (the hook was checked to send it)
- Petting, clicking, dropping and dizziness with a real mouse; the new activities during a real session, and how the kept Discord status looks on a real profile (both are tested as logic only)
- Windows and Linux on real systems, including the new Windows settings window, tray icon, installing, autostart and dragging (cross-compiled only)
- Hover, dragging, click-through and menus by a documented on-screen check
- A full run of `uninstall.sh`
- VoiceOver, several monitors, Intel Macs, other macOS versions

## Screen edges (3.5.0)

Checked on macOS with the installed app and a stored position past the edge: the feet reach the bottom of the screen and the head reaches the top. Dragging by hand was not automated. On Windows and Linux only the placement calculation is tested.
