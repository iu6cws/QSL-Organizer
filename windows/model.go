package main

import (
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

type Item struct {
	ID         int       `json:"id"`
	Path       string    `json:"path"`
	Kind       string    `json:"kind"` // qsl | award
	AwardName  string    `json:"awardName"`
	Call       string    `json:"call"`
	Country    string    `json:"country"`
	Date       time.Time `json:"-"`
	HasTime    bool      `json:"-"`
	Band       string    `json:"band"`
	Mode       string    `json:"mode"`
	OCRText    string    `json:"ocrText"`
	Candidates []string  `json:"candidates"`
	LogMatches []*LogQSO `json:"logMatches"`
	FromLog    bool      `json:"fromLog"`
	Status     string    `json:"status"` // pending analyzing analyzed done error
	Message    string    `json:"message"`
	OCRCall    string    `json:"ocrCall"`
	OCRDate    time.Time `json:"-"`
	OCRTime    string    `json:"ocrTime"`
	OCRBand    string    `json:"ocrBand"`
	OCRMode    string    `json:"ocrMode"`
	LogQSO     *LogQSO   `json:"logQSO"`
}

func (it *Item) Complete() bool {
	if it.Kind == "award" {
		return strings.TrimSpace(it.AwardName) != ""
	}
	return it.Call != "" && !it.Date.IsZero() && it.Band != "" && it.Mode != "" && it.Country != ""
}

func (it *Item) Display() string {
	if it.Status == "analyzed" {
		if it.Complete() {
			return "ready"
		}
		return "incomplete"
	}
	return it.Status
}

type DupGroup struct {
	IDs       []int `json:"ids"`
	Keep      int   `json:"keep"`
	Identical bool  `json:"identical"`
}

type Model struct {
	mu          sync.Mutex
	S           Settings
	log         LogStore
	prefixes    *PrefixDB
	items       []*Item
	nextID      int
	busy        bool
	logLoading  bool
	progress    float64
	logInfo     string
	alert       string
	autoDeleted int
	lastAction  string
	destKeys    map[string]bool
	destBySize  map[int64][]string
	dups        []DupGroup
}

func newModel() *Model {
	m := &Model{S: loadSettings(), prefixes: newPrefixDB(), destKeys: map[string]bool{}, destBySize: map[int64][]string{}}
	english = m.S.English
	return m
}

func (m *Model) find(id int) (*Item, int) {
	for i, it := range m.items {
		if it.ID == id {
			return it, i
		}
	}
	return nil, -1
}

var knownExt = map[string]bool{"jpg": true, "jpeg": true, "png": true, "heic": true, "heif": true, "tif": true, "tiff": true,
	"gif": true, "bmp": true, "webp": true, "pdf": true}
var maybeImgExt = map[string]bool{"php": true, "htm": true, "html": true, "cfm": true, "asp": true, "aspx": true, "jsp": true,
	"bin": true, "dat": true, "tmp": true, "download": true, "": true}

func ext(p string) string { return strings.ToLower(strings.TrimPrefix(filepath.Ext(p), ".")) }

func (m *Model) destPath() string {
	if m.S.DestFolder == "" {
		return ""
	}
	p, _ := filepath.Abs(m.S.DestFolder)
	return strings.ToLower(filepath.Clean(p))
}

func (m *Model) insideDest(p string) bool {
	d := m.destPath()
	if d == "" {
		return false
	}
	a, _ := filepath.Abs(p)
	a = strings.ToLower(filepath.Clean(a))
	return a == d || strings.HasPrefix(a, d+string(filepath.Separator))
}

// ---------- caricamento ----------

func (m *Model) Start() {
	m.mu.Lock()
	if m.busy {
		m.mu.Unlock()
		return
	}
	m.mu.Unlock()
	m.ReloadLog(false)
	m.mu.Lock()
	m.scanLocked()
	m.buildDestIndexLocked()
	m.purgeIdenticalLocked()
	m.relinkLocked()
	m.mu.Unlock()
	m.AnalyzeAll(false)
}

func (m *Model) ReloadLog(force bool) {
	m.mu.Lock()
	if m.logLoading {
		m.mu.Unlock()
		return
	}
	m.logLoading = true
	s := m.S
	m.logInfo = T("Caricamento log…", "Loading log…")
	m.mu.Unlock()

	m.prefixes.LoadCty(s.CtyPath)
	var sources [][]*LogQSO
	var parts, errs []string
	run := func(name string, f func() ([]*LogQSO, error)) {
		q, err := f()
		if err != nil {
			errs = append(errs, name+": "+err.Error())
			return
		}
		sources = append(sources, q)
		parts = append(parts, fmt.Sprintf("%s %d", name, len(q)))
	}
	if s.UseQRZ {
		run("QRZ", func() ([]*LogQSO, error) { return loadQRZ(s.QRZKey, force) })
	}
	if s.UseLoTW {
		run("LoTW", func() ([]*LogQSO, error) { return loadLoTW(s.LoTWUser, s.LoTWPass, force) })
	}
	if s.UseEQSL {
		run("eQSL", func() ([]*LogQSO, error) { return loadEQSL(s.EQSLUser, s.EQSLPass, s.EQSLNick, force) })
	}
	if s.UseADIF {
		run("ADIF", func() ([]*LogQSO, error) { return loadADIFFile(s.ADIFPath) })
	}
	merged := mergeLogs(sources)

	m.mu.Lock()
	defer m.mu.Unlock()
	m.logLoading = false
	m.log.Set(merged)
	switch {
	case len(parts) == 0 && len(errs) == 0:
		m.logInfo = T("Nessun log: solo OCR", "No log: OCR only")
	case len(parts) > 1:
		m.logInfo = strings.Join(parts, " · ") + fmt.Sprintf(" → %d QSO", len(merged))
	default:
		m.logInfo = strings.Join(parts, " · ") + " QSO"
	}
	if m.prefixes.CtyLoaded > 0 {
		m.logInfo += fmt.Sprintf(" · cty.dat: %d", m.prefixes.CtyLoaded)
	}
	if len(errs) > 0 {
		m.logInfo += "\n⚠ " + strings.Join(errs, " · ")
		m.alert = strings.Join(errs, "\n")
	}
}

func (m *Model) scanLocked() {
	if m.S.SourceFolder == "" {
		m.items = nil
		return
	}
	existing := map[string]*Item{}
	for _, it := range m.items {
		existing[strings.ToLower(it.Path)] = it
	}
	var found []string
	_ = filepath.WalkDir(m.S.SourceFolder, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if strings.HasPrefix(d.Name(), ".") && p != m.S.SourceFolder {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			if p != m.S.SourceFolder && m.insideDest(p) {
				return filepath.SkipDir
			}
			return nil
		}
		e := ext(p)
		if knownExt[e] || (maybeImgExt[e] && sniff(p) != nil) {
			found = append(found, p)
		}
		return nil
	})
	sort.Slice(found, func(a, b int) bool { return strings.ToLower(found[a]) < strings.ToLower(found[b]) })
	var items []*Item
	for _, p := range found {
		if it, ok := existing[strings.ToLower(p)]; ok {
			items = append(items, it)
		} else {
			m.nextID++
			items = append(items, &Item{ID: m.nextID, Path: p, Kind: "qsl", Status: "pending"})
		}
	}
	m.items = items
}

