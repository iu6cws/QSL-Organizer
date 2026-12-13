package main

import (
	"sort"
	"strings"
	"time"
	"unicode"
)

type OCRLine struct {
	Text   string  `json:"t"`
	Height float64 `json:"h"`
}

type Parsed struct {
	Calls     []string
	Dates     []time.Time
	Bands     []string
	Modes     []string
	Time      *[2]int
	Words     []string
	WeakDates []time.Time
}

var (
	callRe    = re(`^(?:[A-Z0-9]{1,3}/)?(?:[A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z])[0-9]{1,4}[A-Z]{1,4}(?:/[A-Z0-9]{1,4})?$`)
	locatorRe = re(`^[A-R]{2}[0-9]{2}[A-X]{2}(?:[0-9]{2})?$`)
	dotRe     = re(`(?<!\d)\.|\.(?!\d)`)
)

var modeWords = [][2]string{
	{"FT8", "FT8"}, {"FT-8", "FT8"}, {"PT8", "FT8"}, {"FTB", "FT8"}, {"F18", "FT8"}, {"FI8", "FT8"},
	{"PT4", "FT4"}, {"F14", "FT4"}, {"FI4", "FT4"},
	{"FT4", "FT4"}, {"FT-4", "FT4"}, {"JT65", "JT65"}, {"JT9", "JT9"},
	{"Q65", "Q65"}, {"MSK144", "MSK144"}, {"FST4", "FST4"}, {"JS8", "JS8"}, {"RTTY", "RTTY"},
	{"PSK31", "PSK31"}, {"BPSK31", "PSK31"}, {"PSK63", "PSK63"}, {"PSK", "PSK"}, {"OLIVIA", "OLIVIA"},
	{"SSTV", "SSTV"}, {"MFSK", "MFSK"}, {"HELL", "HELL"}, {"CW", "CW"}, {"A1A", "CW"},
	{"SSB", "SSB"}, {"USB", "SSB"}, {"LSB", "SSB"}, {"J3E", "SSB"}, {"PHONE", "SSB"}, {"FONIA", "SSB"},
	{"FM", "FM"}, {"AM", "AM"},
}

var months = map[string]int{
	"JAN": 1, "FEB": 2, "MAR": 3, "APR": 4, "MAY": 5, "JUN": 6, "JUL": 7, "AUG": 8, "SEP": 9, "OCT": 10,
	"NOV": 11, "DEC": 12, "GEN": 1, "MAG": 5, "GIU": 6, "LUG": 7, "AGO": 8, "SET": 9, "OTT": 10, "DIC": 12,
	"ENE": 1, "ABR": 4, "MAI": 5, "OKT": 10, "DEZ": 12, "FEV": 2, "AVR": 4,
}

var awardWords = map[string]bool{"AWARD": true, "AWARDS": true, "DIPLOMA": true, "DIPLOME": true, "DIPLOM": true,
	"CERTIFICATE": true, "CERTIFICATO": true, "CERTIFICADO": true, "CERTIFICAT": true, "URKUNDE": true,
	"ATTESTATO": true, "TROPHY": true, "TROFEO": true, "PLAQUE": true, "BRONZE": true, "SILVER": true, "GOLD": true,
	"PLATINUM": true, "ENDORSEMENT": true, "CERTIFY": true, "CERTIFIES": true, "PRESENTED": true, "AWARDED": true,
	"CONGRATULATIONS": true, "DIPLOMI": true, "PREMIO": true}

var qslWords = map[string]bool{"QSL": true, "QSO": true, "TNX": true, "PSE": true, "CONFIRMING": true, "RST": true,
	"UTC": true, "RIG": true, "ANT": true}

func normalizeToken(t string) string {
	s := strings.ToUpper(t)
	s = strings.NewReplacer("Ø", "0", "∅", "0").Replace(s)
	return strings.TrimFunc(s, func(r rune) bool { return !(unicode.IsLetter(r) || unicode.IsDigit(r) || r == '/') })
}

