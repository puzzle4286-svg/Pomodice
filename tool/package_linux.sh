#!/usr/bin/env bash
# Builds the Linux release and packs it for GitHub Releases:
#   dist/pomodice-linux-x64.tar.gz         the app (unpacks to pomodice/)
#   dist/pomodice-linux-x64.tar.gz.sha256  its checksum
#   dist/install.sh                        the installer
# The names never carry a version, so .../releases/latest/download/<name>
# always points at the newest one. CI runs this on every published
# release (.github/workflows/linux-release.yml).
#
# Try the result locally:
#   POMODICE_TARBALL=dist/pomodice-linux-x64.tar.gz bash dist/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)"
case "$(uname -m)" in
  x86_64 | amd64) ARCH=x64 ;;
  *) echo "Unsupported build machine: $(uname -m)" >&2; exit 1 ;;
esac
NAME="pomodice-linux-$ARCH.tar.gz"

flutter build linux --release
BUNDLE="build/linux/$ARCH/release/bundle"

rm -rf dist
mkdir -p dist/pomodice/share
cp -r "$BUNDLE"/. dist/pomodice/
cp linux/packaging/pomodice*.png linux/packaging/com.brucewayne.pomodice.desktop \
  dist/pomodice/share/
# Lets the app swap its menu icon when Style changes (lib/platform/app_icon.dart).
echo com.brucewayne.pomodice >dist/pomodice/share/app_id
cp linux/packaging/install.sh dist/pomodice/install.sh
cp linux/packaging/install.sh dist/install.sh
echo "$VERSION" >dist/pomodice/VERSION

tar -czf "dist/$NAME" -C dist pomodice
rm -rf dist/pomodice
(cd dist && sha256sum "$NAME" >"$NAME.sha256")
echo "Pomodice $VERSION packed: dist/$NAME"