// ---------- analisi ----------

func (m *Model) AnalyzeAll(force bool) {
	m.mu.Lock()
	if m.busy {
		m.mu.Unlock()
		return
	}
	m.busy = true
	var ids []int
	for _, it := range m.items {
		if (force && it.Status != "done") || (!force && it.Status == "pending") {
			ids = append(ids, it.ID)
		}
	}
	m.progress = 0
	m.mu.Unlock()
	for n, id := range ids {
		m.mu.Lock()
		m.progress = float64(n) / math.Max(float64(len(ids)), 1)
		m.mu.Unlock()
		m.Analyze(id)
	}
	m.mu.Lock()
	m.busy, m.progress = false, 1
	m.mu.Unlock()
}

func (m *Model) Analyze(id int) {
	m.mu.Lock()
	it, _ := m.find(id)
	if it == nil {
		m.mu.Unlock()
		return
	}
	it.Status = "analyzing"
	path, own := it.Path, m.S.OwnCall
	m.mu.Unlock()

	lines, err := ocrFile(path, own)

	m.mu.Lock()
	defer m.mu.Unlock()
	it, _ = m.find(id)
	if it == nil {
		return
	}
	if err != nil {
		it.Status, it.Message = "error", err.Error()
		return
	}
	stem := strings.TrimSuffix(filepath.Base(path), filepath.Ext(path))
	lines = append(lines, OCRLine{strings.ReplaceAll(stem, "_", " "), 0.08})
	var txt []string
	for _, l := range lines {
		txt = append(txt, l.Text)
	}
	it.OCRText = strings.Join(txt, "\n")
	p := parse(lines, own)
	p.Calls = m.mergeLoose(p.Calls, lines, own)
	if isAward(lines, own) {
		it.Kind = "award"
		it.AwardName = awardName(lines, own)
		if len(p.Dates) > 0 {
			it.Date = p.Dates[0]
		}
		it.Message = T("Riconosciuto come diploma", "Recognized as an award")
		it.Status = "analyzed"
		m.removeIfOrganizedLocked(it)
		return
	}
	it.Kind = "qsl"
	it.Candidates = m.rank(p.Calls)
	it.Call = ""
	if len(it.Candidates) > 0 {
		it.Call = it.Candidates[0]
	}
	m.fill(it, p)
	it.Status = "analyzed"
	m.removeIfOrganizedLocked(it)
}

