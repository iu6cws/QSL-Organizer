package main

import (
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const version = "1.0.0"

func main() {
	// Istanza già aperta? riapri solo la finestra
	portFile := filepath.Join(appDir(), "port.txt")
	if b, err := os.ReadFile(portFile); err == nil {
		url := strings.TrimSpace(string(b))
		c := http.Client{Timeout: 2 * time.Second}
		if resp, err := c.Get(url + "/api/state"); err == nil {
			resp.Body.Close()
			openWindow(url)
			return
		}
	}

	m := newModel()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fatal(err)
	}
	url := fmt.Sprintf("http://%s", ln.Addr().String())
	_ = os.WriteFile(portFile, []byte(url), 0600)
	defer os.Remove(portFile)

	srv := &http.Server{Handler: m.routes()}
	go func() { _ = srv.Serve(ln) }()

	if m.S.SourceFolder != "" && m.S.DestFolder != "" {
		go m.Start()
	}
	lastPing.Store(time.Now().Unix() + 60) // tempo per aprire la finestra
	openWindow(url)

	// Chiusura: quando la finestra non chiede più aggiornamenti e non c'è lavoro in corso
	for {
		time.Sleep(5 * time.Second)
		m.mu.Lock()
		busy := m.busy || m.logLoading
		m.mu.Unlock()
		if !busy && time.Now().Unix()-lastPing.Load() > 25 {
			break
		}
	}
	stopWorker()
}
