#!/usr/bin/env bash
# Packs the Flutter Linux build into a .flatpak bundle with plain flatpak
# commands, without flatpak-builder. Nothing is compiled, so the GNOME SDK
# isn't needed and nothing is downloaded from Flathub. CI uses this because
# Flathub sometimes fails to serve the SDK. The runtime, command and
# permissions are read from io.github.yarden2012.RoloReminders.yml, so the
# result matches a flatpak-builder build of that manifest.
#
# Usage, from the rolo-reminders folder:
#   flutter build linux --release
#   flatpak/build-bundle.sh [output.flatpak]
set -euo pipefail

APP_ID=io.github.yarden2012.RoloReminders
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
MANIFEST="$HERE/$APP_ID.yml"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
WORK="$ROOT/build/flatpak-bundle"
OUT="$(realpath -m "${1:-$ROOT/build/rolo-reminders.flatpak}")"

if [ ! -x "$BUNDLE/rolo-reminders" ]; then
  echo "Build the Linux app first: flutter build linux --release" >&2
  exit 1
fi

field() { sed -n "s/^$1: *\"\{0,1\}\([^\"]*\)\"\{0,1\} *$/\1/p" "$MANIFEST"; }
runtime=$(field runtime)
version=$(field runtime-version)
sdk=$(field sdk)
command=$(field command)
mapfile -t finish_args < <(awk '
  /^finish-args:/ { on = 1; next }
  on && /^[^ #]/ { on = 0 }
  on && /^ *- / { sub(/^ *- */, ""); print }
' "$MANIFEST")

# What "flatpak build-init" would write. That command insists on the SDK
# being installed, which is the download this script avoids.
arch=$(flatpak --default-arch)
rm -rf "$WORK"
mkdir -p "$WORK/app/var"
cat > "$WORK/app/metadata" <<METADATA
[Application]
name=$APP_ID
runtime=$runtime/$arch/$version
sdk=$sdk/$arch/$version
METADATA

files="$WORK/app/files"
mkdir -p "$files/lib" "$files/bin"
cp -a "$BUNDLE" "$files/lib/rolo-reminders"
ln -s ../lib/rolo-reminders/rolo-reminders "$files/bin/rolo-reminders"
install -Dm644 "$HERE/$APP_ID.desktop" "$files/share/applications/$APP_ID.desktop"
install -Dm644 "$HERE/$APP_ID.metainfo.xml" "$files/share/metainfo/$APP_ID.metainfo.xml"
install -Dm644 "$ROOT/assets/icon/rolo.svg" "$files/share/icons/hicolor/scalable/apps/$APP_ID.svg"
install -Dm644 "$ROOT/assets/icon/rolo.png" "$files/share/icons/hicolor/256x256/apps/$APP_ID.png"

# The store listing that software centers show when someone opens the
# .flatpak file, made the way flatpak-builder makes it.
if appstreamcli compose --help > /dev/null 2>&1; then
  appstreamcli compose --prefix=/ --origin="$APP_ID" --result-root="$files" \
    --data-dir="$files/share/app-info/xmls" \
    --icons-dir="$files/share/app-info/icons/flatpak" \
    --components="$APP_ID" "$files"
else
  echo "appstreamcli compose isn't installed (on Ubuntu and Debian it's in" \
    "appstream-compose), so the bundle won't carry a store listing." >&2
fi

flatpak build-finish "$WORK/app" --command="$command" "${finish_args[@]}"
flatpak build-export "$WORK/repo" "$WORK/app" master
flatpak build-bundle "$WORK/repo" "$OUT" "$APP_ID" master \
  --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo
echo "Wrote $OUT"
