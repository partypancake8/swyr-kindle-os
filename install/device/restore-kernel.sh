#!/bin/sh
# Writes Amazon's kernel, and no other, into the main kernel slot, from its start, and proves it by reading the chip back. A gate that was there
# (kernel/gate/GATE.txt) is gone then, and its mark is cleared: afterwards the slot starts as Amazon left it. Whole already: nothing is written.
# usage: restore-kernel.sh [IMAGE]    default: the saved stock kernel beside this script
# IMAGE.sha256 must lie beside the image. The only place this can write is the main kernel
# slot of the Paperwhite 1: blocks 65 to 3648 of 4096 bytes (byte 266240, 14 MiB).
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
DISK=/dev/mmcblk0
KSEEK=65
KMAX=3584
WINDOW=2040	# blocks the bootloader can load (0x7F8000 bytes), found by the kernel work, see kernel/RESCUE.txt
AMAZONS=898a5d0d2c0903643b1149c1f134be89	# md5 of its 1184 blocks
LOCK=/var/run/kos-slot
FILE=${1:-/var/local/kindle-os/boot/stock-kernel.img}
trap '' HUP PIPE TERM INT	# a login or a reader of these words that goes away must not end this between two tries
no() { echo "kernel not written: $*"; exit 3; }

write_kernel() {
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "this is not a Paperwhite 1"
	echo 3 >/proc/sys/vm/drop_caches
	if [ "$(dd if="$DISK" bs=4096 skip="$KSEEK" count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" = $AMAZONS ]; then echo "Amazon's kernel is already in the slot"; return 0; fi
	[ -s "$FILE" ] && [ -s "$FILE.sha256" ] || no "$FILE or its checksum is missing"
	WANT=$(cut -d' ' -f1 "$FILE.sha256")
	[ "$(sha256sum "$FILE" | cut -d' ' -f1)" = "$WANT" ] || no "$FILE is damaged"
	[ "$(md5sum "$FILE" | cut -d' ' -f1)" = $AMAZONS ] || no "$FILE is not Amazon's 5.6.1.1 kernel. Ours goes in only through the gate, never from the start of the slot"
	[ "$(hexdump -v -n 4 -e '4/1 "%02x"' "$FILE")" = 27051956 ] || no "$FILE is not a kernel image"
	[ "$(hexdump -v -s 16 -n 8 -e '8/1 "%02x"' "$FILE")" = 7000800070008000 ] || no "$FILE is for another processor"
	SIZE=$(stat -c %s "$FILE")
	[ $((SIZE % 4096)) -eq 0 ] || no "$FILE is not padded to whole blocks"
	N=$((SIZE / 4096))
	[ "$N" -gt "$KMAX" ] && no "$FILE is larger than the kernel slot"
	[ "$N" -gt "$WINDOW" ] && no "$FILE is larger than the bootloader can load"
	for try in 1 2 3; do
		dd if="$FILE" of="$DISK" bs=4096 seek="$KSEEK" 2>/dev/null
		sync
		echo 3 >/proc/sys/vm/drop_caches
		GOT=$(dd if="$DISK" bs=4096 skip="$KSEEK" count="$N" 2>/dev/null | sha256sum | cut -d' ' -f1)
		[ "$GOT" = "$WANT" ] && { echo "kernel written and read back: $N blocks, sha256 $GOT"; return 0; }
		echo "try $try: the slot does not match what was written"
	done
	return 1
}
# Only now, with no gate left that could read it. gate-slot.sh does it, under Amazon's kernel only. Where there never was a gate, there is no gate-slot.sh.
clear_mark() {
	G=${0%/boot/*}/gate/gate-slot.sh
	[ -s "$G" ] || return 0
	if [ "$(uname -r)" != 2.6.31-rt11-lab126 ] || [ -e /run/kos/boot.env ]; then
		echo "note: the gate's mark can only be cleared in Amazon's system: uninstall-b.sh does it there. Without a gate nothing reads it"; return 0
	fi
	holder=$(cat $LOCK/pid 2>/dev/null)		# write-slot.sh has the lock and has called this: lent on for the moment
	[ "$holder" = "$PPID" ] && echo $$ >$LOCK/pid || holder=
	/bin/sh "$G" - - clear || echo "note: THE MARK OF THE GATE IS NOT CLEARED. Without a gate nothing reads it"
	[ -z "$holder" ] || echo "$holder" >$LOCK/pid
}
write_kernel || { echo "KERNEL SLOT IS NOT GOOD. Do not restart. Run this again."; exit 1; }
rm -f /var/run/kos-gate-bad		# gate-slot.sh's note that the first sector is not good
clear_mark
exit 0
