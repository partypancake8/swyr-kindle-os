#!/bin/sh
# The way of the main kernel slot from stage B to stage C and back, on the Kindle (GATE.txt, STAGE C). gate-slot.sh is the same for the first gate.
# usage: gate-c-slot.sh BOX SUM STEP PROVEN     BOX: the folder slot-c.py made. SUM: the sha256 of its SUMS, as slot-c.py said it on the Mac
#        gate-c-slot.sh - - STEP [PROVEN]       PROVEN: the sha256 of the uImage, from the record of its proof on the Mac (device-backup/kernel-proof.txt)
#   under Amazon's kernel and system, the first gate in the slot, its default Amazon's:
#     BOX SUM to-c PROVEN    Amazon's kernel into place B, the word "bbbb", the gate of stage C (one sector), our kernel into place A. Cut off anywhere: run it again
#     BOX SUM trial PROVEN   one start of place A, now: all the trial rules, the mark "once", a restart
#   under OUR kernel, in swyr:
#     - - passed             what kos-health calls when a start proved good, by way of gate-slot.sh. trying -> none, failed -> kept
#     - - settle PROVEN      after that start: the mark away, THEN the word "aaaa", then our kernel into place B, out of place A. Cut off anywhere: "trial" again when Amazon's system comes, "settle" again in ours
#   under OUR kernel, in rescue, when Amazon's system is back on partition 1 and before any restart:
#     BOX SUM to-b AMAZON1   AMAZON1: the sha256 of the saved partition 1 of Amazon's system, all 367001600 bytes. Partition 1 is read whole and has to be that.
#                            Then Amazon's kernel into place B, the mark away, the word "bbbb", the first gate's slot, the first gate (one sector). Cut off anywhere: run it again, in rescue or in Amazon's system, whichever starts
#   everywhere, reading only:
#     - - state              what stands where
#     - - whole PROVEN       code 0 only if the gate of stage C, the word "aaaa" and the proven kernel in BOTH places read back. install-c.sh asks this before it writes the first byte of partition 1
# Codes: 0 done and read back. 3 refused, nothing written. 4 not done, the Kindle starts a whole kernel all the same.
#        5 THE FIRST SECTOR IS NOT GOOD: do not restart, keep the Kindle awake, run the same call again. It goes on where it was, also without the cable, as often as it takes.
# Whoever calls it starts it with setsid and writes its words to a file, as for gate-slot.sh. In swyr the caller keeps the Kindle awake.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
trap '' HUP PIPE TERM INT
DISK=/dev/mmcblk0
S=65			# the slot, in blocks of 4096. Inside it, the same numbers as in slot-c.py and slot.py:
A=1 WORD=1776 B=1792 ROOM=1775		# the layout of stage C
AFIRST=1184 CHOICE=1264			# the first gate's
STARTS=10		# good starts of the same kernel behind the first gate, each its own start, before it may stand in both places
AMAZON=898a5d0d2c0903643b1149c1f134be89	# md5 of Amazon's kernel, 1184 blocks
GATEC=d5cffaa187212c5c61f0526d4c07db8ca39a52bde8e514ef8694fd019040f48d	# sha256 of the gate of stage C, its 512 bytes: gate-c.bin behind its header
PART1=89600		# blocks of 4096 in partition 1
P=/proc/sys/kernel
BOX=$1; SUM=$2; STEP=$3; PROVEN=$4; p=; own=; held=; mend=
[ -d /var/run ] || mkdir -p /var/run
for D in /var/local/kindle-os /data /p3/kindle-os; do [ ! -d $D/gate ] || break; done	# partition 3 in Amazon's system, in swyr, in rescue
C=$D/gate
LOCK=/var/run/kos-slot; BAD=/var/run/kos-gate-bad; TRIAL=/var/run/kos-gate-trial; M=/proc/kos-gate	# the same as in gate-slot.sh. BAD holds the step, and what panic and softlockup_panic were
HOLD=/run/hold		# while it is there rescue neither restarts nor switches off by itself

