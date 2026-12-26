#!/bin/bash
# run.sh off|on [NAME] [BREAK]   one run of the checklist in a container, nothing on the screen. Results in ~/kindle-tmp/kindle-ui/NAME
S=/Users/owner/kindle-build/ui; P=/Users/owner/kindle-os; N=${2:-$1}
OUT=/Users/owner/kindle-tmp/kindle-ui/$N
[ ! -e "$OUT" ] || mv "$OUT" "/Users/owner/kindle-tmp/kindle-ui/old/$N-$(date +%H%M%S)"
mkdir -p "$OUT"; R=$S/runs/$N-$(date +%H%M%S); mkdir -p "$R"   # the container can write only under $S
docker run --rm --name ko-ui --network none --cpus 2 -m 1500m -e MODE="$1" -e BREAK="$3" -e DRIVE_ONLY -e DRIVE_PARTS -e LIMIT \
  -v $S/emu/lib/koreader:/ko:ro -v $S/seed:/seed:ro -v $S/dict:/dict:ro -v $P/ui:/ui:ro -v "$R":/out \
  -v $P/brand/koreader/overlay/fonts/swyr:/brandfonts:ro -v $P/services/koreader/overlay/plugins/kos.koplugin:/kosplugin:ro \
  kindle-os-tools bash /ui/test/run-inside.sh
cp "$R"/* "$OUT"/
