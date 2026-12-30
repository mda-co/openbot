#!/usr/bin/env bash
# Build the MDA & Co preconfigured OpenBot AppImage by patching the official
# Linux AppImage release. No OpenBot source is rebuilt.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd -P)"
DEFAULTS="$APP_DIR/defaults.json"
VERSION="${OPENBOT_DESKTOP_VERSION:-$(tr -d '[:space:]' < "$APP_DIR/version")}"
OUT_DIR="${OPENBOT_DESKTOP_OUT:-${TMPDIR:-/tmp}/openbot-mda-desktop}"
CACHE_DIR="${OPENBOT_DESKTOP_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/openbot-mda-desktop}"
APPIMAGETOOL_VERSION="1.9.1"
APPIMAGETOOL_SHA256_X86_64="ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0"

usage() {
  cat <<'USAGE'
Usage: mda/desktop/build-linux.sh [--version VERSION] [--out DIR] [--cache DIR]

Builds OpenBot-MDA-<version>-x86_64.AppImage from the official upstream
Linux AppImage. The build injects MDA & Co account/signal endpoints, seeds
the company defaults on first launch, and removes upstream auto-update metadata.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) [ "$#" -ge 2 ] || { echo '--version requires a value' >&2; exit 2; }; VERSION="$2"; shift 2 ;;
    --out) [ "$#" -ge 2 ] || { echo '--out requires a value' >&2; exit 2; }; OUT_DIR="$2"; shift 2 ;;
    --cache) [ "$#" -ge 2 ] || { echo '--cache requires a value' >&2; exit 2; }; CACHE_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "invalid OpenBot version: $VERSION" >&2; exit 2; }
for cmd in curl sha256sum jq bash python3 mksquashfs; do
  command -v "$cmd" >/dev/null || { echo "missing command: $cmd" >&2; exit 1; }
done

mkdir -p "$OUT_DIR" "$CACHE_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd -P)"
CACHE_DIR="$(cd "$CACHE_DIR" && pwd -P)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/openbot-desktop-build.XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT

ARCH="x86_64"
UPSTREAM_NAME="OpenBot-${VERSION}-${ARCH}.AppImage"
UPSTREAM_URL="https://github.com/openbot-hub/openbot/releases/download/v${VERSION}/${UPSTREAM_NAME}"
SUMS_URL="https://github.com/openbot-hub/openbot/releases/download/v${VERSION}/SHA256SUMS-linux.txt"
UPSTREAM="$CACHE_DIR/$UPSTREAM_NAME"
SUMS="$CACHE_DIR/SHA256SUMS-linux-${VERSION}.txt"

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
printf '%s  %s\n' "$EXPECTED" "$UPSTREAM" | sha256sum -c - --status || { echo "upstream AppImage checksum mismatch" >&2; exit 1; }

TOOL="$CACHE_DIR/appimagetool-${APPIMAGETOOL_VERSION}-${ARCH}.AppImage"
if [ ! -x "$TOOL" ]; then
  curl -fL --retry 3 --retry-delay 2 -o "$TOOL.tmp" "https://github.com/AppImage/appimagetool/releases/download/${APPIMAGETOOL_VERSION}/appimagetool-x86_64.AppImage"
  printf '%s  %s\n' "$APPIMAGETOOL_SHA256_X86_64" "$TOOL.tmp" | sha256sum -c - --status || { echo "appimagetool checksum mismatch" >&2; exit 1; }
  mv -f "$TOOL.tmp" "$TOOL"
  chmod 0755 "$TOOL"
fi

chmod +x "$UPSTREAM"
(
  cd "$WORK"
  "$UPSTREAM" --appimage-extract >/dev/null
)
APPDIR="$WORK/squashfs-root"
[ -f "$APPDIR/AppRun" ] && [ -f "$APPDIR/resources/app.asar" ] || { echo "unexpected AppImage payload" >&2; exit 1; }

COMPANY_DIR="$APPDIR/usr/share/openbot-company"
DEFAULTS_OUT="$COMPANY_DIR/defaults"
mkdir -p "$DEFAULTS_OUT"
python3 "$APP_DIR/prepare_seed.py" "$DEFAULTS" "$DEFAULTS_OUT"
install -m 0755 "$APP_DIR/seed.sh" "$COMPANY_DIR/seed.sh"

# Append to AppRun after its existing trap setup: AppRun's final EXIT trap
# execs the Electron binary, so this runs before OpenBot starts.
cat >> "$APPDIR/AppRun" <<'EOF'

