#!/bin/sh
# One step of the gate's way into or out of the main kernel slot, on the Kindle, under Amazon's system (GATE.txt, THE WRITER).
# usage: gate-slot.sh BOX SUM STEP     BOX: the folder slot.py made. SUM: the sha256 of its SUMS, as slot.py said it on the Mac
#   state           only looks
#   prepare         our kernel, the copy of Amazon's first sector and the word "amzn" into the rest of the slot. Amazon's kernel starts as before
#   switch          the gate into the first sector. Amazon's kernel stays the default
#   trial           one start of our kernel, now: does all the trial rules, writes the mark "once" and restarts
#   default-ours    the word "ours".     default-amazon  the word "amzn"
#   remove          Amazon's first sector back, from the box
#        gate-slot.sh - - remove     the same without a box, from the copy in the slot
#        gate-slot.sh - - clear      the mark and the open trial away, under Amazon's kernel, after a trial that failed
#        gate-slot.sh - - passed     under OUR kernel, when a start proved good: writes the record of this start and takes the mark away. Called again in the same start it changes nothing
#        gate-slot.sh - - repair FILE   under either kernel: Amazon's kernel behind the gate is damaged. FILE: a whole copy of it. The gate itself is never written
#        gate-slot.sh - - starts     how many different starts have passed, for each gate and kernel. Only looks
# Code 0: done and read back. 3: refused, nothing written. 4: not done, Amazon's kernel starts as before. 5: THE FIRST SECTOR IS NOT GOOD, do not restart.
# It is not to be run from a login directly: whoever calls it starts it with setsid and writes its words to a file. Its conditions it looks at itself:
#   switch, trial, remove   power from the cable, battery 50 %, 300 s after the start, Amazon's system kept awake
#   prepare, switch         $C/job-b.txt, the result of jobs/rest.sh. The first prepare compares the slot itself with its sum.   switch: job-a.txt as well, from jobs/iram.sh, made with this very gate
#   trial                   $C/job-c.txt, from jobs/mark.sh, and chip.txt, the words of kexec-boot --chip-result
#   default-ours            job-c.txt with the restart by the chip's time (--with-timeout), and trials, which "passed" writes: $GOOD different starts with this gate and this kernel
#   repair                  power from the cable, or battery 50 %
# A result that names another Kindle (its line "KINDLE", jobs/common.sh) is refused. One without that line is taken, and that is said.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
trap '' HUP PIPE TERM INT
DISK=/dev/mmcblk0
S=65			# the slot, in blocks of 4096. Inside it:
AFIRST=1184 CHOICE=1264 OURS=1280
P=/proc/sys/kernel
BOX=$1; SUM=$2; STEP=$3; p=; own=
D=/var/local/kindle-os; C=$D/gate	# partition 3: the switch of swyr's starts, and the results that the steps ask for
BEGUN=$C/prepare-begun			# the sum of job B, once the rest was compared with it and before the first write into it
LOCK=/var/run/kos-slot			# the same as write-slot.sh: one writer at a time
BAD=/var/run/kos-gate-bad		# there while the first sector is being written, and after that if it is not good
GOOD=3					# trials before ours may be the default
TRIAL=/var/run/kos-gate-trial		# kos_gate.ko takes "once" only while this file is there
M=/proc/kos-gate