func (m *Model) parsedFromText(it *Item) Parsed {
	var lines []OCRLine
	for _, l := range strings.Split(it.OCRText, "\n") {
		lines = append(lines, OCRLine{l, 0.01})
	}
	p := parse(lines, m.S.OwnCall)
	p.Calls = m.mergeLoose(p.Calls, lines, m.S.OwnCall)
	return p
}

func (m *Model) mergeLoose(calls []string, lines []OCRLine, own string) []string {
	if m.log.Count == 0 {
		return calls
	}
	maxH := 0.0
	for _, l := range lines {
		maxH = math.Max(maxH, l.Height)
	}
	ownBase := baseCall(own)
	type f struct {
		c string
		h float64
	}
	var found []f
	for _, lt := range looseTokens(lines) {
		if !(len(lt.T) >= 4 || lt.AfterDE) || !(lt.H >= maxH*0.45 || lt.AfterDE) {
			continue
		}
		real := m.log.LookupLoose(lt.T)
		if real == "" || real == ownBase {
			continue
		}
		dup := false
		for i := range found {
			if found[i].c == real {
				found[i].h += lt.H
				dup = true
			}
		}
		if !dup {
			h := lt.H
			if lt.AfterDE {
				h += 0.05
			}
			found = append(found, f{real, h})
		}
	}
	sort.SliceStable(found, func(a, b int) bool { return found[a].h > found[b].h })
	var out []string
	seen := map[string]bool{}
	for _, x := range found {
		if !seen[x.c] {
			seen[x.c] = true
			out = append(out, x.c)
		}
	}
	for _, c := range calls {
		if !seen[c] {
			seen[c] = true
			out = append(out, c)
		}
	}
	return out
}

func (m *Model) rank(calls []string) []string {
	var inLog, other []string
	seen := map[string]bool{}
	for _, c := range calls {
		if r := m.log.Resolve(c); r != "" {
			real := r
			if strings.Contains(c, "/") && baseCall(c) == r {
				real = c
			}
			if !seen[real] {
				seen[real] = true
				inLog = append(inLog, real)
			}
		} else if !seen[c] {
			seen[c] = true
			other = append(other, c)
		}
	}
	return append(inLog, other...)
}

func modeMatches(ocr []string, mode string) bool {
	for _, o := range ocr {
		if o == mode || (isPhone(o) && isPhone(mode)) {
			return true
		}
	}
	return false
}

func containsStr(a []string, s string) bool {
	for _, x := range a {
		if x == s {
			return true
		}
	}
	return false
}

