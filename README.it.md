# QSL Organizer (macOS, Apple Silicon)

App per Mac M4 che legge una cartella di QSL ricevute (JPG, PNG, HEIC, TIFF, PDF…),
riconosce i dati e le salva organizzate così:

```
QSL-Card/
  Italy/
    CW/    IK6ABC_2026-12-10_40m.jpg
    Digi/  IU0XYZ_2026-12-11_20m_FT8.png
    SSB/   I2MNO_2026-12-09_20m.jpg
  United States/
    ...
  Diplomi/
    Worked All Europe_2026-11-30.jpg
```

I **diplomi** (Award, Diploma, Certificate, Urkunde…) vengono riconosciuti da soli e salvati nella
cartella `Diplomi` con il nome del diploma e, se presente, la data. Il tipo si può cambiare a mano (QSL / Diploma).

## Come funziona
1. **OCR di macOS (Vision)** legge il testo della QSL (ruota da sola le cartoline girate; per i PDF legge fronte e retro).
2. Trova il **nominativo** (ignora il tuo, IU6CWS), date, banda/frequenza e modo.
3. Cerca il nominativo nel **log** (MacLoggerDX o file ADIF) e prende data, banda, modo e paese del QSO.
   Se ci sono più QSO con lo stesso nominativo sceglie quello con data/banda/modo corrispondenti, altrimenti te li propone.
4. Il **paese** viene dal log; in mancanza dal prefisso (tabella interna o `cty.dat`).
5. Controlli/correggi e premi **Organizza pronte**: le QSL vengono copiate (o spostate) in `Paese/CW|SSB|Digi/`.

Il database di MacLoggerDX viene letto da una copia temporanea: il log non viene mai modificato.

### Sorgenti del log (si possono usare insieme)
- **MacLoggerDX** (database locale)
- **QRZ.com Logbook** – chiave API del logbook (abbonamento XML)
- **LoTW** – utente e password del sito lotw.arrl.org
- **eQSL.cc** – utente, password e (facoltativo) QTH Nickname; scarica la inbox
- **File ADIF**

I QSO presenti in più sorgenti vengono uniti (stesso nominativo, banda e modo entro 2 minuti).
QRZ, LoTW ed eQSL vengono scaricati una volta e tenuti in cache per 24 ore (pulsante "Scarica di nuovo ora" nel Setup).
Chiave e password sono salvate nel Portachiavi di macOS.

## Duplicati
Il pulsante **Duplicati** cerca:
- file con **contenuto identico** (stesso file salvato più volte);
- **stesso QSO**: stesso nominativo, banda e modo con orario entro **1 minuto** (tolleranza regolabile nel Setup).
  L'orario viene dal log (o dalla QSL), quindi conviene prima premere "Analizza tutte".

Per ogni gruppo viene proposta da tenere la QSL più grande (migliore qualità); clicca su un'altra per cambiarla.
Le altre vengono spostate nel **Cestino** del Finder, da dove si possono recuperare.

## Compilare
Serve Xcode (o i Command Line Tools) con macOS 14 o successivo.

```bash
cd QSL-Organizer
./build_app.sh
```
L'app si trova in `build/QSL Organizer.app`: trascinala in Applicazioni.
In alternativa apri `Package.swift` con Xcode e premi ▶︎.

Made with AI Claude by IU6CWS
