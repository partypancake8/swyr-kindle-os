#!/bin/bash
# In a throwaway container (gate-c.sh starts it): gate/gate-c-slot.sh, unchanged, on a storage chip that is a file: to stage C, a trial, "passed", "settle", and back, cut off
# after every write and in the middle of them. Under Amazon's kernel with Amazon's own shell and programs, under ours with the busybox of rescue, which is swyr's too.
# Every slot that comes out is kept for gate-c.py: /o/list has a line "SUM MARK WHAT-IT-MAY-START LABEL", /o/slots/SUM the slot itself.
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
SUM=$1 PROVEN=$2; R=/w; mkdir -p $R; tar xf /stock-rootfs.tar -C $R 2>/dev/null; cp "$(command -v qemu-arm-static)" $R/usr/bin/; cd $R || exit 1
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
X=sys/devices; mkdir -p proc/sys/kernel/random proc/sys/vm t box var/run $X/platform/aplite_charger.0 $X/system/yoshi_battery/yoshi_battery0 mnt/us/kindle-os run/kos usr/local/bin etc
[ -c dev/null ] || mknod -m 666 dev/null c 1 3; [ -c dev/zero ] || mknod -m 666 dev/zero c 1 5
printf 'Hardware\t: Freescale MX50 YOSHIME Board\n' >proc/cpuinfo; echo 00A1 >proc/board_id; ID=$(sha256sum <proc/board_id | cut -c1-12); cp /gate-c-slot.sh /gate-slot.sh t/
grep -aoE -m1 'Linux version 2\.6\.31-rt11-kos .*' /new | head -1 >proc/version
D=dev/mmcblk0; AT=266240; SLOT=14680064
fail=0; ok() { echo "ok    writer C: $*"; }; bad() { echo "FAIL  writer C: $*"; fail=1; }
cp bin/busybox t/busybox; LC_ALL=C sed -i 's/\x00dd\x00/\x00dc\x00/; s/\x00cat\x00/\x00cax\x00/' bin/busybox
mkdir t/ours; cp /rescue-busybox t/ours/busybox; chmod 755 t/ours/busybox; for a in $(qemu-arm-static t/ours/busybox --list); do [ $a = busybox ] || ln -s /t/ours/busybox t/$a.link; done
LC_ALL=C sed -i 's/\x00dd\x00/\x00dc\x00/; s/\x00cat\x00/\x00cax\x00/' t/ours/busybox
f() { rm -f bin/$1 sbin/$1 usr/bin/$1 usr/sbin/$1; printf '#!/t/sh\n%s\n' "$2" >bin/$1; chmod 755 bin/$1; cp bin/$1 t/$1.fake; }
ln -s busybox t/sh
# the power goes: the script ends, whatever it is in
printf '#!/t/sh\nkill -9 $(/t/busybox cat /var/run/kos-slot/pid)\n' >t/off; chmod 755 t/off
f cat '[ "$*" = /proc/kos-gate ] || exec /t/busybox cat "$@"
read -r a b </proc/kos-gate; o=$(/t/busybox cat /t/lpgr); n=$o; set=
case $a in once) [ ! -e /var/run/kos-gate-trial ] || n=06200168; set=1 ;; clear) n=00000000; set=1 ;; word) n=$b; set=1 ;; esac
[ ! -e /t/stuck ] || n=$o; echo $n >/t/lpgr
case $n in 00000000) w=none ;; 06200168) w=once ;; 06240168) w=trying ;; 06280168) w=failed ;; 062c0168) w=damaged ;; *) w=other ;; esac; echo "$n $w" >/proc/kos-gate
[ -z "$set" ] || { echo "mark $n" >>/t/writes; [ "$(/t/busybox cat /t/cut)" != mark ] || /t/off; }
echo "$n $w"'
f insmod 'case $(/t/busybox uname -r):$1 in *lab126:*/kos_gate-amazon.ko|*-kos:*/kos_gate-ours.ko) [ -s $1 ] && echo x >/proc/kos-gate ;; *) exit 1 ;; esac'
f rmmod '[ "$1" = kos_gate ] && rm /proc/kos-gate'
f reboot 'echo "reboot $* mark $(/t/busybox cat /t/lpgr)" >>/t/reboots; /t/off'
f dd 'case "$*" in *of=/dev/mmcblk0*) ;; *) exec /t/busybox dd "$@" ;; esac
n=$(($(/t/busybox cat /t/n) + 1)); echo $n >/t/n; o=; for a in "$@"; do case $a in seek=*) s=${a#seek=} ;; if=*) i=${a#if=} ;; esac; case $a in of=*) ;; *) o="$o $a" ;; esac; done
w() { /t/busybox dd "$@" 1<>/dev/mmcblk0 2>/dev/null; }	# a file would be cut off behind the write, a disk is not
echo "write $n: ${i##*/} at $((s - 65))" >>/t/writes; [ ! -d /p3/kindle-os ] || [ -s /run/hold ] || echo "write $n" >>/t/nohold
case " $(/t/busybox cat /t/lost) " in *" $n "*) exit 0 ;; esac
if [ "$(/t/busybox cat /t/cut)" = $n ]; then k=$(/t/busybox cat /t/blocks); w $o ${k:+count=$k}; /t/off; exit; fi
w $o'
cp /o/box/kos-sector t/kos-sector.real; chmod 755 t/kos-sector.real
cat >t/kos-sector <<'IN'
#!/t/sh
/t/busybox cat >/t/sector.in
n=$(($(/t/busybox cat /t/n) + 1)); echo $n >/t/n
echo "write $n: sector at $2, panic $(/t/busybox cat /proc/sys/kernel/panic)" >>/t/writes; [ ! -d /p3/kindle-os ] || [ -s /run/hold ] || echo "write $n, the sector" >>/t/nohold
case " $(/t/busybox cat /t/lost) " in *" $n "*) exit 0 ;; esac
case " $(/t/busybox cat /t/torn) " in *" $n "*) /t/busybox dd if=/t/sector.in bs=1 count=200 seek=$(($2 * 512)) 1<>/dev/mmcblk0 2>/dev/null; exit 0 ;; esac
/t/kos-sector.real "$@" </t/sector.in; r=$?
[ "$(/t/busybox cat /t/cut)" != "$n" ] || /t/off
exit $r
IN
chmod 755 t/kos-sector
mkdir /box.test; cp /o/box/* /box.test/; cp t/kos-sector /box.test/; rm /box.test/SUMS
while read -r a b; do [ $b != kos-sector ] || a=$(sha256sum <t/kos-sector | cut -d' ' -f1); echo "$a  $b"; done </o/box/SUMS >/box.test/SUMS; SUM=$(sha256sum </box.test/SUMS | cut -d' ' -f1)
want() { awk -v n="$1" '$2 == n {print $1}' /box.test/SUMS; }
where() { # where amazon|swyr|rescue: which system runs. Partition 3 moves with it
	for d in var/local/kindle-os data p3/kindle-os; do [ ! -d $d/gate ] || mv $d /p3.now; done
	rm -f run/kos/boot.env etc/rescue-version usr/local/bin/*
	case $1 in
	amazon) export QEMU_UNAME=2.6.31-rt11-lab126; SH=/bin/sh; mkdir -p var/local; mv /p3.now var/local/kindle-os ;;
	*)	export QEMU_UNAME=2.6.31-rt11-kos; SH="/t/ours/busybox sh"; for z in t/*.link; do a=${z#t/}; cp -P $z usr/local/bin/${a%.link}; done
		for z in t/*.fake; do a=${z#t/}; rm -f usr/local/bin/${a%.fake}; cp $z usr/local/bin/${a%.fake}; done
		if [ $1 = swyr ]; then rm -rf data; mv /p3.now data; echo KOS_STAGE=B >run/kos/boot.env; else mkdir -p p3; mv /p3.now p3/kindle-os; echo "rescue 7" >etc/rescue-version; fi ;;
	esac
	G=$(ls -d var/local/kindle-os/gate data/gate p3/kindle-os/gate 2>/dev/null | head -1); C=${G%/gate}
}
mkdir -p var/local/kindle-os/gate var/local/kindle-os/boot; where amazon
boot() { cat /proc/sys/kernel/random/uuid >proc/sys/kernel/random/boot_id; rm -f run/kos/healthy run/kos/login-ok run/hold var/run/kos-gate-bad proc/kos-gate var/run/kos-gate-trial var/run/kos-slot/pid; rmdir var/run/kos-slot 2>/dev/null; }	# a restart, for what lies in memory
trials() { : >$G/trials; for i in $(seq $1); do echo "PASSED gate=$(want gate.4k) ours=$(want a.img) 2026-12-26 10:00:00 boot=00000000-0000-0000-0000-$(printf %012d $i)" >>$G/trials; done; }
good() {
	echo 1 >$X/platform/aplite_charger.0/connected; echo 90 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity; echo '400.00 1.0' >proc/uptime
	echo "320 s after power on: preventScreenSaver set, code 0" >var/run/kindle-owner-awake; printf '%s\n' '/dev/loop/0 /mnt/us vfat rw 0 0' '/dev/mmcblk0p3 /p3 ext3 ro 0 0' >proc/mounts; : >$C/boot/enabled
	printf 'REGISTER: 00000000 none, free\ntried with gate.4k %s\nBOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 0 of 62828 bytes differ\n' $(want gate.4k) >$G/job-a.txt
	printf 'KINDLE: id=%s bootloader=x day=2026-12-26\n12:00:00 MARK: HOLDS over: ordered chip timeout\n' $ID >$G/job-c.txt; echo "chip: PASSED, Amazon's kernel says reset=hard" >$G/chip.txt
	rm -f t/stuck $G/trial-open $C/system-is-swyr; trials 10; echo 00000000 >t/lpgr; : >t/reboots
	printf '\x53\xef' | dd of=${D}p1 bs=1 seek=1080 conv=notrunc 2>/dev/null; printf 'amazons-number..' | dd of=${D}p1 bs=1 seek=1128 conv=notrunc 2>/dev/null; P1=$(sha256sum <${D}p1 | cut -d' ' -f1)
}
fresh() { echo 0 >t/n; : >t/writes; : >t/cut; : >t/blocks; : >t/lost; : >t/torn; echo 10 >proc/sys/kernel/panic; echo 1 >proc/sys/kernel/softlockup_panic; : >proc/sys/vm/drop_caches; }
run() { chroot $R $SH /t/gate-c-slot.sh "$@" >t/said 2>&1 </dev/null; c=$?; ! grep -aqE 'invalid option|not found|Usage:|bad number|syntax error|unknown op' t/said || bad "a word the programs do not know: $(cat t/said)"; }
step() { case $1 in to-c|trial) run /box $SUM $1 $PROVEN ;; to-b) run /box $SUM to-b $P1 ;; *) run - - $1 $PROVEN ;; esac; }
keep() { # keep MARKS MAY LABEL: with each of these marks (now: the one that stands) the slot starts one of MAY
	tail -c +$((AT + 1)) $D | head -c $SLOT >/slot; s=$(sha256sum </slot | cut -d' ' -f1); [ -e /o/slots/$s ] || cp /slot /o/slots/$s
	for m in ${1//,/ }; do [ $m != now ] || m=$(cat t/lpgr); echo "$s $m $2 $3" >>/o/list; done
	cmp -s <(head -c $AT $D) <(head -c $AT /chip.before) && cmp -s <(tail -c 65536 $D) <(tail -c 65536 /chip.before) || bad "$3: written outside the slot"
	! awk '/^mark/ {m = $2} /kos-word.4k/ && m != "00000000" {bad = 1} END {exit !bad}' t/writes || bad "$3: the word aaaa was written before the mark was cleared"
}
is() { # is WHAT CODE TEXT MARKS MAY
	if [ $c = $2 ] && grep -qF -- "$3" t/said; then ok "$1: code $c, $(grep -F -- "$3" t/said | tail -1)"; else bad "$1: code $c, $(tail -3 t/said | tr '\n' ' ')"; fi; keep "$4" "$5" "$1"; }
cutoff() { # cutoff LABEL WRITE BLOCKS STEP MARKS MAY
	fresh; echo $2 >t/cut; echo $3 >t/blocks; step $4; [ $c = 137 ] || bad "$1: not cut off, code $c $(cat t/said)"; keep "$5" "$6" "cut off, $1"; ok "cut off, $1"; rm -f var/run/kos-slot/pid; rmdir var/run/kos-slot; rm -f proc/kos-gate var/run/kos-gate-trial; }
no() { if [ $c = 3 ] && grep -qF -- "$2" t/said && cmp -s $D /was && [ ! -s t/writes ] && [ ! -s t/reboots ]; then ok "refused, $1: $(grep REFUSED t/said | cut -c10-)"; else bad "not refused, $1: code $c $(tail -2 t/said) $(cat t/writes)"; fi; }
con() { # con SLOT STEP WHAT-IS-WRONG LABEL WORDS
	cp /$1 $D; cp /$1 /was; fresh; eval "$3"; step $2; no "$2, $4" "$5"; }
N=0 T=06240168 F=06280168 KEPT=06e40168; N=00000000

cp /box.test/* box/; { head -c $AT /dev/zero; cat /o/stage-b; head -c 65536 /dev/zero; } >$D; head -c 65536 /dev/zero >${D}p1; cp $D /chip.before; cp $D /stage-b; good; fresh
step state; is "stage B" 0 "gate: 1." $N,$F amazon

# ---- to stage C, under Amazon's system
for x in "nothing of the first write:1:1:$N,$F" "700 blocks of Amazon's kernel in place B:1:700:$N,$F" "all of it:1::$N,$F" "the word:2::$N,$F" "the one sector:3::$N,now" "one block of ours in place A:4:1:$N,$T,$F" "700 blocks of ours:4:700:$N,$T,$F"; do
	IFS=: read -r l w k m <<<"$x"; cp /stage-b $D; echo $N >t/lpgr; cutoff "to-c, after $l" $w "$k" to-c $m amazon
	fresh; step to-c; is "to-c again after that" 0 "done: to-c" $N,$F amazon; [ -e /c1 ] || cp $D /c1; cmp -s $D /c1 || bad "to-c again ends in another slot"
done
cp /stage-b $D; fresh; step to-c; is "to-c in one go" 0 "done: to-c" $N,$F amazon; cmp -s $D /c1 && ok "the same slot whether cut off or not" || bad "another slot"
[ "$(grep -c '^write' t/writes)" = 4 ] && grep -q "write 3: sector at 520, panic 0" t/writes && [ "$(cat proc/sys/kernel/panic)" = 10 ] && ok "four writes, the third is one sector, no restart after a crash while it lasts" || bad "writes: $(cat t/writes)"
order() { [ "$(sed -n 's/^write [0-9]*: \([^ ,]* at [0-9]*\).*/\1/p' t/writes | tr '\n' ',')" = "$2" ] && ok "$1: the writes in their order" || bad "$1, order: $(cat t/writes)"; }
order to-c "amazon.img at 1792,word-b.4k at 1776,sector at 520,a.img at 1,"
FOUR="$G/kos_gate-ours.ko $G/kos_gate-amazon.ko $G/gate-slot.sh $G/gate-c-slot.sh"; rm -f $FOUR; cp /stage-b $D; cutoff "to-c, after the word, partition 3 was empty" 2 "" to-c $N,$F amazon
ls $FOUR >/dev/null 2>&1 && cmp -s $G/gate-c-slot.sh box/gate-c-slot.sh && ok "both scripts and modules are on partition 3 before the gate of stage C is in the slot" || bad "before the sector partition 3 has only: $(ls $G)"
cp /c1 $D
keep $T,06200168 new "to-c done, once or after a start that was not good"
cp /stage-b $D; fresh; echo "3 4 5" >t/lost; step to-c; is "the sector does not go in: the first gate stays" 4 "reads as it should" $N,$F amazon
cp /stage-b $D; fresh; echo "3 4 5" >t/torn; step to-c; is "the sector torn three times: the first gate is put back" 4 "written and read back: gate.4k" $N,$F amazon
cp /stage-b $D; fresh; echo "3 4 5" >t/torn; echo "6 7 8" >t/lost; step to-c; is "and that is lost three times" 5 "DO NOT RESTART" $N dark
left() { [ -s var/run/kos-gate-bad ] && [ ! -e var/run/kos-slot ] && [ "$(cat proc/sys/kernel/panic)" = 0 ] && ok "$1: it is noted, no lock left, no restart after a crash" || bad "$1: note $(cat var/run/kos-gate-bad), $(ls var/run), panic $(cat proc/sys/kernel/panic)"; }
again() { : >t/writes; echo 0 >t/n; : >t/torn; echo "$1" >t/lost; }	# the same start goes on, the storage answers otherwise
calm() { [ "$(cat proc/sys/kernel/panic) $(cat proc/sys/kernel/softlockup_panic)" = "10 1" ] && [ ! -e var/run/kos-gate-bad ] && ok "$1: a crash restarts the Kindle again" || bad "$1: panic $(cat proc/sys/kernel/panic) $(cat proc/sys/kernel/softlockup_panic)"; }
left "to-c, code 5"; cp $D /c-torn
again "1 2 3 4 5 6"; echo 0 >$X/platform/aplite_charger.0/connected; step to-c; is "to-c again, still nothing goes in, and the cable is out" 5 "DO NOT RESTART" $N dark
printf X | dd of=box/a.img bs=1 seek=300000 conv=notrunc 2>/dev/null; again; step to-c; is "to-c again with a damaged box: refused, but never as harmless" 5 "DO NOT RESTART" $N dark; cp /box.test/a.img box/
again; step to-c; is "to-c again after code 5" 0 "done: to-c" $N,$F amazon; cmp -s $D /c1 || bad "to-c after code 5 ends in another slot"; calm "after that"; good
cp /c-torn $D; fresh; rm -f var/run/kos-gate-bad; step to-c; is "to-c over a torn sector without a note, all the rest is there" 0 "done: to-c" $N,$F amazon; cmp -s $D /c1 || bad "another slot"
cp /stage-b $D; fresh; echo "4 5 6" >t/lost; step to-c; is "our kernel does not go in" 4 "does not read back" $N,$T,$F amazon
hurt() { printf X | dd of=$D bs=1 seek=$((AT + $1)) conv=notrunc 2>/dev/null; }
con stage-b to-c "trials 9" "nine good starts" "only 9 good starts"
con stage-b to-c "trials 9; tail -1 $G/trials >t/x; cat t/x t/x t/x >>$G/trials" "nine starts, one of them written four times" "only 9 good starts"
con stage-b to-c "trials 10; sed -i 's/ boot=.*//' $G/trials" "ten lines that name no start" "only 0 good starts"
con stage-b to-c "trials 10; sed -i 's/ours=..../ours=zzzz/' $G/trials" "ten starts of another kernel" "only 0 good starts"
con stage-b to-c "trials 10; sed -i 's/gate=..../gate=zzzz/' $G/trials" "ten starts behind another gate" "only 0 good starts"
con stage-b to-c "rm $G/trials" "no record at all" "only 0 good starts"; trials 10
P2=$PROVEN; PROVEN=${P2%?}x; con stage-b to-c : "another sum than the proven kernel's" "does not hold the proven kernel"; PROVEN=; con stage-b to-c : "no sum" "name the sha256"; PROVEN=$P2
S2=$SUM; SUM=${S2%?}x; con stage-b to-c : "another box" "not the one that was asked for"; SUM=$S2
con stage-b to-c "printf X | dd of=box/a.img bs=1 seek=300000 conv=notrunc 2>/dev/null" "a damaged box" "a.img is damaged"; cp /box.test/a.img box/
con stage-b to-c "echo 0 >$X/platform/aplite_charger.0/connected" "no cable" "no power"; good
con stage-b to-c "echo 49 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity" "battery" "battery at 49"; good
con stage-b to-c "echo '299.9 1' >proc/uptime" "299 s" "less than 5 minutes"; good
con stage-b to-c "rm var/run/kindle-owner-awake" "not kept awake" "nothing keeps"; good
con stage-b to-c "rm $G/job-a.txt" "no job A" "from jobs/iram.sh"; con stage-b to-c "good; echo 'MARK: HOLDS over: ordered chip' >$G/job-c.txt" "job C without the chip's time" "--with-timeout"; con stage-b to-c "good; rm $G/chip.txt" "no --chip" "chip.txt"; good
cp /c-torn $D; hurt $((0x700000 + 3000000)); cp $D /b-torn; con b-torn to-c : "a torn sector, and place B is not whole" "neither the first gate"
for f in job-a job-c chip; do con stage-b to-c "good; sed -i '/^KINDLE/d' $G/$f.txt; sed -i '1i KINDLE: id=0123456789ab bootloader=x day=2026-12-26' $G/$f.txt" "$f of another Kindle" "$f.txt is from another Kindle"; done; good
cp /stage-b $D; hurt 2000000; cp $D /b-hurt; con b-hurt to-c : "Amazon's kernel behind the first gate is damaged" "is damaged"
cp /stage-b $D; printf ours | dd of=$D bs=1 seek=$((AT + 0x4F0000)) conv=notrunc 2>/dev/null; cp $D /b-ours; con b-ours to-c : "ours is the default" "default-amazon first"
where swyr; con stage-b to-c : "under our kernel" "only under Amazon's kernel"; con stage-b settle ": >run/kos/healthy" "settle behind the first gate" "is not in the slot"; con stage-b whole : "whole behind the first gate" "is not in the slot"; where amazon

