#!/bin/sh
# image-sum.sh away | back [SHA256] | state      runs on the Kindle, in Amazon's system, swyr or rescue
# kindle-os.img.sha256 on the books drive is what lets the rescue system in our kernel write
# kindle-os.img over partition 1 by itself (rescue/root/init, copy_back: no .sha256, no writing).
# While partition 1 holds Amazon's system that must not happen, so whenever our kernel can start then,
# the file is put away under another name. A file RESCUE is not enough for that: when looking at the
# books drive hangs, rescue goes on without asking for it (init, SKIP).
#   away     prints "away" only when the file is really gone from the chip
#   back     puts it back, with SHA256 when given, otherwise with what was put away. Only if the image is that image, and only
#            when partition 1 is ours already or Amazon's kernel is what starts next
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
F=/mnt/us/kindle-os/kindle-os.img
R=
if [ "$(hostname)" = kindle-rescue ]; then R=1; mount-books rw || { echo "REFUSED: the books drive does not mount" >&2; exit 3; }; fi
done_with() { sync; [ -z "$R" ] || mount-books off; }
no() { echo "REFUSED: $*" >&2; done_with; exit 3; }
grep -q ' /mnt/us ' /proc/mounts || no "the books drive is not there"
ours() {	# the number every image of ours has as a file system (rootfs/assemble.sh)
	[ "$(dd if=/dev/mmcblk0p1 bs=1 skip=1128 count=16 2>/dev/null | hexdump -v -e '16/1 "%02x"')" = 6b6f732d707741318000000000000001 ]
}
amazons_kernel() { [ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ]; }
case "$1" in
away)
	[ ! -e $F.sha256 ] || mv -f $F.sha256 $F.sha256.away || no "$F.sha256 could not be put away"
	sync; echo 3 >/proc/sys/vm/drop_caches
	[ ! -e $F.sha256 ] || no "$F.sha256 is still there"
	echo "away: rescue has no copy it could write over partition 1" ;;
back)
	ours || amazons_kernel || no "partition 1 is not swyr's and the slot does not hold Amazon's kernel: rescue could write over Amazon's system"
	want=${2:-}
	[ -n "$want" ] || want=$(cut -c1-64 $F.sha256.away 2>/dev/null)
	if [ -z "$want" ]; then
		if [ -e $F.sha256 ]; then echo "$F.sha256 was not away"; else echo "there was no $F.sha256"; fi
		done_with; exit 0
	fi
	rm -f $F.sha256
	[ "$(sha256sum $F | cut -d' ' -f1)" = "$want" ] || no "the image on the drive is not $want, so it gets no .sha256"
	echo "$want  kindle-os.img" >$F.sha256.new && sync && mv -f $F.sha256.new $F.sha256 || no "$F.sha256 could not be written"
	rm -f $F.sha256.away
	sync; echo 3 >/proc/sys/vm/drop_caches
	[ "$(cut -c1-64 $F.sha256)" = "$want" ] || no "$F.sha256 did not arrive"
	echo "back: $want" ;;
state) if [ -e $F.sha256 ]; then echo there; else echo away; fi ;;
*) no "away, back or state" ;;
esac
done_with
exit 0