end() { [ -z "$own" ] || { rm -f $LOCK/pid; rmdir $LOCK; }; exit $1; }
no() { echo "REFUSED: $*"; end 3; }
sum() { sha256sum | cut -d' ' -f1; }
want() { awk -v n="$1" '$2 == n {print $1; exit}' "$BOX/SUMS"; }
blocks() { dd if=$DISK bs=4096 skip=$((S + $1)) count=$2 2>/dev/null; }
is() { [ "$(blocks $1 $2 | sum)" = "$(want $3)" ]; }	# is BLOCK COUNT NAME: do these blocks read as NAME?
fresh() { sync; echo 3 >/proc/sys/vm/drop_caches; }
put() { # put FILE BLOCK COUNT: three tries, each read back from the chip
	for try in 1 2 3; do
		dd if="$BOX/$1" of=$DISK bs=4096 seek=$((S + $2)) 2>/dev/null
		fresh
		is $2 $3 $1 && { echo "written and read back: $1, $3 blocks at $2"; return 0; }
		echo "try $try: $1 does not read back"
	done
	return 1
}
sector() { # sector FILE: the first 512 bytes of the first block, and only these, in one request
	k=$BOX/kos-sector; [ -f $k ] || k=${0%/*}/kos-sector; [ -x $k ] || return 1
	for try in 1 2 3; do
		$k $DISK $((S * 8)) <"$BOX/$1"
		fresh
		is 0 1 $1 && { echo "written and read back: $1, one sector of 512 at 0"; return 0; }
		echo "try $try: $1 does not read back"
	done
	return 1
}
first() { # first FILE WHOLE [block]: the first sector, "block": if that does not do, the 4096 bytes. Then the 1184 blocks must then read as WHOLE. A crash must not restart the Kindle in here
	[ -n "$p" ] || { p=$(cat $P/panic); l=$(cat $P/softlockup_panic 2>/dev/null); }
	echo 0 >$P/panic; [ -z "$l" ] || echo 0 >$P/softlockup_panic
	: >$BAD
	{ sector $1 || { [ -n "$3" ] && put $1 0 1; }; } && is 0 1184 $2; r=$?
	[ $r != 0 ] || good
	return $r
}
good() { rm -f $BAD; [ -n "$p" ] || return 0; echo "$p" >$P/panic; [ -z "$l" ] || echo "$l" >$P/softlockup_panic; }
back() { # nothing is written when the block never changed: a write that is cut off would tear a good one
	fresh; ! { is 0 1 amazon.4k && is 0 1184 whole-amazon; } || { good; echo "Amazon's first block reads as it should, nothing to put back"; return 0; }
	echo "putting Amazon's first sector back"; first amazon.4k whole-amazon block || { echo "THE FIRST SECTOR IS NOT GOOD. DO NOT RESTART. Run remove again."; end 5; }; }
lock() { # lock [N]: wait N times 0.2 s for another one that is at work
	i=${1:-0}
	until mkdir $LOCK 2>/dev/null; do
		q=$(cat $LOCK/pid 2>/dev/null)
		[ "$q" != $PPID ] || return 0		# write-slot.sh has it and has called this
		[ -z "$q" ] || kill -0 "$q" 2>/dev/null || break
		[ $i -gt 0 ] || no "another write is going on (process ${q:-?})"
		i=$((i - 1)); usleep 200000
	done
	echo $$ >$LOCK/pid; usleep 300000		# two that take over from a dead one: the later has it
	[ "$(cat $LOCK/pid)" = $$ ] || no "another write is going on"
	own=1
}
power() {
	[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] && return 0
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 2>/dev/null); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "no power from the cable, and the battery at ${c:-?} %, 50 needed"
}
ready() { # the same as write-slot.sh asks
	[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || no "no power from the cable"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 2>/dev/null); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
	[ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || no "Amazon's system is up for less than 5 minutes, wait"
	grep -q 'code 0$' /var/run/kindle-owner-awake 2>/dev/null || no "nothing keeps Amazon's system awake in this start"
}
says() { # says FILE TEXT: is that the last line of this result, and is it this Kindle's?
	k=$(sed -n 's/^KINDLE: id=\([0-9a-f]*\) .*/\1/p' $C/$1 2>/dev/null | tail -n 1)
	[ -n "$k" ] || [ ! -s $C/$1 ] || echo "note: $1 does not say which Kindle it is from"
	[ -z "$k" ] || [ "$k" = "$(sha256sum </proc/board_id | cut -c1-12)" ] || no "$C/$1 is from another Kindle ($k)"
	tail -n 1 $C/$1 2>/dev/null | grep -qF -- "$2"
}
unused() { says job-b.txt "REST: UNUSED" || no "no result that the rest of the slot is unused ($C/job-b.txt, from jobs/rest.sh)"; }
same_rest() { # does the rest of the slot still read as job B read it? BEGUN: this was so when our own first write into it began
	seen=$(sed -n 's/^sha256 \([0-9a-f]\{64\}\), 9830400 bytes.*/\1/p' $C/job-b.txt | tail -n 1)
	[ ${#seen} = 64 ] || no "no sum of the rest of the slot in $C/job-b.txt"
	[ "$(cat $BEGUN 2>/dev/null)" != "$seen" ] || return 0
	fresh; [ "$(blocks $AFIRST 2400 | sum)" = "$seen" ] || no "the rest of the slot is not what job B read. Somebody may use it: nothing was written"
	echo "$seen" >$BEGUN.new && mv -f $BEGUN.new $BEGUN && fresh && [ "$(cat $BEGUN)" = "$seen" ] || no "no room for a note on partition 3"
}
holds() { says job-c.txt "MARK: HOLDS over: " || no "no result that the mark holds over a restart ($C/job-c.txt, from jobs/mark.sh)"; }
load() { # load WHOSE FOLDER
	[ -e $M ] || insmod $2/kos_gate-$1.ko || return 1
	mark=$(cat $M); [ -n "$mark" ]
}
unload() { rm -f $TRIAL; rmmod kos_gate; }
clear() { echo clear >$M; [ "$(cat $M)" = "00000000 none" ]; }
passes() { # how many different starts passed, each named by the kernel's own number of the start: passes GATE OURS
	[ -s $C/trials ] || { echo 0; return; }
	awk -v g="gate=$1" -v o="ours=$2" '$1 == "PASSED" && $2 == g && $3 == o && $NF ~ /^boot=[0-9a-f-]+$/ && !($NF in s) {s[$NF] = 1; n++} END {print n + 0}' $C/trials
}
gone() { for f in "$@"; do rm -f "$f"; done; fresh; for f in "$@"; do [ ! -e "$f" ] || return 1; done; }

record() { # record FILE: a line for this start, once. install-b.sh and default-ours count them
	b=boot=$(cat /proc/sys/kernel/random/boot_id); l="PASSED $(cat $C/$1)"
	grep -F "$l " $C/trials 2>/dev/null | grep -qF "$b" || { echo "$l $(date '+%F %T') $b" >>$C/trials && sync; }
}

grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "this is not a Paperwhite 1"
if [ "$BOX $STEP" = "- passed" ]; then	# kos-health calls it, never stage.sh, rescue or init. swyr has partition 3 at /data
	C=/data/gate
	# the gate of stage C has a rule of its own
	[ "$(dd if=$DISK bs=16 skip=$((S * 256 + 2)) count=1 2>/dev/null | dd bs=11 count=1 2>/dev/null)" != "swyr gate C" ] || exec /bin/sh $C/gate-c-slot.sh - - passed
	[ "$(uname -r)" = 2.6.31-rt11-kos ] || no "only under our kernel"
	[ -e /run/kos/healthy ] && [ ! -e /data/tries ] || no "this start has not proved good yet: a real login, or the reader running for 300 s"
	lock 100	# kos-health and install-b.sh may both call: one after the other
	load ours $C || no "the mark cannot be read"
	case $mark in
	*" none") unload; echo "there is no mark"; end 0 ;;
	*" trying") ;;
	*) unload; no "the mark is $mark, not trying" ;;
	esac
	if [ -s $C/trial-open ]; then
		[ -e /run/kos/login-ok ] || { unload; no "a trial needs a real login"; }
		record trial-open && rm -f $C/trial-open || { unload; no "the record cannot be written"; }
	elif [ -s $C/default-open ]; then	# ours is the default: an ordinary start that proved good. Stage C asks for ten (gate-c-slot.sh)
		record default-open || { unload; no "the record cannot be written"; }
	fi
	clear; r=$?; unload
	[ $r = 0 ] || { echo "the mark could not be cleared, the next start is Amazon's kernel"; end 4; }
	echo "done: passed"; end 0
