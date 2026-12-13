package main

import (
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

type LogQSO struct {
	ID      int       `json:"id"`
	Call    string    `json:"call"`
	Date    time.Time `json:"date"`
	Band    string    `json:"band"`
	Mode    string    `json:"mode"`
	Country string    `json:"country"`
}

type LogStore struct {
	Count   int
	byCall  map[string][]*LogQSO
	byCanon map[string]string
	byDay   map[string][]*LogQSO
}

func (l *LogStore) Set(q []*LogQSO) {
	l.Count = len(q)
	l.byCall, l.byCanon, l.byDay = map[string][]*LogQSO{}, map[string]string{}, map[string][]*LogQSO{}
	for i, x := range q {
		x.ID = i + 1
		b := baseCall(x.Call)
		l.byCall[b] = append(l.byCall[b], x)
		l.byDay[ymd(x.Date)] = append(l.byDay[ymd(x.Date)], x)
	}
	for k := range l.byCall {
		l.byCanon[canon(k)] = k
	}
}

func (l *LogStore) Matches(call string) []*LogQSO {
	m := append([]*LogQSO{}, l.byCall[baseCall(call)]...)
	sort.Slice(m, func(a, b int) bool { return m[a].Date.After(m[b].Date) })
	return m
}

func (l *LogStore) Has(call string) bool { _, ok := l.byCall[baseCall(call)]; return ok }

func (l *LogStore) Resolve(call string) string {
	b := baseCall(call)
	if _, ok := l.byCall[b]; ok {
		return b
	}
	return l.byCanon[canon(b)]
}

func (l *LogStore) LookupLoose(t string) string { return l.byCanon[canon(t)] }

func (l *LogStore) OnDay(d time.Time) []*LogQSO { return l.byDay[ymd(d)] }

// ---------- ADIF ----------

func parseADIF(data []byte) []map[string]string {
	var recs []map[string]string
	cur := map[string]string{}
	i := 0
	for i < len(data) {
		if data[i] != '<' {
			i++
			continue
		}
		j := i + 1
		for j < len(data) && data[j] != '>' {
			j++
		}
		if j >= len(data) {
			break
		}
		tag := string(data[i+1 : j])
		parts := strings.Split(tag, ":")
		name := strings.ToUpper(parts[0])
		switch {
		case name == "EOR":
			if len(cur) > 0 {
				recs = append(recs, cur)
			}
			cur = map[string]string{}
			i = j + 1
		case name == "EOH":
			cur = map[string]string{}
			i = j + 1
		case len(parts) >= 2 && isDigits(parts[1]):
			n := atoi(parts[1])
			end := min(j+1+n, len(data))
			cur[name] = string(data[j+1 : end])
			i = end
		default:
			i = j + 1
		}
	}
	return recs
}

func adifToQSO(r map[string]string) *LogQSO {
	call := strings.TrimSpace(r["CALL"])
	ds := strings.TrimSpace(r["QSO_DATE"])
	if call == "" || len(ds) != 8 || !isDigits(ds) {
		return nil
	}
	v := atoi(ds)
	h, m := 12, 0
	if t := strings.TrimSpace(r["TIME_ON"]); len(t) >= 4 && isDigits(t[:4]) {
		tv := atoi(t[:4])
		h, m = tv/100, tv%100
	}
	d, ok := makeDate(v/10000, (v/100)%100, v%100, h)
	if !ok {
		return nil
	}
	d = d.Add(time.Duration(m) * time.Minute)
	f, _ := parseFloat(r["FREQ"])
	return &LogQSO{Call: strings.ToUpper(call), Date: d, Band: bandFromLog(r["BAND"], f),
		Mode: normalizeMode(r["MODE"], r["SUBMODE"]), Country: r["COUNTRY"]}
}

func adifQSOs(data []byte) []*LogQSO {
	var out []*LogQSO
	for _, r := range parseADIF(data) {
		if q := adifToQSO(r); q != nil {
			out = append(out, q)
		}
	}
	return out
}

func loadADIFFile(path string) ([]*LogQSO, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, errors.New(T("File ADIF non trovato", "ADIF file not found"))
	}
	return adifQSOs(data), nil
}

// ---------- cache download ----------

func cacheFile(name string) string { return filepath.Join(appDir(), name+".adi") }

