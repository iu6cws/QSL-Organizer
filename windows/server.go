package main

import (
	"embed"
	"encoding/json"
	"io/fs"
	"mime"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"time"
)

//go:embed web
var webFS embed.FS

var lastPing atomic.Int64

func jsonOut(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(v)
}

func readJSON(r *http.Request, v any) { _ = json.NewDecoder(r.Body).Decode(v) }

type rowOut struct {
	ID       int    `json:"id"`
	Name     string `json:"name"`
	Display  string `json:"display"`
	Subtitle string `json:"subtitle"`
}

func (m *Model) subtitle(it *Item) string {
	if it.Status == "done" {
		if it.Message != "" {
			return it.Message
		}
		return "→ " + m.relPath(it)
	}
	if it.Complete() {
		return m.relPath(it)
	}
	if it.Message != "" {
		return it.Message
	}
	if it.Status == "pending" {
		return T("da analizzare", "to analyze")
	}
	return "—"
}

func publicSettings(s Settings) map[string]any {
	b, _ := json.Marshal(s)
	var mp map[string]any
	_ = json.Unmarshal(b, &mp)
	delete(mp, "qrzKey")
	delete(mp, "lotwPass")
	delete(mp, "eqslPass")
	mp["hasQrzKey"] = s.QRZKey != ""
	mp["hasLotwPass"] = s.LoTWPass != ""
	mp["hasEqslPass"] = s.EQSLPass != ""
	mp["cacheInfo"] = strings.TrimSpace(strings.Join(nonEmpty(
		prefixed("QRZ ", cacheAge("qrz")), prefixed("LoTW ", cacheAge("lotw")), prefixed("eQSL ", cacheAge("eqsl"))), " · "))
	return mp
}

func prefixed(p, s string) string {
	if s == "" {
		return ""
	}
	return p + s
}

func nonEmpty(a ...string) []string {
	var out []string
	for _, s := range a {
		if s != "" {
			out = append(out, s)
		}
	}
	return out
}

func idParam(r *http.Request) int { id, _ := strconv.Atoi(r.URL.Query().Get("id")); return id }