fi
if [ "$BOX $SUM $STEP" = "- - starts" ]; then
	[ -d $C ] || C=/data/gate
	awk '$1 == "PASSED" && $NF ~ /^boot=[0-9a-f-]+$/ && !(($2 $3 $NF) in s) {s[$2 $3 $NF] = 1; n[$2 " " $3]++} END {for (k in n) print n[k], k}' $C/trials 2>/dev/null; exit 0
fi
if [ "$BOX $SUM $STEP" = "- - repair" ]; then	# the gate stays valid at every moment, and ours starts meanwhile. Nothing here writes the first 4096 bytes (REVIEW-B2, F3)
	md5() { md5sum | cut -d' ' -f1; }; AMAZON=898a5d0d2c0903643b1149c1f134be89
	lock
	[ "$(dd if=$DISK bs=16 skip=$((S * 256 + 2)) count=1 2>/dev/null | dd bs=11 count=1 2>/dev/null)" = "swyr gate 1" ] || no "the first gate is not in the slot"
	[ -s "$4" ] && [ "$(dd if="$4" bs=4096 count=1184 2>/dev/null | md5)" = $AMAZON ] || no "$4 is not a whole copy of Amazon's kernel"
	t=$(dd if="$4" bs=512 skip=1 count=7 2>/dev/null | md5); b=$(dd if="$4" bs=4096 skip=1 count=1183 2>/dev/null | md5); h=$(dd if="$4" bs=512 count=1 2>/dev/null | md5)
	tail7() { [ "$(dd if=$DISK bs=512 skip=$((S * 8 + 1)) count=7 2>/dev/null | md5)" = $t ]; }
	body() { [ "$(blocks 1 1183 | md5)" = $b ]; }
	copy() { [ "$(dd if=$DISK bs=512 skip=$(((S + AFIRST) * 8)) count=1 2>/dev/null | md5)" = $h ]; }
	bad=; for look in 1 2; do fresh; if tail7 && body && copy; then echo "look $look: Amazon's kernel behind the gate is whole, nothing to repair"; end 0; fi; done
	tail7 || { echo "the 3584 bytes behind the gate's sector are damaged, and they cannot be written without the gate. gate-slot.sh BOX SUM remove is the way for that"; end 4; }
	power
	for try in 1 2 3; do
		body || dd if="$4" of=$DISK bs=4096 skip=1 seek=$((S + 1)) count=1183 2>/dev/null
		copy || { dd if="$4" bs=512 count=1; dd if=/dev/zero bs=512 count=7; } 2>/dev/null | dd of=$DISK bs=4096 seek=$((S + AFIRST)) 2>/dev/null
		fresh; if tail7 && body && copy; then echo "done: repair, Amazon's kernel behind the gate reads back whole"; end 0; fi
		echo "try $try: it does not read back"
	done
	echo "Amazon's kernel behind the gate is still damaged. The gate goes on starting ours"; end 4