end() { # with a first sector that is not good every end is code 5. Otherwise the slot starts a whole kernel, and rescue may restart again
	if [ -n "$own" ] && [ -e $BAD ] && [ $1 != 0 ]; then echo "THE FIRST SECTOR IS NOT GOOD. DO NOT RESTART. Run this again."; set -- 5; fi
	[ -z "$held" ] || [ $1 = 5 ] || rm -f $HOLD
	[ -z "$own" ] || { rm -f $LOCK/pid; rmdir $LOCK; }; exit $1; }
no() { echo "REFUSED: $*"; end 3; }
sum() { sha256sum | cut -d' ' -f1; }
want() { awk -v n="$1" '$2 == n {print $1; exit}' "$BOX/SUMS"; }
blocks() { dd if=$DISK bs=4096 skip=$((S + $1)) count=$2 2>/dev/null; }
is() { [ "$(blocks $1 $2 | sum)" = "$(want $3)" ]; }
part() { # part FILE BLOCK BYTES: so many bytes of FILE from that block of 4096 on. Amazon's head has no -c
	dd if="$1" bs=4096 skip=$2 count=$(($3 / 4096)); dd if="$1" bs=1 skip=$(($2 * 4096 + $3 / 4096 * 4096)) count=$(($3 % 4096)); } 2>/dev/null
