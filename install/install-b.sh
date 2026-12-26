#!/bin/sh
# install-b.sh [--kernel FILE] [--modules FOLDER] [--image FILE] [login options, see lib.sh]
# install-b.sh --trial [--looked]      one more trial of the kernel that is behind the gate
# install-b.sh --default-ours | --default-amazon
# Stage B: our own kernel goes into the main kernel slot behind the gate (kernel/gate/GATE.txt), never over Amazon's: both are whole in the slot afterwards, Amazon's is what
# starts by itself, and ours gets one start at a time, under the chip's watchdog. A start of ours that does not prove good ends in a restart, and then Amazon's kernel comes.
# The steps, each done by the Kindle itself apart from the login (device/write-slot.sh, which calls kernel/gate/gate-slot.sh), and none after one that did not succeed:
#   the box and the results of the device jobs go to the Kindle, "prepare" (our kernel into the empty rest of the slot), "switch" (one sector: the gate),
#   an ordinary restart (Amazon's kernel must come, now through the gate), "trial" (a restart into ours), and after a good start "passed", which counts it.
# Refuses unless prove-kernel.sh has recorded 3 proofs of this exact file, by checksum, with no failure after them and none older than 7 days, unless the jobs iram.sh, rest.sh
# and mark.sh of kernel/gate/jobs have all said yes on this Kindle, and unless the chip has shown that it ends a hang (kexec-boot --chip, prove-kernel.sh --rescue).
# Needs: stage A installed and confirmed (install-a.sh --confirm), the STOCK system running (put a file BOOT_STOCK
# on the drive and restart) for 5 minutes or more and kept awake, battery at 50 % or more, power from the cable. The last three are asked again on the
# Kindle right before each step.
# --trial needs none of that beforehand: it brings the Kindle into Amazon's system itself. After a trial that failed the gate's mark says so and nothing clears it but
# the word --looked, from somebody who has read why. After a good trial swyr runs under our kernel, and the next restart is Amazon's kernel again.
# --default-ours: our kernel at every start. Only after 3 good trials of this kernel behind this gate, after mark.sh --with-timeout, and only with an image on the Kindle that
# says by itself that a start was good (install/STATUS.txt, THE GATE). None does so far. Then install-a.sh --confirm, which records stage B.
# FOLDER holds lib/modules/VERSION for that kernel. --image names the image that is on the Kindle, as a file here. One that never says its word to the
# chip's watchdog is refused: this kernel would restart it after 5 to 7 minutes, every time.
# From here until stage C our kernel can start on Amazon's partition 1. The rescue system in it repairs only a partition 1 that is
# swyr's. As a second lock kindle-os.img.sha256, without which it never writes, is put away before the slot is written, and stays away. The boot switch puts it away again at every start of stage B.
set -eu
SELF=$0

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
B=/var/local/kindle-os
d_ask() { ( set +eu; . /etc/upstart/functions; "$1" ) 2>/dev/null; }
d_guard() {	# "later": the gate is in the slot already, and a trial has taken the word of trust away
	[ ! -e /run/kos/boot.env ] || no "swyr is running. Put a file BOOT_STOCK on the drive, restart, then run this again"
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(d_ask f_platform)" = yoshime3 ] || no "wrong platform"
	[ "$(d_ask f_board)" = celeste ] || no "wrong board"
	case "$(cat /etc/prettyversion.txt)" in "Kindle 5.6.1.1 "*) ;; *) no "firmware is not 5.6.1.1" ;; esac
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || no "the stock kernel is not running"
	grep -q 'root=/dev/mmcblk0p1' /proc/cmdline || no "the main system is not running"
	[ "$(idme --bootmode -s 2>/dev/null)" = main ] || no "the boot mode is not main"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p1/start)" = 65536 ] || no "the storage is divided differently"
	[ -f $B/boot/enabled ] && [ -f $B/boot/stage.sh ] || no "stage A is not installed and switched on"
	[ "${1:-}" = later ] || { [ -e $B/trust-boot ] && [ ! -e $B/tries ]; } || no "stage A is not confirmed, run install-a.sh --confirm first"
	! ls /mnt/us | grep -qi -e '^RESCUE$' -e '^RESCUE\.txt$' || no "a file RESCUE is on the books drive, the new kernel would stay in rescue. Delete it"
	[ ! -e /usr/sbin/kos-health ] && [ ! -e /etc/upstart/kos-proof.conf ] || no "the kernel proof left something on the system partition, run prove-kernel.sh --clean first"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
	f=$(df -k $B | awk 'END {print int($(NF - 2) / 1024)}')
	[ "$f" -ge 14 ] || [ "${1:-}" = later ] || no "only $f MB free on /var/local, 14 needed"
	f=$(df -k / | awk 'END {print int($(NF - 2) / 1024)}')
	[ "$f" -ge 5 ] || no "only $f MB free on the system partition, 5 needed"
	echo "device is right, battery $c %"
}
d_image() { sha256sum /mnt/us/kindle-os/kindle-os.img | cut -d' ' -f1; }
d_state() {
	if [ -e /run/kos/boot.env ]; then sys=swyr; else sys=amazon; fi
	echo "system=$sys kernel=$(uname -r) up=$(cut -d. -f1 /proc/uptime)"
}
d_proved() { [ -e /run/kos/healthy ] && [ -e /run/kos/login-ok ] && [ ! -e /data/tries ]; }	# a real login, and the counter of starts is cleared
d_passed() { grep -c "^PASSED gate=$1 ours=$2 " $B/gate/trials 2>/dev/null || :; }
d_why() { tail -n 12 $B/log/boot.log; }
d_no_stock() { rm -f /mnt/us/BOOT_STOCK && sync && [ ! -e /mnt/us/BOOT_STOCK ]; }
d_restart() { sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }

