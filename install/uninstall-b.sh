#!/bin/sh
# uninstall-b.sh [--stock FILE] [--clean] [--restart] [login options, see lib.sh]
# Leaves the main kernel slot as Amazon had it: no gate, Amazon's kernel whole, the gate's mark cleared. Each step is done by the Kindle itself
# (device/write-slot.sh), also when the login goes.
# With a gate in the slot (kernel/gate/GATE.txt) Amazon's kernel is whole behind it, so only the gate has to go: "clear", "default-amazon", "remove". That needs
# Amazon's system. If something else runs, --restart lets this script go there first, without it it refuses. Whatever the gate's steps said, the whole slot is
# compared then, and if Amazon's kernel is not there from its first byte to its last it is written and read back. That works from swyr too, and is all there is to do without a gate.
# What "prepare" put behind Amazon's kernel stays: nothing reads it any more. FILE: a stock-kernel.img saved by
# install-b.sh, only needed when the copy on the Kindle is gone (default: the newest save, or
# the kernel from Amazon's own 5.6.1.1 update, which is the same file).
# --clean also deletes our kernel's drivers from the system partition. That only works once the
# stock system runs on the stock kernel again.
# swyr itself stays installed (stage A). uninstall-a.sh removes it. With Amazon's kernel in the slot nothing reads
# kindle-os.img.sha256 any more, so it goes back beside the image, as install-a.sh had left it.
set -eu
SELF=$0

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
d_paths() {
	P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock
	B=$P/var/local/kindle-os
}
d_guard() {
	d_paths
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	! grep -q '^KOS_STAGE=C' /run/kos/boot.env 2>/dev/null || no "Amazon's system is gone from partition 1 (stage C), its kernel would have nothing to start. First install-c.sh --restore"
	[ -b /dev/mmcblk0 ] || no "the storage chip is not visible"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p1/start)" = 65536 ] || no "the storage is divided differently"
	mkdir -p $B/boot
	[ -s $B/boot/stock-kernel.img ] && [ -s $B/boot/stock-kernel.img.sha256 ] && echo "stock kernel copy is on the Kindle" || echo "NEEDCOPY"
}
d_where() { d_paths; echo $B/boot; }
d_clean() {
	d_paths
	[ -z "$P" ] && [ "$(uname -r)" = 2.6.31-rt11-lab126 ] || { echo "drivers stay for now: restart into the stock system, then run this with --clean"; return 0; }
	mount -o remount,rw /
	for d in /lib/modules/2.6.31-rt11-kos*; do
		[ ! -d "$d" ] || rm -r "$d"
	done
	sync
	mount -o remount,ro / || echo "note: / stays writable until the next restart"
	rm -f $B/boot/swyr-kernel.img $B/boot/swyr-kernel.img.sha256 $B/unheard
	for f in gate.4k amazon.4k copy.4k choice-amazon.4k choice-ours.4k ours.img kos-sector kos_gate-amazon.ko kos_gate-ours.ko SUMS; do rm -f $B/gate/box/$f; done
	rm -f $B/gate/gate-slot.sh $B/gate/kos-sector $B/gate/kos_gate-amazon.ko $B/gate/kos_gate-ours.ko $B/gate/trial-open	# the results of the jobs and the record of the trials stay
	[ ! -d $B/gate/box ] || rmdir $B/gate/box
	echo "our kernel and its drivers are gone from the Kindle"
}
d_restart() { sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }

