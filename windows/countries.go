package main

import (
	"os"
	"strings"
)

type PrefixDB struct {
	builtin   map[string]string
	cty       map[string]string
	ctyExact  map[string]string
	CtyLoaded int
}

func newPrefixDB() *PrefixDB {
	db := &PrefixDB{builtin: map[string]string{}}
	for _, c := range builtinCountries {
		for _, p := range c.Prefixes {
			for _, x := range expandPrefix(p) {
				db.builtin[x] = c.Name
			}
		}
	}
	return db
}

func expandPrefix(s string) []string {
	parts := strings.Split(s, "-")
	if len(parts) != 2 || len(parts[0]) != len(parts[1]) {
		return []string{s}
	}
	a, b := []byte(parts[0]), []byte(parts[1])
	diff := -1
	for i := range a {
		if a[i] != b[i] {
			if diff >= 0 {
				return []string{s}
			}
			diff = i
		}
	}
	if diff < 0 || a[diff] > b[diff] {
		return []string{s}
	}
	var out []string
	for c := a[diff]; c <= b[diff]; c++ {
		t := append([]byte{}, a...)
		t[diff] = c
		out = append(out, string(t))
	}
	return out
}

func (db *PrefixDB) LoadCty(path string) {
	db.cty, db.ctyExact, db.CtyLoaded = map[string]string{}, map[string]string{}, 0
	if path == "" {
		return
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return
	}
	for _, rec := range strings.Split(string(data), ";") {
		f := strings.Split(rec, ":")
		if len(f) < 9 {
			continue
		}
		name := strings.TrimSpace(f[0])
		list := strings.Split(strings.Join(f[8:], ":"), ",")
		list = append(list, f[7])
		for _, raw := range list {
			p := strings.ReplaceAll(strings.TrimSpace(raw), "*", "")
			if i := strings.IndexAny(p, "([<{~"); i >= 0 {
				p = p[:i]
			}
			p = strings.ToUpper(strings.TrimSpace(p))
			if p == "" {
				continue
			}
			if strings.HasPrefix(p, "=") {
				db.ctyExact[p[1:]] = name
			} else {
				db.cty[p] = name
			}
		}
		db.CtyLoaded++
	}
}

func (db *PrefixDB) Country(call string) string {
	if c := db.countryExact(call); c != "" {
		return c
	}
	up := strings.ToUpper(call)
	if len(up) > 2 {
		fixed := strings.ReplaceAll(up[:2], "0", "O") + up[2:]
		if fixed != up {
			return db.countryExact(fixed)
		}
	}
	return ""
}

func (db *PrefixDB) countryExact(call string) string {
	full := strings.ToUpper(strings.TrimSpace(call))
	if full == "" {
		return ""
	}
	if e, ok := db.ctyExact[full]; ok {
		return normalizeCountry(e)
	}
	c := baseCall(full)
	parts := strings.Split(full, "/")
	if len(parts) >= 2 && parts[0] != c && len(parts[0]) <= 4 {
		c = parts[0]
	}
	for _, m := range []map[string]string{db.cty, db.builtin} {
		if len(m) == 0 {
			continue
		}
		for n := min(len(c), 6); n >= 1; n-- {
			if v, ok := m[c[:n]]; ok {
				return normalizeCountry(v)
			}
		}
	}
	return ""
}

var countryAliases = map[string]string{
	"UNITED STATES OF AMERICA": "United States", "USA": "United States", "U.S.A.": "United States",
	"FEDERAL REPUBLIC OF GERMANY": "Germany", "FED. REP. OF GERMANY": "Germany",
	"EUROPEAN RUSSIA": "Russia", "ASIATIC RUSSIA": "Russia", "KALININGRAD": "Russia",
	"REPUBLIC OF KOREA": "South Korea", "KOREA, REPUBLIC OF": "South Korea", "CZECHIA": "Czech Republic",
	"ITALIA": "Italy", "SLOVAK REPUBLIC": "Slovakia", "BOSNIA-HERZEGOVINA": "Bosnia-Herzegovina",
	"UNITED STATES": "United States", "CZECH REPUBLIC": "Czech Republic",
}

func normalizeCountry(s string) string {
	t := strings.TrimSpace(s)
	if a, ok := countryAliases[strings.ToUpper(t)]; ok {
		return a
	}
	if t == strings.ToUpper(t) {
		words := strings.Fields(strings.ToLower(t))
		for i, w := range words {
			parts := strings.Split(w, "-")
			for j, p := range parts {
				if p != "" {
					parts[j] = strings.ToUpper(p[:1]) + p[1:]
				}
			}
			words[i] = strings.Join(parts, "-")
		}
		return strings.Join(words, " ")
	}
	return t
}
