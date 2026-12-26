#!/bin/sh
# install-c.sh [--image FILE] [login options, see lib.sh]
# install-c.sh --restore FILE     puts a saved copy of Amazon's partition 1 back
# Stage C: swyr goes onto partition 1, where Amazon's system is now. After it Amazon's system is
# gone from the Kindle and lives only in the copy on the Mac.
# Needs: stage B confirmed (install-a.sh --confirm under our kernel), swyr running, the USB cable, and our proven kernel in the kernel slot: Amazon's
# kernel has no rescue, and would find nothing it can start on swyr's partition 1. That is asked on the Kindle, in swyr and once more in rescue.
# As long as the slot holds the gate (kernel/gate/GATE.txt) it refuses: that gate goes back to Amazon's kernel, which has no system here afterwards. So since
# install-b.sh uses the gate there is no way into stage C, until a gate with two kernels of ours is made and reviewed.
# --restore asks for none of these: it is the way out, Amazon's partition 1 starts under both kernels, and stage C may be there without wifi or a confirmation.
# The write is done by the rescue system inside our kernel, with nothing of partition 1 in use. The file RESCUE lies on the drive before it begins. If the write
# is cut off, the next start stays in rescue and this script can be run again. Rescue looks for that file only after it has mounted partition 1 and run its
# shell, so this rests on a half written partition 1 not crashing the kernel there. Not tried with this kernel, and only another kernel can change it.
# kindle-os.img.sha256 on the books drive lets rescue write the image to partition 1 by itself, up to three times, when that partition
# is broken. That is wanted once swyr lives there and must not happen while Amazon's system does. So it comes back only after the
# partition was read back as swyr, and with --restore it goes away before Amazon's system is written.
# A file kindle-os/system-is-swyr on partition 3 says that partition 1 was given to swyr. Rescue asks for it before it writes a partition 1
# on which no file system can be seen any more. It is written after the partition was read back, and taken away before --restore writes.
# After it: install-a.sh --confirm, which records stage C.
set -eu
SELF=$0
B=/data
PSIZE=367001600		# bytes of partition 1
OURS=6b6f732d707741318000000000000001	# the number every image of ours has as a file system (rootfs/assemble.sh)
MARK=/p3/kindle-os/system-is-swyr
TRUST=/p3/kindle-os/trust-boot

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
d_guard() {	# $1: stage that must run. Only for B: $2 checksum of the image, $3 checksum of the kernel
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p1/start)" = 65536 ] && [ "$(cat /sys/block/mmcblk0/mmcblk0p1/size)" = 716800 ] || no "the storage is divided differently"
	case "$(uname -r)" in 2.6.31-rt11-kos*) ;; *) no "our kernel is not running" ;; esac
	grep -q "^KOS_STAGE=$1" /run/kos/boot.env || no "stage $1 is not what runs now"
	[ "$1" = C ] || { [ -e /run/kos/healthy ] && [ -e $B/trust-boot ]; } || no "this stage is not confirmed on the Kindle, run install-a.sh --confirm first"
	grep -q ' /mnt/us ' /proc/mounts || no "the books drive is not there. The way into rescue is a file on it"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
	if [ "$1" = B ]; then
		d_right_slot "$3"
		[ "$(sha256sum /mnt/us/kindle-os/kindle-os.img | cut -d' ' -f1)" = "$2" ] || no "the image is not the one that was confirmed in stage B"
		[ -s "/lib/modules/$(uname -r)/modules.dep" ] && ! grep -q ' /lib/modules/' /proc/mounts || no "the image does not contain this kernel's drivers itself"
	fi
	echo "device is right, stage $1 runs, battery $c %"
}
slot_kernel() {	# $1: checksum of our proven kernel. Which kernel does the bootloader start next? "ours" only when it is that one, byte by byte, with the length its own head gives
	if [ "$(dd if=/dev/mmcblk0 bs=1 skip=266272 count=9 2>/dev/null)" = "swyr gate" ]; then echo "the gate"; return; fi
	n=$(dd if=/dev/mmcblk0 bs=1 skip=266240 count=16 2>/dev/null | hexdump -v -e '16/1 "%02x"')
	case "$n" in 27051956*) n=$((0x${n#????????????????????????} + 64)) ;; *) n=0 ;; esac
	if [ $n -gt 1000000 ] && [ $n -le 14680064 ]; then
		s=$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=$(((n + 4095) / 4096)) 2>/dev/null | head -c $n | sha256sum | cut -c1-64)
		[ "$s" != "$1" ] || { echo ours; return; }
	fi
	if [ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -c1-32)" = 898a5d0d2c0903643b1149c1f134be89 ]; then echo "Amazon's"; else echo "an unknown one"; fi
}
d_right_slot() {
	[ "$(slot_kernel "$1")" != "the gate" ] || no "the kernel slot holds the gate, and stage C is forbidden with it: after a start that does not prove good the gate goes back to Amazon's kernel, which finds no system on partition 1 then. It would run without a login, at every start, and nobody could clear the mark. It needs a gate with two kernels of ours, which is only a design so far (kernel/gate/GATE.txt, STAGE C)"
	[ "$(slot_kernel "$1")" = ours ] || no "the kernel slot does not hold our proven kernel but $(slot_kernel "$1"). With swyr on partition 1 the next restart would find nothing it can start, and no rescue"
}
d_slot() { slot_kernel "$1"; }
d_rescue_guard() {	# $1: checksum of the image, $2: checksum of the kernel, both empty for --restore
	[ "$(hostname)" = kindle-rescue ] || no "this is not the rescue system"
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p1/start)" = 65536 ] && [ "$(cat /sys/block/mmcblk0/mmcblk0p1/size)" = 716800 ] || no "the storage is divided differently"
	! grep -q '^/dev/mmcblk0p1 ' /proc/mounts || no "partition 1 is in use"
	if [ -n "${1:-}" ]; then	# the same questions as in d_guard, for a run that begins in rescue
		d_right_slot "$2"
		c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 2>/dev/null) || c=; c=${c%%[!0-9]*}
		[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed. The Kindle charges while it stays in rescue, run this again later"
		mount-books ro || no "the books drive does not mount"
		got=$(sha256sum /mnt/us/kindle-os/kindle-os.img | cut -d' ' -f1)
		mount-books off
		[ "$got" = "$1" ] || no "the image is not the one that was confirmed in stage B"
	fi
}
d_hold() {	# in rescue, before the write: the next start stays in rescue as well, and a press of the power button does not end this one
	mount-books rw || no "the books drive does not open for writing"
	: >/mnt/us/RESCUE; sync
	mount-books off; echo 3 >/proc/sys/vm/drop_caches
	mount-books ro || no "the books drive does not open again"
	ls /mnt/us | grep -q '^RESCUE$' || { mount-books off; no "the file RESCUE did not arrive on the books drive"; }
	mount-books off
	: >/run/asked		# the word rescue itself remembers the file by
}
d_ask_rescue() { : >/mnt/us/RESCUE; sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }
d_mark() {
	[ "$(dd if=/dev/mmcblk0p1 bs=1 skip=1128 count=16 2>/dev/null | hexdump -v -e '16/1 "%02x"')" = $OURS ] || no "partition 1 does not have swyr's number"
	mount -o remount,rw /p3 && echo "partition 1 is swyr's" >$MARK
	sync
	mount -o remount,ro /p3; echo 3 >/proc/sys/vm/drop_caches
	[ -s $MARK ] || no "the mark did not arrive on partition 3"
}
d_unmark() {
	mount -o remount,rw /p3 || no "partition 3 does not open for writing"
	rm -f $MARK
	sync
	mount -o remount,ro /p3; echo 3 >/proc/sys/vm/drop_caches
	[ ! -e $MARK ] || no "the mark is still on partition 3"
}
d_untrust() {	# the new system has to be confirmed again
	mount -o remount,rw /p3 || no "partition 3 does not open for writing"
	rm -f $TRUST
	sync
	mount -o remount,ro /p3; echo 3 >/proc/sys/vm/drop_caches
	[ ! -e $TRUST ] || no "trust-boot is still on partition 3"
}

