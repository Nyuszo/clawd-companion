package main

import (
	"runtime"
	"syscall"
	"unsafe"
)

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	gdi32    = syscall.NewLazyDLL("gdi32.dll")
	kernel32 = syscall.NewLazyDLL("kernel32.dll")

	registerClass   = user32.NewProc("RegisterClassExW")
	createWindow    = user32.NewProc("CreateWindowExW")
	defWindowProc   = user32.NewProc("DefWindowProcW")
	getMessage      = user32.NewProc("GetMessageW")
	translate       = user32.NewProc("TranslateMessage")
	dispatch        = user32.NewProc("DispatchMessageW")
	postQuit        = user32.NewProc("PostQuitMessage")
	showWindow      = user32.NewProc("ShowWindow")
	setTimer        = user32.NewProc("SetTimer")
	getCursorPos    = user32.NewProc("GetCursorPos")
	getWindowRect   = user32.NewProc("GetWindowRect")
	updateLayered   = user32.NewProc("UpdateLayeredWindow")
	getDC           = user32.NewProc("GetDC")
	releaseDC       = user32.NewProc("ReleaseDC")
	createMenu      = user32.NewProc("CreatePopupMenu")
	appendMenu      = user32.NewProc("AppendMenuW")
	trackMenu       = user32.NewProc("TrackPopupMenu")
	destroyMenu     = user32.NewProc("DestroyMenu")
	destroyWindow   = user32.NewProc("DestroyWindow")
	setForeground   = user32.NewProc("SetForegroundWindow")
	systemMetrics   = user32.NewProc("GetSystemMetrics")
	setDPIAware     = user32.NewProc("SetProcessDPIAware")
	messageBox      = user32.NewProc("MessageBoxW")
	createCompatDC  = gdi32.NewProc("CreateCompatibleDC")
	createDIB       = gdi32.NewProc("CreateDIBSection")
	selectObject    = gdi32.NewProc("SelectObject")
	getDeviceCaps   = gdi32.NewProc("GetDeviceCaps")
	getModuleHandle = kernel32.NewProc("GetModuleHandleW")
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
	wmDestroy     = 0x0002
	wmTimer       = 0x0113
	wmNCHitTest   = 0x0084
	wmNCRButtonUp = 0x00A5
	htCaption     = 2
	idQuit        = 1
	idTheme       = 2
	idHooks       = 3
)

func utf16(s string) *uint16 {
	p, _ := syscall.UTF16PtrFromString(s)
	return p
}

func runWindow(app *App, scale int) error {
	runtime.LockOSThread()
	setDPIAware.Call()
	screen, _, _ := getDC.Call(0)
	if scale == 0 {
		dpi, _, _ := getDeviceCaps.Call(screen, 88) // LOGPIXELSX
		scale = 1
		if dpi >= 144 {
			scale = 2
		}
	}
	w, h := canvasW*scale, canvasH*scale
	memory, _, _ := createCompatDC.Call(screen)
	header := bitmapInfoHeader{Size: 40, Width: int32(w), Height: int32(-h), Planes: 1, BitCount: 32}
	var bits unsafe.Pointer
	dib, _, err := createDIB.Call(screen, uintptr(unsafe.Pointer(&header)), 0, uintptr(unsafe.Pointer(&bits)), 0, 0)
	if dib == 0 {
		return err
	}
	selectObject.Call(memory, dib)
	releaseDC.Call(0, screen)
	pixels := unsafe.Slice((*byte)(bits), w*h*4)

	paint := func(hwnd uintptr) {
		var cursor point
		var r rect
		getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
		getWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
		near, gx, gy := gaze(int(cursor.X-r.Left)-w/2, int(cursor.Y-r.Top)-(petY+70)*scale, scale)
		copy(pixels, app.Picture(scale, near, gx, gy))
		size := point{int32(w), int32(h)}
		var origin point
		blend := [4]byte{0, 0, 255, 1} // AC_SRC_OVER with per pixel alpha
		updateLayered.Call(hwnd, 0, 0, uintptr(unsafe.Pointer(&size)), memory, uintptr(unsafe.Pointer(&origin)),
			0, uintptr(unsafe.Pointer(&blend)), 2)
	}

	menu := func(hwnd uintptr) {
		m, _, _ := createMenu.Call()
		defer destroyMenu.Call(m)
		check := uintptr(0)
		if app.Painter.Dark {
			check = 0x8 // MF_CHECKED
		}
		appendMenu.Call(m, check, idTheme, uintptr(unsafe.Pointer(utf16("Dunkelmodus"))))
		appendMenu.Call(m, 0, idHooks, uintptr(unsafe.Pointer(utf16("Hook-Datei für Claude Code erstellen"))))
		appendMenu.Call(m, 0x800, 0, 0) // separator
		appendMenu.Call(m, 0, idQuit, uintptr(unsafe.Pointer(utf16("Beenden"))))
		var cursor point
		getCursorPos.Call(uintptr(unsafe.Pointer(&cursor)))
		setForeground.Call(hwnd)
		choice, _, _ := trackMenu.Call(m, 0x100|0x2, uintptr(cursor.X), uintptr(cursor.Y), 0, hwnd, 0)
		switch choice {
		case idTheme:
			app.Painter.Dark = !app.Painter.Dark
		case idHooks:
			text := ""
			if path, err := writeHooksFile(); err != nil {
				text = err.Error()
			} else {
				text = "Erstellt:\n" + path + "\n\nClaude Code so starten:\nclaude --settings \"" + path + "\""
			}
			messageBox.Call(hwnd, uintptr(unsafe.Pointer(utf16(text))), uintptr(unsafe.Pointer(utf16("Clawd Companion"))), 0)
		case idQuit:
			destroyWindow.Call(hwnd)
		}
	}

	proc := syscall.NewCallback(func(hwnd, message, wparam, lparam uintptr) uintptr {
		switch message {
		case wmNCHitTest:
			return htCaption // drag anywhere; fully transparent pixels already click through
		case wmNCRButtonUp:
			menu(hwnd)
			return 0
		case wmTimer:
			paint(hwnd)
			return 0
		case wmDestroy:
			postQuit.Call(0)
			return 0
		}
		r, _, _ := defWindowProc.Call(hwnd, message, wparam, lparam)
		return r
	})

	instance, _, _ := getModuleHandle.Call(0)
	class := utf16("ClawdPetWindow")
	wc := wndClassEx{WndProc: proc, Instance: instance, ClassName: class}
	wc.Size = uint32(unsafe.Sizeof(wc))
	if atom, _, err := registerClass.Call(uintptr(unsafe.Pointer(&wc))); atom == 0 {
		return err
	}
	sw, _, _ := systemMetrics.Call(0)
	sh, _, _ := systemMetrics.Call(1)
	// layered | topmost | tool window (no taskbar entry); popup without frame
	hwnd, _, err := createWindow.Call(0x00080000|0x8|0x80, uintptr(unsafe.Pointer(class)), uintptr(unsafe.Pointer(utf16("Clawd Companion"))),
		0x80000000, sw-uintptr(w)-24, sh-uintptr(h)-64, uintptr(w), uintptr(h), 0, 0, instance, 0)
	if hwnd == 0 {
		return err
	}
	paint(hwnd)
	showWindow.Call(hwnd, 4) // show without stealing focus
	setTimer.Call(hwnd, 1, 1000/fps, 0)
	var m msg
	for {
		r, _, _ := getMessage.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			return nil
		}
		translate.Call(uintptr(unsafe.Pointer(&m)))
		dispatch.Call(uintptr(unsafe.Pointer(&m)))
	}
}
