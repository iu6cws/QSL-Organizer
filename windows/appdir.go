package main

import (
	"os"
	"path/filepath"
)

func appDir() string {
	base, err := os.UserConfigDir() // Windows: %APPDATA%
	if err != nil {
		base = os.TempDir()
	}
	d := filepath.Join(base, "QSLOrganizer")
	_ = os.MkdirAll(d, 0700)
	return d
}
