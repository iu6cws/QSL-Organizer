package main

import (
	"bytes"
	"os"
	"sync"
)

type imgKind struct {
	Ext    string
	Offset int
}

var sniffCache = map[string]*imgKind{}
var sniffMu sync.Mutex

var sigs = []struct {
	b   []byte
	ext string
}{
	{[]byte{0xFF, 0xD8, 0xFF}, "jpg"}, {[]byte{0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A}, "png"},
	{[]byte("%PDF-"), "pdf"}, {[]byte("GIF8"), "gif"}, {[]byte{'I', 'I', 0x2A, 0}, "tif"}, {[]byte{'M', 'M', 0, 0x2A}, "tif"},
	{[]byte("BM"), "bmp"},
}

// Riconosce il tipo vero del file dal contenuto e dove inizia l'immagine
// (QSL salvate come .php, o con un avviso PHP prima del JPEG)
func sniff(path string) *imgKind {
	sniffMu.Lock()
	if k, ok := sniffCache[path]; ok {
		sniffMu.Unlock()
		return k
	}
	sniffMu.Unlock()
	var res *imgKind
	if f, err := os.Open(path); err == nil {
		head := make([]byte, 65536)
		n, _ := f.Read(head)
		f.Close()
		head = head[:n]
		if n > 12 {
			switch {
			case bytes.Equal(head[0:4], []byte("RIFF")) && bytes.Equal(head[8:12], []byte("WEBP")):
				res = &imgKind{"webp", 0}
			case bytes.Equal(head[4:8], []byte("ftyp")):
				res = &imgKind{"heic", 0}
			default:
				best := -1
				ext := ""
				for _, s := range sigs {
					i := bytes.Index(head, s.b)
					if i < 0 || (s.ext == "bmp" && i != 0) {
						continue
					}
					if best < 0 || i < best {
						best, ext = i, s.ext
					}
				}
				if best >= 0 {
					res = &imgKind{ext, best}
				}
			}
		}
	}
	sniffMu.Lock()
	sniffCache[path] = res
	sniffMu.Unlock()
	return res
}

func cleanData(path string) ([]byte, error) {
	d, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if k := sniff(path); k != nil && k.Offset > 0 && k.Offset < len(d) {
		return d[k.Offset:], nil
	}
	return d, nil
}

func forgetSniff(path string) {
	sniffMu.Lock()
	delete(sniffCache, path)
	sniffMu.Unlock()
}
