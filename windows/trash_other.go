//go:build !windows

package main

import "os"

func moveToTrash(p string) error { return os.Remove(p) }
