package main

// The pet itself: a layered, frameless window that is dragged with the left button.

import (
	"image"
	"runtime"
	"syscall"
	"time"
	"unsafe"
)

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	gdi32    = syscall.NewLazyDLL("gdi32.dll")
	kernel32 = syscall.NewLazyDLL("kernel32.dll")

	registerClass    = user32.NewProc("RegisterClassExW")
	createWindow     = user32.NewProc("CreateWindowExW")
	defWindowProc    = user32.NewProc("DefWindowProcW")
	getMessage       = user32.NewProc("GetMessageW")
	translate        = user32.NewProc("TranslateMessage")
	dispatch         = user32.NewProc("DispatchMessageW")
	isDialogMessage  = user32.NewProc("IsDialogMessageW")
	postQuit         = user32.NewProc("PostQuitMessage")
	showWindow       = user32.NewProc("ShowWindow")
	setTimer         = user32.NewProc("SetTimer")
	getCursorPos     = user32.NewProc("GetCursorPos")
	getWindowRect    = user32.NewProc("GetWindowRect")
	setWindowPos     = user32.NewProc("SetWindowPos")
	setCapture       = user32.NewProc("SetCapture")
	releaseCapture   = user32.NewProc("ReleaseCapture")
	updateLayered    = user32.NewProc("UpdateLayeredWindow")
	getDC            = user32.NewProc("GetDC")
	releaseDC        = user32.NewProc("ReleaseDC")
	createMenu       = user32.NewProc("CreatePopupMenu")
	appendMenu       = user32.NewProc("AppendMenuW")
	trackMenu        = user32.NewProc("TrackPopupMenu")
	destroyMenu      = user32.NewProc("DestroyMenu")
	destroyWindow    = user32.NewProc("DestroyWindow")
	setForeground    = user32.NewProc("SetForegroundWindow")
	systemMetrics    = user32.NewProc("GetSystemMetrics")
	setDPIAware      = user32.NewProc("SetProcessDPIAware")
	messageBox       = user32.NewProc("MessageBoxW")
	loadCursor       = user32.NewProc("LoadCursorW")
	createCompatDC   = gdi32.NewProc("CreateCompatibleDC")
	createDIB        = gdi32.NewProc("CreateDIBSection")
	selectObject     = gdi32.NewProc("SelectObject")
	deleteObject     = gdi32.NewProc("DeleteObject")
	getDeviceCaps    = gdi32.NewProc("GetDeviceCaps")
	getModuleHandle  = kernel32.NewProc("GetModuleHandleW")
	monitorFromPoint = user32.NewProc("MonitorFromPoint")
	getMonitorInfo   = user32.NewProc("GetMonitorInfoW")
)

type point struct{ X, Y int32 }
type rect struct{ Left, Top, Right, Bottom int32 }

type msg struct {
	Hwnd           uintptr
	Message        uint32
	WParam, LParam uintptr
	Time           uint32
	Pt             point
	Private        uint32
}

type wndClassEx struct {
	Size, Style                        uint32
	WndProc                            uintptr
	ClsExtra, WndExtra                 int32
	Instance, Icon, Cursor, Background uintptr
	MenuName, ClassName                *uint16
	IconSm                             uintptr
}

type bitmapInfoHeader struct {
	Size                 uint32
	Width, Height        int32
	Planes, BitCount     uint16
	Compression, SizeImg uint32
	XPPM, YPPM           int32
	ClrUsed, ClrImp      uint32
}

const (
	wmDestroy        = 0x0002
	wmClose          = 0x0010
	wmCommand        = 0x0111
	wmTimer          = 0x0113
	wmMouseMove      = 0x0200
	wmLButtonDown    = 0x0201
	wmLButtonUp      = 0x0202
	wmLButtonDblClk  = 0x0203
	wmRButtonUp      = 0x0205
	wmCaptureChanged = 0x0215
	wmTray           = 0x8001

	idSettings = 1
	idQuit     = 2
)

func utf16(s string) *uint16 {
	p, _ := syscall.UTF16PtrFromString(s)
	return p
}

