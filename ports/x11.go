package main

// A minimal X11 client (core protocol plus the SHAPE extension), so the Linux build
// needs no C libraries. It also works on Wayland desktops through XWayland.

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"image"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"time"
)

var le = binary.LittleEndian

type xconn struct {
	c                       net.Conn
	r                       *bufio.Reader
	idBase, root            uint32
	screenW, screenH, depth int
	maxRequest              int // in 4 byte units
	err                     error
}

func pad(n int) int { return (n + 3) &^ 3 }

// request sends one request; body excludes the 4 byte header and is padded.
func (x *xconn) request(op, data byte, body []byte) {
	n := pad(len(body))
	buf := make([]byte, 4+n)
	buf[0], buf[1] = op, data
	le.PutUint16(buf[2:], uint16(1+n/4))
	copy(buf[4:], body)
	if _, err := x.c.Write(buf); err != nil && x.err == nil {
		x.err = err
	}
}

func words(v ...uint32) []byte {
	b := make([]byte, 4*len(v))
	for i, w := range v {
		le.PutUint32(b[4*i:], w)
	}
	return b
}

// message reads one reply, error or event.
func (x *xconn) message() ([]byte, error) {
	m := make([]byte, 32)
	if _, err := io.ReadFull(x.r, m); err != nil {
		return nil, err
	}
	if m[0] == 1 {
		extra := int(le.Uint32(m[4:])) * 4
		if extra > 1<<20 {
			return nil, errors.New("oversized X reply")
		}
		more := make([]byte, extra)
		if _, err := io.ReadFull(x.r, more); err != nil {
			return nil, err
		}
		m = append(m, more...)
	}
	return m, nil
}

// cookie finds the MIT-MAGIC-COOKIE-1 for a display number.
func cookie(file []byte, display string) (name, data []byte) {
	r := bytes.NewReader(file)
	field := func() ([]byte, bool) {
		var n uint16
		if binary.Read(r, binary.BigEndian, &n) != nil {
			return nil, false
		}
		b := make([]byte, n)
		_, err := io.ReadFull(r, b)
		return b, err == nil
	}
	for {
		var family uint16
		if binary.Read(r, binary.BigEndian, &family) != nil {
			return nil, nil
		}
		_, ok1 := field()
		num, ok2 := field()
		n, ok3 := field()
		d, ok4 := field()
		if !(ok1 && ok2 && ok3 && ok4) {
			return nil, nil
		}
		if string(n) == "MIT-MAGIC-COOKIE-1" && (len(num) == 0 || string(num) == display) {
			return n, d
		}
	}
}

func dialX() (*xconn, error) {
	display := os.Getenv("DISPLAY")
	colon := strings.LastIndex(display, ":")
	if colon < 0 {
		return nil, errors.New("no DISPLAY set (an X11 or XWayland session is required)")
	}
	if host := display[:colon]; host != "" && host != "unix" {
		return nil, fmt.Errorf("only local displays are supported, not %q", host)
	}
	num, _, _ := strings.Cut(display[colon+1:], ".")
	c, err := net.Dial("unix", "/tmp/.X11-unix/X"+num)
	if err != nil {
		c, err = net.Dial("unix", "@/tmp/.X11-unix/X"+num)
	}
	if err != nil {
		return nil, err
	}
	auth := os.Getenv("XAUTHORITY")
	if auth == "" {
		home, _ := os.UserHomeDir()
		auth = filepath.Join(home, ".Xauthority")
	}
	file, _ := os.ReadFile(auth)
	name, data := cookie(file, num)
	return handshake(c, name, data)
}

