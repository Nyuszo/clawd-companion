# Test report, version 3.3.0 (7 December 2026)

Test system: one Apple Silicon Mac, macOS 27.2, Command Line Tools only.

## Run and passed
| Check | Result |
|---|---|
| macOS tests (events, states, privacy filter, socket, configuration, choreography) | 73 of 73 |
| Go tests for Windows/Linux (privacy filter, command detection, states, frame strips, socket and hook file, X11 protocol against a stand-in server) | passed |
| `go vet` for macOS, Windows and Linux | clean |
| Real Claude Code session with hooks from a temporary `--settings` file (version 3.1.0) | events arrived; no file contents or full paths |
| Adding hooks to the real `settings.json` | other keys and existing hooks unchanged |
| Search for user name, local paths and email in shipped programs | no matches |
| Scenes and windows | reviewed as offline renders |

## Idle load
About 2 % CPU and 70 MB RSS over five minutes (version 3.1.0). The target of under 1 % was **not met**.

## Not tested
- The Discord status against the real Discord app (only against a stand-in socket)
- Windows and Linux on real systems
- Hover, dragging, click-through and menus by a documented on-screen check
- A full run of `uninstall.sh`
- VoiceOver, several monitors, Intel Macs, other macOS versions
