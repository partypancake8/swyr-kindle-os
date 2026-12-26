#!/bin/sh
# install-d.sh [--kernel FILE] [login options, see lib.sh]
# install-d.sh --restore FOLDER     puts Amazon's diagnostics system back from a stage-d or stage-b save. Runs in swyr of any stage, so before or
#                                   after install-c.sh --restore, and also when stage C is not confirmed
# Stage D: removes Amazon's diagnostics system. Partition 2 becomes empty, and the diagnostics
# kernel area gets a second copy of our proven kernel, with its rescue system. So a Kindle set to
# "diags" in the bootloader starts that instead of something that is gone. Its rescue system does the same there as in the main
# slot: a healthy partition 1 is started, otherwise it stays, answers on the cable and repairs what it can.
# Needs: stage C confirmed, swyr running, power from the cable, one recorded successful use of the rescue system, and everything rescue needs to repair partition 1.
# Before anything is written both areas are saved and looked at: whose are they? A run after one that was cut off finds something of ours there. It goes on
# only when an older save holds the whole of Amazon's, and names that one as the way back, never its own copy.
# The bootloader, the boot mode, the serial numbers and the screen's waveforms are not touched.
# The running system does not use any of this, so a failed write here does not stop the Kindle.
set -eu
SELF=$0
W=/tmp/kos-diags

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
d_board() {
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p2/start)" = 782336 ] && [ "$(cat /sys/block/mmcblk0/mmcblk0p2/size)" = 131072 ] || no "the storage is divided differently"
	[ -e /run/kos/boot.env ] || no "swyr is not running"
	! grep -q '^/dev/mmcblk0p2 ' /proc/mounts || no "partition 2 is in use"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
	[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || no "no power from the cable. On battery the Kindle can fall asleep in the middle"
	f=$(df -k /tmp | awk 'END {print int($(NF - 2) / 1024)}')
	[ "$f" -ge "$1" ] || no "only $f MB free in memory, $1 needed"
	echo "device is right, swyr runs, battery $c %"
}
d_guard() {	# for the way forward only: after stage D the rescue system in our kernel is the only other thing left, so it has to have what it needs
	d_board "$1"
	case "$(uname -r)" in 2.6.31-rt11-kos*) ;; *) no "our kernel is not running" ;; esac
	grep -q '^KOS_STAGE=C' /run/kos/boot.env || no "swyr does not run from partition 1"
	[ -e /run/kos/healthy ] && [ -e /data/trust-boot ] || no "stage C is not confirmed on the Kindle, run install-a.sh --confirm first"
	i=/mnt/us/kindle-os/kindle-os.img
	[ -s /data/system-is-swyr ] || no "the mark system-is-swyr is not on partition 3. Without it rescue leaves a partition 1 that lost its beginning alone. It is a file /data/system-is-swyr with any word in it"
	[ -s $i ] && [ -s $i.sha256 ] || no "$i or its .sha256 is not on the books drive. Without them rescue cannot repair partition 1"
	s=$(cut -c1-64 $i.sha256); z=$(stat -c %s $i)
	[ "$(sha256sum <$i | cut -c1-64)" = "$s" ] || no "$i does not fit its .sha256, rescue would not take it"
	[ "$(dd if=/dev/mmcblk0p1 bs=4096 count=$((z / 4096)) 2>/dev/null | sha256sum | cut -c1-64)" = "$s" ] || no "partition 1 is not the image that rescue would write there"
	echo "stage C runs, rescue has what it needs for a repair"
}
d_folder() { mkdir -p $W; }
d_done() { rm -f $W/kernel.img $W/kernel.img.sha256 $W/dd.txt $W/replace-diags.sh; rmdir $W; }

