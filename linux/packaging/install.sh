#!/usr/bin/env bash
# Installs or updates Pomodice for the current user (no sudo needed).
#
#   curl -fsSL https://github.com/puzzle4286-svg/Pomodice/releases/latest/download/install.sh | bash
#
# Run it again to update. Pomodice also runs it itself when you press
# Update in the app. Remove with:  bash install.sh --uninstall
# (your timers and settings stay in ~/.local/share/com.brucewayne.pomodice).
#
# POMODICE_TARBALL=/path/to/pomodice-linux-x64.tar.gz installs a local
# build instead of downloading the latest release.
set -euo pipefail

REPO="puzzle4286-svg/Pomodice"
APP_ID="com.brucewayne.pomodice"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DEST="$DATA/pomodice"
BIN="$HOME/.local/bin"
DESKTOP="$DATA/applications/$APP_ID.desktop"
ICON="$DATA/icons/hicolor/512x512/apps/$APP_ID.png"

refresh_menus() {
  command -v update-desktop-database >/dev/null &&
    update-desktop-database -q "$DATA/applications" 2>/dev/null || true
  command -v gtk-update-icon-cache >/dev/null &&
    gtk-update-icon-cache -q -t "$DATA/icons/hicolor" 2>/dev/null || true
}

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$DEST" "$DESKTOP" "$ICON"
  [[ -L "$BIN/pomodice" ]] && rm -f "$BIN/pomodice"
  # App blocking's GNOME extension, if Pomodice installed it.
  blocker=pomodice-blocker@puzzle4286svg.github.io
  if [[ -d "$DATA/gnome-shell/extensions/$blocker" ]]; then
    gnome-extensions disable "$blocker" 2>/dev/null || true
    rm -rf "$DATA/gnome-shell/extensions/$blocker"
  fi
  refresh_menus
  echo "Pomodice removed. Your timers and settings are still in $DATA/$APP_ID."
  exit 0
fi

case "$(uname -m)" in
  x86_64 | amd64) ARCH=x64 ;;
  *)
    echo "Sorry, there is no Pomodice download for $(uname -m) yet." >&2
    exit 1
    ;;
esac
NAME="pomodice-linux-$ARCH.tar.gz"

mkdir -p "$DATA" "$BIN" "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
# Unpack next to the final place so the swap below is a quick rename.
WORK="$(mktemp -d "$DATA/.pomodice-new.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

if [[ -n "${POMODICE_TARBALL:-}" ]]; then
  cp "$POMODICE_TARBALL" "$WORK/$NAME"
else
  URL="https://github.com/$REPO/releases/latest/download"
  echo "Downloading Pomodice…"
  curl -fsSL -o "$WORK/$NAME" "$URL/$NAME"
  curl -fsSL -o "$WORK/$NAME.sha256" "$URL/$NAME.sha256"
  (cd "$WORK" && sha256sum --quiet -c "$NAME.sha256") || {
    echo "The download is damaged (checksum mismatch). Try again." >&2
    exit 1
  }
fi
tar -xzf "$WORK/$NAME" -C "$WORK"

# Swap the new version in. A running Pomodice keeps working until it
# restarts, because it still holds the old files open.
rm -rf "$DEST.old"
[[ -d "$DEST" ]] && mv "$DEST" "$DEST.old"
mv "$WORK/pomodice" "$DEST"
rm -rf "$DEST.old"

ln -sfn "$DEST/pomodice" "$BIN/pomodice"
cp "$DEST/share/pomodice.png" "$ICON"
sed "s|@EXEC@|\"$DEST/pomodice\"|" "$DEST/share/$APP_ID.desktop" >"$DESKTOP"
refresh_menus

# Sound playback needs GStreamer, which most desktops already have.
# Libraries shipped in lib/ are found when the app runs, and libjvm is
# only used on Android, so neither counts as missing.
missing=""
for name in $(ldd "$DEST/pomodice" "$DEST"/lib/*.so 2>/dev/null |
  awk '/not found/ {print $1}' | sort -u); do
  [[ -e "$DEST/lib/$name" || "$name" == libjvm.so ]] ||
    missing="$missing $name"
done
if [[ -n "$missing" ]]; then
  echo "Warning: these system libraries are missing: $missing" >&2
  echo "On Ubuntu/Debian: sudo apt install libgtk-3-0 libgstreamer1.0-0 libgstreamer-plugins-base1.0-0 gstreamer1.0-plugins-good" >&2
fi

echo "Pomodice $(cat "$DEST/VERSION") is installed. Open it from your apps menu."
