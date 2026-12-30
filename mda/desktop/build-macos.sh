#!/usr/bin/env bash
# Build an MDA & Co preconfigured macOS OpenBot zip from the official release.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd -P)"
DEFAULTS="$APP_DIR/defaults.json"
VERSION="${OPENBOT_DESKTOP_VERSION:-$(tr -d '[:space:]' < "$APP_DIR/version")}"
ARCH="${OPENBOT_DESKTOP_ARCH:-arm64}"
OUT_DIR="${OPENBOT_DESKTOP_OUT:-${TMPDIR:-/tmp}/openbot-mda-desktop}"
CACHE_DIR="${OPENBOT_DESKTOP_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/openbot-mda-desktop}"

usage() {
  cat <<'USAGE'
Usage: mda/desktop/build-macos.sh [--version VERSION] [--arch arm64|x64] [--out DIR] [--cache DIR]

Builds OpenBot-MDA-<version>-macOS-<arch>.zip from the official macOS release.
The bundle keeps the upstream app, adds our account/signal defaults and seed,
removes upstream auto-update metadata, and is ad-hoc re-signed for local use.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) [ "$#" -ge 2 ] || { echo '--version requires a value' >&2; exit 2; }; VERSION="$2"; shift 2 ;;
    --arch) [ "$#" -ge 2 ] || { echo '--arch requires a value' >&2; exit 2; }; ARCH="$2"; shift 2 ;;
    --out) [ "$#" -ge 2 ] || { echo '--out requires a value' >&2; exit 2; }; OUT_DIR="$2"; shift 2 ;;
    --cache) [ "$#" -ge 2 ] || { echo '--cache requires a value' >&2; exit 2; }; CACHE_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$ARCH" in
  arm64) SUMS_NAME="SHA256SUMS-macos.txt" ;;
  x64) SUMS_NAME="SHA256SUMS-macos-x64.txt" ;;
  *) echo "unsupported macOS architecture: $ARCH" >&2; exit 2 ;;
esac
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid OpenBot version: $VERSION" >&2; exit 2; }
for cmd in curl shasum ditto python3 codesign xattr; do
  command -v "$cmd" >/dev/null || { echo "missing command: $cmd" >&2; exit 1; }
done

mkdir -p "$OUT_DIR" "$CACHE_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd -P)"
CACHE_DIR="$(cd "$CACHE_DIR" && pwd -P)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/openbot-mac-build.XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT

UPSTREAM_NAME="OpenBot-${VERSION}-${ARCH}.zip"
UPSTREAM_URL="https://github.com/openbot-hub/openbot/releases/download/v${VERSION}/${UPSTREAM_NAME}"
SUMS_URL="https://github.com/openbot-hub/openbot/releases/download/v${VERSION}/${SUMS_NAME}"
UPSTREAM="$CACHE_DIR/$UPSTREAM_NAME"
SUMS="$CACHE_DIR/${SUMS_NAME%.txt}-${VERSION}.txt"

if [ ! -f "$UPSTREAM" ]; then
  curl -fL --retry 3 --retry-delay 2 -o "$UPSTREAM.tmp" "$UPSTREAM_URL"
  mv -f "$UPSTREAM.tmp" "$UPSTREAM"
fi
if [ ! -f "$SUMS" ]; then
  curl -fsSL --retry 3 -o "$SUMS.tmp" "$SUMS_URL"
  mv -f "$SUMS.tmp" "$SUMS"
fi
EXPECTED="$(awk -v name="$UPSTREAM_NAME" '$2 == name { print $1 }' "$SUMS")"
[ -n "$EXPECTED" ] || { echo "no upstream checksum for $UPSTREAM_NAME" >&2; exit 1; }
printf '%s  %s\n' "$EXPECTED" "$UPSTREAM" | shasum -a 256 -c - >/dev/null || { echo "upstream archive checksum mismatch" >&2; exit 1; }

mkdir -p "$WORK/unpack"
ditto -x -k "$UPSTREAM" "$WORK/unpack"
APP="$WORK/unpack/OpenBot.app"
[ -d "$APP" ] && [ -f "$APP/Contents/Info.plist" ] && [ -x "$APP/Contents/MacOS/OpenBot" ] \
  || { echo "unexpected macOS AppImage payload" >&2; exit 1; }

RESOURCES="$APP/Contents/Resources"
COMPANY_DIR="$RESOURCES/openbot-company"
DEFAULTS_OUT="$COMPANY_DIR/defaults"
mkdir -p "$DEFAULTS_OUT"
python3 "$APP_DIR/prepare_seed.py" "$DEFAULTS" "$DEFAULTS_OUT"
install -m 0755 "$APP_DIR/seed.sh" "$COMPANY_DIR/seed.sh"
rm -f "$RESOURCES/app-update.yml"
[ ! -e "$RESOURCES/app-update.yml" ] || { echo "updater metadata was not removed" >&2; exit 1; }
rm -f "$APP/Contents/embedded.provisionprofile"

