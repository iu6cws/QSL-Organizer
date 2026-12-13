//go:build windows

package main

import (
	"bufio"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

//go:embed ocr.ps1
var ocrScript string

type ocrWorker struct {
	mu  sync.Mutex
	cmd *exec.Cmd
	in  io.WriteCloser
	out *bufio.Reader
}

var worker = &ocrWorker{}

type ocrReply struct {
	OK    bool   `json:"ok"`
	Err   string `json:"err"`
	Pages int    `json:"pages"`
	Lines []struct {
		T string `json:"t"`
		H int    `json:"h"`
	} `json:"lines"`
}

func (w *ocrWorker) start() error {
	script := filepath.Join(appDir(), "ocr.ps1")
	// BOM UTF-8: PowerShell 5.1 legge correttamente gli accenti dello script
	if err := os.WriteFile(script, append([]byte{0xEF, 0xBB, 0xBF}, []byte(ocrScript)...), 0600); err != nil {
		return err
	}
	cmd := exec.Command("powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
	in, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	outp, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	w.cmd, w.in, w.out = cmd, in, bufio.NewReaderSize(outp, 1<<20)
	// prima riga: pronto
	line, err := w.readLine(60 * time.Second)
	if err != nil {
		w.stop()
		return fmt.Errorf("OCR di Windows non disponibile: %v", err)
	}
	var r ocrReply
	if json.Unmarshal([]byte(line), &r) != nil || !r.OK {
		w.stop()
		return errors.New("OCR di Windows non disponibile: " + line)
	}
	return nil
}

func (w *ocrWorker) stop() {
	if w.cmd != nil && w.cmd.Process != nil {
		_ = w.cmd.Process.Kill()
	}
	w.cmd, w.in, w.out = nil, nil, nil
}

func (w *ocrWorker) readLine(timeout time.Duration) (string, error) {
	type res struct {
		s   string
		err error
	}
	ch := make(chan res, 1)
	go func() {
		for {
			s, err := w.out.ReadString('\n')
			s = strings.TrimSpace(s)
			if err != nil || strings.HasPrefix(s, "{") {
				ch <- res{s, err}
				return
			}
		}
	}()
	select {
	case r := <-ch:
		return r.s, r.err
	case <-time.After(timeout):
		return "", errors.New("timeout")
	}
}

func (w *ocrWorker) call(args ...string) (*ocrReply, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for attempt := 0; attempt < 2; attempt++ {
		if w.cmd == nil {
			if err := w.start(); err != nil {
				return nil, err
			}
		}
		if _, err := io.WriteString(w.in, strings.Join(args, "\t")+"\n"); err != nil {
			w.stop()
			continue
		}
		line, err := w.readLine(120 * time.Second)
		if err != nil {
			w.stop()
			continue
		}
		var r ocrReply
		if err := json.Unmarshal([]byte(line), &r); err != nil {
			return nil, err
		}
		if !r.OK {
			return nil, errors.New(r.Err)
		}
		return &r, nil
	}
	return nil, errors.New("OCR: il processo non risponde")
}

// Se il file ha "spazzatura" iniziale o un'estensione sbagliata, crea una copia pulita temporanea
func prepareForOCR(path string) (string, bool, func(), error) {
	k := sniff(path)
	isPdf := (k != nil && k.Ext == "pdf") || (k == nil && ext(path) == "pdf")
	if k == nil || (k.Offset == 0 && ext(path) == k.Ext) || (k.Offset == 0 && knownExt[ext(path)]) {
		return path, isPdf, func() {}, nil
	}
	data, err := cleanData(path)
	if err != nil {
		return "", false, nil, err
	}
	tmp := filepath.Join(os.TempDir(), fmt.Sprintf("qslorg-%d.%s", time.Now().UnixNano(), k.Ext))
	if err := os.WriteFile(tmp, data, 0600); err != nil {
		return "", false, nil, err
	}
	return tmp, isPdf, func() { os.Remove(tmp) }, nil
}

func toLines(r *ocrReply) []OCRLine {
	var out []OCRLine
	for _, l := range r.Lines {
		out = append(out, OCRLine{l.T, float64(l.H) / 1000})
	}
	return out
}

func pdfFlag(b bool) string {
	if b {
		return "1"
	}
	return "0"
}

// OCR del file; se non trova un nominativo prova a ruotare la QSL. PDF: fronte e retro.
func ocrFile(path, own string) ([]OCRLine, error) {
	src, isPdf, cleanup, err := prepareForOCR(path)
	if err != nil {
		return nil, err
	}
	defer cleanup()
	first, err := worker.call("OCR", src, "0", "0", pdfFlag(isPdf))
	if err != nil {
		return nil, errors.New(T("Impossibile leggere il file: ", "Cannot read file: ") + err.Error())
	}
	pages := 1
	if isPdf && first.Pages > 1 {
		pages = 2
	}
	var all []OCRLine
	for page := 0; page < pages; page++ {
		var best []OCRLine
		for _, rot := range []int{0, 90, 270, 180} {
			var r *ocrReply
			if page == 0 && rot == 0 {
				r = first
			} else if r, err = worker.call("OCR", src, fmt.Sprint(rot), fmt.Sprint(page), pdfFlag(isPdf)); err != nil {
				break
			}
			lines := toLines(r)
			if rot == 0 {
				best = lines
			}
			if len(callCandidates(lines, own)) > 0 {
				best = lines
				break
			}
		}
		all = append(all, best...)
	}
	return all, nil
}

// Anteprima PNG per PDF, TIFF, HEIC (il browser non li mostra direttamente)
func renderPreview(path string) (string, error) {
	src, isPdf, cleanup, err := prepareForOCR(path)
	if err != nil {
		return "", err
	}
	defer cleanup()
	h := fileHash(path)
	if len(h) < 16 {
		return "", errors.New("file non leggibile")
	}
	out := filepath.Join(os.TempDir(), "qslorg-prev-"+h[:16]+".png")
	if _, err := os.Stat(out); err == nil {
		return out, nil
	}
	if _, err := worker.call("RENDER", src, out, pdfFlag(isPdf)); err != nil {
		return "", err
	}
	return out, nil
}
