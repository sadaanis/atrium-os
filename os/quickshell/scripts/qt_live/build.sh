#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${HOME}/.local/lib/qt6/plugins/generic"
mkdir -p "$OUT_DIR"

MOC_BIN="$(command -v moc6 || echo /usr/lib/qt6/moc)"
TMP_MOC="$(mktemp --suffix=.moc)"
trap 'rm -f "$TMP_MOC"' EXIT

"$MOC_BIN" -I"$HERE" "$HERE/anidoslive.cpp" -o "$TMP_MOC"
g++ -std=c++17 -O2 -fPIC -shared \
    -DQT_PLUGIN -DQT_NO_DEBUG \
    -I"$(dirname "$TMP_MOC")" -include "$TMP_MOC" -I"$HERE" \
    $(pkg-config --cflags Qt6Core Qt6Gui) \
    "$HERE/anidoslive.cpp" \
    -o "$OUT_DIR/libanidoslive.so" \
    $(pkg-config --libs Qt6Core Qt6Gui) -ldl