// nominativo → data → ora → frequenza/banda → modo
func (m *Model) score(q *LogQSO, call string, p Parsed) float64 {
	s := 0.0
	cc, qc := canon(baseCall(call)), canon(baseCall(q.Call))
	pts := 0.0
	if cc != "" {
		switch editDistance(cc, qc) {
		case 0:
			pts = 100
		case 1:
			pts = 60
		case 2:
			pts = 25
		}
	}
	for _, w := range p.Words {
		if len(w) < 4 && len(w) != len(qc) {
			continue
		}
		d := editDistance(canon(w), qc)
		if d == 0 {
			pts = math.Max(pts, 90)
		} else if d == 1 && len(qc) >= 4 {
			pts = math.Max(pts, 50)
		}
	}
	s += pts
	weak := len(p.Dates) == 0
	days := p.Dates
	if weak {
		days = p.WeakDates
	}
	dd := 999
	for _, d := range days {
		dd = min(dd, dayDiff(d, q.Date))
	}
	if dd < 999 && !(weak && dd != 0) {
		if weak {
			s += 45
		} else {
			switch {
			case dd == 0:
				s += 60
			case dd == 1:
				s += 20
			case dd > 3:
				s -= 40
			}
		}
		if p.Time != nil {
			mins := 9999.0
			for _, d := range days {
				mins = math.Min(mins, math.Abs(withTime(d, p.Time[0], p.Time[1]).Sub(q.Date).Minutes()))
			}
			switch {
			case mins <= 3:
				s += 60
			case mins <= 15:
				s += 35
			case mins <= 60:
				s += 10
			case mins > 180:
				s -= 20
			}
		}
	} else if p.Time != nil {
		qd := q.Date.UTC()
		diff := int(math.Abs(float64(qd.Hour()*60 + qd.Minute() - (p.Time[0]*60 + p.Time[1]))))
		diff = min(diff, 1440-diff)
		if diff <= 3 {
			s += 40
		} else if diff <= 15 {
			s += 20
		}
	}
	if len(p.Bands) > 0 {
		if containsStr(p.Bands, q.Band) {
			s += 30
		} else {
			s -= 30
		}
	}
	if len(p.Modes) > 0 {
		if modeMatches(p.Modes, q.Mode) {
			s += 15
		} else {
			s -= 10
		}
	}
	return s
}

func (m *Model) findInLog(it *Item, p Parsed) *LogQSO {
	if m.log.Count == 0 {
		return nil
	}
	cands := map[int]*LogQSO{}
	var exact []*LogQSO
	if it.Call != "" {
		exact = m.log.Matches(it.Call)
	}
	for _, q := range exact {
		cands[q.ID] = q
	}
	for _, d := range p.Dates {
		for _, off := range []int{-1, 0, 1} {
			for _, q := range m.log.OnDay(d.AddDate(0, 0, off)) {
				cands[q.ID] = q
			}
		}
	}
	if len(cands) == 0 {
		return nil
	}
	type sc struct {
		q *LogQSO
		s float64
	}
	var list []sc
	for _, q := range cands {
		list = append(list, sc{q, m.score(q, it.Call, p)})
	}
	sort.Slice(list, func(a, b int) bool { return list[a].s > list[b].s })
	best := list[0]
	if len(exact) == 1 && best.q.ID == exact[0].ID {
		dateOK := len(p.Dates) == 0
		for _, d := range p.Dates {
			if dayDiff(d, best.q.Date) <= 3 {
				dateOK = true
			}
		}
		bandOK := len(p.Bands) == 0 || containsStr(p.Bands, best.q.Band)
		if dateOK && bandOK {
			return best.q
		}
	}
	if best.s < 130 {
		return nil
	}
	if len(list) > 1 && best.s-list[1].s < 20 {
		return nil
	}
	return best.q
}

func (m *Model) apply(q *LogQSO, it *Item) {
	it.LogQSO = q
	it.Call = q.Call
	it.Date = q.Date
	it.HasTime = true
	it.Band = q.Band
	it.Mode = q.Mode
	if q.Country != "" {
		it.Country = normalizeCountry(q.Country)
	} else {
		it.Country = m.prefixes.Country(q.Call)
	}
	it.FromLog = true
	it.Message = T("Dati presi dal log", "Data taken from log")
}