func cacheFresh(name string) []byte {
	st, err := os.Stat(cacheFile(name))
	if err != nil || time.Since(st.ModTime()) > 24*time.Hour {
		return nil
	}
	d, _ := os.ReadFile(cacheFile(name))
	return d
}

func cacheAge(name string) string {
	st, err := os.Stat(cacheFile(name))
	if err != nil {
		return ""
	}
	return st.ModTime().Format("02/01/2006 15:04")
}

var httpClient = &http.Client{Timeout: 15 * time.Minute}

func strictQuery(params [][2]string) string {
	var parts []string
	for _, p := range params {
		parts = append(parts, p[0]+"="+strictEscape(p[1]))
	}
	return strings.Join(parts, "&")
}

func strictEscape(s string) string {
	var b strings.Builder
	for _, c := range []byte(s) {
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~' {
			b.WriteByte(c)
		} else {
			fmt.Fprintf(&b, "%%%02X", c)
		}
	}
	return b.String()
}

func httpGet(u string) ([]byte, error) {
	req, _ := http.NewRequest("GET", u, nil)
	req.Header.Set("User-Agent", "QSLOrganizer/1.0 (IU6CWS)")
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	return io.ReadAll(resp.Body)
}

var tagStrip = regexp.MustCompile(`(?s)<script.*?</script>|<style.*?</style>|<[^>]+>`)

func htmlSnippet(s string) string {
	t := tagStrip.ReplaceAllString(s, " ")
	t = strings.Join(strings.Fields(t), " ")
	if len(t) > 160 {
		t = t[:160]
	}
	return t
}

// ---------- QRZ.com ----------

func loadQRZ(key string, force bool) ([]*LogQSO, error) {
	key = strings.TrimSpace(key)
	if key == "" {
		return nil, errors.New(T("Chiave API QRZ mancante", "QRZ API key missing"))
	}
	if !force {
		if c := cacheFresh("qrz"); c != nil {
			return adifQSOs(c), nil
		}
	}
	var all strings.Builder
	all.WriteString("QSL Organizer cache\n<EOH>\n")
	var qsos []*LogQSO
	after := 0
	const page = 500
	for n := 0; n < 400; n++ {
		body := strictQuery([][2]string{{"KEY", key}, {"ACTION", "FETCH"}, {"OPTION", fmt.Sprintf("MAX:%d,AFTERLOGID:%d", page, after)}})
		req, _ := http.NewRequest("POST", "https://logbook.qrz.com/api", strings.NewReader(body))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		req.Header.Set("User-Agent", "QSLOrganizer/1.0 (IU6CWS)")
		resp, err := httpClient.Do(req)
		if err != nil {
			return nil, err
		}
		raw, _ := io.ReadAll(resp.Body)
		resp.Body.Close()
		text := string(raw)
		head, adif := text, ""
		if i := strings.Index(text, "ADIF="); i >= 0 {
			head, adif = text[:i], text[i+5:]
		}
		fields := map[string]string{}
		for _, kv := range strings.Split(head, "&") {
			p := strings.SplitN(kv, "=", 2)
			if len(p) == 2 {
				v, err := url.QueryUnescape(p[1])
				if err != nil {
					v = p[1]
				}
				fields[strings.ToUpper(p[0])] = v
			}
		}
		if fields["RESULT"] != "OK" {
			reason := fields["REASON"]
			lr := strings.ToLower(reason)
			if len(qsos) == 0 && !strings.Contains(lr, "no log") && !strings.Contains(lr, "not found") {
				if reason == "" {
					reason = T("risposta non valida", "invalid response")
				}
				return nil, errors.New("QRZ: " + reason)
			}
			break
		}
		if strings.Contains(strings.ToUpper(adif), "%3C") {
			if u, err := url.QueryUnescape(adif); err == nil {
				adif = u
			}
		}
		adif = strings.NewReplacer("&lt;", "<", "&gt;", ">", "&quot;", "\"", "&amp;", "&").Replace(adif)
		recs := parseADIF([]byte(adif))
		maxID := 0
		for _, r := range recs {
			if q := adifToQSO(r); q != nil {
				qsos = append(qsos, q)
			}
			if id := atoi(r["APP_QRZLOG_LOGID"]); id > maxID {
				maxID = id
			}
			for k, v := range r {
				fmt.Fprintf(&all, "<%s:%d>%s ", k, len(v), v)
			}
			all.WriteString("<EOR>\n")
		}
		if len(recs) < page || maxID <= after {
			break
		}
		after = maxID
	}
	_ = os.WriteFile(cacheFile("qrz"), []byte(all.String()), 0600)
	return qsos, nil
}

