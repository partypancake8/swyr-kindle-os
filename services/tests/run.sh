#!/bin/bash
# Builds services/ for the target, then runs it against a simulated Paperwhite: our own core image in
# Docker with an emulated CPU, pretend kernel files, a pretend radio, and the real KOReader with a
# pretend screen. Never touches the Kindle. Logs go to $KOS_TEST_LOG.
set -u
export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"
SV="$(cd "$(dirname "$0")/.." && pwd)"; P="$(dirname "$SV")"
S="${KOS_BUILD:-/Users/owner/kindle-build}"
T="${KOS_TEST_LOG:-$S/test-services}"
. "$P/engine.sh"
mkdir -p "$T/build"
docker run --rm --platform linux/amd64 -v "$P:/proj:ro" -v "$T/build:/svc" -e DESTDIR=/svc kindle-os-cross \
	sh /proj/services/build.sh >"$T/build.log" 2>&1 || { echo "FAIL  build:"; tail -20 "$T/build.log"; exit 1; }
if grep -i warning "$T/build.log"; then echo "FAIL  compiler warnings"; exit 1; fi
echo "ok    kosd, kos-upload and kos-wifi-ask build for the target without warnings"
docker run --rm --privileged -v "$P:/proj:ro" -v "$T/build:/svc:ro" -v "$T:/log" \
	-v "$S/out/kindle-os-core.tar.gz:/core.tar.gz:ro" -v "$S/work/ko/koreader:/ko:ro" \
	kindle-os-tools timeout 500 bash /proj/services/tests/inside.sh