# ---- the trial
con stage-b trial : "before to-c" "to-c first"; cp /c1 $D; hurt $((4096 + 3000000)); cp $D /c-hurt; con c-hurt trial : "place A is damaged" "to-c first"
con c1 trial ": >mnt/us/kindle-os/kindle-os.img.sha256" "the second lock is open" "second lock"; rm mnt/us/kindle-os/kindle-os.img.sha256
con c1 trial "rm $C/boot/enabled" "swyr is off" "switched off"; con c1 trial "good; : >proc/mounts" "no books drive" "not mounted"; good
cp /c1 $D; fresh; : >t/stuck; echo $T >t/lpgr; step trial; is "trial, the register takes nothing" 4 "did not take the mark" $T new; [ ! -s t/reboots ] && [ ! -e $G/trial-open ] && ok "then no restart and no open trial" || bad "restart without a mark"; good
cp /c1 $D; fresh; : >$C/trust-boot; echo 1 >$C/tries; : >mnt/us/BOOT_STOCK; : >mnt/us/Rescue.txt; echo $T >t/lpgr; step trial
[ $c = 137 ] && grep -q "done: trial" t/said && [ "$(cat t/reboots)" = "reboot  mark 06200168" ] && [ -e $C/boot/trial ] && [ -z "$(ls $C/trust-boot $C/tries mnt/us/BOOT_STOCK mnt/us/Rescue.txt 2>/dev/null)" ] && [ -s $G/gate-c-slot.sh ] && [ -s $G/gate-slot.sh ] && ok "trial: its rules, the mark once, one ordered restart, both scripts and modules on partition 3" || bad "trial: $c $(cat t/said t/reboots)"
keep now new "the trial's restart"; : >t/reboots

