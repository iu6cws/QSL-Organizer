# QSL Organizer

▶️ **Video:** [QSL Organizer su YouTube](https://youtu.be/brOlCoAgEo8)


**Organizza in automatico le QSL e i diplomi ricevuti** – per **macOS (Apple Silicon)** e **Windows 10/11**.

L'app legge una cartella di QSL ricevute (JPG, PNG, HEIC, TIFF, GIF, WEBP, PDF – anche file salvati con estensione
sbagliata come `.php`), le riconosce con l'OCR, le confronta con il **log** e le salva rinominate e organizzate in
`Paese/CW|SSB|Digi/NOMINATIVO_AAAA-MM-GG_BANDA[_MODO].ext`; i diplomi vanno in `Diplomi/Nome_AAAA-MM-GG.ext`.

| | 🍎 macOS | 🪟 Windows |
|---|---|---|
| Cartella | [`mac/`](mac) | [`windows/`](windows) |
| Tecnologia | Swift / SwiftUI, app nativa | Go, un solo `.exe`, finestra di Microsoft Edge in modalità app |
| OCR | Apple Vision | OCR integrato in Windows |
| Log | MacLoggerDX, QRZ.com, LoTW, eQSL, ADIF | QRZ.com, LoTW, eQSL, ADIF |
| Credenziali | Portachiavi di macOS | DPAPI di Windows (cifrate) |

## Funzioni
- **Confronto con il log**: nominativo → data → ora → frequenza/banda → modo, con tabella *QSL ↔ Log*.
- **Tollerante agli errori dell'OCR** (0/O, 1/I, 4/A, 5/S…), nominativi con caratteri decorati ritrovati nel log,
  date in caselle separate, ora con i secondi, cartoline ruotate, PDF fronte e retro.
- **Paese** dal log o dal prefisso (tabella interna o `cty.dat`); **diplomi** riconosciuti da soli.
- **Duplicati** (file identici o stesso QSO entro 1 minuto) e QSL già organizzate → Cestino, recuperabili.
- Copia o sposta, Cancella, passaggio automatico alla QSL successiva, QSL organizzate evidenziate, italiano/inglese.

## 🍎 macOS
![QSL Organizer per macOS](docs/screenshots/mac-main.jpg)

Scarica `QSLOrganizer-1.0.0-macOS-arm64.zip` dalla pagina [Releases](../../releases), estrai e trascina
**QSL Organizer.app** in Applicazioni. L'app non è notarizzata: al primo avvio apri
*Impostazioni di Sistema → Privacy e sicurezza → Apri comunque*.

Oppure compilala (macOS 14+, Xcode o Command Line Tools):
```bash
cd mac
./build_app.sh
```

## 🪟 Windows
![QSL Organizer per Windows](docs/screenshots/windows-main.jpg)

Scarica `QSLOrganizer-1.0.0-Windows-x64.zip` dalla pagina [Releases](../../releases), estrai e avvia `QSLOrganizer.exe`
(programma non firmato: SmartScreen → *Ulteriori informazioni* → *Esegui comunque*). Non serve installare niente.
Per compilarlo: `cd windows && ./build_windows.sh` (Go 1.24+).

## Primo avvio
1. **Setup**: cartella con le QSL ricevute e cartella dove salvare quelle organizzate.
2. Attiva le sorgenti del log che usi; facoltativo `cty.dat`.
3. **Analizza tutte**, controlla le QSL arancioni, poi **Organizza pronte**.

Nella cartella [`docs/demo-qsl`](docs/demo-qsl) ci sono cartoline demo con nominativi inventati e un piccolo log ADIF
per provare l'app.

---
Licenza PolyForm Noncommercial 1.0.0 – solo uso non commerciale, vedi [LICENSE](LICENSE) e [NOTICE.md](NOTICE.md) · Made with AI Claude by IU6CWS
