#!/bin/bash
# Builds the root filesystem image. Usage: build.sh [userland]   ("userland" also recompiles the programs)
set -eu
export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"
P="$(cd "$(dirname "$0")" && pwd)"
S="${KOS_BUILD:-/Users/owner/kindle-build}"
GCC=/opt/x-tools/arm-kindle5-linux-gnueabi/bin/arm-kindle5-linux-gnueabi
. "$P/engine.sh"
mkdir -p "$S/out" "$S/userland" "$S/svc"
docker image inspect kindle-os-tools >/dev/null 2>&1 || docker build -q -t kindle-os-tools -f "$P/docker/tools.Dockerfile" "$P/docker"
if [ "${1:-}" = userland ] || [ ! -x "$S/userland/bin/fsck.fat" ]; then
	docker run --rm --platform linux/amd64 -v "$S/cache:/cache:ro" -v "$S/userland:/userland" -v "$P/rootfs:/rootfs:ro" kindle-os-cross bash /rootfs/build-userland.sh
fi
SVC=()
if [ -f "$P/services/build.sh" ]; then
	docker run --rm --platform linux/amd64 -v "$P:/proj:ro" -v "$S/svc:/svc" -e CC="$GCC-gcc" -e STRIP="$GCC-strip" -e DESTDIR=/svc kindle-os-cross sh /proj/services/build.sh
	SVC=(-v "$S/svc:/svc:ro")
fi
MOD=()
KM="$S/kernel/out-next/modules/lib/modules"	# our kernel's, "rescue 7", see kernel/gate/GATE.txt. check.sh names the same place
[ -d "$KM" ] && MOD=(-v "$KM:/kmodules:ro" -e KOS_KERNEL="$(shasum -a 256 "$S/kernel/out-next/uImage" | cut -d' ' -f1)")
OUT="${KOS_OUT:-$S/out}"; mkdir -p "$OUT"	# KOS_OUT: a build beside the one that gets installed
docker run --rm --privileged -v "$P:/proj:ro" -v "$S/userland:/userland:ro" -v "$S/cache:/cache:ro" -v "$S/work/ko/koreader:/ko:ro" -v "$S/fw/stock:/fw-stock:ro" \
	${SVC[@]+"${SVC[@]}"} ${MOD[@]+"${MOD[@]}"} -e KOS_COMMIT="$(git -C "$P" rev-parse --short HEAD)" -v "$OUT:/out" kindle-os-tools bash /proj/rootfs/assemble.sh
