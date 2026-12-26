#!/bin/bash
# Builds kos_kexec.ko for Amazon's running kernel and the static loader program, in Docker.
# usage: build.sh           results land beside this script. Never touches a Kindle.
set -euo pipefail
export PATH="/usr/local/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
K="${KOS_KERNEL:-/Users/owner/kindle-build/kernel}"
O="$K/kexec"; mkdir -p "$O"
docker run --rm --hostname kindle-os-build --user root --network none -v "$K/amazon/gplrelease:/rel:ro" -v "$(dirname "$HERE"):/proj:ro" -v "$O:/out" \
	kindle-os-kernel-cross bash /proj/kexec/build-inside.sh module
docker run --rm --platform linux/amd64 --network none -v "$K/dl:/dl:ro" -v "$HERE:/proj/kexec:ro" -v "$O:/out" \
	kindle-os-cross bash /proj/kexec/build-inside.sh program
cp "$O/kos_kexec.ko" "$O/kos-kexec" "$HERE/"
ls -l "$HERE/kos_kexec.ko" "$HERE/kos-kexec"
