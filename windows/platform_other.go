//go:build !windows

package main

import (
	"errors"
	"fmt"
	"os"
)

func openWindow(url string)                     { fmt.Println("Apri:", url) }
func openURL(url string)                        { fmt.Println("Apri:", url) }
func openPath(p string)                         {}
func browse(kind, start string) (string, error) { return "", errors.New("solo Windows") }
func fatal(err error)                           { fmt.Fprintln(os.Stderr, err); os.Exit(1) }
func stopWorker()                               {}
