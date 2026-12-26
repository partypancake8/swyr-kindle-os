#!/bin/bash
# In the container. /ko the Linux build, /seed copy of settings and books, /ui our folder, /out results. MODE=off|on, BREAK=what to break, see break.sh
cp -r /ko /opt/koreader; mkdir -p /mnt/us; cp -r /seed/documents /seed/koreader /mnt/us/
rm -f /opt/koreader/update_once.marker
cp -r /brandfonts /opt/koreader/fonts/swyr; cp -r /kosplugin /opt/koreader/plugins/kos.koplugin
mkdir -p /run /mnt/us/koreader/data/dict/test; : >/run/kosd.sock; echo NAME=swyr >/etc/kos-release
rm -f /mnt/us/koreader/patches/2-kos.lua          # talks to the Kindle's own services
cp /dict/test.* /mnt/us/koreader/data/dict/test/
cp /ui/test/1-test-touch-only.lua /ui/test/2-zz-drive.lua /mnt/us/koreader/patches/
[ "$MODE" = off ] || tar -C /ui -cf - icons patches/2-swyr-ui.lua | tar -C /mnt/us/koreader -xof -
[ "$MODE" != removed ] || sh /ui/take-off.sh || echo "FAIL take-off" >>/out/log.txt
[ -z "$BREAK" ] || . /ui/test/break.sh
( cd /mnt/us && find koreader/patches koreader/icons -type f 2>/dev/null | sort >/out/files.txt )
export KO_HOME=/mnt/us/koreader STARDICT_DATA_DIR=/mnt/us/koreader/data/dict EXT_FONT_DIR="/mnt/us/fonts;/mnt/us/koreader/fonts"
export LC_ALL=en_US.UTF-8 SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy HOME=/root DRIVE_OUT=/out
export EMULATE_READER_W=758 EMULATE_READER_H=1024 EMULATE_READER_DPI=212 EMULATE_BB_TYPE=BB8 EMULATE_BW_SCREEN=1
cd /opt/koreader
for i in 1 2 3; do
  timeout ${LIMIT:-400} ./luajit reader.lua >>/out/reader.log 2>&1; rc=$?
  echo "reader ended with $rc" >>/out/log.txt
  [ $rc = 85 ] || break
done
[ "$rc" != 0 ] || [ "$(cat /out/stage 2>/dev/null)" != exiting ] || echo "PASS 45 exit" >>/out/log.txt
cp /mnt/us/koreader/settings.reader.lua /out/settings.after.lua