fresh() { sync; echo 3 >/proc/sys/vm/drop_caches; }
put() { # put FILE BLOCK COUNT: three tries, each read back from the chip. What reads right already is not written
	fresh; ! is $2 $3 $1 || { echo "there already: $1, $3 blocks at $2"; return 0; }
	for try in 1 2 3; do
		dd if="$BOX/$1" of=$DISK bs=4096 seek=$((S + $2)) 2>/dev/null
		fresh
		is $2 $3 $1 && { echo "written and read back: $1, $3 blocks at $2"; return 0; }
		echo "try $try: $1 does not read back"
	done
	return 1
}
head512() { dd if=$DISK bs=512 skip=$((S * 8)) count=1 2>/dev/null; }
which() { # whose first sector is it?
	case "$(head512 | dd bs=16 skip=2 count=2 2>/dev/null | tr -d '\0')" in "swyr gate C "*) echo C ;; "swyr gate 1 "*) echo 1 ;; "Linux-2.6.31-rt11-lab126"*) echo none ;; *) echo other ;; esac
}
sector() { # sector FILE NAME: FILE's first 512 bytes, in one request, three tries. NAME: their sum in SUMS
	k=$BOX/kos-sector
	for try in 1 2 3; do
		$k $DISK $((S * 8)) <"$BOX/$1"
		fresh
		[ "$(head512 | sum)" = "$(want $2)" ] && { echo "written and read back: $1, one sector of 512 at 0"; return 0; }
		echo "try $try: $1 does not read back"
	done
	return 1
}
first() { # first FILE NAME OLDFILE OLDNAME: the one dangerous write. A crash must not restart the Kindle in here. If it does not go in, the gate that was there is put back
	[ "$(head512 | sum)" != "$(want $2)" ] || { calm; return 0; }
	[ -n "$p" ] || { p=$(cat $P/panic); l=$(cat $P/softlockup_panic 2>/dev/null); }
	echo "$STEP $p $l" >$BAD; r=0
	echo 0 >$P/panic; [ -z "$l" ] || echo 0 >$P/softlockup_panic
	sector $1 $2 || { r=4; [ "$(head512 | sum)" = "$(want $4)" ] && echo "the gate that was there reads as it should" || sector $3 $4 || end 5; }
	calm; return $r
}
calm() { rm -f $BAD; [ -n "$p" ] || return 0; echo "$p" >$P/panic; [ -z "$l" ] || echo "$l" >$P/softlockup_panic; }
lock() { # lock [N]: wait N times 0.2 s for another one that is at work
	i=${1:-0}
	until mkdir $LOCK 2>/dev/null; do
		q=$(cat $LOCK/pid 2>/dev/null)
		[ "$q" != $PPID ] || return 0
		[ -z "$q" ] || kill -0 "$q" 2>/dev/null || break
		[ $i -gt 0 ] || no "another write is going on (process ${q:-?})"
		i=$((i - 1)); usleep 200000
	done
	echo $$ >$LOCK/pid; usleep 300000
	[ "$(cat $LOCK/pid)" = $$ ] || no "another write is going on"
	own=1
}
power() {
	[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || no "no power from the cable"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 2>/dev/null); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
}
amazons() { # Amazon's system on Amazon's kernel, kept awake, as gate-slot.sh asks
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] && [ ! -e /run/kos/boot.env ] || no "only under Amazon's kernel and system"
	power
	[ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || no "Amazon's system is up for less than 5 minutes, wait"
	grep -q 'code 0$' /var/run/kindle-owner-awake 2>/dev/null || no "nothing keeps Amazon's system awake in this start"
}
ours() { [ "$(uname -r)" = 2.6.31-rt11-kos ] || no "only under our kernel"; }
says() { # says FILE TEXT: is that the last line of this result, and is it this Kindle's? As in gate-slot.sh
	k=$(sed -n 's/^KINDLE: id=\([0-9a-f]*\) .*/\1/p' $C/$1 2>/dev/null | tail -n 1)
	[ -n "$k" ] || [ ! -s $C/$1 ] || echo "note: $1 does not say which Kindle it is from"
	[ -z "$k" ] || [ "$k" = "$(sha256sum </proc/board_id | cut -c1-12)" ] || no "$C/$1 is from another Kindle ($k)"
	tail -n 1 $C/$1 2>/dev/null | grep -qF -- "$2"
}
gatec() { # the gate of stage C, and every byte of it: its name alone would also fit a damaged one that starts nothing
	[ "$g" = C ] || no "the gate of stage C is not in the slot"
	[ "$(head512 | sum)" = $GATEC ] || no "the gate of stage C in the slot is damaged"
}
load() { # load WHOSE FOLDER
	[ -e $M ] || insmod $2/kos_gate-$1.ko || return 1
	mark=$(cat $M); [ -n "$mark" ]
}
unload() { rm -f $TRIAL; rmmod kos_gate; }
mark() { echo "$1" >$M; mark=$(cat $M); [ "$mark" = "$2" ]; }	# write it and read it back
gone() { for f in "$@"; do rm -f "$f"; done; fresh; for f in "$@"; do [ ! -e "$f" ] || return 1; done; }
theword() { w=$(blocks $WORD 1 | dd bs=4 count=1 2>/dev/null | tr -d '\0'); [ "$w" = bbbb ] && echo b || { [ "$w" = aaaa ] && echo a || echo "neither, so a"; }; }
size() { # size BLOCK: how long is the kernel there by its own head? 0: none, or longer than the place
	n=$(dd if=$DISK bs=16 skip=$(((S + $1) * 256)) count=1 2>/dev/null | hexdump -v -e '16/1 "%02x"')
	case "$n" in 27051956????????????????????????) n=$((0x${n#????????????????????????} + 64)) ;; *) n=0 ;; esac
	[ $n -gt 1000000 ] && [ $n -le $((ROOM * 4096)) ] || n=0
}
kernel() { size $1; [ $n = 0 ] || part $DISK $((S + $1)) $n | sum; }	# the sum of the uImage there
padded() { size $1; [ $n = 0 ] || blocks $1 $(((n + 4095) / 4096)) | sum; }	# the same as the box has it, whole blocks
amazon() { [ "$(blocks $1 1184 | md5sum | cut -d' ' -f1)" = $AMAZON ]; }	# is it Amazon's kernel, whole?
starts() { # starts OURS [GATE]: how many different starts of this kernel were called good. Lines without the start's number do not count
	[ -s $C/trials ] || { echo 0; return; }
	awk -v o="ours=$1" -v g="${2:+gate=$2}" '$1 == "PASSED" && $3 == o && (g == "" || $2 == g) && $NF ~ /^boot=[0-9a-f-]+$/ && !($NF in s) {s[$NF] = 1; n++} END {print n + 0}' $C/trials
}
aword() { # aword a|b: the word, one block, read back
	{ echo "$1$1$1$1" | dd bs=4 count=1; dd if=/dev/zero bs=4092 count=1; } >/var/run/kos-word.4k 2>/dev/null; s=$(sum </var/run/kos-word.4k)
	for try in 1 2 3; do
		[ "$(blocks $WORD 1 | sum)" != $s ] || { echo "the word reads $1$1$1$1"; return 0; }
		dd if=/var/run/kos-word.4k of=$DISK bs=4096 seek=$((S + WORD)) 2>/dev/null; fresh
	done
	[ "$(blocks $WORD 1 | sum)" = $s ]
}
box() {
	[ ${#SUM} = 64 ] && [ "$(sum <"$BOX/SUMS")" = "$SUM" ] || no "the box is not the one that was asked for"
	for f in gate-c.4k a.img a.size amazon.img word-b.4k gate.4k copy.4k choice-amazon.4k kos-sector kos_gate-amazon.ko kos_gate-ours.ko gate-slot.sh gate-c-slot.sh; do [ "$(sum <"$BOX/$f")" = "$(want $f)" ] || no "$f is damaged"; done
	na=$(($(stat -c %s "$BOX/a.img") / 4096)); [ $na -le $ROOM ] || no "our kernel is too big"
	chmod 755 $BOX/kos-sector; [ -x $BOX/kos-sector ] || no "$BOX/kos-sector is not a program here"
	fresh
}
proven() { # the box holds the very kernel that the record of the proof names
	[ ${#PROVEN} = 64 ] || no "name the sha256 of the proven kernel, from the record of its proof"
	[ "$(want a.uImage)" = "$PROVEN" ] && [ "$(part "$BOX/a.img" 0 "$(cat "$BOX/a.size")" | sum)" = "$PROVEN" ] || no "the box does not hold the proven kernel $PROVEN"
}
keep() { # what "passed", "settle" and "whole" need, onto partition 3
	for f in kos_gate-ours.ko kos_gate-amazon.ko gate-slot.sh gate-c-slot.sh; do
		[ "$(sum <$C/$f)" = "$(want $f)" ] || { cp $BOX/$f $C/$f.new && mv -f $C/$f.new $C/$f && fresh && [ "$(sum <$C/$f)" = "$(want $f)" ]; } || return 1
	done 2>/dev/null
}
at_c() { is $B 1184 amazon.img && is $WORD 1 word-b.4k; }	# Amazon's kernel whole in place B, and the default

grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "this is not a Paperwhite 1"
g=$(which)
case $STEP in
state)
	fresh; echo "gate: $g. the word: $(theword). place A: $(k=$(kernel $A); echo ${k:-nothing}). place B: $(amazon $B && echo "Amazon's" || { k=$(kernel $B); echo ${k:-nothing}; })"; exit 0 ;;
whole)
	[ ${#PROVEN} = 64 ] || no "name the sha256 of the proven kernel, from the record of its proof"
	fresh; gatec
	[ "$(theword)" = a ] || no "place A is not the default"
	[ "$(kernel $A)" = "$PROVEN" ] || no "place A does not hold the proven kernel"
	[ "$(kernel $B)" = "$PROVEN" ] || no "place B does not hold the proven kernel"
	echo "STAGE C: BOTH PLACES HOLD $PROVEN"; exit 0 ;;
passed)
	ours; [ "$g" = C ] || no "the gate of stage C is not in the slot"
	lock 100
	[ -e /run/kos/healthy ] && [ ! -e $D/tries ] || no "this start has not proved good yet: a real login, or the reader running for 300 s"
	load ours $C || no "the mark cannot be read"
	case $mark in
	*" none"|06[eE]40168*) unload; echo "nothing to do, the mark is $mark"; end 0 ;;
	*" trying")	# with Amazon's as the default the gate always leaves "failed" when it starts ours. So this start came by kexec, and says nothing about place A
		[ "$(theword)" != b ] || { unload; no "Amazon's kernel is the default and the mark is $mark: the gate did not start this kernel"; }
		to=clear then="00000000 none" ;;
	*" failed") to="word 06e40168" then="06e40168 other" ;;
	*) unload; no "the mark is $mark, that is not from this gate" ;;
	esac
	t=; [ ! -s $C/trial-open ] || t=$(cat $C/trial-open)
	[ -z "$t" ] || [ -e /run/kos/login-ok ] || { unload; no "a trial needs a real login"; }
	# before "settle" ours also starts without a trial, at every second restart of Amazon's system. That is a start out of place A as well
	[ -n "$t" ] || [ "$(theword)" != b ] || t="gate=$(head512 | sum) ours=$(padded $A)"
	if [ -n "$t" ]; then
		echo "PASSED $t $(date '+%F %T') boot=$(cat /proc/sys/kernel/random/boot_id)" >>$C/trials && sync && rm -f $C/trial-open || { unload; no "the record cannot be written"; }
	fi
	mark "$to" "$then"; r=$?; unload
	[ $r = 0 ] || { echo "the mark could not be changed, it reads $mark. The next start is the other place's"; end 4; }
	echo "done: passed, the mark is $mark" ; end 0 ;;
settle)
	ours; [ ${#PROVEN} = 64 ] || no "name the sha256 of the proven kernel, from the record of its proof"
	lock; power; fresh; gatec
	[ -e /run/kos/healthy ] && [ ! -e $D/tries ] || no "this start has not proved good yet"
	[ "$(kernel $A)" = "$PROVEN" ] || no "place A does not hold the proven kernel"
	size $A; blocks $A $(((n + 4095) / 4096)) | grep -qF -- "$(sed 's/.* \(#[0-9]\)/\1/' /proc/version)" || no "the kernel that runs is not the one in place A"
	o=$(padded $A); s=$(starts $o); c=$(starts $o "$(head512 | sum)")
	[ $s -ge $STARTS ] || no "only $s good starts of this kernel, $STARTS needed ($C/trials)"
	[ $c -ge 1 ] || no "no start of this kernel out of place A has passed ($C/trials)"
	load ours $C || no "the mark cannot be read"
	case "$(theword) $mark" in
	*" none"|b" 06"[eE]"40168"*) ;;
	*) unload; no "the mark is $mark: this start was not called good" ;;
	esac
	# the order matters (REVIEW-GATE3, S1): "kept" means the place that is not the default, so it has to go before the default changes
	mark clear "00000000 none"; r=$?; unload
	[ $r = 0 ] || { echo "the mark could not be cleared, it reads $mark. Nothing was written"; end 4; }
	aword a || { echo "the word does not read back"; end 4; }
	n=0; size $A; k=$(((n + 4095) / 4096))
	for try in 1 2 3 4; do
		[ "$(blocks $B $k | sum)" != $o ] || break
		[ $try != 4 ] || { echo "place B does not read back. Place A is whole and the default. Partition 1 must stay as it is, run this again"; end 4; }
		dd if=$DISK of=$DISK bs=4096 skip=$((S + A)) seek=$((S + B)) count=$k 2>/dev/null; fresh
	done
	[ "$(kernel $A)" = "$PROVEN" ] && [ "$(kernel $B)" = "$PROVEN" ] && [ "$(theword)" = a ] || { echo "not everything reads back, run this again"; end 4; }
	echo "done: settle, both places hold $PROVEN"; end 0 ;;
