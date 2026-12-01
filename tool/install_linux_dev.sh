#!/usr/bin/env bash
# Builds the current code and installs it as "Pomodice Dev" next to the
# released Pomodice: its own folder (~/.local/share/pomodice-dev), menu
# entry and data, so testing never touches your real timers. It never
# offers updates. Run again after changes; remove with --uninstall.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID="com.brucewayne.pomodice.dev"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DEST="$DATA/pomodice-dev"
DESKTOP="$DATA/applications/$APP_ID.desktop"
ICON="$DATA/icons/hicolor/512x512/apps/$APP_ID.png"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$DEST" "$DESKTOP" "$ICON"
  update-desktop-database -q "$DATA/applications" 2>/dev/null || true
  echo "Pomodice Dev removed. Its data stays in $DATA/$APP_ID."
  exit 0
fi

POMODICE_DEV=1 flutter build linux --release

mkdir -p "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
rm -rf "$DEST"
cp -r build/linux/x64/release/bundle "$DEST"
mkdir -p "$DEST/share"
cp linux/packaging/pomodice*.png "$DEST/share/"
echo "$APP_ID" >"$DEST/share/app_id"
cp linux/packaging/pomodice.png "$ICON"
sed -e "s|@EXEC@|\"$DEST/pomodice\"|" \
  -e "s|^Name=Pomodice$|Name=Pomodice Dev|" \
  -e "s|com\.brucewayne\.pomodice$|$APP_ID|" \
  linux/packaging/com.brucewayne.pomodice.desktop >"$DESKTOP"
update-desktop-database -q "$DATA/applications" 2>/dev/null || true
gtk-update-icon-cache -q -t "$DATA/icons/hicolor" 2>/dev/null || true
echo "Pomodice Dev installed. Open it from your apps menu."