// ---------- LoTW ----------

func loadLoTW(user, pass string, force bool) ([]*LogQSO, error) {
	user = strings.TrimSpace(user)
	pass = strings.Trim(pass, "\r\n")
	if user == "" || pass == "" {
		return nil, errors.New(T("Utente o password LoTW mancanti", "LoTW user or password missing"))
	}
	if !force {
		if c := cacheFresh("lotw"); c != nil {
			return adifQSOs(c), nil
		}
	}
	u := "https://lotw.arrl.org/lotwuser/lotwreport.adi?" + strictQuery([][2]string{{"login", user}, {"password", pass},
		{"qso_query", "1"}, {"qso_qsl", "no"}, {"qso_qsldetail", "yes"}, {"qso_startdate", "1945-01-01"}})
	var data []byte
	var err error
	for attempt := 0; attempt < 5; attempt++ {
		data, err = httpGet(u)
		if err != nil {
			return nil, err
		}
		if !strings.Contains(strings.ToLower(string(data)), "page request limit") || attempt == 4 {
			break
		}
		time.Sleep(time.Duration(45+attempt*30) * time.Second)
	}
	text := string(data)
	if !strings.Contains(strings.ToLower(text), "<eoh>") {
		if strings.Contains(strings.ToLower(text), "password incorrect") {
			return nil, errors.New(T("LoTW risponde: utente/password errati. Usa utente e password del sito lotw.arrl.org (non quelli di TQSL).",
				"LoTW says: username/password incorrect. Use the lotw.arrl.org website login (not TQSL)."))
		}
		return nil, errors.New("LoTW: " + htmlSnippet(text))
	}
	_ = os.WriteFile(cacheFile("lotw"), data, 0600)
	return adifQSOs(data), nil
}

// ---------- eQSL ----------

var eqslLink = regexp.MustCompile(`(?i)downloadedfiles/([A-Za-z0-9_\-]+\.adi)`)

func loadEQSL(user, pass, nick string, force bool) ([]*LogQSO, error) {
	user = strings.TrimSpace(user)
	pass = strings.Trim(pass, "\r\n")
	if user == "" || pass == "" {
		return nil, errors.New(T("Utente o password eQSL mancanti", "eQSL user or password missing"))
	}
	if !force {
		if c := cacheFresh("eqsl"); c != nil {
			return adifQSOs(c), nil
		}
	}
	params := [][2]string{{"UserName", user}, {"Password", pass}, {"RcvdSince", "190001010000"}}
	if strings.TrimSpace(nick) != "" {
		params = append(params, [2]string{"QTHNickname", strings.TrimSpace(nick)})
	}
	page, err := httpGet("https://www.eqsl.cc/qslcard/DownloadInBox.cfm?" + strictQuery(params))
	if err != nil {
		return nil, err
	}
	html := string(page)
	m := eqslLink.FindStringSubmatch(html)
	if m == nil {
		lh := strings.ToLower(html)
		if strings.Contains(lh, "no log entries") || strings.Contains(lh, "you have no") {
			return nil, nil
		}
		return nil, errors.New("eQSL: " + htmlSnippet(html))
	}
	data, err := httpGet("https://www.eqsl.cc/downloadedfiles/" + m[1])
	if err != nil {
		return nil, err
	}
	_ = os.WriteFile(cacheFile("eqsl"), data, 0600)
	return adifQSOs(data), nil
}

// Unisce più log: stesso nominativo, banda e modo entro 2 minuti = stesso QSO
func mergeLogs(sources [][]*LogQSO) []*LogQSO {
	var out []*LogQSO
	index := map[string][]int{}
	for _, src := range sources {
		for _, q := range src {
			m := q.Mode
			if isPhone(m) {
				m = "SSB"
			}
			key := baseCall(q.Call) + "|" + q.Band + "|" + m
			dup := false
			for _, j := range index[key] {
				if math.Abs(out[j].Date.Sub(q.Date).Seconds()) <= 120 {
					if out[j].Country == "" && q.Country != "" {
						out[j].Country = q.Country
					}
					dup = true
					break
				}
			}
			if dup {
				continue
			}
			index[key] = append(index[key], len(out))
			out = append(out, q)
		}
	}
	return out
}