# ---- "passed" under our kernel, as kos-health calls it: by way of gate-slot.sh
cp $G/trial-open /open; where swyr; boot; fresh; echo $F >t/lpgr
p() { chroot $R $SH /data/gate/gate-slot.sh - - passed >t/said 2>&1 </dev/null; c=$?; }
ref() { [ $c = 3 ] && grep -qF -- "$2" t/said && [ "$(cat t/lpgr)" = $F ] && [ "$(wc -l <$G/trials)" = 10 ] && [ ! -e proc/kos-gate ] && [ ! -e var/run/kos-slot ] && ok "refused, passed, $1: $(grep REFUSED t/said | cut -c10-)" || bad "not refused, passed, $1: $c $(cat t/said)"; }
p; ref "no good start yet" "not proved good"; : >run/kos/healthy; echo 1 >$C/tries; p; ref "the counter stands" "not proved good"; rm $C/tries; p; ref "a trial without a real login" "needs a real login"; echo x >run/kos/login-ok
con c1 settle : "before passed: this start was not called good" "no start of this kernel out of place A"
cp $G/trials /ten; cat >/two.sh <<'IN'
chroot /w /t/ours/busybox sh /data/gate/gate-slot.sh - - passed >/w/t/said.$1 2>&1 </dev/null; echo $? >/w/t/code.$1
IN
bash /two.sh 1 & bash /two.sh 2 & wait
[ "$(cat t/code.1 t/code.2 | tr '\n' ' ')" = "0 0 " ] && [ "$(cat t/lpgr)" = $KEPT ] && [ "$(wc -l <$G/trials)" = 11 ] && [ ! -e $G/trial-open ] && [ ! -e var/run/kos-slot ] && ok "passed, called twice at the same time: failed becomes kept, one record" || bad "passed: $(cat t/code.* t/said.* t/lpgr) $(wc -l <$G/trials)"
grep -qE "^PASSED gate=$(want gate-c.512) ours=$(want a.img) .* boot=$(cat proc/sys/kernel/random/boot_id)$" $G/trials && ok "the record names the gate, the kernel and the start" || bad "record: $(tail -1 $G/trials)"
echo $T >t/lpgr; cp /open $G/trial-open; p; [ $c = 3 ] && grep -q "did not start this kernel" t/said && [ "$(cat t/lpgr)" = $T ] && [ "$(wc -l <$G/trials)" = 11 ] && [ -s $G/trial-open ] && [ ! -e proc/kos-gate ] && ok "refused, passed, trying with Amazon's as the default: that start came by kexec" || bad "kexec: $c $(cat t/said t/lpgr) $(wc -l <$G/trials)"; rm -f $G/trial-open
boot; : >run/kos/healthy; echo $F >t/lpgr; p; p; [ $c = 0 ] && [ "$(cat t/lpgr)" = $KEPT ] && [ "$(wc -l <$G/trials)" = 12 ] && [ "$(tail -1 $G/trials | cut -d' ' -f1-3,6)" = "PASSED gate=$(want gate-c.512) ours=$(want a.img) boot=$(cat proc/sys/kernel/random/boot_id)" ] && ok "passed, a start of place A without a trial: one record, kept" || bad "without a trial: $c $(cat t/said) $(tail -2 $G/trials)"
{ cat /ten; tail -1 $G/trials; } >t/x; cp t/x $G/trials; cp /c1 $D; fresh; step settle; is "settle after such a start" 0 "done: settle" $N new
cp /c1 $D; printf aaaa | dd of=$D bs=1 seek=$((AT + 0x6F0000)) conv=notrunc 2>/dev/null; echo $T >t/lpgr; p; [ $c = 0 ] && [ "$(cat t/lpgr)" = $N ] && [ "$(wc -l <$G/trials)" = 11 ] && ok "passed, ours the default: trying becomes none, no record" || bad "trying: $c $(cat t/said)"; cp /c1 $D; echo x >run/kos/login-ok
echo 02345678 >t/lpgr; p; [ $c = 3 ] && ok "passed, a mark that is not this gate's is left alone" || bad "a strange mark: $c"
echo $KEPT >t/lpgr; cp /c1 $D; keep now new "passed: ours stays"

