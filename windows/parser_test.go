package main

import (
	"strings"
	"testing"
)

func L(text string) []OCRLine {
	var out []OCRLine
	for _, l := range strings.Split(text, "\n") {
		out = append(out, OCRLine{l, 0.03})
	}
	return out
}

func TestSamples(t *testing.T) {
	cases := map[string]string{
		"5B4AMM": "SALUDOS DESDE MALAGA\n584AMM\nTO RADIO\nIU6CWS\nYOUR: 20m\nPT8\nRECEIVED AT 20:37 GMT ON 2018 -03-07",
		"N1SK":   "NISK\nYear Month Day\nIU6CWS\n2026 12 03\nUTC Time\n16:34\n17m\nFT8\n73, thinks for the QSO • de NISK",
		"PC2K":   "7.075350 MHZ\nNetherland\n2026-12-07152\nPCEK\nIU6CWS\nCo: 14 - ITU: 27 - LOC. J022al\nTwww.PC2K.nt",
		"DK1BF":  "DK1BF\nDATE\nM\n12\nVIA\n08\nY\n18\nUNIVERSAL TIME\n18:54:00\n40 Meter",
		"F4NGC":  "FANGC\nGRID: IN95uo - CQ Zone: 14\n2026-12-1219:18\n7.076320 MHZ\nRST 0",
		"EA5KDD": "EA5KDD\nI4.074000 MHz\nFT8\n2026-09-19 16:20z",
	}
	for name, txt := range cases {
		p := parse(L(txt), "IU6CWS")
		var ds, wds []string
		for _, d := range p.Dates {
			ds = append(ds, ymd(d))
		}
		for _, d := range p.WeakDates {
			wds = append(wds, ymd(d))
		}
		t.Logf("%-7s calls=%v dates=%v weak=%v time=%v bands=%v modes=%v words=%v", name, p.Calls, ds, wds, p.Time, p.Bands, p.Modes, p.Words)
	}
}
