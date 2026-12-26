#!/bin/bash
# install.sh   puts the swyr look (one patch and the icons) on the Kindle over the cable and starts the reader again.
# No file of KOReader and no setting is changed. If the reader does not come back, everything is taken off at once.
cd "$(dirname "$0")" || exit 1
. ./kindle.sh
lock
# files in the reader's icons folder that are not ours would be yours: do not touch them
others=$(login 'ls /mnt/us/koreader/icons 2>/dev/null' | while IFS= read -r f; do [ -e "icons/$f" ] || echo "$f"; done)
[ -z "$others" ] || { echo "koreader/icons on the Kindle holds other files: $others. Nothing done."; exit 1; }

back_out() { echo "$1, taking it off again"; unlock; exec ./remove.sh; }
# the icons first, the patch last
COPYFILE_DISABLE=1 tar --no-xattrs -cf - icons patches/2-swyr-ui.lua | login 'tar -xof - -C /mnt/us/koreader && sync' || back_out "copying failed"
shasum -a 256 patches/2-swyr-ui.lua icons/* | login 'cd /mnt/us/koreader && sha256sum -c >/dev/null 2>&1' || back_out "a file did not arrive whole"
out=$(login /bin/sh -s <restart-reader.sh)
echo "$out"
case "$out" in *"READER RUNS"*) echo "installed" ;; *) back_out "the reader did not come back" ;; esac