# ---- settle: the mark, then the word, then place B
con c1 settle "cp /ten $G/trials" "no good start out of place A" "out of place A has passed"; tail -1 /ten >t/x; cp /ten $G/trials; echo "PASSED gate=$(want gate-c.512) ours=$(want a.img) 2026-12-26 10:00:00 boot=$(cat proc/sys/kernel/random/boot_id)" >>$G/trials; cp $G/trials /eleven
con c1 settle "sed -i 4,9d $G/trials" "too few good starts" "only 5 good starts"; cp /eleven $G/trials
con c1 settle "echo $F >t/lpgr" "not called good, failed" "was not called good"; con c1 settle "echo $T >t/lpgr" "not called good, trying" "was not called good"; echo $KEPT >t/lpgr
cp proc/version /v; con c1 settle "sed -i 's/#7/#9/' proc/version" "another kernel runs" "not the one in place A"; cp /v proc/version
con c-hurt settle : "place A is damaged" "does not hold the proven kernel"; con c1 settle "echo 0 >$X/platform/aplite_charger.0/connected" "no cable" "no power"; echo 1 >$X/platform/aplite_charger.0/connected
con c1 whole : "Amazon's kernel still in place B" "not the default"
for x in "the mark:mark::amazon" "the word:1::new" "one block of place B:2:1:new" "700 blocks:2:700:new" "all of it:2::new"; do
	IFS=: read -r l w k m <<<"$x"; cp /c1 $D; echo $KEPT >t/lpgr; cutoff "settle, after $l" $w "$k" settle now $m
	[ "$(cat t/lpgr)" = $N ] || bad "the mark stands after the cut"
	[ $w = mark ] || { keep $T new,amazon "the same, and the start after it was not called good"; }
	fresh; step settle; is "settle again after that" 0 "done: settle" $N,$T,$F,$KEPT,02345678 new; [ -e /c2 ] || cp $D /c2; cmp -s $D /c2 || bad "settle again ends in another slot"