fi
[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || no "only under Amazon's kernel"
[ "$STEP" = state ] || lock
if [ "$BOX $STEP" = "- clear" ]; then
	load amazon $C || no "the mark cannot be read"
	echo "the mark was: $mark"; clear; r=$?; unload
	[ $r = 0 ] || { echo "it could not be cleared"; end 4; }
	gone $C/trial-open || { echo "the open trial could not be taken away: $C/trial-open"; end 4; }	# or a later "passed" would take another start for this trial
	echo "done: clear"; end 0
fi
[ "$STEP" != remove ] || [ -e $BAD ] || ready	# with a bad first sector nothing is worse than leaving it
if [ "$BOX $STEP" = "- remove" ]; then		# makes itself a box of the one block it needs
	BOX=/var/run/kos-gate-box; mkdir -p $BOX
	{ dd if=$DISK bs=512 skip=$(((S + AFIRST) * 8)) count=1; dd if=$DISK bs=512 skip=$((S * 8 + 1)) count=7; } >$BOX/amazon.4k 2>/dev/null
	[ "$({ cat $BOX/amazon.4k; blocks 1 1183; } | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] || no "the copy in the slot and what lies behind the gate are not Amazon's kernel"
	{ echo "$(sum <$BOX/amazon.4k)  amazon.4k"; echo "$({ cat $BOX/amazon.4k; blocks 1 1183; } | sum)  whole-amazon"; } >$BOX/SUMS
	back; echo "done: remove"; end 0
fi
[ ${#SUM} = 64 ] && [ "$(sum <"$BOX/SUMS")" = "$SUM" ] || no "the box is not the one that was asked for"
for f in gate.4k amazon.4k copy.4k choice-amazon.4k choice-ours.4k ours.img kos-sector kos_gate-amazon.ko kos_gate-ours.ko; do [ "$(sum <"$BOX/$f")" = "$(want $f)" ] || no "$f is damaged"; done
n=$(($(stat -c %s "$BOX/ours.img") / 4096))
[ $((OURS + n)) -le 3584 ] || no "our kernel is too big"
echo 3 >/proc/sys/vm/drop_caches
now=other; is 0 1184 whole-amazon && now=amazon; is 0 1184 whole-gate && now=gate
word=amazon; [ "$(dd if=$DISK bs=4 skip=$(((S + CHOICE) * 1024)) count=1 2>/dev/null)" != ours ] || word=ours
rest=no; is $AFIRST 1 copy.4k && is $OURS $n ours.img && rest=whole
echo "the slot starts with: $now. The word: $word. Our kernel and the copy: $rest"

case $STEP in
state) ;;
prepare)
	[ $now != other ] || no "Amazon's kernel in the slot is not whole, or not behind this gate"
	[ $now != gate ] || [ $word = amazon ] || no "ours is the default. default-amazon first"
	[ $now = gate ] || { unused; same_rest; }
	rm -f $C/trial-open $C/default-open
	put choice-amazon.4k $CHOICE 1 && put copy.4k $AFIRST 1 && put ours.img $OURS $n || end 4 ;;
switch)
	[ $now != gate ] || { echo "the gate is there already"; end 0; }
	ready; unused
	says job-a.txt "BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS" && grep -q "gate.4k $(want gate.4k)" $C/job-a.txt || no "no result that this Kindle's bootloader takes this gate ($C/job-a.txt, from jobs/iram.sh)"
	grep -q '^REGISTER: 00000000 ' $C/job-a.txt || no "the register of the mark was not empty when job A read it"
	chmod 755 $BOX/kos-sector; [ -x $BOX/kos-sector ] || no "$BOX/kos-sector is not a program here"
	[ $now = amazon ] && [ $word = amazon ] && [ $rest = whole ] && is $CHOICE 1 choice-amazon.4k || no "prepare first"
	first gate.4k whole-gate || { back; end 4; } ;;
trial)
	[ $now = gate ] && [ $word = amazon ] && [ $rest = whole ] || no "prepare and switch first, and Amazon's kernel must be the default"
	ready; holds
	says chip.txt "chip: PASSED" || no "no result that the chip's watchdog ends a hang on this Kindle ($C/chip.txt, from kexec-boot --chip-result)"
	[ -e $D/boot/enabled ] || no "swyr is switched off, the trial would start Amazon's system"
	grep -q ' /mnt/us ' /proc/mounts || no "the books drive is not mounted, so nobody can say whether a file RESCUE is on it"
	[ ! -e /mnt/us/kindle-os/kindle-os.img.sha256 ] || no "kindle-os.img.sha256 is still on the drive, the second lock on Amazon's partition 1 is open"
	{ mkdir -p $C && cp $BOX/kos_gate-ours.ko $BOX/kos_gate-amazon.ko $C/ && cp $0 $C/gate-slot.sh.new && mv -f $C/gate-slot.sh.new $C/gate-slot.sh; } || no "no room for the modules on partition 3"
	load amazon $BOX || no "the mark cannot be read"
	case $mark in *" none"|*" failed"|*" damaged") ;; *) unload; no "the mark is $mark, that is not from the gate" ;; esac
	: >$D/boot/trial	# one start that does not prove good is enough for the way back
	set -- $C/default-open $D/trust-boot $D/tries $D/unheard /mnt/us/BOOT_STOCK
	for f in /mnt/us/*; do case ${f##*/} in [Rr][Ee][Ss][Cc][Uu][Ee]|[Rr][Ee][Ss][Cc][Uu][Ee].[Tt][Xx][Tt]) set -- "$@" "$f" ;; esac; done
	gone "$@" && [ -e $D/boot/trial ] || { unload; no "what would hold the trial could not be taken away: $*"; }
	echo "gate=$(want gate.4k) ours=$(want ours.img)" >$C/trial-open
	: >$TRIAL; echo once >$M; mark=$(cat $M)
	case $mark in *" once") ;; *) clear; unload; rm -f $C/trial-open; echo "the register did not take the mark: $mark"; end 4 ;; esac
	unload; echo "done: trial, our kernel starts now"
	# An ordered restart goes through the power chip and so clears the watchdog's bit 3, which a running kernel has set. wdog_rst does not: never here
	sync; reboot; sleep 120; reboot -n -f; sleep 60
	load amazon $BOX && clear && unload; rm -f $C/trial-open; echo "NO RESTART HAPPENED, the mark is away again"; end 4 ;;
