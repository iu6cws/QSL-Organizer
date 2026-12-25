//go:build windows

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

func hidden(cmd *exec.Cmd) *exec.Cmd {
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
	return cmd
}

// Finestra dell'app: Microsoft Edge in modalità app (come QSL Manager)
func openWindow(url string) {
	candidates := []string{
		filepath.Join(os.Getenv("ProgramFiles(x86)"), `Microsoft\Edge\Application\msedge.exe`),
		filepath.Join(os.Getenv("ProgramFiles"), `Microsoft\Edge\Application\msedge.exe`),
		filepath.Join(os.Getenv("LocalAppData"), `Microsoft\Edge\Application\msedge.exe`),
	}
	for _, c := range candidates {
		if _, err := os.Stat(c); err == nil {
			prof := filepath.Join(appDir(), "edge")
			if exec.Command(c, "--app="+url, "--user-data-dir="+prof, "--window-size=1400,900",
				"--no-first-run", "--disable-features=Translate").Start() == nil {
				return
			}
		}
	}
	_ = exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
}

// openURL apre un indirizzo nel browser predefinito
func openURL(url string) {
	_ = exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
}

func openPath(p string) {
	if p == "" {
		return
	}
	if st, err := os.Stat(p); err == nil && !st.IsDir() {
		_ = exec.Command("explorer.exe", "/select,", p).Start()
		return
	}
	_ = exec.Command("explorer.exe", p).Start()
}

// Finestra di Windows per scegliere cartella o file (sempre in primo piano)
func browse(kind, start string) (string, error) {
	ps := `Add-Type -AssemblyName System.Windows.Forms
$f = New-Object System.Windows.Forms.Form
$f.TopMost = $true; $f.ShowInTaskbar = $false; $f.WindowState = 'Minimized'
$null = $f.Show(); $f.Hide()
`
	start = strings.ReplaceAll(start, "'", "''")
	if kind == "folder" {
		ps += `$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.ShowNewFolderButton = $true
if ('` + start + `' -ne '') { $d.SelectedPath = '` + start + `' }
if ($d.ShowDialog($f) -eq 'OK') { [Console]::Out.Write($d.SelectedPath) }`
	} else {
		ps += `$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Filter = 'Tutti i file (*.*)|*.*'
if ('` + start + `' -ne '') { $d.InitialDirectory = [System.IO.Path]::GetDirectoryName('` + start + `') }
if ($d.ShowDialog($f) -eq 'OK') { [Console]::Out.Write($d.FileName) }`
	}
	enc := utf16le(ps)
	out, err := hidden(exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", enc)).Output()
	if err != nil {
		return "", err
	}
	return strings.TrimSpace(string(out)), nil
}

func utf16le(s string) string {
	u := windows.StringToUTF16(s)
	u = u[:len(u)-1]
	b := unsafe.Slice((*byte)(unsafe.Pointer(&u[0])), len(u)*2)
	return base64Std(b)
}

func fatal(err error) {
	t, _ := windows.UTF16PtrFromString("QSL Organizer")
	m, _ := windows.UTF16PtrFromString(err.Error())
	windows.MessageBox(0, m, t, 0x10)
	os.Exit(1)
}

func stopWorker() {
	worker.mu.Lock()
	defer worker.mu.Unlock()
	worker.stop()
}