func (m *Model) routes() *http.ServeMux {
	mux := http.NewServeMux()
	sub, _ := fs.Sub(webFS, "web")
	mux.Handle("/", http.FileServer(http.FS(sub)))

	mux.HandleFunc("/api/state", func(w http.ResponseWriter, r *http.Request) {
		lastPing.Store(time.Now().Unix())
		m.mu.Lock()
		defer m.mu.Unlock()
		rows := make([]rowOut, 0, len(m.items))
		ready, done := 0, 0
		for _, it := range m.items {
			d := it.Display()
			if d == "ready" {
				ready++
			}
			if d == "done" {
				done++
			}
			rows = append(rows, rowOut{it.ID, filepath.Base(it.Path), d, m.subtitle(it)})
		}
		jsonOut(w, map[string]any{"items": rows, "busy": m.busy || m.logLoading, "progress": m.progress, "logInfo": m.logInfo,
			"alert": m.alert, "autoDeleted": m.autoDeleted, "lastAction": m.lastAction, "ready": ready, "done": done,
			"english": m.S.English, "operation": m.S.Operation, "configured": m.S.SourceFolder != "" && m.S.DestFolder != "",
			"dups": len(m.dups)})
	})

	mux.HandleFunc("/api/alert/clear", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		m.alert = ""
		m.mu.Unlock()
		jsonOut(w, true)
	})

	mux.HandleFunc("/api/item", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		defer m.mu.Unlock()
		it, _ := m.find(idParam(r))
		if it == nil {
			jsonOut(w, nil)
			return
		}
		type cmp struct {
			Label, OCR, Log string
			State           int
		}
		rows := []cmp{}
		if it.Kind == "qsl" {
			q := it.LogQSO
			lc, ld, lt, lb, lm := "", "", "", "", ""
			if q != nil {
				lc, ld, lt, lb, lm = q.Call, ymd(q.Date), hm(q.Date), q.Band, q.Mode
			}
			st := func(a, b string, eq bool) int {
				if a == "" || b == "" {
					return 2
				}
				if eq {
					return 0
				}
				return 1
			}
			timeEq := false
			if len(it.OCRTime) == 5 && len(lt) == 5 {
				a := atoi(it.OCRTime[:2])*60 + atoi(it.OCRTime[3:])
				b := atoi(lt[:2])*60 + atoi(lt[3:])
				d := a - b
				if d < 0 {
					d = -d
				}
				timeEq = min(d, 1440-d) <= 5
			}
			rows = []cmp{
				{T("Nominativo", "Callsign"), it.OCRCall, lc, st(it.OCRCall, lc, canon(baseCall(it.OCRCall)) == canon(baseCall(lc)))},
				{T("Data", "Date"), ymd(it.OCRDate), ld, st(ymd(it.OCRDate), ld, ymd(it.OCRDate) == ld)},
				{T("Ora UTC", "Time UTC"), it.OCRTime, lt, st(it.OCRTime, lt, timeEq)},
				{T("Banda", "Band"), it.OCRBand, lb, st(it.OCRBand, lb, it.OCRBand == lb)},
				{T("Modo", "Mode"), it.OCRMode, lm, st(it.OCRMode, lm, it.OCRMode == lm || (isPhone(it.OCRMode) && isPhone(lm)))},
			}
		}
		type mOut struct {
			ID                     int
			Date, Time, Band, Mode string
		}
		var ms []mOut
		for i, q := range it.LogMatches {
			if i >= 25 {
				break
			}
			ms = append(ms, mOut{q.ID, ymd(q.Date), hm(q.Date), q.Band, q.Mode})
		}
		dest := ""
		if it.Complete() {
			dest = m.relPath(it)
		}
		jsonOut(w, map[string]any{"id": it.ID, "name": filepath.Base(it.Path), "path": it.Path, "kind": it.Kind,
			"awardName": it.AwardName, "call": it.Call, "country": it.Country, "date": ymd(it.Date), "band": it.Band,
			"mode": it.Mode, "ocrText": it.OCRText, "candidates": it.Candidates, "matches": ms, "fromLog": it.FromLog,
			"display": it.Display(), "message": it.Message, "compare": rows, "matched": it.LogQSO != nil, "dest": dest,
			"complete": it.Complete(), "bands": allBands, "modes": commonModes})
	})

	post := func(path string, f func(r *http.Request) any) {
		mux.HandleFunc(path, func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodPost {
				http.Error(w, "POST", http.StatusMethodNotAllowed)
				return
			}
			jsonOut(w, f(r))
		})
	}
	type idReq struct {
		ID    int    `json:"id"`
		Field string `json:"field"`
		Value string `json:"value"`
		QID   int    `json:"qid"`
	}
	post("/api/item/update", func(r *http.Request) any {
		var q idReq
		readJSON(r, &q)
		m.Update(q.ID, func(it *Item) {
			switch q.Field {
			case "country":
				it.Country = q.Value
			case "band":
				it.Band = q.Value
			case "mode":
				it.Mode = strings.ToUpper(q.Value)
			case "awardName":
				it.AwardName = q.Value
			case "date":
				if d, ok := parseYMD(q.Value); ok {
					it.Date, it.HasTime = d, false
				} else if strings.TrimSpace(q.Value) == "" {
					it.Date = time.Time{}
				}
			}
		})
		return true
	})
	post("/api/item/call", func(r *http.Request) any { var q idReq; readJSON(r, &q); m.CallEdited(q.ID, q.Value); return true })
	post("/api/item/use", func(r *http.Request) any { var q idReq; readJSON(r, &q); m.UseMatch(q.ID, q.QID); return true })
	post("/api/item/kind", func(r *http.Request) any { var q idReq; readJSON(r, &q); m.SetKind(q.ID, q.Value); return true })
	post("/api/item/prefix", func(r *http.Request) any { var q idReq; readJSON(r, &q); m.CountryFromPrefix(q.ID); return true })
	post("/api/item/analyze", func(r *http.Request) any { var q idReq; readJSON(r, &q); go m.Analyze(q.ID); return true })
	post("/api/item/organize", func(r *http.Request) any {
		var q idReq
		readJSON(r, &q)
		return map[string]int{"next": m.OrganizeOne(q.ID)}
	})
	post("/api/item/delete", func(r *http.Request) any {
		var q idReq
		readJSON(r, &q)
		return map[string]int{"next": m.DeleteManually(q.ID)}
	})
	post("/api/rescan", func(r *http.Request) any {
		m.mu.Lock()
		m.scanLocked()
		m.mu.Unlock()
		go m.AnalyzeAll(false)
		return true
	})
	post("/api/analyzeAll", func(r *http.Request) any { go m.AnalyzeAll(true); return true })
	post("/api/organizeReady", func(r *http.Request) any { m.OrganizeReady(); return true })
	post("/api/start", func(r *http.Request) any { go m.Start(); return true })
	post("/api/refreshDownloads", func(r *http.Request) any {
		go func() {
			m.ReloadLog(true)
			m.mu.Lock()
			m.relinkLocked()
			m.mu.Unlock()
		}()
		return true
	})

	mux.HandleFunc("/api/settings", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			var in map[string]any
			readJSON(r, &in)
			m.mu.Lock()
			s := m.S
			b, _ := json.Marshal(s)
			var cur map[string]any
			_ = json.Unmarshal(b, &cur)
			for k, v := range in {
				if (k == "qrzKey" || k == "lotwPass" || k == "eqslPass") && v == "" {
					continue // campo segreto lasciato vuoto = non cambiare
				}
				cur[k] = v
			}
			b, _ = json.Marshal(cur)
			_ = json.Unmarshal(b, &s)
			m.S = s
			english = s.English
			m.mu.Unlock()
			if err := saveSettings(s); err != nil {
				jsonOut(w, map[string]string{"error": err.Error()})
				return
			}
			jsonOut(w, true)
			return
		}
		m.mu.Lock()
		defer m.mu.Unlock()
		jsonOut(w, publicSettings(m.S))
	})

	mux.HandleFunc("/api/browse", func(w http.ResponseWriter, r *http.Request) {
		p, err := browse(r.URL.Query().Get("kind"), r.URL.Query().Get("start"))
		if err != nil {
			jsonOut(w, map[string]string{"error": err.Error()})
			return
		}
		jsonOut(w, map[string]string{"path": p})
	})

	// Pagina "Buy me a Coffee" di IU6CWS (offerta volontaria)
	mux.HandleFunc("/api/kofi", func(w http.ResponseWriter, r *http.Request) {
		openURL("https://ko-fi.com/iu6cws")
		jsonOut(w, true)
	})

	mux.HandleFunc("/api/open", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		target := m.S.DestFolder
		if id := idParam(r); id > 0 {
			if it, _ := m.find(id); it != nil {
				target = it.Path
			}
		}
		m.mu.Unlock()
		openPath(target)
		jsonOut(w, true)
	})

	mux.HandleFunc("/api/image", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		it, _ := m.find(idParam(r))
		path := ""
		if it != nil {
			path = it.Path
		}
		m.mu.Unlock()
		serveImage(w, path)
	})

	post("/api/dups/find", func(r *http.Request) any { m.FindDuplicates(); return true })
	mux.HandleFunc("/api/dups", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		defer m.mu.Unlock()
		type card struct {
			ID                                 int
			Name, Size, Call, Band, Mode, When string
		}
		type grp struct {
			Identical bool
			Keep      int
			Cards     []card
		}
		var out []grp
		for _, g := range m.dups {
			gg := grp{Identical: g.Identical, Keep: g.Keep}
			for _, id := range g.IDs {
				it, _ := m.find(id)
				if it == nil {
					continue
				}
				sz := ""
				if st, err := os.Stat(it.Path); err == nil {
					sz = humanSize(st.Size())
				}
				when := ymd(it.Date)
				if it.HasTime {
					when += " " + hm(it.Date) + " UTC"
				}
				gg.Cards = append(gg.Cards, card{id, filepath.Base(it.Path), sz, it.Call, it.Band, it.Mode, when})
			}
			out = append(out, gg)
		}
		jsonOut(w, out)
	})
	post("/api/dups/trash", func(r *http.Request) any {
		var in struct {
			Keep map[string]int `json:"keep"`
		}
		readJSON(r, &in)
		keep := map[int]int{}
		for k, v := range in.Keep {
			i, _ := strconv.Atoi(k)
			keep[i] = v
		}
		m.TrashDuplicates(keep)
		return true
	})

	mux.HandleFunc("/api/tree", func(w http.ResponseWriter, r *http.Request) {
		m.mu.Lock()
		defer m.mu.Unlock()
		tree := map[string]map[string][]map[string]any{}
		for _, it := range m.items {
			if !it.Complete() {
				continue
			}
			parts := strings.Split(m.relPath(it), "/")
			top, cat, file := parts[0], "", parts[len(parts)-1]
			if len(parts) == 3 {
				cat = parts[1]
			}
			if tree[top] == nil {
				tree[top] = map[string][]map[string]any{}
			}
			tree[top][cat] = append(tree[top][cat], map[string]any{"name": file, "done": it.Status == "done"})
		}
		jsonOut(w, map[string]any{"root": filepath.Base(m.S.DestFolder), "tree": tree})
	})
	return mux
}

