package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
)

type Settings struct {
	SourceFolder       string `json:"sourceFolder"`
	DestFolder         string `json:"destFolder"`
	OwnCall            string `json:"ownCall"`
	Operation          string `json:"operation"` // copy | move
	AutoDeleteExisting bool   `json:"autoDeleteExisting"`
	UseQRZ             bool   `json:"useQRZ"`
	UseLoTW            bool   `json:"useLoTW"`
	UseEQSL            bool   `json:"useEQSL"`
	UseADIF            bool   `json:"useADIF"`
	LoTWUser           string `json:"lotwUser"`
	EQSLUser           string `json:"eqslUser"`
	EQSLNick           string `json:"eqslNick"`
	ADIFPath           string `json:"adifPath"`
	CtyPath            string `json:"ctyPath"`
	PhoneFolder        string `json:"phoneFolder"`
	CWFolder           string `json:"cwFolder"`
	DigiFolder         string `json:"digiFolder"`
	AwardFolder        string `json:"awardFolder"`
	AppendDigiMode     bool   `json:"appendDigiMode"`
	DupMinutes         int    `json:"dupMinutes"`
	English            bool   `json:"english"`
	// segreti: salvati cifrati con DPAPI di Windows (legati al tuo utente)
	QRZKey   string `json:"qrzKey,omitempty"`
	LoTWPass string `json:"lotwPass,omitempty"`
	EQSLPass string `json:"eqslPass,omitempty"`
}

var settingsMu sync.Mutex

func defaultSettings() Settings {
	return Settings{OwnCall: "IU6CWS", Operation: "copy", AutoDeleteExisting: true, LoTWUser: "IU6CWS", EQSLUser: "IU6CWS",
		PhoneFolder: "SSB", CWFolder: "CW", DigiFolder: "Digi", AwardFolder: "Diplomi", AppendDigiMode: true, DupMinutes: 1}
}

type secrets struct {
	QRZKey   string `json:"qrzKey"`
	LoTWPass string `json:"lotwPass"`
	EQSLPass string `json:"eqslPass"`
}

func loadSettings() Settings {
	s := defaultSettings()
	if d, err := os.ReadFile(filepath.Join(appDir(), "settings.json")); err == nil {
		_ = json.Unmarshal(d, &s)
	}
	if enc, err := os.ReadFile(filepath.Join(appDir(), "secrets.bin")); err == nil {
		if plain, err := unprotect(enc); err == nil {
			var sec secrets
			if json.Unmarshal(plain, &sec) == nil {
				s.QRZKey, s.LoTWPass, s.EQSLPass = sec.QRZKey, sec.LoTWPass, sec.EQSLPass
			}
		}
	}
	return s
}

func saveSettings(s Settings) error {
	settingsMu.Lock()
	defer settingsMu.Unlock()
	pub := s
	pub.QRZKey, pub.LoTWPass, pub.EQSLPass = "", "", ""
	d, _ := json.MarshalIndent(pub, "", "  ")
	if err := os.WriteFile(filepath.Join(appDir(), "settings.json"), d, 0600); err != nil {
		return err
	}
	plain, _ := json.Marshal(secrets{s.QRZKey, s.LoTWPass, s.EQSLPass})
	enc, err := protect(plain)
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(appDir(), "secrets.bin"), enc, 0600)
}
