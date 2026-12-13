QSL Organizer 1.0.0 - Windows x64
Made with AI Claude by IU6CWS
================================================

ITALIANO
--------
1. Estrai lo zip in una cartella e avvia QSLOrganizer.exe.
   Se Windows SmartScreen avvisa (programma non firmato): "Ulteriori informazioni" -> "Esegui comunque".
2. L'app si apre in una sua finestra (Microsoft Edge in modalita' app).
3. Setup (pulsante grigio in alto a destra):
   - cartella con le QSL ricevute e cartella dove salvare le QSL organizzate (pulsante "Sfoglia...");
   - Copia o Sposta; eliminazione automatica delle QSL gia' presenti nella cartella organizzata;
   - log per il confronto: QRZ.com (chiave API), LoTW, eQSL, file ADIF; cty.dat facoltativo.
4. "Analizza tutte", controlla le QSL in arancione, poi "Organizza pronte" (oppure una alla volta
   con "Organizza questa"; "Cancella" o Ctrl+Canc sposta la QSL nel Cestino).

- OCR: usa il riconoscimento testo integrato in Windows 10/11, niente da installare.
  Serve una lingua con alfabeto latino installata (italiano o inglese vanno benissimo).
- Struttura: Paese/CW|SSB|Digi/NOMINATIVO_AAAA-MM-GG_BANDA[_MODO].ext e Diplomi/Nome_AAAA-MM-GG.ext
- Duplicati: file identici o stesso QSO entro 1 minuto -> Cestino di Windows (recuperabili).
- Chiave QRZ e password LoTW/eQSL sono salvate cifrate (DPAPI di Windows, legate al tuo utente).
- I dati sono in %APPDATA%\QSLOrganizer
- La finestra si puo' chiudere: l'app si ferma da sola quando non ci sono analisi in corso.

ENGLISH
-------
1. Unzip and run QSLOrganizer.exe.
   If Windows SmartScreen warns (unsigned program): "More info" -> "Run anyway".
2. The app opens in its own window (Microsoft Edge app mode).
3. Setup (grey button, top right): folder with received QSLs, folder for organized QSLs,
   copy or move, log sources (QRZ.com API key, LoTW, eQSL, ADIF file), optional cty.dat.
4. "Analyze all", check the orange cards, then "Organize ready" (or "Organize this one";
   "Delete" or Ctrl+Del moves the card to the Recycle Bin).

- OCR uses the text recognition built into Windows 10/11 - nothing to install.
- Credentials are encrypted with Windows DPAPI. Data in %APPDATA%\QSLOrganizer