to-c|trial|to-b) ;;
*) no "unknown step" ;;
esac

lock; box
now=$(head512 | sum); new=$(want gate-c.512); old=$(want gate.512)
[ "$new" = $GATEC ] || no "this box has another gate of stage C than this program knows"
# BAD: the same step was here in this start, all its conditions held, and the first sector did not go in. Then nothing is worse than leaving it, so only the writes are left
! read -r x q z 2>/dev/null <$BAD || [ -z "$q" ] || { p=$q l=$z; }
case $now in
$new|$old) calm ;;
*) [ ! -e $BAD ] || [ "$x" != $STEP ] || { mend=1; echo "the first sector is not good, going on with it"; } ;;
esac
case $STEP in
to-c)
	proven
	if [ -z "$mend" ]; then
	amazons
	says job-a.txt "BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS" && grep -q "gate.4k $(want gate.4k)" $C/job-a.txt || no "no result that this Kindle's bootloader takes the first gate ($C/job-a.txt, from jobs/iram.sh)"
	says job-c.txt "MARK: HOLDS over: " && tail -n 1 $C/job-c.txt | grep -q 'HOLDS over: .*timeout' || no "no result that the mark holds over the restart that a hang makes ($C/job-c.txt, from jobs/mark.sh --with-timeout)"
	says chip.txt "chip: PASSED" || no "no result that the chip's watchdog ends a hang on this Kindle ($C/chip.txt)"
	s=$(starts "$(want a.img)" "$(want gate.4k)")
	[ $s -ge $STARTS ] || no "only $s good starts of this kernel behind the first gate, $STARTS needed ($C/trials)"
	case $now in
	$old)
		is 0 1184 whole-gate || no "Amazon's kernel behind the first gate is damaged. gate-slot.sh - - repair first"
		[ "$(blocks $CHOICE 1 | dd bs=4 count=1 2>/dev/null)" != ours ] || no "ours is the default. gate-slot.sh default-amazon first" ;;
	$new) [ "$(theword)" = b ] && amazon $B || no "the way to stage C is past this step already, or place B is damaged: $(theword)" ;;
	*) at_c && ! is 0 1184 amazon.img || no "neither the first gate nor the gate of stage C is in the slot" ;;	# at_c: only the sector is missing
	esac
	gone $C/trial-open $C/default-open || no "partition 3 cannot be written"
	keep || no "no room for the modules and the two scripts on partition 3"
	fi
	put amazon.img $B 1184 && put word-b.4k $WORD 1 || end 4
	at_c || { echo "place B or the word does not read back, the first gate stays"; end 4; }
	first gate-c.4k gate-c.512 gate.4k gate.512 || end 4
	put a.img $A $na || end 4
	at_c && is $A $na a.img || { echo "not everything reads back, run this again"; end 4; } ;;
