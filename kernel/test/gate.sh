#!/bin/bash
# The gate (../gate/GATE.txt) without a Kindle, about 5 minutes: the writer with Amazon's shell and programs on a made-up storage chip, cut off
# after every write and in the middle of them (gate-writer.sh, in a container), then every slot that leaves, and the damaged and torn
# ones, started by the published bootloader in an emulated processor (gate.py). Exit 0 only if all of it holds.
# usage: gate.sh [emulated]     "emulated": the slots of the last run again, without the writer
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd); . "$HERE/../engine.sh"
export KOS_STORE="${KOS_STORE:-/Users/owner/kindle-build}"
O="$KOS_STORE/kernel/check/gate"; V="$KOS_STORE/kernel/uc-venv"; mkdir -p "$O/slots"
[ -x "$V/bin/python" ] && "$V/bin/python" -c 'import unicorn' 2>/dev/null ||
	{ python3 -m venv "$V" && "$V/bin/pip" install -q --only-binary :all: unicorn==2.1.4; } || { echo "FAIL  no Unicorn in $V"; exit 1; }
if [ "${1:-}" != emulated ]; then
	mkdir -p "$O/again"; PATH="/usr/local/bin:$PATH" docker run --rm --network none -v "$HERE/gate:/g:ro" -v "$KOS_STORE/fw/uImage:/amazon:ro" -v "$O/again:/out" kindle-os-tools bash /g/build-inside.sh gate &&
		cmp "$O/again/gate.bin" "$HERE/gate/gate.bin" && echo "ok    gate.bin is what gate.S gives" || { echo "FAIL  gate.bin does not come from gate.S, run gate/build.sh"; exit 1; }
	python3 -B "$HERE/test/gate-words.py" "$HERE" || { echo "FAIL  a word for the register of the mark that must not be"; exit 1; }
	PATH="/usr/local/bin:$PATH" docker run --rm --network none -v "$HERE:/k:ro" kindle-os-kernel-cross bash -c 'mkdir /m && cd /m && grep -v "^#include <linux" /k/gate/kos_gate.c >kos_gate_body.c && gcc -w -I/m -o t -x c /k/test/gate-module.c && ./t' || { echo "FAIL  the module of the mark"; exit 1; }
	python3 -B "$HERE/gate/slot.py" "$O/box" >"$O/sum" || { echo "FAIL  $(cat "$O/sum")"; exit 1; }
	cp "$KOS_STORE/fw/uImage" "$O/amazon"; : >"$O/list"
	PATH="/usr/local/bin:$PATH" docker run --rm --network none -v "$HERE/gate/gate-slot.sh:/gate-slot.sh:ro" -v "$HERE/test/gate-writer.sh:/cases.sh:ro" -v "$O:/o" \
		-v "$KOS_STORE/fw/stock-rootfs.tar:/stock-rootfs.tar:ro" kindle-os-tools bash /cases.sh "$(cat "$O/sum")" >"$O/writer.log" 2>&1
	grep -E '^(ok|FAIL|WRITER)' "$O/writer.log"
	[ "$(tail -1 "$O/writer.log")" = "WRITER CASES PASSED" ] || { tail -5 "$O/writer.log"; echo "GATE CASES FAILED"; exit 1; }
fi
exec "$V/bin/python" -B "$HERE/test/gate.py" "$O"
