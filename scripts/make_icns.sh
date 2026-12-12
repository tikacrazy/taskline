#!/bin/bash
# Turns a 1024x1024 PNG into Resources/AppIcon.icns.
set -euo pipefail
SRC="${1:?usage: scripts/make_icns.sh icon1024.png}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$SRC" --out "$SET/icon_${sz}x${sz}.png" >/dev/null
  sips -z $((sz*2)) $((sz*2)) "$SRC" --out "$SET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
echo "✅ Wrote Resources/AppIcon.icns"
