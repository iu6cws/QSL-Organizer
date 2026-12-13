# QSL Organizer (macOS, Apple Silicon)

A native SwiftUI app for **Mac (M1/M2/M3/M4)** that reads a folder of **received QSL cards and awards**,
recognizes them with the macOS OCR (Vision), checks them against your **log** and saves them renamed and organized:

```
QSL-Card/
  Italy/
    CW/    IK6ABC_2026-12-10_40m.jpg
    Digi/  IU0XYZ_2026-12-11_20m_FT8.png
    SSB/   I2MNO_2026-12-09_20m.jpg
  United States/
    Digi/  K1JT_2026-12-01_17m_FT4.jpg
  Diplomi/
    Worked All Europe_2026-11-30.jpg
```

## Features
- **OCR** of JPG, PNG, HEIC, TIFF, GIF, WEBP and PDF (front and back); rotated cards are handled.
- Files are recognized **by content**, not by extension (e.g. QSLs saved as `.php`, or JPEGs with garbage before the image).
- **Log comparison** – callsign → date → time → frequency/band → mode, with a score and a side-by-side
  *QSL ↔ Log* table. Sources can be combined:
  - MacLoggerDX (local database, read from a temporary copy)
  - QRZ.com Logbook (API key)
  - LoTW (ARRL Logbook of the World)
  - eQSL.cc (inbox)
  - ADIF file
- OCR error tolerant: 0/O, 1/I, 4/A, 5/S, 6/G, 7/T, 8/B, 2/Z; callsigns misread by fancy fonts are
  matched against the log; dates in separate D/M/Y boxes; times with seconds.
- Country from the log or from the callsign prefix (built-in table or `cty.dat`).
- **Awards / diplomas** detected automatically and stored in their own folder.
- **Duplicates**: identical files or same QSO (same call, band and mode within 1 minute) → Trash.
- QSLs already present in the organized folder are removed from the source folder automatically (optional).
- Copy or move, manual delete (⌘⌫), automatic advance to the next card, modern 3D interface, Italian/English.
- Credentials (QRZ key, LoTW and eQSL passwords) are stored in the macOS **Keychain**.

## Build
Requires Xcode or the Command Line Tools, macOS 14 or later.

```bash
./build_app.sh
```
The app is created in `build/QSL Organizer.app`. Alternatively open `Package.swift` in Xcode and press ▶︎.
If an *Apple Development* certificate is installed, the script signs the app with it, so the Keychain
does not ask for permission again after every rebuild.

## First run
1. **Setup**: choose the folder with the received QSLs and the folder for the organized QSLs.
2. Enable the log sources you use (MacLoggerDX, QRZ, LoTW, eQSL, ADIF) and optionally select `cty.dat`.
3. **Analyze all**, check the orange cards, then **Organize ready**.

## Windows version
The `windows/` folder contains the **Windows 10/11 x64** version (Go, single `QSLOrganizer.exe`, interface in a
Microsoft Edge app window, OCR with the built-in `Windows.Media.Ocr`). Log sources: QRZ.com, LoTW, eQSL, ADIF.
Build it from Mac/Linux with `windows/build_windows.sh` (Go 1.24+). The ready-to-run zip is attached to the GitHub release.

Italian documentation: [README.it.md](README.it.md)

---
Made with AI Claude by IU6CWS
