#!/bin/bash
# Proves the built root filesystem is sound without a Kindle. Written before the build.
#   1. the image and its manifest exist and the checksum matches
#   2. it is a clean filesystem that mounts as a root for the Paperwhite 1's CPU
#   3. it contains no Amazon program or library (every file is compared with stock 5.6.1.1)
#   4. every program and library in it resolves all of its libraries
#   5. its init, SSH server and KOReader start under emulation of that CPU
#      (KOReader has to get as far as opening the screen, which cannot be emulated)
#   6. every shell script in the image passes a syntax check
#   7. the login over cable and wifi comes up before and without KOReader, only a completed login
#      makes a start count as good, and without one the device goes back to the stock system
#   8. all of it also starts and works under a real 2.6.31 kernel, laid out as in stage A and in stage C,
#      with the drivers of the kernel that runs, and with settings in RAM after a rescue
#   9. it gets by without anyone looking after it: one group of checks per item of pass 6
# It also reports, without failing on it, whether kernel/, services/ and install/ are done.
# Exit 0 only if 1 to 9 hold.
set -u
export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="${KOS_BUILD:-/Users/owner/kindle-build}"
IMG="$BUILD/out/kindle-os.img"
MANIFEST="$BUILD/out/MANIFEST.txt"
TOOLS=kindle-os-tools
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }

if [ -s "$IMG" ]; then ok "image exists: $IMG ($(stat -f %z "$IMG") bytes)"; else bad "image missing: $IMG"; exit 1; fi
if [ -s "$MANIFEST" ]; then ok "manifest exists: $MANIFEST"; else bad "manifest missing"; exit 1; fi
want="$(awk '$1=="sha256"{print $2; exit}' "$MANIFEST")"
got="$(shasum -a 256 "$IMG" | awk '{print $1}')"
if [ -n "$want" ] && [ "$want" = "$got" ]; then ok "checksum matches manifest: $got"; else bad "checksum: manifest '$want', image '$got'"; fi

. "$HERE/engine.sh"
docker info >/dev/null 2>&1 || { bad "docker engine not running"; exit 1; }
docker image inspect "$TOOLS" >/dev/null 2>&1 ||
	docker build -q -t "$TOOLS" -f "$HERE/docker/tools.Dockerfile" "$HERE/docker" >/dev/null || { bad "tools container did not build"; exit 1; }

docker run --rm --privileged -v "$BUILD/out:/out:ro" -v "$BUILD/fw:/fw:ro" -v "$HERE:/proj:ro" "$TOOLS" \
	bash /proj/tests/check-inside.sh || fail=1

# Pass 2, written before the rebuild: the start order, the login that never depends on KOReader,
# what counts as a good start, and the way back to the stock system.
docker run --rm --privileged -v "$BUILD/out:/out:ro" -v "$HERE:/proj:ro" "$TOOLS" \
	bash /proj/tests/check-boot.sh || fail=1

# Pass 6: faults that show after weeks or months: full, damaged or missing storage, programs that
# hang, a dead clock, a wifi chip or a connection that fails, settings that crash KOReader.
docker run --rm --privileged -v "$BUILD/out:/out:ro" -v "$HERE:/proj:ro" -v "$BUILD/fw/stock:/stock:ro" \
	-v "$BUILD/kernel/out-next/modules:/kmods:ro" -v "$BUILD/kernel/out-next/uImage:/uImage:ro" "$TOOLS" \
	bash /proj/tests/check-robust.sh || fail=1

# Pass 4: with a real kernel of the Kindle's version instead of the container's modern one,
# which accepts mount options and system calls the Kindle refuses.
[ -s "$BUILD/test-kernel/zImage" -a -s "$BUILD/test-kernel/zImage-lab126" -a -s "$BUILD/test-kernel/koswifi.ko" ] || "$HERE/tests/build-test-kernel.sh" || bad "the test kernel did not build"
docker run --rm --privileged -v "$BUILD/out:/out:ro" -v "$BUILD/test-kernel:/k:ro" -v "$HERE:/proj:ro" "$TOOLS" \
	bash /proj/tests/real-kernel.sh || fail=1

report() {	# $1 folder, $2 the first line it must have when done
	line="$(head -1 "$HERE/$1/STATUS.txt" 2>/dev/null)"
	case "$line" in
	"$2"*) echo "info  $1: done ($line)" ;;
	"") echo "info  $1: not done yet (no $HERE/$1/STATUS.txt)" ;;
	*) echo "info  $1: not done yet ($line)" ;;
	esac
}
report kernel "STATE: KERNEL BUILT"
report services "STATE: SERVICES READY"
report install "STATE: INSTALL READY"

if [ "$fail" -eq 0 ]; then echo "CHECK PASSED"; else echo "CHECK FAILED"; fi
exit "$fail"