AUTH_URL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["authApiUrl"])' "$DEFAULTS")"
SIGNAL_URL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["signalUrl"])' "$DEFAULTS")"
MACOS_DIR="$APP/Contents/MacOS"
mv "$MACOS_DIR/OpenBot" "$MACOS_DIR/OpenBot-real"
cat > "$MACOS_DIR/OpenBot" <<EOF
#!/bin/bash
set -e
DIR="\$(cd "\$(dirname "\$0")" && pwd -P)"
RES="\$DIR/../Resources"
export OPENBOT_AUTH_API_URL="\${OPENBOT_AUTH_API_URL:-$AUTH_URL}"
export OPENBOT_REMOTE_SIGNAL_URL="\${OPENBOT_REMOTE_SIGNAL_URL:-$SIGNAL_URL}"
if [ -r "\$RES/openbot-company/seed.sh" ]; then
  bash "\$RES/openbot-company/seed.sh" "\$RES/openbot-company/defaults" "\$HOME/Library/Application Support/OpenBot" || true
fi
exec "\$DIR/OpenBot-real" "\$@"
EOF
chmod 0755 "$MACOS_DIR/OpenBot"
chmod 0755 "$MACOS_DIR/OpenBot-real"

PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName OpenBot (MDA & Co)" "$PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string OpenBot (MDA & Co)" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName OpenBot MDA" "$PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleName string OpenBot MDA" "$PLIST"

mv "$APP" "$WORK/OpenBot MDA.app"
APP="$WORK/OpenBot MDA.app"
xattr -cr "$APP"
codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep --strict --verbose=2 "$APP"

STAGE="$WORK/OpenBot-MDA-${VERSION}-macOS-${ARCH}"
mkdir -p "$STAGE"
mv "$APP" "$STAGE/"
cat > "$STAGE/Install OpenBot MDA.command" <<'EOF'
#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
dest="$HOME/Applications/OpenBot MDA.app"
mkdir -p "$HOME/Applications"
osascript -e 'quit app "OpenBot"' >/dev/null 2>&1 || true
rm -rf "$dest"
ditto "$here/OpenBot MDA.app" "$dest"
xattr -dr com.apple.quarantine "$dest" >/dev/null 2>&1 || true
open "$dest"
EOF
chmod 0755 "$STAGE/Install OpenBot MDA.command"

OUT_NAME="OpenBot-MDA-${VERSION}-macOS-${ARCH}.zip"
OUT_PATH="$OUT_DIR/$OUT_NAME"
rm -f "$OUT_PATH"
ditto -c -k --sequesterRsrc --keepParent "$STAGE" "$OUT_PATH"
(
  cd "$OUT_DIR"
  shasum -a 256 "$OUT_NAME" > "$OUT_NAME.sha256"
)

# Verify the rebuilt archive and first-run seed in a fresh location.
VERIFY="$WORK/verify"
mkdir -p "$VERIFY"
ditto -x -k "$OUT_PATH" "$VERIFY"
BUILT="$VERIFY/OpenBot-MDA-${VERSION}-macOS-${ARCH}/OpenBot MDA.app"
[ -d "$BUILT" ] || { echo "rebuilt macOS app could not be extracted for verification" >&2; exit 1; }
[ ! -e "$BUILT/Contents/Resources/app-update.yml" ] || { echo "updater metadata present in rebuilt app" >&2; exit 1; }
codesign --verify --deep --strict "$BUILT"
FRESH_CONFIG="$WORK/fresh-config"
bash "$BUILT/Contents/Resources/openbot-company/seed.sh" \
  "$BUILT/Contents/Resources/openbot-company/defaults" "$FRESH_CONFIG"
for name in openbot-language-preference-v1.json openbot-setup-v2.json openbot-remote-servers-v1.json voice-server.json voice-preference.json openbot-update-preference-v1.json; do
  [ -s "$FRESH_CONFIG/$name" ] || { echo "seed missing or empty $name" >&2; exit 1; }
  python3 -m json.tool "$FRESH_CONFIG/$name" >/dev/null
done
python3 - "$FRESH_CONFIG/openbot-update-preference-v1.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert data["autoDownload"] is False and data["allowRemoteUpdates"] is False and data["autoInstall"] is False
PY

printf 'Built %s\n' "$OUT_PATH"
printf 'SHA-256: %s\n' "$(awk '{print $1}' "$OUT_DIR/$OUT_NAME.sha256")"
