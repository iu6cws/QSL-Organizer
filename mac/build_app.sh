#!/bin/bash
# Compila "QSL Organizer.app" (Apple Silicon) nella cartella build/
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/QSLOrganizer"
APP="build/QSL Organizer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/QSLOrganizer"
cp Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon-1024.png ]; then
  ICONSET="build/AppIcon.iconset"; rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s*2)); sips -z $d $d Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
fi
# Firma con un certificato stabile (Apple Development) se presente:
# il Portachiavi riconosce l'app anche dopo una nuova compilazione e non richiede la password.
SIGN_ID="${CODESIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -E 'Apple Development|Developer ID Application' | sed -E 's/.*"(.*)"/\1/')}"
if [ -n "$SIGN_ID" ]; then
  echo "Firma con: $SIGN_ID"
  codesign --force --deep --sign "$SIGN_ID" "$APP"
else
  echo "Nessun certificato Apple Development: firma ad-hoc (il Portachiavi chiederà il permesso dopo ogni compilazione)"
  codesign --force --deep --sign - "$APP"
fi
echo "Pronto: $APP"