func tokens(line string) []string {
	line = replaceRe(dotRe, line, " ")
	parts := strings.FieldsFunc(line, func(r rune) bool { return strings.ContainsRune(" \t,;:|", r) })
	out := parts[:0]
	for _, p := range parts {
		if t := normalizeToken(p); t != "" {
			out = append(out, t)
		}
	}
	return out
}

func baseCall(c string) string {
	u := strings.ToUpper(c)
	parts := strings.Split(u, "/")
	if len(parts) <= 1 {
		return u
	}
	best := ""
	for _, p := range parts {
		hasD := strings.ContainsAny(p, "0123456789")
		hasL := strings.IndexFunc(p, unicode.IsLetter) >= 0
		if hasD && hasL && len(p) > len(best) {
			best = p
		}
	}
	if best == "" {
		return u
	}
	return best
}

func isModeWord(s string) bool {
	for _, w := range modeWords {
		if w[0] == s {
			return true
		}
	}
	return false
}

func isCall(s, own string) bool {
	if len(s) < 3 || len(s) > 14 || !matches(callRe, s) || matches(locatorRe, s) {
		return false
	}
	if own != "" && baseCall(s) == baseCall(own) {
		return false
	}
	return !isModeWord(s)
}

func callCandidates(lines []OCRLine, own string) []string {
	score := map[string]float64{}
	for _, l := range lines {
		toks := tokens(l.Text)
		for i, t := range toks {
			if isCall(t, own) {
				score[t] += l.Height + 0.01
			} else if i+1 < len(toks) && len(t) <= 3 && strings.ContainsAny(t, "0123456789") &&
				len(toks[i+1]) <= 4 && isAllLetters(toks[i+1]) && !matches(locatorRe, t) {
				j := t + toks[i+1]
				if isCall(j, own) && !isCall(toks[i+1], own) {
					score[j] += (l.Height + 0.01) * 0.5
				}
			}
		}
	}
	keys := make([]string, 0, len(score))
	for k := range score {
		keys = append(keys, k)
	}
	sort.SliceStable(keys, func(a, b int) bool { return score[keys[a]] > score[keys[b]] })
	return keys
}

func isAllLetters(s string) bool {
	for _, r := range s {
		if !unicode.IsLetter(r) {
			return false
		}
	}
	return s != ""
}

type looseTok struct {
	T       string
	H       float64
	AfterDE bool
}

func looseTokens(lines []OCRLine) []looseTok {
	var out []looseTok
	for _, l := range lines {
		toks := tokens(l.Text)
		for i, t := range toks {
			if len(t) < 3 || len(t) > 10 {
				continue
			}
			after := i > 0 && (toks[i-1] == "DE" || toks[i-1] == "FROM")
			out = append(out, looseTok{t, l.Height, after})
			if strings.Contains(t, "/") {
				for _, p := range strings.Split(t, "/") {
					if len(p) >= 3 {
						out = append(out, looseTok{p, l.Height, after})
					}
				}
			}
		}
	}
	return out
}

func year(s string) (int, bool) {
	if !isDigits(s) {
		return 0, false
	}
	y := atoi(s)
	if len(s) == 2 {
		y += 2000
		if y > time.Now().Year()+1 {
			y -= 100
		}
	}
	return y, true
}

var (
	fixDig1   = re(`(?<![A-Z0-9])[IL](?=\d)`)
	fixDig2   = re(`(?<=\d)[O](?=[\d.,])`)
	fixDig3   = re(`(?<=[\d.,])[O](?=\d)`)
	spacedSep = re(`(?<=\d)[ \t]*([-./])[ \t]*(?=\d)`)
	datePats  = []struct {
		r    string
		kind int
	}{
		{`(?<!\d)(\d{4})[-./](\d{1,2})[-./](\d{1,2})(?!\d)`, 0},                          // Y-M-D
		{`(?<!\d)((?:19|20)\d{2})[-./](\d{2})[-./](\d{2})`, 0},                           // Y-M-D seguito da cifre
		{`(?<![\d.,])((?:19|20)\d{2})\s+(\d{1,2})\s+(\d{1,2})(?![\d.,])`, 0},             // Y M D
		{`(?<![\d.,]|\d[-./])(\d{1,2})[-./ ](\d{1,2})[-./ ](\d{4}|\d{2})(?![\d.,:])`, 1}, // D/M/Y
		{`(?<![A-Z\d])(\d{1,2})(?:ST|ND|RD|TH)?(?:\s+(?:DE|DEL|DI|OF)\s+|[- ./]?)([A-Z]{3})[A-Z]*(?:\s+(?:DE|DEL|DI|OF)\s+|[- ./,]*)(\d{4}|\d{2})(?!\d)`, 2},
		{`(?<![A-Z])([A-Z]{3})[A-Z]*\.?[ ]+(\d{1,2})(?:ST|ND|RD|TH)?(?:\s?-\s?\d{1,2})?,?[ ]+(\d{4})(?!\d)`, 3},
		{`(?<!\d)((?:19|20)\d{2})(\d{2})(\d{2})(?!\d)`, 0}, // YYYYMMDD
	}
)