func (m *Model) fill(it *Item, p Parsed) {
	it.FromLog, it.Message, it.LogQSO = false, "", nil
	it.OCRCall = it.Call
	it.OCRDate = time.Time{}
	if len(p.Dates) > 0 {
		it.OCRDate = p.Dates[0]
	}
	it.OCRTime = ""
	if p.Time != nil {
		it.OCRTime = fmt.Sprintf("%02d:%02d", p.Time[0], p.Time[1])
	}
	it.OCRBand, it.OCRMode = "", ""
	if len(p.Bands) > 0 {
		it.OCRBand = p.Bands[0]
	}
	if len(p.Modes) > 0 {
		it.OCRMode = p.Modes[0]
	}
	if r := m.log.Resolve(it.Call); r != "" && baseCall(it.Call) != r && !strings.Contains(it.Call, "/") {
		it.Call = r
	}
	it.LogMatches = nil
	if it.Call != "" {
		it.LogMatches = m.log.Matches(it.Call)
	}
	if q := m.findInLog(it, p); q != nil {
		if it.OCRDate.IsZero() {
			for _, wd := range p.WeakDates {
				if dayDiff(wd, q.Date) == 0 {
					it.OCRDate = wd
				}
			}
		}
		read := it.OCRCall
		m.apply(q, it)
		it.LogMatches = m.log.Matches(q.Call)
		if read != "" && canon(baseCall(read)) != canon(baseCall(q.Call)) {
			it.Message = T("Nominativo corretto dal log: ", "Callsign corrected from log: ") + read + " → " + q.Call
		} else if read == "" {
			it.Message = T("Trovato nel log per data, ora, banda e modo", "Found in log by date, time, band and mode")
		}
		return
	}
	it.Date, it.HasTime = time.Time{}, false
	if len(p.Dates) > 0 {
		it.Date = p.Dates[0]
		if p.Time != nil {
			it.Date, it.HasTime = withTime(it.Date, p.Time[0], p.Time[1]), true
		}
	}
	it.Band, it.Mode = it.OCRBand, it.OCRMode
	it.Country = m.prefixes.Country(it.Call)
	switch {
	case it.Call == "":
		it.Message = T("Nominativo non riconosciuto", "Callsign not recognized")
	case len(it.LogMatches) > 0 && len(p.Dates) > 0:
		it.Message = fmt.Sprintf(T("Il QSO del %s con %s non è nel log: dati presi dalla QSL", "QSO of %s with %s is not in the log: data taken from the QSL"), ymd(p.Dates[0]), it.Call)
	case len(it.LogMatches) > 1:
		it.Message = fmt.Sprintf(T("%d QSO nel log con %s: scegli quale", "%d QSOs in log with %s: pick one"), len(it.LogMatches), it.Call)
	case len(it.LogMatches) == 0 && m.log.Count > 0:
		it.Message = T("Nominativo non trovato nel log", "Callsign not found in log")
	}
}

func (m *Model) relinkLocked() {
	for _, it := range m.items {
		if it.Status != "analyzed" || it.Kind != "qsl" || it.OCRText == "" {
			continue
		}
		p := m.parsedFromText(it)
		if m.log.Count > 0 {
			r := m.rank(p.Calls)
			if len(r) > 0 {
				it.Candidates = r
				if m.log.Has(r[0]) && !m.log.Has(it.Call) {
					it.Call = r[0]
				}
			}
		}
		m.fill(it, p)
	}
	for _, it := range append([]*Item{}, m.items...) {
		m.removeIfOrganizedLocked(it)
	}
}

// ---------- azioni dal pannello ----------

func (m *Model) Update(id int, f func(it *Item)) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if it, _ := m.find(id); it != nil {
		f(it)
		if it.Status != "done" && it.Status != "pending" && it.Status != "analyzing" {
			it.Status = "analyzed"
		}
	}
}

func (m *Model) CallEdited(id int, call string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	it, _ := m.find(id)
	if it == nil {
		return
	}
	it.Call = strings.ToUpper(strings.TrimSpace(call))
	m.fill(it, m.parsedFromText(it))
	if it.Status != "done" {
		it.Status = "analyzed"
	}
}

func (m *Model) UseMatch(id, qid int) {
	m.mu.Lock()
	defer m.mu.Unlock()
	it, _ := m.find(id)
	if it == nil {
		return
	}
	for _, q := range it.LogMatches {
		if q.ID == qid {
			m.apply(q, it)
		}
	}
	if it.Status != "done" {
		it.Status = "analyzed"
	}
}

func (m *Model) SetKind(id int, kind string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	it, _ := m.find(id)
	if it == nil {
		return
	}
	it.Kind = kind
	if kind == "award" {
		if it.AwardName == "" {
			var lines []OCRLine
			for _, l := range strings.Split(it.OCRText, "\n") {
				lines = append(lines, OCRLine{l, 0.01})
			}
			it.AwardName = awardName(lines, m.S.OwnCall)
		}
		it.Message = ""
	} else {
		p := m.parsedFromText(it)
		if it.Call == "" {
			it.Candidates = m.rank(p.Calls)
			if len(it.Candidates) > 0 {
				it.Call = it.Candidates[0]
			}
		}
		m.fill(it, p)
	}
	if it.Status != "done" && it.Status != "pending" {
		it.Status = "analyzed"
	}
}

func (m *Model) CountryFromPrefix(id int) {
	m.Update(id, func(it *Item) {
		if c := m.prefixes.Country(it.Call); c != "" {
			it.Country = c
		}
	})
}