# --- MDA & Co company defaults (managed by mda/desktop/build-linux.sh) ---
if [ -r "$APPDIR/usr/share/openbot-company/defaults/env.sh" ]; then
  # shellcheck disable=SC1091
  . "$APPDIR/usr/share/openbot-company/defaults/env.sh"
fi
if [ -r "$APPDIR/usr/share/openbot-company/seed.sh" ]; then
  bash "$APPDIR/usr/share/openbot-company/seed.sh" \
    "$APPDIR/usr/share/openbot-company/defaults" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/OpenBot" || true
fi
EOF

# Manual company updates only: removing this file disables electron-updater.
rm -f "$APPDIR/resources/app-update.yml"

COMPANY_NAME="$(jq -r .name "$DEFAULTS")"
python3 - "$APPDIR/openbot.desktop" "$COMPANY_NAME" "$VERSION" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
name = sys.argv[2]
version = sys.argv[3]
lines = path.read_text().splitlines()
out = []
for line in lines:
    if line.startswith("Name="):
        line = f"Name={name}"
    elif line.startswith("Comment="):
        line = "Comment=Preconfigured OpenBot for MDA & Co."
    elif line.startswith("X-AppImage-Version="):
        line = f"X-AppImage-Version={version}"
    out.append(line)
path.write_text("\n".join(out) + "\n")
PY

OUT_NAME="OpenBot-MDA-${VERSION}-${ARCH}.AppImage"
OUT_PATH="$OUT_DIR/$OUT_NAME"
rm -f "$OUT_PATH"
ARCH="$ARCH" APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream "$APPDIR" "$OUT_PATH" >/dev/null
chmod 0755 "$OUT_PATH"
(
  cd "$OUT_DIR"
  sha256sum "$OUT_NAME" > "$OUT_NAME.sha256"
)

# Verify the built payload and the seed script in a fresh config dir.
VERIFY="$WORK/verify"
mkdir -p "$VERIFY"
(
  cd "$VERIFY"
  "$OUT_PATH" --appimage-extract >/dev/null 2>&1
)
BUILT="$VERIFY/squashfs-root"
[ -f "$BUILT/AppRun" ] || { echo "rebuilt AppImage could not be extracted for verification" >&2; exit 1; }
[ ! -e "$BUILT/resources/app-update.yml" ] || { echo "updater metadata was not removed" >&2; exit 1; }
grep -q 'OPENBOT_AUTH_API_URL' "$BUILT/usr/share/openbot-company/defaults/env.sh" || { echo "company env missing" >&2; exit 1; }
grep -q "$(jq -r .server.id "$DEFAULTS")" "$BUILT/usr/share/openbot-company/defaults/openbot-remote-servers-v1.json" || { echo "server seed missing" >&2; exit 1; }
FRESH_HOME="$VERIFY/home"
FRESH_CONFIG="$VERIFY/config"
mkdir -p "$FRESH_HOME" "$FRESH_CONFIG"
HOME="$FRESH_HOME" XDG_CONFIG_HOME="$FRESH_CONFIG" bash "$BUILT/usr/share/openbot-company/seed.sh" \
  "$BUILT/usr/share/openbot-company/defaults" "$FRESH_CONFIG/OpenBot"
for name in openbot-language-preference-v1.json openbot-setup-v2.json openbot-remote-servers-v1.json voice-server.json voice-preference.json openbot-update-preference-v1.json; do
  [ -s "$FRESH_CONFIG/OpenBot/$name" ] || { echo "seed missing or empty $name" >&2; exit 1; }
  jq -e . "$FRESH_CONFIG/OpenBot/$name" >/dev/null || { echo "seed invalid JSON $name" >&2; exit 1; }
done
jq -e '(.autoDownload == false) and (.allowRemoteUpdates == false) and (.autoInstall == false)' \
  "$FRESH_CONFIG/OpenBot/openbot-update-preference-v1.json" >/dev/null \
  || { echo "updates are not disabled in the update preference seed" >&2; exit 1; }
# Existing settings survive a second launch.
printf '%s\n' '{"keep":"existing"}' > "$FRESH_CONFIG/OpenBot/voice-server.json"
HOME="$FRESH_HOME" XDG_CONFIG_HOME="$FRESH_CONFIG" bash "$BUILT/usr/share/openbot-company/seed.sh" \
  "$BUILT/usr/share/openbot-company/defaults" "$FRESH_CONFIG/OpenBot"
grep -q '"keep":"existing"' "$FRESH_CONFIG/OpenBot/voice-server.json" || { echo "seed overwrote existing settings" >&2; exit 1; }

printf 'Built %s\n' "$OUT_PATH"
printf 'SHA-256: %s\n' "$(awk '{print $1}' "$OUT_DIR/$OUT_NAME.sha256")"