func humanSize(n int64) string {
	switch {
	case n > 1<<20:
		return strconv.FormatFloat(float64(n)/(1<<20), 'f', 1, 64) + " MB"
	case n > 1<<10:
		return strconv.FormatInt(n>>10, 10) + " KB"
	}
	return strconv.FormatInt(n, 10) + " B"
}

func serveImage(w http.ResponseWriter, path string) {
	if path == "" {
		http.NotFound(w, nil)
		return
	}
	k := sniff(path)
	e := ext(path)
	if k != nil {
		e = k.Ext
	}
	if e == "pdf" || e == "tif" || e == "tiff" || e == "heic" || e == "heif" {
		if png, err := renderPreview(path); err == nil {
			if b, err := os.ReadFile(png); err == nil {
				w.Header().Set("Content-Type", "image/png")
				w.Header().Set("Cache-Control", "max-age=3600")
				_, _ = w.Write(b)
				return
			}
		}
	}
	data, err := cleanData(path)
	if err != nil {
		http.NotFound(w, nil)
		return
	}
	ct := mime.TypeByExtension("." + e)
	if e == "jpg" {
		ct = "image/jpeg"
	}
	if ct == "" {
		ct = "application/octet-stream"
	}
	w.Header().Set("Content-Type", ct)
	w.Header().Set("Cache-Control", "max-age=3600")
	_, _ = w.Write(data)
}