// ---------- organizzazione ----------

func (m *Model) category(mode string) string {
	u := strings.ToUpper(mode)
	if u == "CW" {
		return m.S.CWFolder
	}
	if isPhone(u) {
		return m.S.PhoneFolder
	}
	return m.S.DigiFolder
}

func (m *Model) baseName(it *Item) string {
	if it.Kind == "award" {
		n := cleanName(it.AwardName)
		if !it.Date.IsZero() {
			n += "_" + ymd(it.Date)
		}
		return n
	}
	n := cleanName(strings.ToUpper(it.Call)) + "_" + ymd(it.Date) + "_" + it.Band
	if m.S.AppendDigiMode && m.category(it.Mode) == m.S.DigiFolder {
		n += "_" + cleanName(strings.ToUpper(it.Mode))
	}
	return n
}

func realExt(p string) string {
	e := ext(p)
	if k := sniff(p); k != nil {
		if k.Ext == "jpg" && e == "jpeg" {
			return "jpeg"
		}
		if k.Ext == "tif" && e == "tiff" {
			return "tiff"
		}
		return k.Ext
	}
	return e
}

func (m *Model) folderOf(it *Item) string {
	if it.Kind == "award" {
		return cleanName(m.S.AwardFolder)
	}
	return cleanName(it.Country) + "/" + m.category(it.Mode)
}

func (m *Model) relPath(it *Item) string {
	return m.folderOf(it) + "/" + m.baseName(it) + "." + realExt(it.Path)
}

func sameFile(a, b string) bool {
	sa, err1 := os.Stat(a)
	sb, err2 := os.Stat(b)
	if err1 != nil || err2 != nil || sa.Size() != sb.Size() {
		return false
	}
	return fileHash(a) == fileHash(b)
}

func fileHash(p string) string {
	f, err := os.Open(p)
	if err != nil {
		return ""
	}
	defer f.Close()
	h := sha256.New()
	_, _ = io.Copy(h, f)
	return fmt.Sprintf("%x", h.Sum(nil))
}

func (m *Model) perform(it *Item) (string, error) {
	if m.S.DestFolder == "" {
		return "", errors.New(T("Cartella di destinazione non impostata", "Destination folder not set"))
	}
	dir := filepath.Join(m.S.DestFolder, filepath.FromSlash(m.folderOf(it)))
	if err := os.MkdirAll(dir, 0755); err != nil {
		return "", err
	}
	base, e := m.baseName(it), realExt(it.Path)
	k := sniff(it.Path)
	dirty := k != nil && k.Offset > 0
	target := filepath.Join(dir, base+"."+e)
	for n := 2; ; n++ {
		if _, err := os.Stat(target); err != nil {
			break
		}
		if sameFile(target, it.Path) {
			return target, nil
		}
		if dirty {
			if d, err := cleanData(it.Path); err == nil {
				if t, err := os.ReadFile(target); err == nil && string(t) == string(d) {
					return target, nil
				}
			}
		}
		target = filepath.Join(dir, fmt.Sprintf("%s_%d.%s", base, n, e))
	}
	data, err := cleanData(it.Path)
	if err != nil {
		return "", err
	}
	if !dirty && m.S.Operation == "move" {
		if err := os.Rename(it.Path, target); err == nil {
			return target, nil
		}
	}
	if err := os.WriteFile(target, data, 0644); err != nil {
		return "", err
	}
	if st, err := os.Stat(it.Path); err == nil {
		_ = os.Chtimes(target, st.ModTime(), st.ModTime())
	}
	if m.S.Operation == "move" {
		if err := os.Remove(it.Path); err != nil {
			return target, err
		}
	}
	return target, nil
}

func (m *Model) organizeItemLocked(it *Item) error {
	target, err := m.perform(it)
	if err != nil {
		return err
	}
	m.addDestLocked(target)
	it.Status = "done"
	it.Message = "→ " + m.relPath(it)
	if m.S.Operation == "move" {
		it.Path = target
	}
	return nil
}

