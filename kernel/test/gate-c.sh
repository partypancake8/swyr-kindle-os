#!/bin/bash
# The gate of stage C (../gate/GATE.txt, STAGE C) without a Kindle: gate-c.bin comes from gate-c.S, the first gate is still the reviewed one, and every state, started
# by the bootloader read from the Kindle in an emulated processor, ends as the table says (gate-c.py). Each rule taken out is seen. Exit 0 only if all of it holds.
# usage: gate-c.sh [table]     "table": prints the table for GATE.txt.     Needs the uImage of kernel/out-next (or KOS_NEXT=FILE) and test/gate.sh run once before
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd); . "$HERE/../engine.sh"
export KOS_STORE="${KOS_STORE:-/Users/owner/kindle-build}"
O="$KOS_STORE/kernel/check/gate-c"; V="$KOS_STORE/kernel/uc-venv"; mkdir -p "$O"
bad() { echo "FAIL  $*"; echo "GATE C CASES FAILED"; exit 1; }
"$V/bin/python" -c 'import unicorn' 2>/dev/null || bad "no Unicorn in $V, run test/gate.sh"
[ "$(shasum -a 256 <"$HERE/gate/gate.bin" | cut -c1-64)" = 134d0b9c238c15082c6f2134711f16ca42599b2072bc350037903b7e4857877d ] && echo "ok    gate.bin is the reviewed one" || bad "gate.bin is not the reviewed one"
PATH="/usr/local/bin:$PATH" docker run --rm --network none -v "$HERE/gate:/g:ro" -v "$O:/out" kindle-os-tools bash /g/build-inside.sh gate-c >"$O/build.log" 2>&1 &&
	cmp "$O/gate-c.bin" "$HERE/gate/gate-c.bin" && echo "ok    gate-c.bin is what gate-c.S gives, $(stat -f %z "$O/gate-c.bin" 2>/dev/null || stat -c %s "$O/gate-c.bin") bytes" || { cat "$O/build.log"; bad "gate-c.bin does not come from gate-c.S, run gate/build.sh gate-c"; }
if [ "${1:-}" != table ]; then	# the writer: every step, cut off everywhere. Its slots are started by gate-c.py
	NEXT="${KOS_NEXT:-$KOS_STORE/kernel/out-next/uImage}"; W=$O/writer; mkdir -p "$W/slots"
	python3 -B "$HERE/gate/slot-c.py" "$W/box" "$NEXT" >"$W/sum" && python3 -B - "$HERE/gate" "$NEXT" "$W/stage-b" <<'PY' || bad "$(cat "$W/sum")"
import sys
sys.path.insert(0, sys.argv[1]); import slot
open(sys.argv[3], 'wb').write(slot.slot('amazon', rest=0, ours=sys.argv[2]))
PY
	: >"$W/list"; PATH="/usr/local/bin:$PATH" docker run --rm --network none -v "$HERE/gate/gate-c-slot.sh:/gate-c-slot.sh:ro" -v "$HERE/gate/gate-slot.sh:/gate-slot.sh:ro" -v "$HERE/test/gate-c-writer.sh:/cases.sh:ro" -v "$W:/o" -v "$NEXT:/new:ro" \
		-v "$KOS_STORE/kernel/rescue/bin/busybox:/rescue-busybox:ro" -v "$KOS_STORE/fw/stock-rootfs.tar:/stock-rootfs.tar:ro" kindle-os-tools bash /cases.sh "$(cat "$W/sum")" "$(shasum -a 256 <"$NEXT" | cut -c1-64)" >"$W/writer.log" 2>&1
	grep -E '^(ok|FAIL|WRITER)' "$W/writer.log"; [ "$(tail -1 "$W/writer.log")" = "WRITER C CASES PASSED" ] || { tail -5 "$W/writer.log"; echo "GATE C CASES FAILED"; exit 1; }
fi
exec "$V/bin/python" -B "$HERE/test/gate-c.py" "$O" ${1:-}