func fixDigits(s string) string {
	s = replaceRe(fixDig1, s, "1")
	s = replaceRe(fixDig2, s, "0")
	return replaceRe(fixDig3, s, "0")
}

var compiledDates = func() []struct {
	r    *regexpT
	kind int
} {
	var out []struct {
		r    *regexpT
		kind int
	}
	for _, p := range datePats {
		out = append(out, struct {
			r    *regexpT
			kind int
		}{re(p.r), p.kind})
	}
	return out
}()

func dates(text string) []time.Time {
	t := fixDigits(strings.ReplaceAll(strings.ToUpper(text), "Ø", "0"))
	t = replaceRe(spacedSep, t, "$1")
	var out []time.Time
	for _, p := range compiledDates {
		for _, g := range allGroups(p.r, t) {
			var d time.Time
			ok := false
			switch p.kind {
			case 0:
				d, ok = makeDate(atoi(g[0]), atoi(g[1]), atoi(g[2]), 12)
			case 1:
				a, b := atoi(g[0]), atoi(g[1])
				if y, yok := year(g[2]); yok {
					if b > 12 && a <= 12 {
						d, ok = makeDate(y, a, b, 12)
					} else {
						d, ok = makeDate(y, b, a, 12)
					}
				}
			case 2:
				if m, mok := months[g[1]]; mok {
					if y, yok := year(g[2]); yok {
						d, ok = makeDate(y, m, atoi(g[0]), 12)
					}
				}
			case 3:
				if m, mok := months[g[0]]; mok {
					d, ok = makeDate(atoi(g[2]), m, atoi(g[1]), 12)
				}
			}
			if ok {
				out = append(out, d)
			}
		}
	}
	limit := time.Now().Add(48 * time.Hour)
	seen := map[string]bool{}
	var res []time.Time
	for _, d := range out {
		if d.After(limit) || seen[ymd(d)] {
			continue
		}
		seen[ymd(d)] = true
		res = append(res, d)
	}
	return res
}

var timePats = []*regexpT{
	re(`\d{4}[-./]\d{2}[-./]\d{2}[ T]?([01]\d|2[0-3]):?([0-5]\d)`),
	re(`(?<![\d.,])([01]\d|2[0-3])[:.H]?([0-5]\d)\s?(?:UTC|GMT|UT|Z)(?![A-Z])`),
	re(`(?<![\d.,:])([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?![\d:])`),
}

func qsoTime(text string) *[2]int {
	t := strings.ToUpper(text)
	for _, r := range timePats {
		if g := allGroups(r, t); len(g) > 0 {
			return &[2]int{atoi(g[0][0]), atoi(g[0][1])}
		}
	}
	return nil
}

var (
	bandRe1 = re(`(?<![\d.,A-Z])(\d{1,4}(?:[.,]\d{1,2})?)\s?(METERS|METER|METRI|MTRS|MTR|MT|CM|M)(?![A-Z])`)
	bandRe2 = re(`(?<![\d.,])(\d{1,5}[.,]\d{1,6})(?![\d.,])\s?(MHZ|KHZ)?`)
	bandRe3 = re(`(?<![\d.,])(\d{3,6})\s?(KHZ|MHZ)`)
)

