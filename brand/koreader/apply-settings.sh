#!/bin/sh
# apply-settings.sh [SETTINGS_FILE]     put the swyr look into KOReader's settings
# Sets only the keys in keys.lua, keeps the old file as SETTINGS_FILE.before-swyr.
# KOReader must not be running: it writes its settings when it ends.
HERE=$(cd "$(dirname "$0")" && pwd) || exit 1
S="${1:-/mnt/us/koreader/settings.reader.lua}"
for L in /opt/koreader/luajit luajit lua; do
	command -v "$L" >/dev/null 2>&1 || continue
	exec "$L" "$HERE/first-run.lua" "$S"
done
echo "apply-settings: no Lua found"
exit 1
