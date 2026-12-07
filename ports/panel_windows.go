package main

// The settings window, the tray icon and installing for the current user only (no administrator rights).

import (
	"bytes"
	"image"
	"image/draw"
	"image/png"
	"io"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

var (
	shell32  = syscall.NewLazyDLL("shell32.dll")
	ole32    = syscall.NewLazyDLL("ole32.dll")
	advapi32 = syscall.NewLazyDLL("advapi32.dll")

	notifyIcon     = shell32.NewProc("Shell_NotifyIconW")
	shellExecute   = shell32.NewProc("ShellExecuteW")
	coInitialize   = ole32.NewProc("CoInitialize")
	coCreate       = ole32.NewProc("CoCreateInstance")
	regCreateKey   = advapi32.NewProc("RegCreateKeyExW")
	regSetValue    = advapi32.NewProc("RegSetValueExW")
	regDeleteValue = advapi32.NewProc("RegDeleteValueW")
	regQueryValue  = advapi32.NewProc("RegQueryValueExW")
	regCloseKey    = advapi32.NewProc("RegCloseKey")
	iconFromBytes  = user32.NewProc("CreateIconFromResourceEx")
	sendMessage    = user32.NewProc("SendMessageW")
	setWindowText  = user32.NewProc("SetWindowTextW")
	createFont     = gdi32.NewProc("CreateFontW")
)

const (
	appName = "Clawd Companion"
	runKey  = `Software\Microsoft\Windows\CurrentVersion\Run`

	cConnect = 100 + iota
	cBubble
	cDark
	cTop
	cLogin
	cSmall
	cMedium
	cLarge
	cInstall
	cUninstall
	cQuit
)

type notifyData struct {
	Size            uint32
	Hwnd            uintptr
	ID, Flags, Call uint32
	Icon            uintptr
	Tip             [128]uint16
	State, Mask     uint32
	Info            [256]uint16
	Version         uint32
	InfoTitle       [64]uint16
	InfoFlags       uint32
	GUID            [16]byte
	BalloonIcon     uintptr
}

// petIcon makes the tray and window icon from the first idle picture.
func petIcon(p *Painter) uintptr {
	img := image.NewRGBA(image.Rect(0, 0, 128, 128))
	draw.Draw(img, img.Bounds(), p.strips["idle"], image.Pt((frameW-128)/2, 6), draw.Src)
	var b bytes.Buffer
	if png.Encode(&b, img) != nil {
		return 0
	}
	data := b.Bytes()
	h, _, _ := iconFromBytes.Call(uintptr(unsafe.Pointer(&data[0])), uintptr(len(data)), 1, 0x00030000, 0, 0, 0)
	return h
}

func (d *desk) tray(action uintptr) {
	n := notifyData{Hwnd: d.pet, ID: 1, Flags: 0x1 | 0x2 | 0x4, Call: wmTray, Icon: d.icon}
	n.Size = uint32(unsafe.Sizeof(n))
	tip, _ := syscall.UTF16FromString(appName)
	copy(n.Tip[:], tip)
	notifyIcon.Call(action, uintptr(unsafe.Pointer(&n)))
}

func (d *desk) addTray()    { d.tray(0) }
func (d *desk) removeTray() { d.tray(2) }

func installDir() string {
	return filepath.Join(os.Getenv("LOCALAPPDATA"), "Programs", "ClawdCompanion")
}
func installedExe() string { return filepath.Join(installDir(), "clawdpet.exe") }
func shortcutPath() string {
	return filepath.Join(os.Getenv("APPDATA"), "Microsoft", "Windows", "Start Menu", "Programs", appName+".lnk")
}

func isInstalled() bool {
	exe, err := os.Executable()
	return err == nil && strings.EqualFold(exe, installedExe())
}

func ask(owner uintptr, text string) bool {
	r, _, _ := messageBox.Call(owner, ptr(text), ptr(appName), 0x4|0x20) // yes / no, question
	return r == 6
}

func tell(owner uintptr, text string) { messageBox.Call(owner, ptr(text), ptr(appName), 0x40) }

func runKeyHandle() uintptr {
	var key uintptr
	// HKEY_CURRENT_USER, KEY_READ|KEY_WRITE
	if r, _, _ := regCreateKey.Call(0x80000001, ptr(runKey), 0, 0, 0, 0x2001F, 0, uintptr(unsafe.Pointer(&key)), 0); r != 0 {
		return 0
	}
	return key
}

func startsWithWindows() bool {
	key := runKeyHandle()
	if key == 0 {
		return false
	}
	defer regCloseKey.Call(key)
	r, _, _ := regQueryValue.Call(key, ptr(appName), 0, 0, 0, 0)
	return r == 0
}

func setStartWithWindows(on bool, exe string) {
	key := runKeyHandle()
	if key == 0 {
		return
	}
	defer regCloseKey.Call(key)
	if !on {
		regDeleteValue.Call(key, ptr(appName))
		return
	}
	value, _ := syscall.UTF16FromString(`"` + exe + `"`)
	regSetValue.Call(key, ptr(appName), 0, 1, uintptr(unsafe.Pointer(&value[0])), uintptr(len(value)*2))
}

type guid struct {
	A    uint32
	B, C uint16
	D    [8]byte
}

var com = [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}

// method calls entry n of a COM object's function table.
func method(object unsafe.Pointer, n int, args ...uintptr) uintptr {
	table := *(*unsafe.Pointer)(object)
	fn := *(*uintptr)(unsafe.Add(table, n*int(unsafe.Sizeof(uintptr(0)))))
	r, _, _ := syscall.SyscallN(fn, append([]uintptr{uintptr(object)}, args...)...)
	return r
}

// makeShortcut writes the Start menu entry through the shell's own link object.
func makeShortcut(target, link string) bool {
	coInitialize.Call(0)
	class, shellLink, persist := guid{0x00021401, 0, 0, com}, guid{0x000214F9, 0, 0, com}, guid{0x0000010B, 0, 0, com}
	var l, f unsafe.Pointer
	if r, _, _ := coCreate.Call(uintptr(unsafe.Pointer(&class)), 0, 1, uintptr(unsafe.Pointer(&shellLink)), uintptr(unsafe.Pointer(&l))); r != 0 {
		return false
	}
	defer method(l, 2)
	method(l, 20, ptr(target))                                                             // SetPath
	method(l, 9, ptr(filepath.Dir(target)))                                                // SetWorkingDirectory
	method(l, 7, ptr("Desktop pet that shows what Claude Code is doing"))                  // SetDescription
	if method(l, 0, uintptr(unsafe.Pointer(&persist)), uintptr(unsafe.Pointer(&f))) != 0 { // QueryInterface
		return false
	}
	defer method(f, 2)
	return method(f, 6, ptr(link), 1) == 0 // Save
}

func copyFile(from, to string) error {
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

func (d *desk) install() {
	if !ask(d.panel, "Install for your user account?\n\nThe program is copied to\n"+installDir()+"\nand added to the Start menu. No administrator rights are needed.") {
		return
	}
	exe, err := os.Executable()
	if err == nil {
		err = os.MkdirAll(installDir(), 0o700)
	}
	if err == nil {
		err = copyFile(exe, installedExe())
	}
	if err != nil {
		tell(d.panel, "Installing failed:\n"+err.Error())
		return
	}
	note := ""
	if !makeShortcut(installedExe(), shortcutPath()) {
		note = "\n\nThe Start menu entry could not be created."
	}
	// Hooks must point at the installed copy.
	if connected(claudeSettings()) {
		if err := setHooks(claudeSettings(), installedExe()); err != nil {
			note += "\n\n" + err.Error()
		}
	}
	if startsWithWindows() {
		setStartWithWindows(true, installedExe())
	}
	tell(d.panel, "Installed. The pet now restarts from its new place; you can delete the download."+note)
	d.app.Restart = installedExe()
	destroyWindow.Call(d.pet)
}

func (d *desk) uninstall() {
	if !ask(d.panel, "Remove Clawd Companion?\n\nIts hooks, Start menu entry, autostart and preferences are removed. Your other Claude settings stay.") {
		return
	}
	if err := setHooks(claudeSettings(), ""); err != nil && connected(claudeSettings()) {
		tell(d.panel, err.Error())
		return
	}
	setStartWithWindows(false, "")
	os.Remove(shortcutPath())
	os.Remove(filepath.Join(configDir(), "prefs.json"))
	tell(d.panel, "Removed. One file is left because it is still running: delete this folder after the pet has closed.\n\n"+installDir())
	shellExecute.Call(0, ptr("open"), ptr(installDir()), 0, 0, 1)
	d.prefs = Prefs{}
	destroyWindow.Call(d.pet)
}

func (d *desk) toggleConnection() {
	path := claudeSettings()
	exe, err := os.Executable()
	if err != nil {
		tell(d.panel, err.Error())
		return
	}
	if connected(path) {
		err = setHooks(path, "")
	} else if ask(d.panel, "Add the pet's observer hooks to\n"+path+"?\n\nOnly entries that start this program are added; your other settings stay. A backup is made first.") {
		err = setHooks(path, exe)
	}
	if err != nil {
		tell(d.panel, err.Error())
	}
	d.refresh()
}

func (d *desk) refresh() {
	if connected(claudeSettings()) {
		setWindowText.Call(d.status, ptr("Connected. New Claude Code sessions are shown."))
		setWindowText.Call(d.connectBtn, ptr("Disconnect"))
	} else {
		setWindowText.Call(d.status, ptr("Not connected: the pet cannot see Claude Code yet."))
		setWindowText.Call(d.connectBtn, ptr("Connect to Claude Code"))
	}
}

func (d *desk) openPanel() {
	if d.panel != 0 {
		showWindow.Call(d.panel, 9) // restore
		setForeground.Call(d.panel)
		return
	}
	dpi := d.dpi
	if dpi == 0 {
		dpi = 96
	}
	u := func(v int) uintptr { return uintptr(v * dpi / 96) }
	width, height := 380, 440
	sw, _, _ := systemMetrics.Call(0)
	sh, _, _ := systemMetrics.Call(1)
	d.panel, _, _ = createWindow.Call(0, ptr("ClawdPetSettings"), ptr(appName+" "+version),
		0x00CA0000, (sw-u(width))/2, (sh-u(height))/2, u(width), u(height), 0, 0, d.instance, 0) // caption, system menu, minimize
	if d.panel == 0 {
		return
	}
	height32 := int32(-14 * dpi / 96)
	font, _, _ := createFont.Call(uintptr(height32), 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, ptr("Segoe UI"))
	add := func(class, text string, style uintptr, id, x, y, w, h int) uintptr {
		c, _, _ := createWindow.Call(0, ptr(class), ptr(text), 0x50000000|style, u(x), u(y), u(w), u(h), d.panel, uintptr(id), d.instance, 0)
		sendMessage.Call(c, 0x30, font, 1) // WM_SETFONT
		return c
	}
	check := func(text string, id, y int, on bool) {
		c := add("BUTTON", text, 0x10000|0x3, id, 20, y, 320, 22) // tab stop, auto check box
		if on {
			sendMessage.Call(c, 0xF1, 1, 0)
		}
	}
	add("STATIC", "Claude Code", 0, 0, 20, 14, 320, 20)
	d.status = add("STATIC", "", 0, 0, 20, 36, 330, 36)
	d.connectBtn = add("BUTTON", "", 0x10000, cConnect, 20, 76, 220, 30)
	add("STATIC", "Pet", 0, 0, 20, 124, 320, 20)
	check("Speech bubble", cBubble, 146, d.prefs.Bubble)
	check("Dark speech bubble", cDark, 170, d.prefs.Dark)
	check("Always on top", cTop, 194, d.prefs.Topmost)
	check("Start with Windows", cLogin, 218, startsWithWindows())
	add("STATIC", "Size", 0, 0, 20, 252, 60, 20)
	for i, label := range []string{"Small", "Medium", "Large"} {
		style := uintptr(0x9) // auto radio button
		if i == 0 {
			style |= 0x30000 // first of the group, tab stop
		}
		c := add("BUTTON", label, style, cSmall+i, 80+i*90, 250, 86, 22)
		if d.scale() == i+1 {
			sendMessage.Call(c, 0xF1, 1, 0)
		}
	}
	if !isInstalled() {
		add("BUTTON", "Install (Start menu)", 0x10000, cInstall, 20, 292, 220, 30)
	} else {
		add("BUTTON", "Uninstall", 0x10000, cUninstall, 20, 292, 220, 30)
	}
	add("BUTTON", "Quit pet", 0x10000, cQuit, 20, 330, 220, 30)
	add("STATIC", "Closing this window keeps the pet running.", 0, 0, 20, 372, 330, 20)
	d.refresh()
	showWindow.Call(d.panel, 5)
	setForeground.Call(d.panel)
}

func (d *desk) checked(lparam uintptr) bool {
	r, _, _ := sendMessage.Call(lparam, 0xF0, 0, 0)
	return r == 1
}

func (d *desk) panelProc(hwnd, message, wparam, lparam uintptr) uintptr {
	switch message {
	case wmCommand:
		switch id := int(wparam & 0xffff); id {
		case cConnect:
			d.toggleConnection()
		case cBubble:
			d.prefs.Bubble = d.checked(lparam)
			d.apply()
		case cDark:
			d.prefs.Dark = d.checked(lparam)
			d.apply()
		case cTop:
			d.prefs.Topmost = d.checked(lparam)
			d.apply()
		case cLogin:
			if exe, err := os.Executable(); err == nil {
				setStartWithWindows(d.checked(lparam), exe)
			}
		case cSmall, cMedium, cLarge:
			d.prefs.Scale = id - cSmall + 1
			d.apply()
		case cInstall:
			d.install()
		case cUninstall:
			d.uninstall()
		case cQuit:
			destroyWindow.Call(d.pet)
		case 2: // Escape
			destroyWindow.Call(hwnd)
		}
		return 0
	case wmClose:
		destroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		d.panel = 0
		return 0
	}
	r, _, _ := defWindowProc.Call(hwnd, message, wparam, lparam)
	return r
}
