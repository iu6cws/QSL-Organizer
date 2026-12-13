//go:build windows

package main

import (
	"fmt"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

type shFileOpStruct struct {
	hwnd                  uintptr
	wFunc                 uint32
	pFrom                 *uint16
	pTo                   *uint16
	fFlags                uint16
	fAnyOperationsAborted int32
	hNameMappings         uintptr
	lpszProgressTitle     *uint16
}

var procSHFileOperation = windows.NewLazySystemDLL("shell32.dll").NewProc("SHFileOperationW")

// Sposta il file nel Cestino di Windows (recuperabile)
func moveToTrash(p string) error {
	from, err := syscall.UTF16FromString(p)
	if err != nil {
		return err
	}
	from = append(from, 0) // doppio terminatore
	op := shFileOpStruct{wFunc: 3 /*FO_DELETE*/, pFrom: &from[0],
		fFlags: 0x40 | 0x10 | 0x4 | 0x400 /*ALLOWUNDO|NOCONFIRMATION|SILENT|NOERRORUI*/}
	r, _, _ := procSHFileOperation.Call(uintptr(unsafe.Pointer(&op)))
	if r != 0 {
		return fmt.Errorf("SHFileOperation 0x%x", r)
	}
	if op.fAnyOperationsAborted != 0 {
		return fmt.Errorf("operazione annullata")
	}
	return nil
}
