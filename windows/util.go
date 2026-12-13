package main

import (
	"math"
	"strings"
	"time"

	"github.com/dlclark/regexp2"
)

// ---------- lingua ----------

var english = false

func T(it, en string) string {
	if english {
		return en
	}
	return it
}

// ---------- regex helper (regexp2 supporta lookbehind/lookahead come su macOS) ----------

func re(p string) *regexp2.Regexp { return regexp2.MustCompile(p, regexp2.None) }

func allGroups(r *regexp2.Regexp, s string) [][]string {
	var out [][]string
	m, _ := r.FindStringMatch(s)
	for m != nil {
		gs := m.Groups()
		g := make([]string, 0, len(gs)-1)
		for i := 1; i < len(gs); i++ {
			g = append(g, gs[i].String())
		}
		out = append(out, g)
		m, _ = r.FindNextMatch(m)
	}
	return out
}

func matches(r *regexp2.Regexp, s string) bool { ok, _ := r.MatchString(s); return ok }

func replaceRe(r *regexp2.Regexp, s, repl string) string {
	out, err := r.Replace(s, repl, -1, -1)
	if err != nil {
		return s
	}
	return out
}

// ---------- date ----------

func makeDate(y, m, d, hour int) (time.Time, bool) {
	if y < 1950 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31 {
		return time.Time{}, false
	}
	t := time.Date(y, time.Month(m), d, hour, 0, 0, 0, time.UTC)
	if t.Day() != d {
		return time.Time{}, false
	}
	return t, true
}

func ymd(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format("2006-01-02")
}

func hm(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format("15:04")
}

func dayStart(t time.Time) time.Time {
	t = t.UTC()
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, time.UTC)
}

func dayDiff(a, b time.Time) int {
	return int(math.Abs(math.Round(dayStart(a).Sub(dayStart(b)).Hours() / 24)))
}

func withTime(d time.Time, h, m int) time.Time {
	d = d.UTC()
	return time.Date(d.Year(), d.Month(), d.Day(), h, m, 0, 0, time.UTC)
}

func parseYMD(s string) (time.Time, bool) {
	s = strings.TrimSpace(s)
	if len(s) == 8 && isDigits(s) {
		v := atoi(s)
		return makeDate(v/10000, (v/100)%100, v%100, 12)
	}
	parts := strings.FieldsFunc(s, func(r rune) bool { return r == '-' || r == '/' || r == '.' })
	if len(parts) != 3 {
		return time.Time{}, false
	}
	return makeDate(atoi(parts[0]), atoi(parts[1]), atoi(parts[2]), 12)
}