func ptr(s string) uintptr { return uintptr(unsafe.Pointer(utf16(s))) }

// desk holds everything that belongs to the running windows.
type desk struct {
	app         *App
	prefs       Prefs
	pet, panel  uintptr
	instance    uintptr
	icon        uintptr
	dpi         int
	memory, dib uintptr
	pixels      []byte
	w, h        int
	held        bool
	grab        point
	home        image.Point // where the pet was put
	openAt      time.Time   // a double click opens the settings, unless clicking goes on
	status      uintptr
	connectBtn  uintptr
}

func (d *desk) scale() int {
	if d.prefs.Scale > 0 {
		return d.prefs.Scale
	}
	if d.dpi >= 144 {
		return 2
	}
	return 1
}

func pointArg(x, y int) uintptr {
	return uintptr(uint32(int32(x))) | uintptr(uint32(int32(y)))<<32
}

// monitor returns the screen the pet is on, when its window is at the given place.
func (d *desk) monitor(at image.Point) image.Rectangle {
	m, _, _ := monitorFromPoint.Call(pointArg(at.X+d.w/2, at.Y+d.h/2), 2) // nearest
	info := struct {
		Size          uint32
		Monitor, Work rect
		Flags         uint32
	}{}
	info.Size = uint32(unsafe.Sizeof(info))
	if r, _, _ := getMonitorInfo.Call(m, uintptr(unsafe.Pointer(&info))); r == 0 {
		w, _, _ := systemMetrics.Call(0)
		h, _, _ := systemMetrics.Call(1)
		return image.Rect(0, 0, int(w), int(h))
	}
	return image.Rect(int(info.Monitor.Left), int(info.Monitor.Top), int(info.Monitor.Right), int(info.Monitor.Bottom))
}

func (d *desk) moveTo(p image.Point) {
	setWindowPos.Call(d.pet, 0, uintptr(p.X), uintptr(p.Y), 0, 0, 0x1|0x4|0x10) // move only
}

// resize creates the drawing surface for the current size.
func (d *desk) resize() error {
	screen, _, _ := getDC.Call(0)
	defer releaseDC.Call(0, screen)
	d.w, d.h = canvasW*d.scale(), canvasH*d.scale()
	if d.memory == 0 {
		d.memory, _, _ = createCompatDC.Call(screen)
	}
	header := bitmapInfoHeader{Size: 40, Width: int32(d.w), Height: int32(-d.h), Planes: 1, BitCount: 32}
	var bits unsafe.Pointer
	dib, _, err := createDIB.Call(screen, uintptr(unsafe.Pointer(&header)), 0, uintptr(unsafe.Pointer(&bits)), 0, 0)
	if dib == 0 {
		return err
	}
	selectObject.Call(d.memory, dib)
	if d.dib != 0 {
		deleteObject.Call(d.dib)
	}
	d.dib = dib
	d.pixels = unsafe.Slice((*byte)(bits), d.w*d.h*4)
	return nil
}

func (d *desk) paint() {
	var cursor point
	var r rect
	getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
	getWindowRect.Call(d.pet, uintptr(unsafe.Pointer(&r)))
	s := d.scale()
	// At an edge the pet makes room for what it holds or shows, and returns afterwards.
	if !d.held {
		area := d.monitor(d.home)
		want := place(d.home, s, d.app.Painter.Box(), area)
		if want.X != int(r.Left) || want.Y != int(r.Top) {
			d.moveTo(want)
			getWindowRect.Call(d.pet, uintptr(unsafe.Pointer(&r)))
		}
		d.app.Painter.BubbleBelow = noRoomAbove(want.Y, s, area)
	}
	near, gx, gy := gaze(int(cursor.X-r.Left)-d.w/2, int(cursor.Y-r.Top)-(petY+70)*s, s)
	copy(d.pixels, d.app.Picture(s, near, gx, gy))
	size := point{int32(d.w), int32(d.h)}
	var origin point
	blend := [4]byte{0, 0, 255, 1} // AC_SRC_OVER with per pixel alpha
	updateLayered.Call(d.pet, 0, 0, uintptr(unsafe.Pointer(&size)), d.memory, uintptr(unsafe.Pointer(&origin)),
		0, uintptr(unsafe.Pointer(&blend)), 2)
}