func (m *Model) OrganizeReady() {
	m.mu.Lock()
	defer m.mu.Unlock()
	ok, skipped := 0, 0
	var errs []string
	for _, it := range m.items {
		if it.Display() != "ready" {
			continue
		}
		if err := m.organizeItemLocked(it); err != nil {
			errs = append(errs, filepath.Base(it.Path)+": "+err.Error())
		} else {
			ok++
		}
	}
	msg := fmt.Sprintf(T("QSL organizzate: %d", "QSLs organized: %d"), ok)
	if skipped > 0 {
		msg += fmt.Sprintf("\n"+T("Saltate: %d", "Skipped: %d"), skipped)
	}
	if len(errs) > 0 {
		if len(errs) > 10 {
			errs = errs[:10]
		}
		msg += "\n\n" + strings.Join(errs, "\n")
	}
	m.alert = msg
}

// Organizza una QSL, ricarica la cartella e restituisce la prossima da sistemare
func (m *Model) OrganizeOne(id int) int {
	m.mu.Lock()
	defer m.mu.Unlock()
	it, i := m.find(id)
	if it == nil || !it.Complete() || it.Status == "done" {
		return id
	}
	if err := m.organizeItemLocked(it); err != nil {
		m.alert = filepath.Base(it.Path) + ": " + err.Error()
		return id
	}
	m.lastAction = "✓ " + m.relPath(it)
	m.scanLocked()
	return m.nextPendingLocked(i)
}

func (m *Model) nextPendingLocked(from int) int {
	n := len(m.items)
	if n == 0 {
		return 0
	}
	from = max(0, min(from, n-1))
	for k := 0; k < n; k++ {
		it := m.items[(from+k)%n]
		if it.Status != "done" {
			return it.ID
		}
	}
	return m.items[0].ID
}

func (m *Model) DeleteManually(id int) int {
	m.mu.Lock()
	defer m.mu.Unlock()
	it, i := m.find(id)
	if it == nil {
		return 0
	}
	if err := moveToTrash(it.Path); err != nil {
		m.alert = T("Impossibile cancellare ", "Cannot delete ") + filepath.Base(it.Path) + ": " + err.Error()
		return id
	}
	m.items = append(m.items[:i], m.items[i+1:]...)
	if len(m.items) == 0 {
		return 0
	}
	return m.items[min(i, len(m.items)-1)].ID
}

// ---------- cartella organizzata ----------

var suffixN = regexp.MustCompile(`_\d+$`)

func destKey(folder, stem string) string {
	return strings.ToLower(folder + "/" + suffixN.ReplaceAllString(stem, ""))
}

func (m *Model) buildDestIndexLocked() {
	m.destKeys, m.destBySize = map[string]bool{}, map[int64][]string{}
	if m.S.DestFolder == "" {
		return
	}
	_ = filepath.WalkDir(m.S.DestFolder, func(p string, d os.DirEntry, err error) error {
		if err != nil || d.IsDir() || strings.HasPrefix(d.Name(), ".") {
			return nil
		}
		if knownExt[ext(p)] {
			m.addDestLocked(p)
		}
		return nil
	})
}

func (m *Model) addDestLocked(p string) {
	m.destKeys[destKey(filepath.Base(filepath.Dir(p)), strings.TrimSuffix(filepath.Base(p), filepath.Ext(p)))] = true
	if st, err := os.Stat(p); err == nil {
		m.destBySize[st.Size()] = append(m.destBySize[st.Size()], p)
	}
}

func (m *Model) existsInDest(it *Item) bool {
	if !it.Complete() {
		return false
	}
	folder := cleanName(m.S.AwardFolder)
	if it.Kind != "award" {
		folder = m.category(it.Mode)
	}
	return m.destKeys[destKey(folder, m.baseName(it))]
}

func (m *Model) identicalInDest(p string) bool {
	st, err := os.Stat(p)
	if err != nil {
		return false
	}
	for _, c := range m.destBySize[st.Size()] {
		if fileHash(c) == fileHash(p) {
			return true
		}
	}
	return false
}

func (m *Model) trashSourceLocked(it *Item) bool {
	if m.insideDest(it.Path) {
		return false
	}
	if err := moveToTrash(it.Path); err != nil {
		return false
	}
	if _, i := m.find(it.ID); i >= 0 {
		m.items = append(m.items[:i], m.items[i+1:]...)
	}
	m.autoDeleted++
	return true
}

func (m *Model) purgeIdenticalLocked() {
	for _, it := range append([]*Item{}, m.items...) {
		if it.Status == "done" || m.insideDest(it.Path) || !m.identicalInDest(it.Path) {
			continue
		}
		if m.S.AutoDeleteExisting {
			m.trashSourceLocked(it)
		} else {
			it.Status = "done"
			it.Message = T("Già presente nella cartella organizzata", "Already in the organized folder")
		}
	}
}