func handshake(c net.Conn, authName, authData []byte) (*xconn, error) {
	x := &xconn{c: c, r: bufio.NewReader(c)}
	req := make([]byte, 12+pad(len(authName))+pad(len(authData)))
	req[0] = 'l'
	le.PutUint16(req[2:], 11)
	le.PutUint16(req[6:], uint16(len(authName)))
	le.PutUint16(req[8:], uint16(len(authData)))
	copy(req[12:], authName)
	copy(req[12+pad(len(authName)):], authData)
	if _, err := c.Write(req); err != nil {
		return nil, err
	}
	head := make([]byte, 8)
	if _, err := io.ReadFull(x.r, head); err != nil {
		return nil, err
	}
	body := make([]byte, int(le.Uint16(head[6:]))*4)
	if _, err := io.ReadFull(x.r, body); err != nil {
		return nil, err
	}
	if head[0] != 1 {
		return nil, errors.New("the X server refused the connection")
	}
	if len(body) < 32 {
		return nil, errors.New("short X setup reply")
	}
	x.idBase = le.Uint32(body[4:])
	x.maxRequest = int(le.Uint16(body[18:]))
	screen := 32 + pad(int(le.Uint16(body[16:]))) + 8*int(body[21])
	if len(body) < screen+40 {
		return nil, errors.New("short X screen record")
	}
	s := body[screen:]
	x.root = le.Uint32(s)
	x.screenW, x.screenH = int(le.Uint16(s[20:])), int(le.Uint16(s[22:]))
	x.depth = int(s[38])
	if x.depth != 24 && x.depth != 32 {
		return nil, fmt.Errorf("unsupported colour depth %d", x.depth)
	}
	return x, nil
}

type xrect struct{ x, y, w, h uint16 }

// opaque turns the alpha channel into row runs for the window shape.
func opaque(pix []byte, w, h int) []xrect {
	var out []xrect
	for y := 0; y < h; y++ {
		start := -1
		for x := 0; x <= w; x++ {
			solid := x < w && pix[(y*w+x)*4+3] > 127
			if solid && start < 0 {
				start = x
			} else if !solid && start >= 0 {
				out = append(out, xrect{uint16(start), uint16(y), uint16(x - start), 1})
				start = -1
			}
		}
	}
	return out
}

func (x *xconn) putImage(window, gc uint32, pix []byte, w, h int) {
	rows := (x.maxRequest - 6) / w
	if rows < 1 {
		rows = 1
	}
	for y := 0; y < h; y += rows {
		n := min(rows, h-y)
		body := make([]byte, 20+w*n*4)
		le.PutUint32(body, window)
		le.PutUint32(body[4:], gc)
		le.PutUint16(body[8:], uint16(w))
		le.PutUint16(body[10:], uint16(n))
		le.PutUint16(body[14:], uint16(y))
		body[17] = byte(x.depth)
		copy(body[20:], pix[y*w*4:(y+n)*w*4])
		x.request(72, 2, body)
	}
}

func (x *xconn) shape(major byte, window uint32, rects []xrect) {
	body := make([]byte, 12+8*len(rects))
	le.PutUint32(body[4:], window)
	for i, r := range rects {
		o := 12 + 8*i
		le.PutUint16(body[o:], r.x)
		le.PutUint16(body[o+2:], r.y)
		le.PutUint16(body[o+4:], r.w)
		le.PutUint16(body[o+6:], r.h)
	}
	x.request(major, 1, body) // ShapeRectangles: set, bounding
}

