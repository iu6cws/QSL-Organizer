//go:build windows

package main

import (
	"unsafe"

	"golang.org/x/sys/windows"
)

func blob(d []byte) *windows.DataBlob {
	if len(d) == 0 {
		return &windows.DataBlob{}
	}
	return &windows.DataBlob{Size: uint32(len(d)), Data: &d[0]}
}

func blobBytes(b windows.DataBlob) []byte {
	out := make([]byte, b.Size)
	copy(out, unsafe.Slice(b.Data, b.Size))
	windows.LocalFree(windows.Handle(unsafe.Pointer(b.Data)))
	return out
}

// protect cifra con DPAPI: solo il tuo utente Windows può decifrare
func protect(d []byte) ([]byte, error) {
	var out windows.DataBlob
	if err := windows.CryptProtectData(blob(d), nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return nil, err
	}
	return blobBytes(out), nil
}

func unprotect(d []byte) ([]byte, error) {
	var out windows.DataBlob
	if err := windows.CryptUnprotectData(blob(d), nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return nil, err
	}
	return blobBytes(out), nil
}