func bands(text string) []string {
	t := fixDigits(strings.ToUpper(text))
	var out []string
	add := func(b string) {
		if b == "" {
			return
		}
		for _, x := range out {
			if x == b {
				return
			}
		}
		out = append(out, b)
	}
	for _, g := range allGroups(bandRe1, t) {
		u := "m"
		if g[1] == "CM" {
			u = "cm"
		}
		add(normalizeBand(g[0] + u))
	}
	for _, g := range allGroups(bandRe2, t) {
		if v, ok := parseFloat(g[0]); ok {
			if g[1] == "KHZ" {
				v /= 1000
			}
			add(bandForMHz(v))
		}
	}
	for _, g := range allGroups(bandRe3, t) {
		if v, ok := parseFloat(g[0]); ok {
			if g[1] == "KHZ" {
				v /= 1000
			}
			add(bandForMHz(v))
		}
	}
	return out
}

func modesIn(lines []OCRLine) []string {
	set := map[string]bool{}
	for _, l := range lines {
		for _, t := range tokens(l.Text) {
			for _, p := range strings.Split(t, "/") {
				set[p] = true
			}
		}
	}
	var out []string
	for _, w := range modeWords {
		if set[w[0]] {
			dup := false
			for _, o := range out {
				if o == w[1] {
					dup = true
				}
			}
			if !dup {
				out = append(out, w[1])
			}
		}
	}
	return out
}

func weakDates(lines []OCRLine) []time.Time {
	var nums []string
	for _, l := range lines {
		t := strings.TrimSpace(l.Text)
		if len(t) >= 1 && len(t) <= 4 && isDigits(t) {
			nums = append(nums, t)
		}
	}
	var out []time.Time
	limit := time.Now().Add(48 * time.Hour)
	add := func(d time.Time, ok bool) {
		if !ok || d.After(limit) {
			return
		}
		for _, o := range out {
			if o.Equal(d) {
				return
			}
		}
		out = append(out, d)
	}
	for i := 0; i+2 < len(nums); i++ {
		a, b, c := nums[i], nums[i+1], nums[i+2]
		if len(c) == 2 || len(c) == 4 {
			if y, ok := year(c); ok {
				add(makeDate(y, atoi(b), atoi(a), 12))
				add(makeDate(y, atoi(a), atoi(b), 12))
			}
		}
		if len(a) == 2 || len(a) == 4 {
			if y, ok := year(a); ok {
				add(makeDate(y, atoi(b), atoi(c), 12))
			}
		}
	}
	return out
}

func isAward(lines []OCRLine, own string) bool {
	maxH := 0.0
	for _, l := range lines {
		maxH = max(maxH, l.Height)
	}
	keyword, keywordTall, ownBig := false, false, false
	qsl := 0
	ownBase := ""
	if own != "" {
		ownBase = baseCall(own)
	}
	for _, l := range lines {
		toks := tokens(l.Text)
		for _, t := range toks {
			if awardWords[t] {
				keyword = true
				if l.Height >= maxH*0.5 {
					keywordTall = true
				}
			}
			if qslWords[t] {
				qsl++
			}
			if ownBase != "" && l.Height >= maxH*0.75 && baseCall(t) == ownBase {
				ownBig = true
			}
		}
	}
	return keywordTall || (keyword && qsl < 2) || (ownBig && qsl < 2)
}

var genericAward = map[string]bool{"CERTIFICATE": true, "CERTIFICATO": true, "DIPLOMA": true, "DIPLOME": true, "AWARD": true,
	"OF": true, "THE": true, "RECOGNITION": true, "ACHIEVEMENT": true, "THIS": true, "IS": true, "TO": true, "CERTIFY": true,
	"PRESENTED": true, "IN": true, "AND": true, "FOR": true, "URKUNDE": true, "ATTESTATO": true}

var keepUpper = map[string]bool{"ARI": true, "ORARI": true, "DX": true, "DXCC": true, "IOTA": true, "QRP": true, "CQ": true,
	"ARRL": true, "RSGB": true, "DARC": true, "URE": true, "REF": true, "ITU": true, "IARU": true, "WAE": true, "WAC": true,
	"WAS": true, "WAZ": true, "WPX": true, "SOTA": true, "POTA": true, "WFF": true, "HF": true, "VHF": true, "UHF": true,
	"FT8": true, "FT4": true, "CW": true, "SSB": true, "RTTY": true, "DIG": true, "EU": true, "USA": true, "UK": true,
	"QSO": true, "QSL": true, "AGCW": true, "EPC": true, "EUDXF": true, "WAIP": true, "DCI": true, "IIA": true, "WWFF": true,
	"SKCC": true, "FOC": true}