default-ours)
	[ $now = gate ] && [ $rest = whole ] || no "the gate and our kernel must be whole"
	holds; tail -n 1 $C/job-c.txt | grep -q 'HOLDS over: .*timeout' || no "job C has not tried the restart that a hang makes (jobs/mark.sh --with-timeout)"
	n=$(passes "$(want gate.4k)" "$(want ours.img)"); [ $n -ge $GOOD ] || no "only $n different starts of this kernel behind this gate have passed, $GOOD needed ($C/trials)"
	gone $C/trial-open; echo "gate=$(want gate.4k) ours=$(want ours.img)" >$C/default-open && sync || no "no room for a note on partition 3"
	put choice-ours.4k $CHOICE 1 || { rm -f $C/default-open; put choice-amazon.4k $CHOICE 1; end 4; } ;;
default-amazon) [ $now = gate ] || no "the first gate is not in the slot"; put choice-amazon.4k $CHOICE 1 || end 4; rm -f $C/default-open ;;
remove)
	[ $now != amazon ] || { echo "there is no gate"; rm -f $BAD; end 0; }
	is 1 1183 rest-amazon || no "Amazon's kernel behind the gate is damaged. Write the whole of it: restore-kernel.sh"
	back ;;
*) no "unknown step" ;;
esac
echo "done: $STEP"
end 0
