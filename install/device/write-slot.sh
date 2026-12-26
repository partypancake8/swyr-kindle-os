#!/bin/sh
# One step with the main kernel slot, apart from the login that ordered it: a login that goes must not end it halfway.
# usage: write-slot.sh ready                    may something be written now? Power from the cable, battery, Amazon's system up and kept awake
#        write-slot.sh look                     what the slot holds, reads only, in every system: "first=... word=... rest=...", see look()
#        write-slot.sh JOB gate BOX SUM STEP    one step of kernel/gate/gate-slot.sh, whose words these are ("- -" for the steps without a box). THE ONLY PLACE in install/ that calls it
#        write-slot.sh JOB mark                 the gate's mark, reads only
#        write-slot.sh JOB amazon               the whole of Amazon's kernel, stock-kernel.img, unless it is in the slot already. The gate and its mark are gone afterwards
# There is no order that writes our kernel from the start of the slot: that would destroy the gate and Amazon's kernel behind it.
# lib.sh (slot_job) starts it with setsid. It lies in boot/ beside restore-kernel.sh, gate-slot.sh lies in gate/. Its words go to ../log/slot-JOB.log, the last line
# is "END JOB CODE": 0 done, 3 refused and nothing written, 4 not done and Amazon's kernel starts as before, 5 the slot is not good, do not restart.
# After "gate ... trial" there is no such line: the restart ends this program.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
trap '' HUP PIPE TERM INT	# holds for the writers as well
JOB=; own=
LOCK=/var/run/kos-slot		# in RAM: one write at a time. gate-slot.sh goes on under it
BAD=/var/run/kos-gate-bad	# gate-slot.sh: the first sector is not good

end() {
	[ -z "$own" ] || { rm -f $LOCK/pid; rmdir $LOCK; }
	[ -z "$JOB" ] || { sync; echo "END $JOB $1"; sync; }
	exit "$1"
}
no() { echo "REFUSED: $*"; end 3; }
ready() {
	[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || no "no power from the cable"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
	[ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || no "Amazon's system is up for less than 5 minutes, wait"
	grep -q 'code 0$' /var/run/kindle-owner-awake 2>/dev/null || no "nothing keeps Amazon's system awake in this start, it could fall asleep in the middle of the write. The keep-awake job (make-persistent.sh --add-awake) says its word 5 to 9 minutes after a start"
}
# look: first=amazon    all 1184 blocks are Amazon's kernel          first=gate          our gate, and behind it all of Amazon's kernel is whole
#       first=damaged   our gate, and Amazon's kernel is not whole   first=other         none of these
#       word=ours       the gate would start ours by default. word=amazon: anything else
#       rest=ours       a kernel lies where the gate looks for ours. rest=none: nothing there
bytes() { dd if=/dev/mmcblk0 bs="$1" skip="$2" count="$3" 2>/dev/null; }
whole() { [ "$({ bytes 512 $((520 + $1)) 1; bytes 512 521 9471; } | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ]; }	# with the first sector from sector $1 of the slot
look() {
	echo 3 >/proc/sys/vm/drop_caches
	first=other; word=amazon; rest=none
	if [ "$(bytes 1 266272 9)" = "swyr gate" ]; then first=damaged; ! whole 9472 || first=gate
	elif whole 0; then first=amazon; fi
	[ "$(bytes 4 1360896 1)" != ours ] || word=ours
	[ "$(bytes 4 1377280 1 | hexdump -v -e '4/1 "%02x"')" != 27051956 ] || rest=ours
	echo "first=$first word=$word rest=$rest"
}

gate() {	# BOX SUM STEP
	case "${3:-}" in
	prepare|switch|trial|default-ours)
		[ ! -e $BAD ] || { echo "THE FIRST SECTOR OF THE SLOT IS NOT GOOD. Do not restart the Kindle, take the gate out first (uninstall-b.sh)"; end 5; }
		[ ! -e /mnt/us/kindle-os/kindle-os.img.sha256 ] || no "kindle-os.img.sha256 is still on the drive, the second lock on Amazon's partition 1 is open"
		sh -n $B/boot/restore-kernel.sh || no "the kernel writer is damaged"
		[ "$(md5sum $B/boot/stock-kernel.img | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] &&
			[ "$(sha256sum $B/boot/stock-kernel.img | cut -d' ' -f1)" = "$(cut -d' ' -f1 $B/boot/stock-kernel.img.sha256)" ] || no "the copy of Amazon's kernel on the Kindle is damaged"
		ready ;;
	esac
	case "${3:-}" in trial|default-ours) [ -s /lib/modules/2.6.31-rt11-kos/modules.dep ] || no "our kernel's drivers are not in Amazon's system, rescue would not start that" ;; esac
	[ -s $B/gate/gate-slot.sh ] && sh -n $B/gate/gate-slot.sh || no "the gate's own writer is not on the Kindle, or damaged"
	r=0; /bin/sh $B/gate/gate-slot.sh "$1" "$2" "$3" || r=$?
	[ ! -e $BAD ] || { echo "THE FIRST SECTOR OF THE SLOT IS NOT GOOD. Do not restart the Kindle"; end 5; }
	case $r in 0|3|4|5) end $r ;; esac
	echo "the gate's writer ended with code $r"; end 4		# it was not at the first sector, so Amazon's kernel starts
}
mark() {
	k=amazon; [ "$(uname -r)" = 2.6.31-rt11-lab126 ] || k=ours
	[ -e /proc/kos-gate ] || insmod $B/gate/kos_gate-$k.ko || no "the mark cannot be read"
	echo "mark: $(cat /proc/kos-gate)"
	rmmod kos_gate
	end 0
}
amazon() {
	r=0; /bin/sh $B/boot/restore-kernel.sh || r=$?
	case $r in 0) end 0 ;; 3) end 3 ;; *) end 5 ;; esac
}

case "${1:-}" in ready) ready; exit 0 ;; look) look; exit 0 ;; esac
B=${0%/boot/*}
mkdir -p $B/log
exec >$B/log/slot-$1.log 2>&1 || exit 3
JOB=$1; shift
echo "JOB $JOB: $*"
if ! mkdir $LOCK 2>/dev/null; then
	p=$(cat $LOCK/pid 2>/dev/null)
	[ -n "$p" ] && ! kill -0 "$p" 2>/dev/null || no "another write is going on (process ${p:-?})"
fi
own=1; echo $$ >$LOCK/pid
case "${1:-}" in
gate) gate "${2:-}" "${3:-}" "${4:-}" ;;
mark) mark ;;
amazon) amazon ;;
ours) no "our kernel goes into the slot only through the gate, never from its start (kernel/gate/GATE.txt)" ;;
esac
no "unknown order"