func isDigits(s string) bool {
	if s == "" {
		return false
	}
	for _, c := range s {
		if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

func atoi(s string) int {
	n := 0
	for _, c := range s {
		if c < '0' || c > '9' {
			return n
		}
		n = n*10 + int(c-'0')
	}
	return n
}

// ---------- bande ----------

var allBands = []string{"2190m", "630m", "160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m",
	"6m", "4m", "2m", "1.25m", "70cm", "23cm", "13cm", "3cm"}

type bandRange struct {
	lo, hi float64
	name   string
}

var bandRanges = []bandRange{
	{0.1357, 0.1378, "2190m"}, {0.472, 0.479, "630m"}, {1.8, 2.0, "160m"}, {3.5, 4.0, "80m"},
	{5.06, 5.45, "60m"}, {7.0, 7.3, "40m"}, {10.1, 10.15, "30m"}, {14.0, 14.35, "20m"},
	{18.068, 18.168, "17m"}, {21.0, 21.45, "15m"}, {24.89, 24.99, "12m"}, {28.0, 29.7, "10m"},
	{50, 54, "6m"}, {70, 71, "4m"}, {144, 148, "2m"}, {222, 225, "1.25m"},
	{420, 450, "70cm"}, {1240, 1300, "23cm"}, {2300, 2450, "13cm"}, {10000, 10500, "3cm"},
}

func bandForMHz(f float64) string {
	for _, b := range bandRanges {
		if f >= b.lo && f <= b.hi {
			return b.name
		}
	}
	if f > 1000 {
		for _, b := range bandRanges {
			if f/1000 >= b.lo && f/1000 <= b.hi {
				return b.name
			}
		}
	}
	return ""
}

func normalizeBand(raw string) string {
	s := strings.ToLower(strings.ReplaceAll(strings.ReplaceAll(raw, " ", ""), ",", "."))
	for _, suf := range []string{"meters", "meter", "metri", "mtrs", "mtr", "mt"} {
		if strings.HasSuffix(s, suf) {
			s = strings.TrimSuffix(s, suf) + "m"
			break
		}
	}
	for _, b := range allBands {
		if b == s {
			return s
		}
	}
	if f, ok := parseFloat(s); ok {
		return bandForMHz(f)
	}
	return ""
}

func parseFloat(s string) (float64, bool) {
	s = strings.ReplaceAll(strings.TrimSpace(s), ",", ".")
	if s == "" {
		return 0, false
	}
	var v, frac float64
	div := 1.0
	dot := false
	for _, c := range s {
		switch {
		case c >= '0' && c <= '9':
			if dot {
				div *= 10
				frac = frac*10 + float64(c-'0')
			} else {
				v = v*10 + float64(c-'0')
			}
		case c == '.' && !dot:
			dot = true
		default:
			return 0, false
		}
	}
	return v + frac/div, true
}

func bandFromLog(bandText string, freq float64) string {
	if b := normalizeBand(bandText); b != "" {
		return b
	}
	if freq > 0 {
		if freq > 1_000_000 {
			freq /= 1_000_000
		}
		return bandForMHz(freq)
	}
	return ""
}

// ---------- modi ----------

var phoneModes = map[string]bool{"SSB": true, "USB": true, "LSB": true, "AM": true, "FM": true, "PHONE": true,
	"DV": true, "C4FM": true, "DSTAR": true, "DMR": true, "DIGITALVOICE": true}

var commonModes = []string{"SSB", "CW", "FT8", "FT4", "RTTY", "PSK31", "JT65", "Q65", "MSK144", "JS8", "SSTV", "FM", "AM"}

func isPhone(m string) bool { return phoneModes[strings.ToUpper(m)] }

func normalizeMode(mode, sub string) string {
	m := strings.ToUpper(strings.TrimSpace(mode))
	s := strings.ToUpper(strings.TrimSpace(sub))
	if m == "USB" || m == "LSB" {
		return "SSB"
	}
	if s != "" && (m == "MFSK" || m == "PSK" || m == "DIGITAL" || m == "DATA" || m == "DIGI") {
		return s
	}
	return m
}

// ---------- confronto nominativi ----------

func editDistance(a, b string) int {
	x, y := []rune(a), []rune(b)
	if len(x) == 0 {
		return len(y)
	}
	if len(y) == 0 {
		return len(x)
	}
	prev := make([]int, len(y)+1)
	cur := make([]int, len(y)+1)
	for j := range prev {
		prev[j] = j
	}
	for i := 1; i <= len(x); i++ {
		cur[0] = i
		for j := 1; j <= len(y); j++ {
			c := 1
			if x[i-1] == y[j-1] {
				c = 0
			}
			cur[j] = min(prev[j]+1, cur[j-1]+1, prev[j-1]+c)
		}
		prev, cur = cur, prev
	}
	return prev[len(y)]
}

// 0/O, 1/I, 5/S, 8/B, 2/Z, 4/A, 6/G, 7/T si confondono nell'OCR
func canon(s string) string {
	r := []rune(strings.ToUpper(s))
	for i, c := range r {
		switch c {
		case '0':
			r[i] = 'O'
		case '1':
			r[i] = 'I'
		case '5':
			r[i] = 'S'
		case '8':
			r[i] = 'B'
		case '2':
			r[i] = 'Z'
		case '4':
			r[i] = 'A'
		case '6':
			r[i] = 'G'
		case '7':
			r[i] = 'T'
		}
	}
	return string(r)
}

func cleanName(s string) string {
	s = strings.TrimSpace(s)
	r := strings.NewReplacer("/", "-", ":", "-", "\\", "-", "*", "", "?", "", "\"", "", "<", "", ">", "", "|", "")
	return strings.TrimRight(r.Replace(s), ". ")
}

type regexpT = regexp2.Regexp
