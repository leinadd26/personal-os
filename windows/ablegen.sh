#!/usr/bin/env bash
# Puts a finished build into the folder the companion runs from:  ablegen.sh <build.zip> <folder>
# A running program cannot be overwritten, but renamed. It notices the new file and hands over to it.
set -euo pipefail
zip=$1 folder=$2
mkdir -p "$folder"
rm -rf "$folder/.neu"
rm -f "$folder/PersonalOS.alt.exe" 2>/dev/null || true
python -m zipfile -e "$zip" "$folder/.neu"
test -s "$folder/.neu/PersonalOS.exe"
if [ -e "$folder/PersonalOS.exe" ]; then mv -f "$folder/PersonalOS.exe" "$folder/PersonalOS.alt.exe"; fi
mv -f "$folder/.neu/"* "$folder/"
rmdir "$folder/.neu"
# Stays only while the old version is still running.
rm -f "$folder/PersonalOS.alt.exe" 2>/dev/null || true
ls "$folder"
