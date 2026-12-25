#!/bin/bash
# Compila QSLOrganizer.exe (Windows x64) da Mac o Linux con Go 1.24+
set -e
cd "$(dirname "$0")"
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-H windowsgui -s -w" -o build/QSLOrganizer.exe .
cp README.txt build/
(cd build && rm -f QSLOrganizer-1.1.0-Windows-x64.zip && zip -q QSLOrganizer-1.1.0-Windows-x64.zip QSLOrganizer.exe README.txt)
echo "Pronto: build/QSLOrganizer-1.1.0-Windows-x64.zip"