# ---------------------------------------------------------------- on the Mac
# The gate out of the slot, step by step. A step that does not do is no reason to stop: behind this comes the look at the whole slot.
gate_out() {
	to_amazon || say "note: not everything is ready for the gate's own steps, trying all the same"
	gate_tools
	gate_step - clear || say "note: the mark was not cleared, going on"
	have=$(kssh "sha256sum $GATE_ON/gate/box/SUMS 2>/dev/null" </dev/null | cut -d' ' -f1) || have=
	for f in "$SAVE_ROOT"/stage-b-*/box/SUMS; do [ ! -s "$f" ] || [ "$(sum "$f")" != "$have" ] || BOX_SUM=$have; done	# only a box that this Mac has made
	if [ -n "$BOX_SUM" ]; then gate_step default-amazon || say "note: the default could not be set to Amazon's, going on"; fi
	gate_step - remove || say "the gate was not taken out by its own writer (code $?), so the whole of Amazon's kernel is written"
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/uninstall-b.sh
	. "$HERE/lib.sh"
	STOCK=; CLEAN=; RESTART=; PUT=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --stock ]; then STOCK=$2; shift 2
		elif [ "$1" = --clean ]; then CLEAN=1; shift
		elif [ "$1" = --restart ]; then RESTART=1; shift
		else die "unknown option $1"; fi
	done
	find_login
	keep_awake anyway	# this may be the repair of a bad slot
	l=$(slot_look)
	say "in the slot: $l"
	case "$l" in first=gate*)
		if ! in_amazon; then
			[ -n "$RESTART" ] || no "the gate is in the slot and can only be taken out in Amazon's system, which does not run. Nothing is in danger, Amazon's kernel is whole behind it. With --restart this script goes there by itself"
			dev d_guard >/dev/null || exit 3
			to_amazon || die "Amazon's system did not come, or is not ready. Nothing was written"
			PUT=1
		fi ;;
	esac
	state=$(dev d_guard)
	say "$state"
	where=$(dev d_where)
	put "$HERE/device/restore-kernel.sh" "$where/restore-kernel.sh"
	if [ -n "$STOCK" ] || [ "$state" = NEEDCOPY ]; then
		if [ -z "$STOCK" ]; then
			for f in "$SAVE_ROOT"/stage-b-*/stock-kernel.img "$KOS_BUILD/fw/uImage"; do
				[ ! -s "$f" ] || [ "$(md5 -q "$f")" != 898a5d0d2c0903643b1149c1f134be89 ] || STOCK=$f
			done
		fi
		[ -n "$STOCK" ] || die "no copy of the stock kernel on this Mac"
		[ "$(md5 -q "$STOCK")" = 898a5d0d2c0903643b1149c1f134be89 ] || die "$STOCK is not Amazon's 5.6.1.1 kernel"
		t=$(mktemp); sum "$STOCK" >"$t"
		put "$STOCK" "$where/stock-kernel.img"
		put "$t" "$where/stock-kernel.img.sha256"
		rm "$t"
	fi
	stage_note B withdrawn "Amazon's kernel goes back into the slot"		# no stage C and no stage D on the word of an older stage B
	! in_amazon || case "$l" in first=gate*) gate_out ;; esac
	code=0; slot_job "$where" amazon || code=$?		# looks at all of Amazon's kernel, writes it if it is not whole, and clears the mark
	case $code in
	0) ;;
	3) die "the Kindle refused, for the reason above, and nothing was written: the slot is as it was" ;;
	*) die "THE KERNEL SLOT IS NOT GOOD. Do not restart the Kindle. Run this again." ;;
	esac
	l=$(slot_look)
	case "$l" in first=amazon*) say "in the slot now: Amazon's kernel, whole, and no gate" ;; *) die "THE KERNEL SLOT IS NOT GOOD ($l). Do not restart the Kindle. Run this again." ;; esac
	image_sum back || say "note: kindle-os.img.sha256 stays away, install-a.sh writes a new one"
	[ -z "$CLEAN" ] || dev d_clean
	if [ -n "$RESTART" ]; then
		[ -z "$PUT" ] || kssh 'rm -f /mnt/us/BOOT_STOCK && sync' </dev/null || :		# this script had put it there
		restart_and_wait || die "no login came back yet"
		kssh 'uname -r' </dev/null
	fi
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
