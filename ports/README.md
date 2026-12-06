# Windows and Linux

**Not tested on real Windows or Linux yet.** These programs were cross-compiled on a Mac.

Smaller than the macOS app: the animated pet, eyes that follow the mouse, a speech bubble and dragging. No activity window or settings window.

## Run
- **Windows:** unzip and start `clawdpet.exe`. Right-click the pet for dark mode, the hook file and quit.
- **Linux (X11 or XWayland):** unpack and run `./clawdpet`. Drag with the left button, right-click toggles light/dark, middle-click quits. Options: `--scale 2`, `--light`.

## Connect to Claude Code
Your Claude settings are not changed. The program writes its own hook file:

```bash
./clawdpet hooks-file
```

Then start Claude Code with the `claude --settings "<path>"` command it prints. On Windows use the menu item "Create hook file for Claude Code". Create the file again if you move the program.

## Remove
Quit the program, delete the unpacked files and the `clawdpet` folder in your config folder (`%AppData%` or `~/.config`) and cache folder.

## Build
Go 1.22 or newer, no other packages: `./build.sh`
