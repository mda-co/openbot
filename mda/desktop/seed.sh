#!/usr/bin/env bash
# Seed only missing MDA & Co defaults into OpenBot's userData directory.
# Existing files are never overwritten, so upgrades and personal settings stay.
set -euo pipefail

defaults="${1:?defaults directory required}"
config_root="${2:?OpenBot config directory required}"
mkdir -p "$config_root"

for name in \
  openbot-language-preference-v1.json \
  openbot-setup-v2.json \
  openbot-remote-servers-v1.json \
  voice-server.json \
  voice-preference.json \
  openbot-update-preference-v1.json
do
  src="$defaults/$name"
  dst="$config_root/$name"
  [ -f "$src" ] || continue
  [ -e "$dst" ] && continue
  tmp="$dst.tmp.$$"
  (
    umask 077
    cp "$src" "$tmp"
    chmod 600 "$tmp"
    mv -n "$tmp" "$dst"
  ) || rm -f "$tmp"
done
