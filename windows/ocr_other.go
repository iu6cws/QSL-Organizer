//go:build !windows

package main

import (
	"errors"
	"os"
	"strings"
)

// Solo per i test fuori da Windows: legge il testo da "<file>.ocr.txt" (righe "altezza|testo")
func ocrFile(path, own string) ([]OCRLine, error) {
	b, err := os.ReadFile(path + ".ocr.txt")
	if err != nil {
		return nil, errors.New("OCR disponibile solo su Windows")
	}
	var out []OCRLine
	for _, l := range strings.Split(string(b), "\n") {
		if l == "" {
			continue
		}
		h := 0.03
		if i := strings.Index(l, "|"); i > 0 {
			if v, ok := parseFloat(l[:i]); ok {
				h, l = v, l[i+1:]
			}
		}
		out = append(out, OCRLine{l, h})
	}
	return out, nil
}

func renderPreview(path string) (string, error) { return "", errors.New("solo Windows") }