# ---------------------------------------------------------------- on the Mac
# same FILE 'COMMAND': does FILE equal what COMMAND prints on the Kindle?
same() { [ "$(sum "$1")" = "$(kssh "$2 2>/dev/null | sha256sum" </dev/null | cut -d' ' -f1)" ]; }
save_area() {	# $1 name, $2 the read command on the Kindle
	say "saving $1"
	kssh "$2 2>/dev/null" </dev/null >"$SAVE/$1"
	same "$SAVE/$1" "$2" || no "the copy of $1 does not match the Kindle"
}
# first_bytes FILE: the checksum of as many bytes as the proven kernel file has
first_bytes() { head -c "$SIZE" "$1" | shasum -a 256 | cut -d' ' -f1; }
# the slot must be what LOOK says, asked on the Kindle now
slot_is() { l=$(slot_look) || l="no answer"; [ "$l" = "$1" ] || { say "the slot: $l, wanted: $1"; return 1; }; }
# One step of the gate. Nothing goes on after a step that was not done.
step() {
	code=0; gate_step "$@" || code=$?
	case $code in
	0) return 0 ;;
	3) die "the Kindle refused the step \"$*\", for the reason above. Nothing was written, the slot is as it was before it" ;;
	4) die "the step \"$*\" was not done. Amazon's kernel starts as before, the Kindle can be restarted" ;;
	9) stage_note B failed "no login after the trial"; rescue_says; die "no login came back within $((LOGIN_WAIT / 60)) minutes after the trial began. By itself it leads back to Amazon's kernel, see RECOVERY.txt. Look again after an hour, press nothing" ;;
	*) die "THE KERNEL SLOT IS NOT GOOD. DO NOT RESTART THE KINDLE. Run uninstall-b.sh now" ;;
	esac
}
# read_back: the slot once more from here, before anything can restart. No answer is not a wrong answer.
read_back() {
	tries=0
	until kssh "dd if=/dev/mmcblk0 bs=4096 skip=65 count=$((1280 + BLOCKS)) 2>/dev/null" </dev/null >"$SAVE/slot-after.img" && [ "$(stat -f %z "$SAVE/slot-after.img")" = $(((1280 + BLOCKS) * 4096)) ]; do
		tries=$((tries + 1))
		[ $tries -lt 30 ] || die "the Kindle did the step and read it back, but no login works for the second look from here. The slot is good by the Kindle's own word"
		sleep 5; try_login || :
	done
	for r in "0 1184 $1" "1184 1 copy.4k" "1264 1 choice-amazon.4k" "1280 $BLOCKS ours.img"; do
		set -- $r
		[ "$(dd if="$SAVE/slot-after.img" bs=4096 skip=$1 count=$2 2>/dev/null | shasum -a 256 | cut -d' ' -f1)" = "$(gate_want "$SAVE/box" "$3")" ] || die "the slot does not hold what was written ($3). DO NOT RESTART THE KINDLE. Run uninstall-b.sh now"
	done
	say "read back from here as well: identical"
}
# The first start through the gate is an ordinary one: Amazon's kernel must come, and the gate must not have marked anything
through_the_gate() {
	say "an ordinary restart: Amazon's kernel has to come through the gate"
	to_amazon restart || die "Amazon's system did not come back through the gate. Look again after an hour, then RECOVERY.txt"
	slot_is "first=gate word=amazon rest=ours" || die "the slot is not what was written"
	the_mark
	[ "$MARK" = "00000000 none" ] || die "the gate's mark is \"$MARK\" after an ordinary restart, it must be empty. No trial"
	stage_note B gate "Amazon's kernel came through it, kernel $KERNEL_SUM"
}
the_mark() {	# sets MARK
	words=$(slot_job "$GATE_ON/boot" mark) || die "the gate's mark cannot be read: $words"
	MARK=$(say "$words" | sed -n 's/^mark: //p')
}
# One start of our kernel. It is counted only when the login works and swyr has called the start good
trial() {
	stage_note B trial "begins, kernel $KERNEL_SUM"
	say "the trial: one restart into our kernel. If it does not prove good, Amazon's kernel comes back by itself"
	step trial
	[ -z "$HOLDING" ] || no_sleep again || :
	n=0; until st=$(dev d_state); do	# one login that breaks off is no failed trial
		st="no answer"; n=$((n + 1)); [ $n -lt 12 ] || break
		sleep 5; try_login || :
	done
	say "after the trial: $st"
	case "$st" in
	'system=swyr kernel=2.6.31-rt11-kos '*) ;;
	*)	dev d_why || :
		stage_note B failed "the trial: $st"
		die "THE TRIAL FAILED, and Amazon's kernel came back by itself. Its mark stays until somebody has read why: $B/log/boot.log and failed-*.log beside it. Then install-b.sh --trial --looked, or uninstall-b.sh" ;;
	esac
	n=0
	until dev d_proved; do
		n=$((n + 1)); [ $n -lt 24 ] || { stage_note B failed "swyr did not call the start good"; die "swyr runs under our kernel, but has not called this start good after 2 minutes. It does not count, the next start is Amazon's kernel"; }
		sleep 5
	done
	GATE_ON=/data
	step - passed
	GATE_ON=/var/local/kindle-os
	good=$(kssh "grep -c '^PASSED gate=$(gate_want "$SAVE/box" gate.4k) ours=$(gate_want "$SAVE/box" ours.img) ' /data/gate/trials" </dev/null) || good=0
	stage_note B trial "passed, $good good so far, kernel $KERNEL_SUM"
	say "a good trial, number $good. swyr runs under our kernel now. The next restart is Amazon's kernel again, and until install-a.sh --confirm has run there a start without a login within 10 minutes goes back to Amazon's system"
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/install-b.sh
	. "$HERE/lib.sh"
	KERNEL=$KOS_BUILD/kernel/out-next/uImage; MODULES=$KOS_BUILD/kernel/out-next/modules; IMAGE=$KOS_BUILD/out/kindle-os.img; DO=all; LOOKED=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --kernel ]; then KERNEL=$2; shift 2
		elif [ "$1" = --modules ]; then MODULES=$2; shift 2
		elif [ "$1" = --image ]; then IMAGE=$2; shift 2
		elif [ "$1" = --looked ]; then LOOKED=1; shift
		else case "$1" in --trial|--default-ours|--default-amazon) DO=${1#--}; shift ;; *) die "unknown option $1" ;; esac; fi
	done
	mac_awake
	right_kernel
	[ -s "$IMAGE" ] || die "no image at $IMAGE"
	if [ $DO != default-amazon ]; then	# the way back asks for no proof
		[ "$(proof_good "$KERNEL_SUM" "$(sum "$IMAGE")")" -ge 3 ] || no "this exact kernel has not been proven with this image ($IMAGE), or its proofs are older than 7 days, than the file, or than a failure. prove-kernel.sh has to start it by kexec 3 times, with a login to its rescue system (--rescue) and to swyr (--system) each time"
		proof_wifi "$KERNEL_SUM" "$(sum "$IMAGE")" || no "no start under this kernel with this image ($IMAGE) had a login over wifi. Missing is one good round of prove-kernel.sh --system without --cable-only, with the Kindle in reach of its own network: joining it, getting an address and traffic under our kernel were never shown"
		for k in guard hang crash alone; do
			proof_last $k "$KERNEL_SUM" || no "the one time proof \"$k\" is missing, too old, or failed the last time: rescue leaves Amazon's partition 1 alone (guard), the watchdog ends a hang, a crash restarts, rescue leaves by itself (alone). prove-kernel.sh --rescue does all four, but leaves out one that has ever passed: to have them made again, first move $SAVE_ROOT/kernel-proof.txt aside"
		done
		proof_last restart "$KERNEL_SUM" || no "no run of prove-kernel.sh --system has shown yet that this kernel does not crash when it is told to restart, or the last one says it does (the line \"restart\" in $SAVE_ROOT/kernel-proof.txt). One round, begun in swyr, is enough"
		stage_done A || no "stage A is not confirmed (install-a.sh --confirm)"
		lacks=$(knows_rescue "$IMAGE") || no "$IMAGE is too old for this kernel: $lacks"
	fi
	[ $DO != default-ours ] || gate_passes "$IMAGE" || no "$IMAGE does not call \"gate-slot.sh - - passed\" by itself when a start was good. With ours as the default every second start would find the mark \"trying\" and stay with Amazon's kernel. What the image has to do is in $HERE/STATUS.txt, THE GATE"
	SAVE=$SAVE_ROOT/stage-b-$(date +%Y%m%d-%H%M%S)
	mkdir -p "$SAVE"
	[ $DO = default-amazon ] || lacks=$(gate_results "$SAVE/results") || no "$lacks"
	[ $DO = default-amazon ] || say "$lacks"
	[ $DO != default-ours ] || tail -n 1 "$SAVE/results/job-c.txt" | grep -q 'HOLDS over: .*timeout' || no "job c has not tried the restart that a hang makes (kernel/gate/jobs/mark.sh --with-timeout)"
	# One copy, and everything from here on is that copy: the file in the build folder can change at any moment.
	cp "$KERNEL" "$SAVE/uImage"
	[ "$(sum "$SAVE/uImage")" = "$KERNEL_RIGHT" ] || no "$KERNEL has changed since it was looked at"
	SIZE=$(stat -f %z "$SAVE/uImage")
	REL=$(check_kernel "$SAVE/uImage" "$SAVE/swyr-kernel.img") || die "$KERNEL is not usable"
	[ "$REL" != 2.6.31-rt11-lab126 ] || die "that is a kernel with the stock version name, its drivers would collide with the stock ones"
	case "$REL" in 2.6.31-rt11-kos*) ;; *) die "unexpected kernel version $REL" ;; esac
	gate_box "$SAVE/box" "$SAVE/uImage"
	[ "$(sum "$SAVE/box/ours.img")" = "$(sum "$SAVE/swyr-kernel.img")" ] && [ "$(first_bytes "$SAVE/box/ours.img")" = "$KERNEL_RIGHT" ] || die "the kernel in the box is not the proven one"
	BLOCKS=$(($(stat -f %z "$SAVE/box/ours.img") / 4096))
	[ -s "$MODULES/lib/modules/$REL/modules.dep" ] || die "no drivers for $REL in $MODULES"
	say "kernel $REL, checksums good"

	find_login
	if [ $DO = all ]; then first_time; else later; fi
}
first_time() {
	dev d_guard
	keep_awake
	kssh /bin/sh -s -- ready <"$HERE/device/write-slot.sh" || exit 3
	[ "$(dev d_image)" = "$(sum "$IMAGE")" ] || no "the image on the Kindle is not $IMAGE, so nobody here knows whether it can live under this kernel. Name the right file with --image"
	l=$(slot_look)
	case "$l" in
	'first=amazon '*) ;;
	'first=gate '*) no "the gate is in the slot already ($l). Go on with install-b.sh --trial, or take it out with uninstall-b.sh" ;;
	*) no "the slot does not hold Amazon's 5.6.1.1 kernel, whole ($l). First uninstall-b.sh" ;;
	esac

	# Everything needed for a repair goes to the Mac first. The last three exist nowhere else:
	# Amazon's update files do not contain them.
	save_area stock-kernel-slot.img 'dd if=/dev/mmcblk0 bs=4096 skip=65 count=3584'
	dd if="$SAVE/stock-kernel-slot.img" of="$SAVE/stock-kernel.img" bs=4096 count=1184 2>/dev/null
	[ "$(md5 -q "$SAVE/stock-kernel.img")" = 898a5d0d2c0903643b1149c1f134be89 ] || no "the kernel in the slot is not Amazon's 5.6.1.1 kernel"
	save_area first-blocks.img 'dd if=/dev/mmcblk0 bs=4096 count=65'
	save_area diags-kernel-slot.img 'dd if=/dev/mmcblk0 bs=4096 skip=3649 count=3584'
	save_area diags-system.img 'dd if=/dev/mmcblk0p2 bs=4096 count=16384'
	sum "$SAVE/stock-kernel.img" >"$SAVE/stock-kernel.img.sha256"
	for f in diags-kernel-slot.img diags-system.img; do sum "$SAVE/$f" >"$SAVE/$f.sha256"; done		# install-d.sh asks for them
	say "stock kernel saved and verified: $SAVE/stock-kernel.img"

	for f in stock-kernel.img stock-kernel.img.sha256; do
		put "$SAVE/$f" $B/boot/$f
	done
	put "$HERE/device/restore-kernel.sh" $B/boot/restore-kernel.sh
	put "$HERE/device/stage.sh" $B/boot/stage.sh
	COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --format ustar -cf "$SAVE/modules.tar" -C "$MODULES" "lib/modules/$REL"
	put "$SAVE/modules.tar" $B/boot/modules.tar
	put "$HERE/device/add-drivers.sh" $B/boot/add-drivers.sh
	kssh "/bin/sh $B/boot/add-drivers.sh $REL" </dev/null || die "the drivers did not go in, the slot was not touched"
	gate_send "$SAVE/box" "$SAVE/results"
	image_sum away || die "the image's checksum is still on the drive, the slot was not touched"
	stage_note B writing "the gate, kernel $KERNEL_SUM"		# an older "confirmed" is void from here on
	step prepare
	read_back whole-amazon
	step switch
	stage_note B switched "Amazon's is the default, kernel $KERNEL_SUM"
	read_back whole-gate
	through_the_gate
	trial
	say "Amazon's kernel is whole in the slot, and once more on the Kindle at $B/boot/stock-kernel.img"
	say "Next: install-b.sh --trial, until 3 were good"
}
later() {
	to_amazon || die "the Kindle did not come into Amazon's system, where the gate can be reached"
	dev d_guard later
	keep_awake
	[ "$(dev d_image)" = "$(sum "$IMAGE")" ] || no "the image on the Kindle is not $IMAGE. Name the right file with --image"
	l=$(slot_look)
	case "$l" in 'first=gate '*' rest=ours') ;; *) no "there is no gate with our kernel in the slot ($l)" ;; esac
	if [ $DO = default-amazon ]; then
		step default-amazon
		stage_note B default "Amazon's"
		say "Amazon's kernel is what starts by itself again"
		return 0
	fi
	put "$HERE/device/stage.sh" $B/boot/stage.sh
	gate_send "$SAVE/box" "$SAVE/results"
	image_sum away || die "the image's checksum is still on the drive, the slot was not touched"
	[ "$(stage_word B)" != switched ] || through_the_gate		# an earlier run ended between the two
	the_mark
	case "$MARK" in
	*' none') ;;
	*)	[ -n "$LOOKED" ] || no "the gate's mark is \"$MARK\": the last start of our kernel did not prove good. Read why first ($B/log/boot.log and failed-*.log), then run this with --looked"
		step - clear ;;
	esac
	if [ $DO = trial ]; then
		case "$l" in *word=ours*) no "ours is the default already" ;; esac
		trial; return 0
	fi
	good=$(dev d_passed "$(gate_want "$SAVE/box" gate.4k)" "$(gate_want "$SAVE/box" ours.img)") || good=0
	[ "${good:-0}" -ge 3 ] || no "only ${good:-0} good trials of this kernel behind this gate, 3 needed: install-b.sh --trial"
	step default-ours
	stage_note B default "ours, kernel $KERNEL_SUM"
	dev d_no_stock || die "BOOT_STOCK is still on the drive. Ours is the default, but Amazon's system would come"
	restart_and_wait || { rescue_says; die "swyr's login did not come back within 25 minutes, see RECOVERY.txt. After a start that did not prove good Amazon's kernel comes by itself"; }
	say "our kernel is the default: $(dev d_state). Next: install-a.sh --confirm, which records stage B"
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