# ---------------------------------------------------------------- on the Mac
send() {	# $1 file on the Mac, $2 name on the Kindle: the file and its checksum
	sum "$1" >"$SAVE/$2.sha256"
	put "$1" "$W/$2"
	put "$SAVE/$2.sha256" "$W/$2.sha256"
}
# whose_kernel FILE: what is in this copy of the diagnostics kernel area? amazon (undamaged by its own two checksums, and no build of ours), swyr (our kernel and nothing behind it) or mixed
whose_kernel() {
	python3 -I - "$1" "$KERNEL_RIGHT" <<'PY'
import hashlib, struct, sys, zlib
d = open(sys.argv[1], 'rb').read()
magic, hcrc, _, size, _, _, dcrc, _ = struct.unpack('>8I', d[:32])
n = size + 64
if magic != 0x27051956 or n > len(d) or zlib.crc32(d[:4] + bytes(4) + d[8:64]) != hcrc or zlib.crc32(d[64:n]) != dcrc: print('mixed')
elif hashlib.sha256(d[:n]).hexdigest() == sys.argv[2]: print('mixed' if any(d[n:]) else 'swyr')
else: print('mixed' if b'2.6.31-rt11-kos' in d[:n] else 'amazon')
PY
}
# whose_part FILE: and in this copy of partition 2? amazon (an ext3 file system), swyr (empty) or mixed. The writes begin at the front, so half of
# them can look like amazon here: before an older whole save counts, see whole_save
whose_part() {
	if [ "$(dd if="$1" bs=1 skip=1080 count=2 2>/dev/null | xxd -p)" = 53ef ]; then echo amazon
	elif [ "$(sum "$1")" = "$(dd if=/dev/zero bs=4096 count=16384 2>/dev/null | shasum -a 256 | cut -d' ' -f1)" ]; then echo swyr
	else echo mixed; fi
}
# whole_save FOLDER: does it hold Amazon's diagnostics system, both parts, undamaged?
whole_save() {
	for f in diags-kernel-slot.img diags-system.img; do
		[ -s "$1/$f" ] && [ -s "$1/$f.sha256" ] && [ "$(sum "$1/$f")" = "$(cut -c1-64 "$1/$f.sha256")" ] || return 1
	done
	[ "$(stat -f %z "$1/diags-system.img")" = 67108864 ] && [ "$(stat -f %z "$1/diags-kernel-slot.img")" = 14680064 ] || return 1
	[ "$(whose_kernel "$1/diags-kernel-slot.img")" = amazon ] && [ "$(whose_part "$1/diags-system.img")" = amazon ]
}
older_save() {	# the oldest whole save but $SAVE. Those of stage B were made in Amazon's system, before any stage D
	for d in "$SAVE_ROOT"/stage-b-* "$SAVE_ROOT"/stage-d-*; do
		[ "$d" != "$SAVE" ] && whole_save "$d" || continue
		say "$d"; return 0
	done
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/install-d.sh
	. "$HERE/lib.sh"
	KERNEL=$KOS_BUILD/kernel/out-next/uImage; RESTORE=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --kernel ]; then KERNEL=$2; shift 2
		elif [ "$1" = --restore ]; then RESTORE=$2; shift 2
		else die "unknown option $1"; fi
	done
	[ -n "$RESTORE" ] || stage_done C || no "stage C is not confirmed (install-a.sh --confirm after install-c.sh)"
	[ -n "$RESTORE" ] || rescue_used || no "the rescue system in our kernel has not been used successfully on this Kindle yet"
	[ -n "$RESTORE" ] || right_kernel
	SAVE=$SAVE_ROOT/stage-d-$(date +%Y%m%d-%H%M%S)
	mkdir -p "$SAVE"
	if [ -z "$RESTORE" ]; then
		need=10
		[ "$(proof_count "$KERNEL_SUM")" -ge 3 ] || no "$KERNEL is not a proven kernel"
		check_kernel "$KERNEL" "$SAVE/kernel.img" >/dev/null || die "$KERNEL is not usable"
	else
		need=20		# the kernel area. Partition 2 goes through the login into the chip
		whole_save "$RESTORE" || { o=$(older_save); no "$RESTORE does not hold Amazon's whole diagnostics system, or it is damaged. ${o:+The one to take: $o}"; }
	fi
	find_login
	if [ -n "$RESTORE" ]; then dev d_board $need; else dev d_guard $need; fi
	keep_awake ${RESTORE:+anyway}
	if [ -z "$RESTORE" ]; then
		same "$SAVE/kernel.img" "dd if=/dev/mmcblk0 bs=4096 skip=65 count=$(($(stat -f %z "$SAVE/kernel.img") / 4096))" || no "the kernel this Kindle runs from is a different one than $KERNEL"
	fi

	save_area diags-kernel-slot.img 'dd if=/dev/mmcblk0 bs=4096 skip=3649 count=3584'
	same "$SAVE/diags-kernel-slot.img" 'dd if=/dev/mmcblk0 bs=4096 skip=3649 count=3584' || no "the copy of the diagnostics kernel does not match the Kindle"
	save_area diags-system.img 'dd if=/dev/mmcblk0p2 bs=4096 count=16384'
	same "$SAVE/diags-system.img" 'dd if=/dev/mmcblk0p2 bs=4096 count=16384' || no "the copy of partition 2 does not match the Kindle"
	[ "$(stat -f %z "$SAVE/diags-system.img")" = 67108864 ] && [ "$(stat -f %z "$SAVE/diags-kernel-slot.img")" = 14680064 ] || no "the copies are not complete"
	for f in diags-kernel-slot.img diags-system.img; do sum "$SAVE/$f" >"$SAVE/$f.sha256"; done
	# Whose is it? Only a whole copy of Amazon's keeps the names a way back has
	WAY_BACK=$(older_save)
	k=$(whose_kernel "$SAVE/diags-kernel-slot.img"); p=$(whose_part "$SAVE/diags-system.img")
	if [ "$k$p" = amazonamazon ] && { [ -z "$WAY_BACK" ] || { cmp -s "$SAVE/diags-system.img" "$WAY_BACK/diags-system.img" && cmp -s "$SAVE/diags-kernel-slot.img" "$WAY_BACK/diags-kernel-slot.img"; }; }; then
		WAY_BACK=$SAVE
		say "Amazon's diagnostics system saved and compared: $SAVE"
	else
		for f in diags-kernel-slot.img diags-system.img; do mv "$SAVE/$f" "$SAVE/not-amazon-$f"; mv "$SAVE/$f.sha256" "$SAVE/not-amazon-$f.sha256"; done
		say "what is there now (kernel area: $k, partition 2: $p) is not the whole of Amazon's any more. Saved as not-amazon-...: $SAVE"
		if [ -z "$RESTORE" ]; then
			[ -n "$WAY_BACK" ] || no "and no whole copy of Amazon's is in $SAVE_ROOT, so there would be no way back"
			if [ "$k$p" = swyrswyr ]; then
				[ "$(stage_word D)" = done ] || stage_note D done "diagnostics system removed, copy in $WAY_BACK"
				say "stage D is done already, nothing was written. Way back: install-d.sh --restore $WAY_BACK"
				return 0
			fi
			say "an earlier run was cut off, going on. Amazon's whole diagnostics system is in $WAY_BACK"
		fi
	fi

	dev d_folder
	put "$HERE/device/replace-diags.sh" $W/replace-diags.sh
	if [ -n "$RESTORE" ]; then
		send "$RESTORE/diags-kernel-slot.img" kernel.img
		kssh "/bin/sh $W/replace-diags.sh kernel $W/kernel.img" </dev/null || die "the diagnostics kernel area is not right, run this again"
		kssh "/bin/sh $W/replace-diags.sh part - $(sum "$RESTORE/diags-system.img")" <"$RESTORE/diags-system.img" || die "partition 2 is not right, run this again"
		stage_note D restored "from $RESTORE"
		done_text="Amazon's diagnostics system is back"
	else
		send "$SAVE/kernel.img" kernel.img
		kssh "/bin/sh $W/replace-diags.sh kernel $W/kernel.img" </dev/null || die "the diagnostics kernel area is not right, run this again. Partition 2 was not touched"
		kssh "/bin/sh $W/replace-diags.sh part-empty" </dev/null || die "partition 2 is not right, run this again"
		stage_note D done "diagnostics system removed, copy in $WAY_BACK"
		done_text="Amazon's diagnostics system is gone, a second copy of our kernel is in its place. Way back: install-d.sh --restore $WAY_BACK"
	fi
	dev d_done
	say "$done_text"
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