trial)
	amazons; proven
	[ "$now" = "$new" ] && at_c && is $A $na a.img || no "to-c first, all of it"
	says chip.txt "chip: PASSED" || no "no result that the chip's watchdog ends a hang on this Kindle ($C/chip.txt)"
	[ -e $D/boot/enabled ] || no "swyr is switched off, the trial would start Amazon's system"
	grep -q ' /mnt/us ' /proc/mounts || no "the books drive is not mounted, so nobody can say whether a file RESCUE is on it"
	[ ! -e /mnt/us/kindle-os/kindle-os.img.sha256 ] || no "kindle-os.img.sha256 is still on the drive, the second lock on Amazon's partition 1 is open"
	keep || no "no room for the modules and the two scripts on partition 3"
	load amazon $BOX || no "the mark cannot be read"
	case $mark in *" none"|*" trying"|*" failed") ;; *) unload; no "the mark is $mark, that is not from a gate that starts Amazon's" ;; esac
	: >$D/boot/trial
	set -- $D/trust-boot $D/tries $D/unheard /mnt/us/BOOT_STOCK
	for f in /mnt/us/*; do case ${f##*/} in [Rr][Ee][Ss][Cc][Uu][Ee]|[Rr][Ee][Ss][Cc][Uu][Ee].[Tt][Xx][Tt]) set -- "$@" "$f" ;; esac; done
	gone "$@" && [ -e $D/boot/trial ] || { unload; no "what would hold the trial could not be taken away: $*"; }
	echo "gate=$new ours=$(want a.img)" >$C/trial-open
	: >$TRIAL
	mark once "06200168 once" || { was=$mark; mark clear "00000000 none"; unload; rm -f $C/trial-open; echo "the register did not take the mark: $was"; end 4; }
	unload; echo "done: trial, our kernel starts now, out of place A"
	sync; reboot; sleep 120; reboot -n -f; sleep 60		# an ordered restart, never wdog_rst: see gate-slot.sh
	load amazon $BOX && mark clear "00000000 none" && unload; rm -f $C/trial-open; echo "NO RESTART HAPPENED, the mark is away again"; end 4 ;;