func (m *Model) removeIfOrganizedLocked(it *Item) {
	if it.Status != "analyzed" || m.insideDest(it.Path) {
		return
	}
	if !m.existsInDest(it) && !m.identicalInDest(it.Path) {
		return
	}
	if m.S.AutoDeleteExisting {
		m.trashSourceLocked(it)
	} else {
		it.Status = "done"
		it.Message = "→ " + m.relPath(it)
	}
}

// ---------- duplicati ----------

func (m *Model) FindDuplicates() {
	m.mu.Lock()
	if m.busy {
		m.mu.Unlock()
		return
	}
	m.busy = true
	type f struct {
		id   int
		path string
	}
	var files []f
	for _, it := range m.items {
		files = append(files, f{it.ID, it.Path})
	}
	m.mu.Unlock()

	hashes := map[int]string{}
	for _, x := range files {
		hashes[x.id] = fileHash(x.path)
	}

	m.mu.Lock()
	defer m.mu.Unlock()
	m.busy = false
	parent := map[int]int{}
	for _, it := range m.items {
		parent[it.ID] = it.ID
	}
	var root func(int) int
	root = func(x int) int {
		for parent[x] != x {
			x = parent[x]
		}
		return x
	}
	join := func(a, b int) {
		ra, rb := root(a), root(b)
		if ra != rb {
			parent[rb] = ra
		}
	}
	byHash := map[string][]int{}
	for id, h := range hashes {
		if h != "" {
			byHash[h] = append(byHash[h], id)
		}
	}
	for _, ids := range byHash {
		for _, x := range ids[1:] {
			join(ids[0], x)
		}
	}
	tol := float64(max(m.S.DupMinutes, 0) * 60)
	byQSO := map[string][]*Item{}
	for _, it := range m.items {
		if it.Kind == "qsl" && it.HasTime && !it.Date.IsZero() && it.Call != "" && it.Band != "" {
			mode := strings.ToUpper(it.Mode)
			if isPhone(mode) {
				mode = "SSB"
			}
			k := baseCall(it.Call) + "|" + it.Band + "|" + mode
			byQSO[k] = append(byQSO[k], it)
		}
	}
	for _, list := range byQSO {
		sort.Slice(list, func(a, b int) bool { return list[a].Date.Before(list[b].Date) })
		for i := 1; i < len(list); i++ {
			if list[i].Date.Sub(list[i-1].Date).Seconds() <= tol {
				join(list[i-1].ID, list[i].ID)
			}
		}
	}
	groups := map[int][]int{}
	for _, it := range m.items {
		r := root(it.ID)
		groups[r] = append(groups[r], it.ID)
	}
	m.dups = nil
	for _, ids := range groups {
		if len(ids) < 2 {
			continue
		}
		keep, bestSize := ids[0], int64(-1)
		hs := map[string]bool{}
		for _, id := range ids {
			it, _ := m.find(id)
			hs[hashes[id]] = true
			if st, err := os.Stat(it.Path); err == nil && st.Size() > bestSize {
				keep, bestSize = id, st.Size()
			}
		}
		m.dups = append(m.dups, DupGroup{IDs: ids, Keep: keep, Identical: len(hs) == 1})
	}
	sort.Slice(m.dups, func(a, b int) bool { return m.dups[a].Keep < m.dups[b].Keep })
}

func (m *Model) TrashDuplicates(keep map[int]int) {
	m.mu.Lock()
	defer m.mu.Unlock()
	ok := 0
	var errs []string
	for gi, g := range m.dups {
		k := g.Keep
		if v, has := keep[gi]; has {
			k = v
		}
		for _, id := range g.IDs {
			if id == k {
				continue
			}
			it, i := m.find(id)
			if it == nil {
				continue
			}
			if err := moveToTrash(it.Path); err != nil {
				errs = append(errs, filepath.Base(it.Path)+": "+err.Error())
				continue
			}
			m.items = append(m.items[:i], m.items[i+1:]...)
			ok++
		}
	}
	m.dups = nil
	msg := fmt.Sprintf(T("Duplicati spostati nel Cestino: %d", "Duplicates moved to Recycle Bin: %d"), ok)
	if len(errs) > 0 {
		msg += "\n\n" + strings.Join(errs, "\n")
	}
	m.alert = msg
}
