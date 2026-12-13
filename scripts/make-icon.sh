#!/bin/bash
# Makes an app icon file (.icns). Run it again only when the drawing in make-icon.swift changes.
# Usage: scripts/make-icon.sh free|pro <out.icns>
set -euo pipefail
EDITION="$1"
OUT="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET" "$(dirname "$OUT")"
swift "$HERE/make-icon.swift" "$EDITION" "$TMP/icon.png"
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$TMP/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$OUT"
cp "$TMP/icon.png" "${OUT%.icns}.png"
echo "Wrote $OUT"