to-b)
	who=ours; is_b=; ! at_c || is_b=1
	if [ -n "$mend" ]; then [ "$(uname -r)" = 2.6.31-rt11-kos ] || who=amazon
	elif [ "$(uname -r)" = 2.6.31-rt11-lab126 ]; then	# cut off after the word: Amazon's system is what starts now, and it goes on here
		amazons; who=amazon; [ -n "$is_b" ] || [ "$now" = "$old" ] || no "Amazon's kernel is not the default"
	else
		ours; power
		[ "$(cut -c1-6 /etc/rescue-version 2>/dev/null)" = rescue ] || no "only in rescue, right after Amazon's system was put back on partition 1"
		[ ${#PROVEN} = 64 ] || no "name the sha256 of the saved partition 1 of Amazon's system"
		[ $D = /p3/kindle-os ] && grep -q "^${DISK}p3 /p3 " /proc/mounts || no "partition 3 is not mounted, so nobody can say whose partition 1 is"
		[ ! -e $D/system-is-swyr ] || no "partition 3 says that partition 1 is swyr's. Amazon's system goes back first"
		x=$(dd if=${DISK}p1 bs=8 skip=135 count=8 2>/dev/null | hexdump -v -e '64/1 "%02x"')	# bytes 1080 to 1143: 53ef first, the number of the file system at 48
		case "$x" in 53ef*) ;; *) no "there is no file system on partition 1" ;; esac
		case "$x" in *6b6f732d707741318000000000000001) no "partition 1 is swyr's. With Amazon's kernel as the default nothing would start" ;; esac
	fi
	tail7() { dd if=$DISK bs=512 skip=$((S * 8 + 1)) count=7 2>/dev/null | sum; }
	case $now in
	$new) ;;
	$old) echo "the first gate is there already"; end 0 ;;
	*) [ -n "$mend" ] || { at_c && is 1 1183 rest-amazon && [ "$(tail7)" = "$(want tail.7)" ] && is $AFIRST 1 copy.4k && is $CHOICE 1 choice-amazon.4k; } || no "the gate of stage C is not in the slot" ;;	# all but the sector
	esac
	if [ $who = ours ]; then
		if [ -z "$mend" ]; then	# in Amazon's system that system itself is the proof. Here every byte of it is compared: its kernel feeds the watchdog also when the system behind it does not start
			fresh; x=$(dd if=${DISK}p1 bs=4096 count=$PART1 2>/dev/null | sum)
			[ "$x" = "$PROVEN" ] || no "partition 1 is not the saved system of Amazon's: $x"
			[ ! -s $HOLD ] || grep -q "^The kernel slot is being written" $HOLD || no "another write is not finished: $(cat $HOLD)"
		fi
		held=1; echo "The kernel slot is being written. Do not switch off or restart." >$HOLD; [ -n "$mend" ] || [ -s $HOLD ] || no "$HOLD cannot be written, rescue could restart in the middle"
	fi
	[ -n "$mend" ] || load $who $BOX || no "the mark cannot be read"
	put amazon.img $B 1184 || { [ ! -e $M ] || unload; end 4; }
	if [ -e $M ]; then mark clear "00000000 none"; r=$?; unload; [ $r = 0 ] || { echo "the mark could not be cleared, it reads $mark"; end 4; }; fi
	put word-b.4k $WORD 1 || end 4
	at_c || { echo "place B or the word does not read back, ours stays the default"; end 4; }
	# the first gate wants Amazon's bytes 512 to 4095 behind it. to-c never touched them. If they are gone after all, these seven sectors are written, not the first
	if [ "$(tail7)" != "$(want tail.7)" ]; then
		dd if="$BOX/gate.4k" of=$DISK bs=512 skip=1 seek=$((S * 8 + 1)) count=7 2>/dev/null; fresh
		[ "$(tail7)" = "$(want tail.7)" ] || { echo "the bytes behind the first sector do not read back"; end 4; }
	fi
	for try in 1 2 3; do ! is 1 1183 rest-amazon || break; dd if="$BOX/amazon.img" of=$DISK bs=4096 skip=1 seek=$((S + 1)) 2>/dev/null; fresh; done
	is 1 1183 rest-amazon || { echo "Amazon's kernel does not read back in its first place"; end 4; }
	put copy.4k $AFIRST 1 && put choice-amazon.4k $CHOICE 1 || end 4
	first gate.4k gate.512 gate-c.4k gate-c.512 || end 4
	is 0 1184 whole-gate || { echo "Amazon's kernel does not read back behind the first gate"; end 4; }
	[ $who != ours ] || rm -f $HOLD
	gone $C/trial-open $C/default-open || : ;;
esac
echo "done: $STEP"
end 0
