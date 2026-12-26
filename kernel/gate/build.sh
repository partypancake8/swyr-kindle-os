#!/bin/bash
# Builds the gate (gate.bin), its modules and the reading program, in Docker. Results land beside this script. Never touches a Kindle.
# usage: build.sh           gate.bin: gate.S. kos_gate-amazon.ko, kos_gate-ours.ko: the mark, under Amazon's kernel and under ours.
#                           kos_crash.ko: only for jobs/, crashes Amazon's kernel. kos-iram: reads the chip's own memory.
#                           kos-sector: writes one sector
#        build.sh gate      only gate.bin.   build.sh gate-c      only gate-c.bin, the gate of stage C: gate-c.S
set -euo pipefail
export PATH="/usr/local/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../../engine.sh"	# which Docker
S="${KOS_STORE:-/Users/owner/kindle-build}"; K="${KOS_KERNEL:-$S/kernel}"
O="$K/gate/build"; mkdir -p "$O"
if [ "${1:-}" = gate-c ]; then
	docker run --rm --network none -v "$HERE:/g:ro" -v "$O:/out" kindle-os-tools bash /g/build-inside.sh gate-c
	cp "$O/gate-c.bin" "$HERE/"; ls -l "$HERE/gate-c.bin"; exit
fi
docker run --rm --network none -v "$HERE:/g:ro" -v "$S/fw/uImage:/amazon:ro" -v "$O:/out" kindle-os-tools bash /g/build-inside.sh gate
[ "${1:-}" != gate ] || { cp "$O/gate.bin" "$HERE/"; ls -l "$HERE/gate.bin"; exit; }
for v in amazon ours; do
	docker run --rm --hostname kindle-os-build --user root --network none -v "$K/amazon/gplrelease:/rel:ro" -v "$HERE/..:/proj:ro" -v "$O:/out" \
		kindle-os-kernel-cross bash /proj/gate/build-inside.sh $v
done
docker run --rm --platform linux/amd64 --network none -v "$K/dl:/dl:ro" -v "$HERE:/g:ro" -v "$O:/out" kindle-os-cross bash /g/build-inside.sh program
cp "$O"/{gate.bin,kos_gate-amazon.ko,kos_gate-ours.ko,kos_crash.ko,kos-iram,kos-sector} "$HERE/"
ls -l "$HERE"/gate.bin "$HERE"/*.ko "$HERE/kos-iram" "$HERE/kos-sector"
