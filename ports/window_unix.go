//go:build !windows

package main

func runWindow(app *App, scale int) error {
	x, err := dialX()
	if err != nil {
		return err
	}
	defer x.c.Close()
	return runX11(x, app, scale)
}
