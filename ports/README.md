# Windows and Linux

**Not tested on real Windows or Linux yet.** These programs were cross-compiled on a Mac.

Smaller than the macOS app: the animated pet with its reactions to the mouse, eyes that follow it, a speech bubble and dragging. No activity window, no Discord status, no compaction animation.

## Windows
1. Unzip and start `clawdpet.exe`. The settings window opens.
2. Click **Connect to Claude Code**. It asks first, makes a backup and adds only its own hooks to `%USERPROFILE%\.claude\settings.json`.
3. Click **Install (Start menu)** to copy it to your user profile. No administrator rights are needed.
4. Start a new Claude Code session.

Open the settings again with the tray icon, a double-click on the pet or the Start menu entry. There you can change size, speech bubble, always on top and start with Windows, disconnect, quit or uninstall.

## Linux (X11 or XWayland)
Unpack and run `./clawdpet`. Drag with the left button, right-click toggles light/dark, middle-click quits. Options: `--scale 2`, `--light`.

Your Claude settings are not changed. The program writes its own hook file:

```bash
./clawdpet hooks-file
```

Then start Claude Code with the `claude --settings "<path>"` command it prints.

## Remove
Windows: **Uninstall** in the settings, then delete the folder it opens. Linux: quit, delete the unpacked files and the `clawdpet` folder in `~/.config`.

## Build
Go 1.22 or newer, no other packages: `./build.sh`