done
cp /c1 $D; echo $KEPT >t/lpgr; fresh; step settle; is "settle in one go" 0 "done: settle" $N new; cmp -s $D /c2 || bad "another slot"
[ "$(cut -d' ' -f1 t/writes | tr '\n' ' ')" = "mark write write " ] && ok "first the mark, then the word, then place B" || bad "order: $(cat t/writes)"
fresh; step whole; is "whole: what install-c.sh asks" 0 "BOTH PLACES HOLD $PROVEN" $N new; step state; is "state" 0 "gate: C. the word: a. place A: $PROVEN. place B: $PROVEN" $N new
cp /c1 $D; echo $KEPT >t/lpgr; fresh; : >t/stuck; step settle; is "the mark cannot be cleared: nothing is written" 4 "Nothing was written" now new; cmp -s $D /c1 && [ -z "$(grep write t/writes)" ] || bad "written all the same"; rm t/stuck
cp /c1 $D; echo $KEPT >t/lpgr; fresh; echo "1 2 3" >t/lost; step settle; is "the word does not go in" 4 "the word does not read back" now amazon
cp /c1 $D; echo $KEPT >t/lpgr; fresh; echo "2 3 4" >t/lost; step settle; is "place B does not go in" 4 "place B does not read back" now new
for b in "A:$((4096 + 3000000))" "B:$((0x700000 + 3000000))"; do cp /c2 $D; hurt ${b#*:}; cp $D /w-hurt; con w-hurt whole : "place ${b%%:*} is damaged" "place ${b%%:*} does not hold"; done
con c2 to-b : "in swyr" "only in rescue"
cp /c2 $D; hurt 164; cp $D /g-hurt; con g-hurt whole : "one byte of the gate's program is another" "is damaged"; cp /c1 $D; hurt 164; cp $D /g-hurt; con g-hurt settle : "one byte of the gate's program is another" "is damaged"

# ---- and back to stage B: in rescue, and in Amazon's system from the moment the word says so
where rescue; boot; echo $N >t/lpgr
con c2 to-b ": >$C/system-is-swyr" "partition 1 is given to swyr" "partition 1 is swyr's"; rm $C/system-is-swyr
printf '\x6b\x6f\x73\x2d\x70\x77\x41\x31\x80\0\0\0\0\0\0\x01' | dd of=${D}p1 bs=1 seek=1128 conv=notrunc 2>/dev/null; con c2 to-b : "swyr's file system on partition 1" "partition 1 is swyr's"
printf '\0\0' | dd of=${D}p1 bs=1 seek=1080 conv=notrunc 2>/dev/null; con c2 to-b : "nothing on partition 1" "no file system on partition 1"; where amazon; good; where rescue; echo $N >t/lpgr
con c2 to-b ": >$C/system-is-swyr; mv p3/kindle-os /p3.away; sed -i /mmcblk0p3/d proc/mounts" "partition 3 is not mounted" "partition 3 is not mounted"; mv /p3.away p3/kindle-os; con c2 to-b "rm $C/system-is-swyr" "partition 3 is there, but not as a mounted one" "partition 3 is not mounted"; where amazon; good; where rescue; echo $N >t/lpgr
P2=$P1; P1=; con c2 to-b : "no sum of Amazon's partition 1" "name the sha256"; P1=$PROVEN; con c2 to-b : "another sum" "not the saved system"; P1=$P2
echo "A kernel is half written." >run/hold; con c2 to-b : "flash-kernel is not finished" "another write is not finished"; [ -s run/hold ] || bad "the hold of flash-kernel is gone"; rm run/hold
# as big as the real one: every one of its 367001600 bytes counts
cp ${D}p1 /p1; truncate -s 367001600 ${D}p1; printf X | dd of=${D}p1 bs=1 seek=367001599 conv=notrunc 2>/dev/null; P1=$(sha256sum <${D}p1 | cut -d' ' -f1); printf Y | dd of=${D}p1 bs=1 seek=367001599 conv=notrunc 2>/dev/null
con c2 to-b : "only the last byte of partition 1 is another" "not the saved system"; con c2 to-b "cp /p1 ${D}p1; truncate -s 367001600 ${D}p1" "only the first block of partition 1 is Amazon's" "not the saved system"
printf X | dd of=${D}p1 bs=1 seek=367001599 conv=notrunc 2>/dev/null; cp /c2 $D; fresh; step to-b; is "to-b, partition 1 is Amazon's to the last byte" 0 "done: to-b" $N amazon; order to-b "amazon.img at 1792,word-b.4k at 1776,amazon.img at 1,copy.4k at 1184,choice-amazon.4k at 1264,sector at 520,"
cp /p1 ${D}p1; P1=$P2; cp $D /b2; [ ! -e run/hold ] || bad "to-b is done and rescue may still not restart"
cp /c2 $D; fresh; echo "1 2 3" >t/lost; step to-b; is "to-b, place B does not go in" 4 "does not read back" $N new; [ ! -e run/hold ] && ok "then rescue may restart, ours starts" || bad "the hold is still there"
cp /c2 $D; fresh; echo "6 7 8" >t/lost; step to-b; is "to-b, the sector does not go in: the gate of stage C stays" 4 "reads as it should" $N amazon; [ ! -e run/hold ] || bad "the hold is still there"
cp /c2 $D; fresh; echo "6 7 8" >t/torn; echo "9 10 11" >t/lost; step to-b; is "to-b, the sector torn three times, and the old one lost three times" 5 "DO NOT RESTART" $N dark; left "to-b, code 5"; [ -s run/hold ] && ok "and rescue neither restarts nor switches off" || bad "no /run/hold after code 5"
again "1 2 3 4 5 6"; echo 0 >$X/platform/aplite_charger.0/connected; step to-b; is "to-b again, still nothing goes in, and the cable is out" 5 "DO NOT RESTART" $N dark; [ -s run/hold ] || bad "the hold is gone"
again; step to-b; is "to-b again after code 5" 0 "done: to-b" $N,$T,$F amazon; cmp -s $D /b2 || bad "to-b after code 5 ends in another slot"; calm "after that"; [ ! -e run/hold ] && ok "the sector reads back, rescue may restart" || bad "the hold is still there"
echo 1 >$X/platform/aplite_charger.0/connected
for x in "700 blocks of Amazon's kernel in place B:1:700:new:rescue" "all of it:1::new,amazon:rescue" "the mark:mark::new:rescue" "the word:2::amazon:amazon" "700 blocks in the first place:3:700:amazon:amazon" "the copy:4::amazon:amazon" "the first gate's word:5::amazon:amazon" "the one sector:6::amazon:amazon"; do
	IFS=: read -r l w k m next <<<"$x"; where rescue; cp /c2 $D; echo $N >t/lpgr; cutoff "to-b, after $l" $w "$k" to-b $N $m
	[ $next = rescue ] || keep $T,$F new,amazon "to-b, after $l, with another mark"
	where $next; boot; fresh; step to-b; if [ $w = 6 ]; then is "to-b again after that, in $next" 0 "there already" $N,$F amazon; else is "to-b again after that, in $next" 0 "done: to-b" $N,$T,$F amazon; fi
	[ -e /b2 ] || cp $D /b2; cmp -s $D /b2 || bad "to-b again ends in another slot"
done
parts() { for x in "0 1185" "1264 1"; do dd if=$1 bs=4096 skip=$((65 + ${x% *})) count=${x#* } 2>/dev/null; done | sha256sum; }; [ "$(parts /b2)" = "$(parts /stage-b)" ] && ok "the first gate, Amazon's kernel, the copy and the word are what they were in stage B" || bad "stage B looks different"
where rescue; cp /c2 $D; dd if=/dev/zero of=$D bs=1 seek=$((AT + 512)) count=3584 conv=notrunc 2>/dev/null; fresh; step to-b; is "to-b, the bytes behind the first sector were gone" 0 "done: to-b" $N amazon; cmp -s $D /b2 || bad "another slot"
[ ! -e t/nohold ] && ok "in rescue no write without /run/hold" || bad "written without /run/hold: $(sort t/nohold | uniq -c | tr '\n' ' ')"

[ $fail = 0 ] && echo "WRITER C CASES PASSED" || echo "WRITER C CASES FAILED"
exit $fail
