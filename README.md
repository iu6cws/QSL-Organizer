# QSL Organizer

▶️ **Video:** [QSL Organizer on YouTube](https://youtu.be/brOlCoAgEo8)


**Organize your received QSL cards and awards automatically** – for **macOS (Apple Silicon)** and **Windows 10/11**.

QSL Organizer reads a folder of received QSLs (JPG, PNG, HEIC, TIFF, GIF, WEBP, PDF – even files saved with a wrong
extension such as `.php`), recognizes them with OCR, checks them against your **log** and saves them renamed and organized:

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

| | 🍎 macOS | 🪟 Windows |
|---|---|---|
| Folder | [`mac/`](mac) | [`windows/`](windows) |
| Technology | Swift / SwiftUI, native app | Go, single `.exe`, window in Microsoft Edge app mode |
| OCR | Apple Vision | Windows built-in OCR (`Windows.Media.Ocr`) |
| Log sources | MacLoggerDX, QRZ.com, LoTW, eQSL, ADIF | QRZ.com, LoTW, eQSL, ADIF |
| Credentials | macOS Keychain | Windows DPAPI (encrypted) |
| Deleted files | Trash | Recycle Bin |

## Features (both versions)
- **Log comparison**: callsign → date → time → frequency/band → mode, with a score and a side-by-side *QSL ↔ Log* table.
  Several log sources can be combined; QSOs found in more than one source are merged.
- **OCR error tolerant**: 0/O, 1/I, 4/A, 5/S, 6/G, 7/T, 8/B, 2/Z; fancy-font callsigns are matched against the log;
  dates in separate D/M/Y boxes, dates glued to the time, times with seconds, rotated cards, PDF front and back.
- **Country** from the log or from the callsign prefix (built-in table or `cty.dat`).
- **Awards / diplomas** detected automatically and saved in their own folder.
- **Duplicates**: identical files or same QSO (same call, band and mode within 1 minute) → Trash, recoverable.
- QSLs already present in the organized folder are removed automatically from the checked folder (optional).
- **☕ Buy me a Coffee** button (Ko-fi) in the toolbar.
- Copy or move, manual delete, automatic advance to the next card, organized cards highlighted, Italian / English.

---

## 🍎 macOS

![QSL Organizer for macOS](docs/screenshots/mac-main.jpg)

![Duplicates on macOS](docs/screenshots/mac-duplicates.jpg)

**Download:** get `QSLOrganizer-1.1.0-macOS-arm64.zip` from the [Releases](../../releases) page, unzip it and drag
**QSL Organizer.app** to Applications. The app is not notarized: on first launch open
*System Settings → Privacy & Security → Open Anyway* (or run `xattr -dr com.apple.quarantine "/Applications/QSL Organizer.app"`).

**Build from source** (Mac with Apple Silicon, macOS 14 or later, Xcode or the Command Line Tools):

```bash
cd mac
./build_app.sh
```
The app is created in `mac/build/QSL Organizer.app` – drag it to Applications.
Alternatively open `mac/Package.swift` in Xcode and press ▶︎.
If an *Apple Development* certificate is installed, the script signs the app with it, so the Keychain does not ask
for permission again after every rebuild.

**Log sources:** MacLoggerDX (read from a temporary copy of its database, the log is never modified),
QRZ.com Logbook (API key), LoTW, eQSL, ADIF file.

---

## 🪟 Windows

![QSL Organizer for Windows](docs/screenshots/windows-main.jpg)

| Setup | Duplicates | Folder structure |
|---|---|---|
| ![Setup](docs/screenshots/windows-setup.jpg) | ![Duplicates](docs/screenshots/windows-duplicates.jpg) | ![Structure](docs/screenshots/windows-structure.jpg) |

**Requirements:** Windows 10 or 11 (x64) with Microsoft Edge. Nothing else to install: OCR uses the text recognition built into Windows.

**Download:** get `QSLOrganizer-1.1.0-Windows-x64.zip` from the [Releases](../../releases) page, unzip it and run
`QSLOrganizer.exe` (unsigned program: SmartScreen → *More info* → *Run anyway*).

**Build from source** (on Mac, Linux or Windows with Go 1.24+):
```bash
cd windows
./build_windows.sh
```

Settings and the download cache are stored in `%APPDATA%\QSLOrganizer`.

---

## First run
1. **Setup**: choose the folder with the received QSLs and the folder for the organized QSLs.
2. Enable the log sources you use and, optionally, select `cty.dat` for full DXCC country names.
3. **Analyze all**, check the orange cards (the *QSL ↔ Log* table shows what does not match), then **Organize ready**.

Want to try it first? The folder [`docs/demo-qsl`](docs/demo-qsl) contains demo cards with invented callsigns and a
small demo ADIF log (`demo_log.adi`) – the screenshots above were made with them.

Italian documentation: [README.it.md](README.it.md)

## Author

Damian, **IU6CWS** – Cupello (JN72ib), Italy. 73!

- 🌐 QRZ.com: [qrz.com/db/IU6CWS](https://www.qrz.com/db/IU6CWS)
- ▶️ YouTube: [Radio Station IU6CWS](https://www.youtube.com/@RadioStationIU6CWS)
- 💻 GitHub: [github.com/iu6cws](https://github.com/iu6cws)
- ☕ Ko-fi: [ko-fi.com/iu6cws](https://ko-fi.com/iu6cws)

## License

PolyForm Noncommercial 1.0.0 – free for personal, amateur radio and other non-commercial use; commercial use only with the author's written permission. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). Made with AI Claude by IU6CWS.

## Support
If you find this software useful, you can support its development with a voluntary tip (no goods or services are provided in exchange):

[![Support IU6CWS on Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20IU6CWS-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/iu6cws)