// apply takes over changed preferences and stores them.
func (d *desk) apply() {
	d.app.Painter.Dark = d.prefs.Dark
	d.app.Painter.Quiet = !d.prefs.Bubble
	if d.w != canvasW*d.scale() {
		d.resize()
	}
	after := ^uintptr(1) // HWND_NOTOPMOST (-2)
	if d.prefs.Topmost {
		after = ^uintptr(0) // HWND_TOPMOST (-1)
	}
	setWindowPos.Call(d.pet, after, 0, 0, uintptr(d.w), uintptr(d.h), 0x2|0x10) // keep position, do not activate
	d.paint()
	savePrefs(d.prefs)
}

func (d *desk) drop() {
	if !d.held {
		return
	}
	moved := d.app.Painter.Dragging
	d.held, d.app.Painter.Dragging = false, false
	releaseCapture.Call()
	if !moved {
		d.openAt = time.Time{}
		if d.app.Painter.Click(time.Now()) == 2 {
			d.openAt = time.Now().Add(400 * time.Millisecond)
		}
		return
	}
	var r rect
	getWindowRect.Call(d.pet, uintptr(unsafe.Pointer(&r)))
	at := image.Pt(int(r.Left), int(r.Top))
	d.app.Painter.PutDown(at.Y/d.scale(), time.Now())
	d.app.Painter.shown = "" // measure the resting figure
	d.home = place(at, d.scale(), d.app.Painter.Box(), d.monitor(at))
	d.moveTo(d.home)
	d.prefs.Placed, d.prefs.X, d.prefs.Y = true, d.home.X, d.home.Y
	savePrefs(d.prefs)
}

func (d *desk) menu(owner uintptr) {
	m, _, _ := createMenu.Call()
	defer destroyMenu.Call(m)
	appendMenu.Call(m, 0, idSettings, ptr("Settings ..."))
	appendMenu.Call(m, 0x800, 0, 0) // separator
	appendMenu.Call(m, 0, idQuit, ptr("Quit"))
	var cursor point
	getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
	setForeground.Call(owner)
	choice, _, _ := trackMenu.Call(m, 0x100|0x2, uintptr(cursor.X), uintptr(cursor.Y), 0, owner, 0)
	switch choice {
	case idSettings:
		d.openPanel()
	case idQuit:
		destroyWindow.Call(d.pet)
	}
}

func (d *desk) petProc(hwnd, message, wparam, lparam uintptr) uintptr {
	switch message {
	case wmLButtonDown, wmLButtonDblClk:
		var cursor point
		var r rect
		getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
		getWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
		d.grab = point{cursor.X - r.Left, cursor.Y - r.Top}
		d.held = true
		setCapture.Call(hwnd)
		return 0
	case wmMouseMove:
		if d.held {
			var cursor point
			var r rect
			getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
			getWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
			x, y := cursor.X-d.grab.X, cursor.Y-d.grab.Y
			// A click that does not move is not yet a drag.
			if d.app.Painter.Dragging || abs32(x-r.Left)+abs32(y-r.Top) > 3 {
				if !d.app.Painter.Dragging {
					d.app.Painter.PickUp(int(r.Top) / d.scale())
				}
				d.app.Painter.Dragging = true
				d.app.Painter.Carried(int(x)/d.scale(), int(y)/d.scale(), time.Now())
				setWindowPos.Call(hwnd, 0, uintptr(x), uintptr(y), 0, 0, 0x1|0x4|0x10) // move only
			}
		}
		if !d.held {
			var cursor point
			getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
			d.app.Painter.Pointer(int(cursor.X)/d.scale(), true, time.Now())
		}
		return 0
	case wmLButtonUp, wmCaptureChanged:
		d.drop()
		return 0
	case wmRButtonUp:
		d.menu(hwnd)
		return 0
	case wmTray:
		switch lparam & 0xffff {
		case wmLButtonUp:
			d.openPanel()
		case wmRButtonUp:
			d.menu(hwnd)
		}
		return 0
	case wmTimer:
		d.paint()
		if !d.openAt.IsZero() && time.Now().After(d.openAt) {
			d.openAt = time.Time{}
			d.openPanel()
		}
		if d.app.Show {
			d.app.Show = false
			d.openPanel()
		}
		return 0
	case wmDestroy:
		d.removeTray()
		postQuit.Call(0)
		return 0
	}
	r, _, _ := defWindowProc.Call(hwnd, message, wparam, lparam)
	return r
}

