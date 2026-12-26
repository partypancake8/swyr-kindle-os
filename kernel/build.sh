#!/bin/bash
# Builds the kernel, its modules and the spare u-boot from Amazon's published
# source, in Docker. Results: /Users/owner/kindle-build/kernel/out
# (out-stock: Amazon's own config, used only for comparing). Never touches a Kindle.
# usage: build.sh [rescue|ours|next|stock|uboot|board ...]   default: the first four
# board: a kernel for QEMU only, on which check.sh runs the rescue system (test/build-board.sh); board2: the same without
#   patch 0004, for the rescue systems 1 and 2; board-next: board once more in its own folder, for the cases of the next one (it can crash on demand)
# next: the next kernel, "rescue 7": ours with next/patches and next/root on top, into out-next. out is not touched
# KOS_OUT=FOLDER: ours goes to that folder below the results instead of out
# rescue: the static programs and keys of the ramdisk inside our kernel, needed by ours
set -euo pipefail
export PATH="/usr/local/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../engine.sh"	# which Docker
K="${KOS_KERNEL:-/Users/owner/kindle-build/kernel}"
docker image inspect kindle-os-kernel-cross >/dev/null 2>&1 ||
	docker build -t kindle-os-kernel-cross -f "$HERE/docker/toolchain.Dockerfile" "$K/ctx"
R="$K/rescue"; mkdir -p "$R/font"
rescue() {
	[ -s "$R/font/font_8x16.c" ] || tar xzOf "$K/amazon/gplrelease/linux-2.6.31.tar.gz" drivers/video/console/font_8x16.c >"$R/font/font_8x16.c"
	docker run --rm --platform linux/amd64 --network none -v "$K/dl:/dl:ro" -v "$R/font:/font:ro" -v "$HERE:/proj:ro" -v "$R:/out" \
		kindle-os-cross bash /proj/rescue/build-userland.sh
	# two login keys: the present one and the spare one
	cat "${KOS_KEYPUB:-/Users/owner/.ssh/kindle-login-owner.pub}" "${KOS_KEYPUB2:-$K/../keys/kindle-login-spare.pub}" >"$R/authorized_keys"
	# the ramdisk's own host key: made once, then kept, so the Mac keeps knowing it
	docker run --rm --network none -e QEMU_CPU=cortex-a8 -v "$R:/r" kindle-os-tools bash -c '
		[ -s /r/host_ed25519 ] || qemu-arm-static /r/bin/dropbearmulti dropbearkey -t ed25519 -f /r/host_ed25519
		qemu-arm-static /r/bin/busybox --list-full >/r/busybox.links'
}
for v in ${*:-rescue ours stock uboot}; do
	[ "$v" != rescue ] || { rescue; continue; }
	if [ "$v" = board ] || [ "$v" = board2 ] || [ "$v" = board-next ]; then
		skip=; [ "$v" != board2 ] || skip=0004
		mkdir -p "$K/test-$v"
		docker run --rm --network none -e SKIP=$skip -v "$K/amazon/gplrelease:/rel:ro" -v "$HERE:/proj:ro" -v "$K/test-$v:/out" kindle-os-kernel-cross bash /proj/test/build-board.sh
		continue
	fi
	n=; case $v in ours) o=${KOS_OUT:-out};; next) o=out-next; n=7; v=ours;; stock) o=out-stock;; uboot) o=out-uboot;; *) echo "unknown: $v"; exit 2;; esac
	mkdir -p "$K/$o"
	# modules of an earlier build must not stay beside the new ones
	if [ -d "$K/$o/modules" ]; then mkdir -p "$K/old"; mv "$K/$o/modules" "$K/old/$o-modules-$(date +%Y%m%d-%H%M%S)"; fi
	# the sums are the last thing written: a build that is going on or was cut off has none
	[ ! -e "$K/$o/SHA256SUMS" ] || : >"$K/$o/SHA256SUMS"
	docker run --rm --hostname kindle-os-build --user root -e NEXT=$n \
		-v "$K/amazon/gplrelease:/rel:ro" -v "$HERE:/proj:ro" -v "$R:/rescue:ro" -v "$K/$o:/out" \
		kindle-os-kernel-cross bash /proj/build-inside.sh "$v"
	[ "$v" = uboot ] || python3 -I - "$K/$o" <<'PY'
import glob, hashlib, os, sys
os.chdir(sys.argv[1]); f = [x for x in ('uImage', 'Image', 'vmlinux', 'System.map', '.config', 'ramdisk.list') if os.path.exists(x)] + sorted(glob.glob('modules/lib/modules/**/*.ko', recursive=True))
with open('SHA256SUMS.new', 'w') as o: o.writelines('%s  %s\n' % (hashlib.sha256(open(x, 'rb').read()).hexdigest(), x) for x in f)
os.replace('SHA256SUMS.new', 'SHA256SUMS')
PY
done