# ---------------------------------------------------------------- on the Mac
write_root() {	# $1: image file. Checked by the writer itself, then once more from here.
	blocks=$(($(stat -f %z "$1") / 4096))
	image_sum away || die "the image's checksum is still on the books drive. Partition 1 was not touched"
	dev d_hold || die "without the file RESCUE a write that is cut off could lead to a start of half a system. Partition 1 was not touched"
	[ -z "$RESTORE" ] || { stage_note C withdrawn "Amazon's partition 1 goes back"; stage_note B withdrawn "partition 1 is another one"; }
	[ -z "$RESTORE" ] || dev d_unmark || die "partition 3 still says that partition 1 is swyr's. Partition 1 was not touched"
	gzip -1 -c "$1" | kssh 'flash-root -' || die "partition 1 is not good. The Kindle stays in rescue, run this again"
	same "$1" "dd if=/dev/mmcblk0p1 bs=4096 count=$blocks" || die "the partition does not hold what was sent. DO NOT RESTART, the Kindle stays in rescue, run this again"
	say "read back from partition 1: identical"
	[ -n "$RESTORE" ] || dev d_mark || say "note: without the mark rescue cannot repair a partition 1 that lost its beginning. Everything else works"
	stage_note rescue used "wrote partition 1 with $(sum "$1")"
	dev d_untrust || say "note: the Kindle still holds the confirmation of the stage before (partition 3, see the reason above). So a first start without a login may count as good. Everything else goes on"
	[ -n "$RESTORE" ] || image_sum back "$(sum "$1")" || say "note: without kindle-os.img.sha256 rescue cannot repair partition 1 by itself. Everything else works"
	kssh leave-rescue </dev/null		# also clears the start counter and rescue's own notes on partition 3
	use_system
	sleep 20
	wait_login "$LOGIN_WAIT" || { rescue_says; die "swyr's login did not come back. After three starts that were not good the Kindle stays in rescue, reachable over the cable, and tries again every 10 minutes"; }
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/install-c.sh
	. "$HERE/lib.sh"
	IMAGE=$KOS_BUILD/out/kindle-os.img; RESTORE=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --image ]; then IMAGE=$2; shift 2
		elif [ "$1" = --restore ]; then RESTORE=$2; shift 2
		else die "unknown option $1"; fi
	done
	[ -n "$RESTORE" ] || stage_done B || no "stage B is not confirmed (install-a.sh --confirm under our kernel), or a kernel was written since"
	WHAT=${RESTORE:-$IMAGE}
	[ -s "$WHAT" ] || die "no file $WHAT"
	[ "$(dd if="$WHAT" bs=1 skip=1080 count=2 2>/dev/null | xxd -p)" = 53ef ] || die "$WHAT is not an ext3 image"
	size=$(stat -f %z "$WHAT")
	[ "$size" -le $PSIZE ] && [ $((size % 4096)) = 0 ] || die "$WHAT does not fit partition 1"
	[ -n "$RESTORE" ] || lacks=$(knows_rescue "$IMAGE") || no "$IMAGE is too old for this kernel: $lacks"
	if [ -n "$RESTORE" ]; then
		[ "$size" = $PSIZE ] && [ "$(sum "$RESTORE")" = "$(cat "$RESTORE.sha256")" ] || die "$RESTORE is not a whole, undamaged copy of partition 1"
		whose=$(whose_system "$RESTORE")
		[ "$whose" = amazon ] || no "$RESTORE is not Amazon's system but: $whose. $(amazon_saved || say "No whole copy of Amazon's system is in $SAVE_ROOT")"
		LC_ALL=C grep -a -q '2\.6\.31-rt11-kos' "$RESTORE" || say "note: this copy holds no drivers for our kernel. With our kernel in the slot rescue will not start it but stay, with a login. Then write Amazon's kernel back too, RECOVERY.txt has the line"
	fi

	[ -n "$RESTORE" ] || [ "$(dd if="$IMAGE" bs=1 skip=1128 count=16 2>/dev/null | xxd -p)" = "$OURS" ] || no "$IMAGE does not have swyr's file system number, rescue would not take it for swyr"

	use_rescue
	if try_login && [ "$(kssh hostname </dev/null)" = kindle-rescue ]; then
		say "the Kindle is in rescue already, going on there"	# an earlier run was cut off
	else
		use_system
		find_login
		if [ -n "$RESTORE" ]; then dev d_guard C; else dev d_guard B "$(sum "$IMAGE")" "$KERNEL_RIGHT"; fi
		keep_awake ${RESTORE:+anyway}		# until the restart into rescue, which has no sleep
	fi
	enter_rescue
	if [ -n "$RESTORE" ]; then dev d_rescue_guard; SLOT=$(dev d_slot "$KERNEL_RIGHT"); say "in the kernel slot: $SLOT"; else dev d_rescue_guard "$(sum "$IMAGE")" "$KERNEL_RIGHT"; fi

	SAVE=$SAVE_ROOT/stage-c-$(date +%Y%m%d-%H%M%S)
	mkdir -p "$SAVE"
	save_area partition1.img 'dd if=/dev/mmcblk0p1 bs=65536'
	same "$SAVE/partition1.img" 'dd if=/dev/mmcblk0p1 bs=65536' && [ "$(stat -f %z "$SAVE/partition1.img")" = $PSIZE ] || no "the copy of partition 1 does not match the Kindle"
	sum "$SAVE/partition1.img" >"$SAVE/partition1.img.sha256"
	whose=$(whose_system "$SAVE/partition1.img"); COPY=$SAVE/partition1.img
	if [ "$whose" != amazon ]; then	# the name partition1.img is for Amazon's system only
		COPY=$SAVE/partition1-$whose.img
		mv "$SAVE/partition1.img" "$COPY"; mv "$SAVE/partition1.img.sha256" "$COPY.sha256"
	fi
	say "partition 1 saved and compared: $COPY"
	if [ -z "$RESTORE" ]; then amazon_saved || no "no complete copy of Amazon's partition 1 is on this Mac"; fi

	write_root "$WHAT"
	kssh 'uname -r; cat /run/kos/boot.env 2>/dev/null' </dev/null || :
	if [ -n "$RESTORE" ]; then
		case "$SLOT" in
		Amazon*) say "Amazon's partition 1 is back, and Amazon's kernel is in the slot, so stage A runs again" ;;
		"the gate") say "Amazon's partition 1 is back. The gate is in the slot, so Amazon's kernel starts unless ours is the default there: stage A or B" ;;
		*) say "Amazon's partition 1 is back, stage B runs again. Next: install-a.sh --confirm" ;;
		esac
		[ "$(stage_word D)" != done ] || say "Amazon's diagnostics system is still gone (stage D). install-d.sh --restore puts it back, from swyr of any stage"
	else say "swyr is on partition 1. Next: install-a.sh --confirm. Way back: install-c.sh --restore FILE, with the partition1.img saved from Amazon's system"; fi
}
# After an interrupted run the copy just made is half swyr. One whole copy of Amazon's system has to exist. Names the oldest.
amazon_saved() {
	for f in "$SAVE_ROOT"/stage-c-*/partition1.img; do
		[ -s "$f.sha256" ] && [ "$(sum "$f")" = "$(cat "$f.sha256")" ] || continue
		[ "$(whose_system "$f")" != amazon ] || { say "Amazon's system: $f"; return 0; }
	done
	return 1
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