func abs32(v int32) int32 {
	if v < 0 {
		return -v
	}
	return v
}

func (d *desk) register(name string, style uint32, background uintptr, proc func(hwnd, message, wparam, lparam uintptr) uintptr) error {
	arrow, _, _ := loadCursor.Call(0, 32512)
	wc := wndClassEx{Style: style, WndProc: syscall.NewCallback(proc), Instance: d.instance, ClassName: utf16(name),
		Cursor: arrow, Background: background, Icon: d.icon, IconSm: d.icon}
	wc.Size = uint32(unsafe.Sizeof(wc))
	if atom, _, err := registerClass.Call(uintptr(unsafe.Pointer(&wc))); atom == 0 {
		return err
	}
	return nil
}

func runWindow(app *App, scale int) error {
	runtime.LockOSThread()
	setDPIAware.Call()
	d := &desk{app: app, prefs: loadPrefs()}
	if scale > 0 {
		d.prefs.Scale = scale
	}
	screen, _, _ := getDC.Call(0)
	dpi, _, _ := getDeviceCaps.Call(screen, 88) // LOGPIXELSX
	releaseDC.Call(0, screen)
	d.dpi = int(dpi)
	if err := d.resize(); err != nil {
		return err
	}
	d.instance, _, _ = getModuleHandle.Call(0)
	d.icon = petIcon(app.Painter)
	if err := d.register("ClawdPetWindow", 0x8, 0, d.petProc); err != nil { // CS_DBLCLKS
		return err
	}
	if err := d.register("ClawdPetSettings", 0, 16, d.panelProc); err != nil { // COLOR_BTNFACE
		return err
	}
	sw, _, _ := systemMetrics.Call(0)
	sh, _, _ := systemMetrics.Call(1)
	x, y := int(sw)-d.w-24, int(sh)-d.h-30
	if d.prefs.Placed {
		// A remembered place is only used while a screen is still there.
		if m, _, _ := monitorFromPoint.Call(pointArg(d.prefs.X+d.w/2, d.prefs.Y+d.h/2), 0); m != 0 {
			x, y = d.prefs.X, d.prefs.Y
		}
	}
	// layered | tool window (no taskbar entry); popup without frame
	hwnd, _, err := createWindow.Call(0x00080000|0x80, ptr("ClawdPetWindow"), ptr("Clawd Companion"),
		0x80000000, uintptr(x), uintptr(y), uintptr(d.w), uintptr(d.h), 0, 0, d.instance, 0)
	if hwnd == 0 {
		return err
	}
	d.pet = hwnd
	d.home = image.Pt(x, y)
	d.apply()
	showWindow.Call(hwnd, 4) // show without stealing focus
	setTimer.Call(hwnd, 1, 1000/fps, 0)
	d.addTray()
	// First start: show where to connect it.
	if !connected(claudeSettings()) {
		d.openPanel()
	}
	var m msg
	for {
		r, _, _ := getMessage.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			return nil
		}
		if d.panel != 0 {
			if used, _, _ := isDialogMessage.Call(d.panel, uintptr(unsafe.Pointer(&m))); used != 0 {
				continue
			}
		}
		translate.Call(uintptr(unsafe.Pointer(&m)))
		dispatch.Call(uintptr(unsafe.Pointer(&m)))
	}
}