// runX11 drives the pet on an established connection until quit or disconnect.
func runX11(x *xconn, app *App, scale int) error {
	if scale == 0 {
		scale = 1
		if x.screenH >= 1800 {
			scale = 2
		}
	}
	w, h := canvasW*scale, canvasH*scale

	name := []byte("SHAPE")
	q := make([]byte, 4+len(name))
	le.PutUint16(q, uint16(len(name)))
	copy(q[4:], name)
	x.request(98, 0, q)
	reply, err := x.message()
	if err != nil {
		return err
	}
	if reply[0] != 1 || reply[8] == 0 {
		return errors.New("the X server has no SHAPE extension")
	}
	shapeOp := reply[9]

	window, gc := x.idBase+1, x.idBase+2
	px, py := x.screenW-w-24, x.screenH-h-30
	home := image.Pt(px, py) // where the pet was put
	screen := image.Rect(0, 0, x.screenW, x.screenH)
	move := func(to image.Point) {
		px, py = to.X, to.Y
		x.request(12, 0, words(window, 0x1|0x2, uint32(int32(px)), uint32(int32(py))))
	}
	create := words(window, x.root)
	create = append(create, make([]byte, 12)...)
	le.PutUint16(create[8:], uint16(int16(px)))
	le.PutUint16(create[10:], uint16(int16(py)))
	le.PutUint16(create[12:], uint16(w))
	le.PutUint16(create[14:], uint16(h))
	le.PutUint16(create[18:], 1) // InputOutput
	// visual: copy from parent; override-redirect and event mask
	create = append(create, words(0, 0x200|0x800, 1, 0x4|0x8|0x8000)...)
	x.request(1, 0, create)
	x.request(55, 0, words(gc, window, 0))
	x.shape(shapeOp, window, nil)
	x.request(8, 0, words(window))

	messages := make(chan []byte, 64)
	failed := make(chan error, 1)
	go func() {
		for {
			m, err := x.message()
			if err != nil {
				failed <- err
				return
			}
			messages <- m
		}
	}()

	tick := time.NewTicker(time.Second / fps)
	defer tick.Stop()
	var cx, cy, grabX, grabY, ticks int
	var dragging, pressed bool
	var downX, downY int
	var last, lastShape []byte
	for {
		select {
		case err := <-failed:
			return err
		case m := <-messages:
			switch m[0] & 0x7f {
			case 0:
				return fmt.Errorf("X error %d on request %d", m[1], m[10])
			case 1: // pointer position
				cx, cy = int(int16(le.Uint16(m[16:]))), int(int16(le.Uint16(m[18:])))
				if pressed && !dragging && abs(cx-downX)+abs(cy-downY) > 3 {
					dragging, app.Painter.Dragging = true, true
					app.Painter.PickUp(py / scale)
				}
				if !pressed {
					box := app.Painter.Box()
					over := image.Pt((cx-px)/scale, (cy-py)/scale).In(box)
					app.Painter.Pointer(cx/scale, over, time.Now())
				}
				if dragging {
					move(image.Pt(cx-grabX, cy-grabY))
					app.Painter.Carried(px/scale, py/scale, time.Now())
				}
			case 4: // button press
				switch m[1] {
				case 1:
					pressed = true
					downX = px + int(int16(le.Uint16(m[24:])))
					downY = py + int(int16(le.Uint16(m[26:])))
					grabX, grabY = int(int16(le.Uint16(m[24:]))), int(int16(le.Uint16(m[26:])))
				case 2:
					return nil // middle click quits
				case 3:
					app.Painter.Dark = !app.Painter.Dark
				}
			case 5:
				if m[1] == 1 && !dragging {
					if pressed {
						app.Painter.Click(time.Now())
					}
					pressed = false
				} else if m[1] == 1 {
					pressed = false
					app.Painter.PutDown(py/scale, time.Now())
					dragging, app.Painter.Dragging = false, false
					app.Painter.shown = "" // measure the resting figure
					home = place(image.Pt(px, py), scale, app.Painter.Box(), screen)
					move(home)
				}
			case 12: // expose
				last = nil
			}
		case <-tick.C:
			x.request(38, 0, words(x.root))
			if !dragging {
				if want := place(home, scale, app.Painter.Box(), screen); want != image.Pt(px, py) {
					move(want)
				}
				app.Painter.BubbleBelow = noRoomAbove(py, scale, screen)
			}
			near, gx, gy := gaze(cx-px-w/2, cy-py-(petY+70)*scale, scale)
			pix := app.Picture(scale, near, gx, gy)
			if ticks++; ticks%(2*fps) == 0 {
				x.request(12, 0, words(window, 0x40, 0)) // stay above other windows
			}
			alpha := make([]byte, w*h)
			for i := range alpha {
				if pix[i*4+3] > 127 {
					alpha[i] = 1
				}
			}
			changed := !bytes.Equal(pix, last)
			if !bytes.Equal(alpha, lastShape) {
				x.shape(shapeOp, window, opaque(pix, w, h))
				lastShape, changed = alpha, true
			}
			if changed {
				x.putImage(window, gc, pix, w, h)
				last = append(last[:0], pix...)
			}
			if x.err != nil {
				return x.err
			}
		}
	}
}

func abs(v int) int {
	if v < 0 {
		return -v
	}
	return v
}