var romanRe = re(`^(?=[IVXLC]+$)C{0,3}(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$`)

func niceCase(s string) string {
	if s != strings.ToUpper(s) || len(s) <= 6 {
		return s
	}
	words := strings.Fields(s)
	for i, w := range words {
		if keepUpper[w] || matches(romanRe, w) || strings.ContainsAny(w, "0123456789") {
			continue
		}
		lw := strings.ToLower(w)
		words[i] = strings.ToUpper(lw[:1]) + lw[1:]
	}
	return strings.Join(words, " ")
}

func awardName(lines []OCRLine, own string) string {
	ownBase := ""
	if own != "" {
		ownBase = baseCall(own)
	}
	var useful []OCRLine
	for _, l := range lines {
		t := strings.TrimSpace(l.Text)
		if len(t) < 3 || len(t) > 70 || strings.IndexFunc(t, unicode.IsLetter) < 0 {
			continue
		}
		toks := tokens(t)
		hasOwn := false
		for _, x := range toks {
			if ownBase != "" && baseCall(x) == ownBase {
				hasOwn = true
			}
		}
		if hasOwn && len(toks) <= 2 {
			continue
		}
		useful = append(useful, l)
	}
	if len(useful) == 0 {
		return ""
	}
	maxH := 0.0
	for _, l := range useful {
		maxH = max(maxH, l.Height)
	}
	specific := func(l OCRLine) bool {
		for _, t := range tokens(l.Text) {
			if !genericAward[t] && len(t) >= 3 && strings.IndexFunc(t, unicode.IsLetter) >= 0 {
				return true
			}
		}
		return false
	}
	keyword := func(l OCRLine) bool {
		for _, t := range tokens(l.Text) {
			if awardWords[t] {
				return true
			}
		}
		return false
	}
	sort.SliceStable(useful, func(a, b int) bool { return useful[a].Height > useful[b].Height })
	var pick *OCRLine
	for i := range useful {
		if keyword(useful[i]) && specific(useful[i]) && useful[i].Height >= maxH*0.25 {
			pick = &useful[i]
			break
		}
	}
	if pick == nil {
		for i := range useful {
			if specific(useful[i]) && useful[i].Height >= maxH*0.6 {
				pick = &useful[i]
				break
			}
		}
	}
	if pick == nil {
		pick = &useful[0]
	}
	name := strings.Join(strings.Fields(strings.NewReplacer("/", " ", "\\", " ", ":", " ", "*", " ", "?", " ", "\"", " ",
		"<", " ", ">", " ", "|", " ").Replace(pick.Text)), " ")
	if len([]rune(name)) > 60 {
		name = strings.TrimSpace(string([]rune(name)[:60]))
	}
	return niceCase(name)
}

func parse(lines []OCRLine, own string) Parsed {
	texts := make([]string, len(lines))
	maxH := 0.0
	for i, l := range lines {
		texts[i] = l.Text
		maxH = max(maxH, l.Height)
	}
	text := strings.Join(texts, "\n")
	ownBase := ""
	if own != "" {
		ownBase = baseCall(own)
	}
	var words []string
	seen := map[string]bool{}
	for _, lt := range looseTokens(lines) {
		w := lt.T
		if (lt.H >= maxH*0.45 || lt.AfterDE) && len(w) >= 3 && len(w) <= 8 &&
			strings.IndexFunc(w, unicode.IsLetter) >= 0 && baseCall(w) != ownBase && !seen[w] {
			seen[w] = true
			words = append(words, w)
		}
	}
	return Parsed{Calls: callCandidates(lines, own), Dates: dates(text), Bands: bands(text),
		Modes: modesIn(lines), Time: qsoTime(text), Words: words, WeakDates: weakDates(lines)}
}
