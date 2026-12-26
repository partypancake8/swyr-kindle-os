#!/bin/bash
# In a throwaway container (gate.sh starts it): gate/gate-slot.sh, unchanged, with Amazon's own shell and programs. The storage chip is a
# file. dd is Amazon's behind a made-up one that counts the writes and cuts them off. Every slot that comes out is kept
# for gate.py: /o/list has a line "SUM WHAT-IT-MUST-DO LABEL", /o/slots/SUM the slot itself.
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
SUM=$1; R=/w; mkdir -p $R; tar xf /stock-rootfs.tar -C $R 2>/dev/null; cp "$(command -v qemu-arm-static)" $R/usr/bin/; cd $R || exit 1
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
X=sys/devices; mkdir -p proc/sys/kernel/random proc/sys/vm t box var/run $X/platform/aplite_charger.0 $X/system/yoshi_battery/yoshi_battery0 mnt/us/kindle-os var/local/kindle-os/boot var/local/kindle-os/gate run/kos
[ -e data ] || ln -s /var/local/kindle-os data; [ -c dev/null ] || mknod -m 666 dev/null c 1 3
printf 'Hardware\t: Freescale MX50 YOSHIME Board\n' >proc/cpuinfo; cp /gate-slot.sh t/; echo 00A1 >proc/board_id; ID=$(sha256sum <proc/board_id | cut -c1-12); start_of() { echo 00000000-0000-0000-0000-00000000000$1 >proc/sys/kernel/random/boot_id; }; start_of 9
D=dev/mmcblk0; AT=266240; SLOT=14680064
fail=0; ok() { echo "ok    writer: $*"; }; bad() { echo "FAIL  writer: $*"; fail=1; }
# Amazon's shell has dd and cat inside and never looks for files of that name. In this copy the words inside are others
cp bin/busybox t/busybox; LC_ALL=C sed -i 's/\x00dd\x00/\x00dc\x00/; s/\x00cat\x00/\x00cax\x00/' bin/busybox
f() { rm -f bin/$1 sbin/$1 usr/bin/$1 usr/sbin/$1; printf '#!/bin/sh\n%s\n' "$2" >bin/$1; chmod 755 bin/$1; }
# the module: a file /proc/kos-gate, whose word is taken over when it is read. "once" only with the trial's file, as in kos_gate.c
f cat '[ "$*" = /proc/kos-gate ] || exec /t/busybox cat "$@"
read -r a b </proc/kos-gate; o=$(/t/busybox cat /t/lpgr); n=$o
case $a in once) [ ! -e /var/run/kos-gate-trial ] || n=06200168 ;; clear) n=00000000 ;; esac
[ ! -e /t/stuck ] || n=$o; echo $n >/t/lpgr
case $n in 00000000) w=none ;; 06200168) w=once ;; 06240168) w=trying ;; 06280168) w=failed ;; 062c0168) w=damaged ;; *) w=other ;; esac; echo "$n $w" >/proc/kos-gate; echo "$n $w"'
f insmod 'case $(/t/busybox uname -r):$1 in *lab126:*/kos_gate-amazon.ko|*-kos:*/kos_gate-ours.ko) [ -s $1 ] && echo x >/proc/kos-gate ;; *) exit 1 ;; esac'
f rmmod '[ "$1" = kos_gate ] && rm /proc/kos-gate'
f reboot 'echo "reboot $* mark $(/t/busybox cat /t/lpgr)" >>/t/reboots; /t/busybox kill -9 $PPID'
rm -f bin/dd; cat >bin/dd <<'IN'
#!/bin/sh
case "$*" in *of=/dev/mmcblk0*) ;; *) exec /t/busybox dd "$@" ;; esac
n=$(($(cat /t/n) + 1)); echo $n >/t/n
f=; s=; for a in "$@"; do case $a in if=*) f=$a ;; seek=*) s=${a#seek=} ;; esac; done
case "$*" in *skip=*) o=; for a in "$@"; do case $a in of=*|seek=*) ;; *) o="$o $a" ;; esac; done; /t/busybox dd $o >/t/part 2>/dev/null; f=if=/t/part ;; esac; [ -n "$f" ] || { /t/busybox cat >/t/part; f=if=/t/part; }
echo "write $n: ${f##*/} at $((s - 65)), panic $(cat /proc/sys/kernel/panic) $(cat /proc/sys/kernel/softlockup_panic)" >>/t/writes
w() { /t/busybox dd "$@" 1<>/dev/mmcblk0; }	# a file would be cut off behind the write, a disk is not
case " $(cat /t/lost) " in *" $n "*) exit 0 ;; esac				# a write that never reaches the chip
case " $(cat /t/torn) " in *" $n "*) w $f bs=1 count=200 seek=$((s * 4096)) 2>/dev/null; exit 0 ;; esac
if [ "$(cat /t/cut)" = "$n" ]; then
	k=$(cat /t/blocks); w $f bs=4096 seek=$s ${k:+count=$k}; kill -9 $PPID; exit
fi
w $f bs=4096 seek=$s
IN
chmod 755 bin/dd
# the one sector: the real program behind a made-up one that counts and cuts off in the same way
cp /o/box/kos-sector t/kos-sector.real; chmod 755 t/kos-sector.real
cat >t/kos-sector <<'IN'
#!/bin/sh
/t/busybox cat >/t/sector.in
r=$(cat /t/refuse 2>/dev/null); [ "${r:-0}" = 0 ] || { echo $((r - 1)) >/t/refuse; echo "kos-sector: refused, nothing sent"; exit 3; }
n=$(($(cat /t/n) + 1)); echo $n >/t/n; w=amazon.4k; ! grep -q "swyr gate" /t/sector.in || w=gate.4k
echo "write $n: sector $w at $2, panic $(cat /proc/sys/kernel/panic) $(cat /proc/sys/kernel/softlockup_panic)" >>/t/writes
[ $# = 2 ] && [ "$1" = /dev/mmcblk0 ] && [ "$(stat -c %s /t/sector.in)" = 4096 ] || exit 3
case " $(cat /t/lost) " in *" $n "*) exit 0 ;; esac
case " $(cat /t/torn) " in *" $n "*) /t/busybox dd if=/t/sector.in bs=1 count=200 seek=$(($2 * 512)) 1<>/dev/mmcblk0 2>/dev/null; exit 0 ;; esac
/t/kos-sector.real "$@" </t/sector.in; r=$?
[ "$(cat /t/cut)" != "$n" ] || kill -9 $PPID
exit $r
IN
chmod 755 t/kos-sector
mkdir /box.test; cp /o/box/* /box.test/; cp t/kos-sector /box.test/; rm /box.test/SUMS
while read -r a b; do [ $b != kos-sector ] || a=$(sha256sum <t/kos-sector | cut -d' ' -f1); echo "$a  $b"; done </o/box/SUMS >/box.test/SUMS; REAL=$SUM; SUM=$(sha256sum </box.test/SUMS | cut -d' ' -f1)
# everything the steps ask for, as it must be
FF=$(head -c 9830400 /dev/zero | tr '\0' '\377' | sha256sum | cut -d' ' -f1)
G=var/local/kindle-os/gate; want() { awk -v n="$1" '$2 == n {print $1}' /box.test/SUMS; }
good() {
	echo 1 >$X/platform/aplite_charger.0/connected; echo 90 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity; echo '400.00 1.0' >proc/uptime
	echo "320 s after power on: preventScreenSaver set, code 0" >var/run/kindle-owner-awake; echo '/dev/loop/0 /mnt/us vfat rw 0 0' >proc/mounts; : >var/local/kindle-os/boot/enabled
	printf 'REGISTER: 00000000 none, free\ntried with gate.4k %s\n   ours.img x\nBOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 0 of 62828 bytes differ\n' $(want gate.4k) >$G/job-a.txt
	printf 'sha256 %s, 9830400 bytes, slot bytes 4849664 to 14680063\nREST: UNUSED, every byte is FF\n' $FF >$G/job-b.txt; echo "12:00:00 MARK: HOLDS over: ordered chip timeout" >$G/job-c.txt; echo "chip: PASSED, Amazon's kernel says reset=hard" >$G/chip.txt
	for i in 1 2 3; do echo "PASSED gate=$(want gate.4k) ours=$(want ours.img) 2026-12-26 10:00:00 boot=00000000-0000-0000-0000-00000000000$i"; done >$G/trials
	rm -f $G/default-open t/stuck proc/kos-gate var/run/kos-gate-trial $G/trial-open; echo 00000000 >t/lpgr; : >t/reboots
}
fresh() { echo 0 >t/n; : >t/writes; : >t/cut; : >t/blocks; : >t/lost; : >t/torn; echo 10 >proc/sys/kernel/panic; echo 1 >proc/sys/kernel/softlockup_panic; : >proc/sys/vm/drop_caches; }
box() { cp /box.test/* box/; }
new() { # new BYTE: a chip as Amazon left it, the rest of the slot filled with BYTE
	head -c $((AT + SLOT + 65536)) /dev/zero | tr '\0' "$1" >$D; dd if=/o/box/amazon.4k of=$D bs=4096 seek=65 conv=notrunc 2>/dev/null; dd if=/amazon.rest of=$D bs=4096 seek=66 conv=notrunc 2>/dev/null; cp $D /chip.before; }
run() { chroot $R /bin/sh /t/gate-slot.sh "$@" >t/said 2>&1 </dev/null; c=$?; ! grep -aqE 'invalid option|not found|Usage:|bad number|syntax error' t/said || bad "a word Amazon's programs do not know: $(cat t/said)"; }
step() { run /box $SUM $1; }
keep() { # keep MUST LABEL
	tail -c +$((AT + 1)) $D | head -c $SLOT >/slot; s=$(sha256sum </slot | cut -d' ' -f1); [ -e /o/slots/$s ] || cp /slot /o/slots/$s; echo "$s $1 $2" >>/o/list
	cmp -s <(head -c $AT $D) <(head -c $AT /chip.before) && cmp -s <(tail -c 65536 $D) <(tail -c 65536 /chip.before) || bad "$2: written outside the slot"
}
is() { # is WHAT CODE TEXT MUST
	if [ $c = $2 ] && grep -qF -- "$3" t/said; then ok "$1: code $c, $(grep -F -- "$3" t/said | tail -1)"; else bad "$1: code $c, $(tail -3 t/said | tr '\n' ' ')"; fi; keep "$4" "$1"; }
cutoff() { # cut LABEL WRITE BLOCKS STEP MUST: the power goes after WRITE, or after BLOCKS of it
	fresh; echo $2 >t/cut; echo $3 >t/blocks; step $4; [ $c = 137 ] || bad "$1: not cut off, code $c"; keep "$5" "$1"; ok "cut off, $1"; }

box; good; fresh
# Amazon's kernel without its first block, from the box's own files: made of the image that slot.py saw
tail -c +4097 /o/amazon >/amazon.rest
# what the gate must do is in gate.py: amazon = Amazon's always, gate = Amazon's the default, ours = ours the default, dark = the prompt
new '\377'; step state; is "the slot of today" 0 "starts with: amazon. The word: amazon. Our kernel and the copy: no" amazon
step switch; is "switch before prepare" 3 "prepare first" amazon
step default-ours; is "default-ours without a gate" 3 "must be whole" amazon
cp $D /none
for x in "the word:1::" "the copy:2::" "one block of ours:3:1:" "700 blocks of ours:3:700:" "all of ours:3::"; do
	IFS=: read -r l w k _ <<<"$x"; cp /none $D; rm -f $G/prepare-begun; cutoff "prepare, after $l" $w "$k" prepare amazon
	step prepare; is "prepare again after that" 0 "done: prepare" amazon
done
cp $D /prepared; [ "$(grep -c . t/writes)" -ge 3 ] || bad "prepare did not write three times"
step state; is "prepared" 0 "starts with: amazon. The word: amazon. Our kernel and the copy: whole" amazon
cutoff "switch, after the one sector" 1 "" switch gate
cp /prepared $D; fresh; step switch; is "switch" 0 "done: switch" gate; cp $D /gate
grep -q 'write 1: sector gate.4k at 520, panic 0 0' t/writes && [ "$(cat proc/sys/kernel/panic) $(cat proc/sys/kernel/softlockup_panic)" = "10 1" ] && [ "$(wc -l <t/writes)" = 1 ] && ok "one write of one sector, no restart after a crash while it lasts, then as before" || bad "switch: $(cat t/writes)"
[ "$(cmp -l /prepared /gate | awk '{print $1}' | sort -n | sed -n '1p;$p' | awk -v a=$AT 'NR == 1 {ok = $1 > a} END {print ok && $1 <= a + 512}')" = 1 ] && ok "only bytes of the first 512 differ from before" || bad "switch changed more than a sector"
step switch; is "switch twice" 0 "there already" gate
fresh; step prepare; is "a new kernel behind the gate" 0 "done: prepare" gate
cutoff "a new kernel behind the gate, after 700 blocks" 3 700 prepare gate
cp /gate $D; cutoff "default-ours, after the one block" 1 "" default-ours ours
cp /gate $D; fresh; step default-ours; is "default-ours" 0 "done: default-ours" ours; cp $D /ours
[ "$(cmp -l /gate /ours | wc -l)" -le 4 ] && ok "only one word differs from before" || bad "default-ours changed more than a word"
step prepare; is "prepare while ours is the default" 3 "default-amazon first" ours
cutoff "default-amazon, after the one block" 1 "" default-amazon gate
cp /ours $D; fresh; step default-amazon; is "default-amazon" 0 "done: default-amazon" gate
cutoff "remove, after the one sector" 1 "" remove amazon
for from in gate ours; do
	cp /$from $D; fresh; step remove; is "remove, from the box, $from" 0 "done: remove" amazon
	cp /$from $D; fresh; run - - remove; is "remove, from the copy in the slot, $from" 0 "done: remove" amazon
	[ "$(tail -c +$((AT + 1)) $D | head -c 4849664 | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] && ok "the slot starts with Amazon's 4849664 bytes" || bad "not Amazon's kernel after remove"
done
# the ways other parts have today: a whole kernel over the gate, block by block
cp /ours $D; cat /o/box/amazon.4k /amazon.rest >/a; for k in 1 700 1184; do cp /ours $D; dd if=/a of=$D bs=4096 seek=65 count=$k conv=notrunc 2>/dev/null; keep amazon "Amazon's whole kernel written over the gate, after $k blocks"; done; ok "Amazon's whole kernel over the gate, three cut-offs"

# writes that fail
cp /prepared $D; fresh; echo "1 2" >t/lost; step switch; is "switch, two writes lost" 0 "done: switch" gate
cp /prepared $D; fresh; echo "1 2 3" >t/lost; step switch; is "switch, three lost" 4 "nothing to put back" amazon
cp /prepared $D; fresh; echo "1 2 3 4" >t/torn; step switch; is "switch, four torn" 4 "putting Amazon's first sector back" amazon
[ "$(cat proc/sys/kernel/panic) $(cat proc/sys/kernel/softlockup_panic)" = "10 1" ] && ok "after code 4 a crash restarts again as before" || bad "panic after code 4"
cp /prepared $D; fresh; echo "1 2 3" >t/torn; echo "4 5 6 7 8 9" >t/lost; step switch; is "switch, three torn and then three lost" 5 "DO NOT RESTART" dark
[ "$(cat proc/sys/kernel/panic)" = 0 ] && ok "then a crash still does not restart" || bad "panic after code 5"
echo 0 >$X/platform/aplite_charger.0/connected; fresh; run - - remove; is "remove after that, also without the cable: it cannot get worse" 0 "done: remove" amazon; good
cp /prepared $D; fresh; echo "2 3 4 5 6" >t/lost; echo 1 >t/torn; step switch; is "switch, the sector never goes in, the way back only by the whole block" 4 "written and read back: amazon.4k, 1 blocks at 0" amazon
cp /gate $D; fresh; echo "1 2 3" >t/lost; step default-ours; is "default-ours, three lost" 4 "written and read back: choice-amazon" gate
cp /none $D; fresh; echo "3 4 5" >t/torn; step prepare; is "prepare, our kernel does not go in" 4 "does not read back" amazon
# kos-sector does not run or refuses before it has sent anything: then the good block is not written again either
cp /prepared $D; fresh; echo 3 >t/refuse; step switch; is "switch, kos-sector refuses three times" 4 "nothing to put back" amazon; rm t/refuse
[ ! -s t/writes ] && cmp -s $D /prepared && [ "$(cat proc/sys/kernel/panic) $(cat proc/sys/kernel/softlockup_panic)" = "10 1" ] && [ ! -e var/run/kos-gate-bad ] && ok "then nothing was written, and a crash restarts as before" || bad "written for nothing: $(cat t/writes)"
# what it must refuse
no() { if [ $c = 3 ] && grep -q '^REFUSED' t/said && cmp -s $D /was && [ ! -s t/writes ]; then ok "refused, $1: $(grep REFUSED t/said | cut -c10-)"; else bad "not refused, $1: code $c $(tail -2 t/said)"; fi; box; }
r() { cp $D /was; fresh; }
hurt() { printf X | dd of=$D bs=1 seek=$((AT + $1)) conv=notrunc 2>/dev/null; }
cp /prepared $D; r; run /box ${SUM%?}0 switch; no "another box"
r; run /box "" switch; no "no sum"
r; printf X | dd of=box/gate.4k bs=1 seek=300 conv=notrunc 2>/dev/null; step switch; no "a damaged gate"
r; printf X | dd of=box/ours.img bs=1 seek=300000 conv=notrunc 2>/dev/null; step switch; no "a damaged kernel in the box"
r; echo x >proc/cpuinfo; step switch; printf 'Hardware\t: Freescale MX50 YOSHIME Board\n' >proc/cpuinfo; no "another machine"
r; QEMU_UNAME=2.6.31-rt11-kos step switch; no "another kernel"
r; step nonsense; no "an unknown step"
hurt $((0x500000 + 3000000)); r; step switch; no "our kernel in the slot is damaged"
cp /prepared $D; hurt $((0x4A0000 + 100)); r; step switch; no "the copy in the slot is damaged"
cp /prepared $D; hurt 2000000; r; step switch; no "Amazon's kernel in the slot is damaged"
cp /gate $D; hurt 2000000; r; step remove; no "remove, but Amazon's kernel behind the gate is damaged"
r; run - - remove; no "the same without a box"
cp /gate $D; hurt $((0x500000 + 3000000)); r; step default-ours; no "default-ours with a damaged kernel"

# each condition, one by one: not met, refused, nothing written
C=var/local/kindle-os; con() { # con STATE STEP WHAT-IS-WRONG LABEL WORDS-OF-THE-REFUSAL
	cp /$1 $D; good; r; eval "$3"; if [ "$2" = "- remove" ]; then run - - remove; else step $2; fi
	grep -qF -- "$5" t/said || bad "$2, $4: another reason, $(tail -1 t/said)"; [ ! -s t/reboots ] || bad "$2, $4: a restart"; no "$2, $4"; good; }
tail -f /dev/null & O=$!	# somebody else, alive
for x in "prepared switch" "gate remove" "gate - remove" "gate trial"; do
	a=${x%% *}; b=${x#* }
	con $a "$b" "echo 0 >$X/platform/aplite_charger.0/connected" "no cable" "no power from the cable"
	con $a "$b" "echo 49 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity" "battery 49 %" "battery at 49 %"
	con $a "$b" "echo '299.90 1.0' >proc/uptime" "299 s after the start" "less than 5 minutes"
	con $a "$b" "rm var/run/kindle-owner-awake" "not kept awake" "nothing keeps"
	con $a "$b" "mkdir var/run/kos-slot; echo $O >var/run/kos-slot/pid" "another writer has the lock" "another write is going on (process $O)"; rm var/run/kos-slot/pid; rmdir var/run/kos-slot
done; kill $O
con gate default-ours "mkdir var/run/kos-slot" "a lock without a number" "another write is going on"; rmdir var/run/kos-slot
A=$G/job-a.txt; con none prepare "rm $G/job-b.txt" "no result of job B" "from jobs/rest.sh"; con none prepare "echo 'REST: OLD DATA, not known yet' >$G/job-b.txt" "job B is not sure" "from jobs/rest.sh"
B=$G/prepare-begun; cp /none $D; hurt 9000000; cp $D /used; cp /none $D; hurt $((SLOT - 1)); cp $D /used-end; con used prepare "rm -f $B" "something was stored in the rest since job B" "not what job B read"; con used-end prepare "rm -f $B" "the same in its last byte" "not what job B read"
con none prepare "rm -f $B; echo 'REST: UNUSED, every byte is FF' >$G/job-b.txt" "job B without its sum" "no sum of the rest"
con used prepare "echo x >$B" "begun after another job B" "not what job B read"; rm -f $B
con prepared switch "rm $G/job-b.txt" "no result of job B" "from jobs/rest.sh"; con prepared switch "echo 'REST: IN USE' >>$G/job-b.txt" "job B says in use" "from jobs/rest.sh"
con prepared switch "rm $A" "no result of job A" "from jobs/iram.sh"; con prepared switch "echo 'BOOTLOADER: NOT USABLE FOR THE GATE' >>$A" "job A says no" "from jobs/iram.sh"
con prepared switch "sed -i 's/gate.4k ...../gate.4k zzzzz/' $A" "job A was made with another gate" "from jobs/iram.sh"; con prepared switch "sed -i 's/REGISTER: 0/REGISTER: 1/' $A" "the register was not empty" "was not empty"
con gate default-ours "rm $G/trials" "no trial" "only 0 different starts"; con gate default-ours "sed -i 's/ours=...../ours=zzzzz/' $G/trials" "trials of another kernel" "only 0 different starts"
con gate default-ours "sed -i 3d $G/trials" "two trials" "only 2 different starts"; con gate default-ours "sed -i 's/000[123]$/0001/' $G/trials" "one trial written three times" "only 1 different starts"; con gate default-ours "sed -i 's/ boot=.*//' $G/trials" "lines that name no start" "only 0 different starts"
con prepared switch "sed -i '1iKINDLE: id=0123456789ab bootloader=x day=2026-12-26' $G/job-a.txt" "job A is from another Kindle" "from another Kindle"; con gate trial "sed -i '1i23:00:00 x\\nKINDLE: id=0123456789ab bootloader=x day=2026-12-26' $G/job-c.txt" "job C is from another Kindle" "from another Kindle"
con gate default-ours "sed -i 's/gate=...../gate=zzzzz/' $G/trials" "trials behind another gate" "only 0 different starts"
con gate default-ours "rm $G/job-c.txt" "no result of job C" "from jobs/mark.sh"; con gate default-ours "echo 'MARK: HOLDS over: ordered chip' >$G/job-c.txt" "job C without the chip's time" "--with-timeout"
con gate default-ours "echo 'MARK: DOES NOT HOLD' >>$G/job-c.txt" "the mark does not hold" "from jobs/mark.sh"
con prepared trial : "no gate" "prepare and switch first"; con ours trial : "ours is the default" "must be the default"; con gate trial "rm $G/job-c.txt" "no result of job C" "from jobs/mark.sh"
con gate trial "rm $G/chip.txt" "no --chip" "from kexec-boot"; con gate trial "echo 'chip: NOT PROVEN, refused' >>$G/chip.txt" "--chip not passed" "from kexec-boot"
con gate trial "rm $C/boot/enabled" "swyr is off" "switched off"; con gate trial ": >proc/mounts" "no books drive" "not mounted"; con gate trial "echo 02345678 >t/lpgr" "a mark that is not the gate's" "not from the gate"
con gate trial ": >mnt/us/kindle-os/kindle-os.img.sha256" "the second lock is open" "second lock"; rm mnt/us/kindle-os/kindle-os.img.sha256
con prepared default-amazon : "no gate" "first gate is not in the slot"; cp /gate $D; printf 'swyr gate C' | dd of=$D bs=1 seek=$((AT + 32)) conv=notrunc 2>/dev/null; cp $D /gate-c; con gate-c default-amazon : "the gate of stage C is in the slot" "first gate is not in the slot"
cp /gate $D; hurt $((0x500000 + 3000000)); r; step trial; no "trial with a damaged kernel"
# the trial itself: all its rules, then the mark, then one ordered restart
cp /gate $D; good; fresh; : >$C/trust-boot; echo 1 >$C/tries; : >$C/unheard; : >mnt/us/BOOT_STOCK; : >mnt/us/RESCUE; : >mnt/us/rescue.txt; : >mnt/us/rescue-book.epub; echo 06280168 >t/lpgr; step trial
[ $c = 137 ] && grep -q "done: trial" t/said && [ "$(cat t/reboots)" = "reboot  mark 06200168" ] && ok "trial: the mark is once, one ordered restart" || bad "trial: code $c $(cat t/said t/reboots)"
l=$(ls $C/trust-boot $C/tries $C/unheard mnt/us/BOOT_STOCK mnt/us/RESCUE mnt/us/rescue.txt var/run/kos-gate-trial proc/kos-gate 2>/dev/null); [ -z "$l" ] && [ -e $C/boot/trial ] && [ -e mnt/us/rescue-book.epub ] && ok "trial: nothing is left that would hold it, one bad start counts as three" || bad "trial left $l"
! grep -v '^[[:space:]]*#' /gate-slot.sh | grep -q wdog_rst && ok "gate-slot.sh never orders the chip's own reset" || bad "gate-slot.sh uses wdog_rst"
keep gate "after the order for a trial"; rm var/run/kos-slot/pid; rmdir var/run/kos-slot
# what our kernel's system calls when a start proved good. It has no slot to write
p() { cp t/lpgr /l; export QEMU_UNAME=${1:-2.6.31-rt11-kos}; run - - passed; export QEMU_UNAME=2.6.31-rt11-lab126; }
ref() { [ $c = 3 ] && cmp -s t/lpgr /l && [ ! -s $G/trials ] && [ ! -e proc/kos-gate ] && ok "refused, passed, $1: $(grep REFUSED t/said | cut -c10-)" || bad "not refused, passed, $1: $c $(cat t/said)"; }
: >$G/trials; echo 06240168 >t/lpgr
p; ref "no good start yet"; : >run/kos/healthy; echo 3 >$C/tries; p; ref "the reader has not run for 300 s"; rm $C/tries; p; ref "a trial without a real login"
echo 10.55.0.1 >run/kos/login-ok; p 2.6.31-rt11-lab126; ref "under Amazon's kernel"
p; [ $c = 0 ] && [ "$(cat t/lpgr)" = 00000000 ] && grep -q "^PASSED gate=$(want gate.4k) ours=$(want ours.img) 20" $G/trials && [ ! -e $G/trial-open ] && ok "passed: the record is written, the mark away" || bad "passed: $c $(cat t/said $G/trials)"
echo 06280168 >t/lpgr; p; [ $c = 3 ] && [ "$(cat t/lpgr)" = 06280168 ] && ok 'passed never takes "failed" away' || bad "failed was taken away"
grep -q " boot=$(cat proc/sys/kernel/random/boot_id)$" $G/trials && ok "the record names its start" || bad "no start in the record: $(cat $G/trials)"
# F4: kos-health and install-b.sh call it for the same start, at the same moment or one after the other
again() { echo "gate=$(want gate.4k) ours=$(want ours.img)" >$G/trial-open; echo 06240168 >t/lpgr; }
for pair in same after; do start_of 8; : >$G/trials; again; export QEMU_UNAME=2.6.31-rt11-kos
	chroot $R /bin/sh /t/gate-slot.sh - - passed >t/one 2>&1 </dev/null & o=$!; [ $pair = same ] || { wait $o; r=$?; again; }; chroot $R /bin/sh /t/gate-slot.sh - - passed >t/two 2>&1 </dev/null; b=$?; [ $pair = after ] || { wait $o; r=$?; }
	export QEMU_UNAME=2.6.31-rt11-lab126; [ "$r $b $(wc -l <$G/trials | tr -d ' ') $(cat t/lpgr)" = "0 0 1 00000000" ] && [ ! -e var/run/kos-slot ] && [ ! -e proc/kos-gate ] && ok "passed, two calls for one start, $pair: both say yes, one record" || bad "two calls, $pair: $r $b $(cat t/one t/two $G/trials)"
done
cp /gate $D; r; step default-ours; no "default-ours after one trial that two programs reported"
for i in 6 7; do start_of $i; again; p; done; [ "$(wc -l <$G/trials | tr -d ' ')" = 3 ] && ok "two more starts, two more records" || bad "records: $(cat $G/trials)"
run - - starts; [ "$c $(cat t/said)" = "0 3 gate=$(want gate.4k) ours=$(want ours.img)" ] && ok "starts: $(cut -c1-24 t/said)" || bad "starts: $(cat t/said)"
cp /gate $D; fresh; step default-ours; is "default-ours with the records that passed wrote" 0 "done: default-ours" ours
start_of 5; echo 06240168 >t/lpgr; rm run/kos/login-ok; p; [ $c = 0 ] && [ "$(cat t/lpgr)" = 00000000 ] && [ "$(wc -l <$G/trials | tr -d ' ')" = 4 ] && [ -s $G/default-open ] && ok "ours the default: an ordinary good start leaves its record too, ten of them are asked for by stage C" || bad "no record of an ordinary start: $c $(cat t/said $G/trials)"
fresh; step default-amazon; [ ! -e $G/default-open ] && ok "with Amazon's the default no more" || bad "default-open is still there"; echo x >run/kos/login-ok
# F3: Amazon's kernel behind the gate is damaged. The gate stays, whatever happens
cp /o/amazon t/stock.img; rep() { run - - repair "${1:-/t/stock.img}"; }
broken() { cp /$1 $D; hurt 2000000; hurt 3000000; }
for from in gate ours; do
	broken $from; fresh; rep; is "repair, $from" 0 "done: repair" $from; cmp -s $D /$from && ok "the slot is what it was before the damage" || bad "repair leaves another slot"
	for x in "1:1" "1:600" "1:"; do broken $from; fresh; echo ${x%:*} >t/cut; echo ${x#*:} >t/blocks; rep; [ $c = 137 ] || bad "repair not cut off: $c $(cat t/said)"; [ "$x" = 1: ] && m=$from || m=oursonly; keep $m "cut off, repair, $from, after ${x#*:} blocks"; ok "cut off, repair, $from, after ${x#*:} blocks"; done
	fresh; rep; is "repair again, $from" 0 "nothing to repair" $from
done
! grep -q " at 0," t/writes && ok "the first block is never written" || bad "repair wrote the first block"
cp /gate $D; hurt $((0x4A0000 + 100)); fresh; rep; is "repair, only the copy of the first sector" 0 "done: repair" gate; cmp -s $D /gate || bad "another slot"
QEMU_UNAME=2.6.31-rt11-kos; broken ours; fresh; rep; is "repair, under our kernel, as stage.sh needs it" 0 "done: repair" ours; QEMU_UNAME=2.6.31-rt11-lab126
broken gate; r; echo 0 >$X/platform/aplite_charger.0/connected; echo 49 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity; rep; no "repair, no cable and 49 %"; good
broken gate; r; { cat t/stock.img | head -c 3000000; echo x; } >t/half; rep /t/half; no "repair, from a file that is not whole"; r; rep /t/none; no "repair, no file"
cp /prepared $D; hurt 2000000; r; rep; no "repair, no gate"
cp /gate $D; r; hurt 1000; cp $D /was; rep; [ $c = 4 ] && cmp -s $D /was && [ ! -s t/writes ] && ok "repair, the bytes right behind the gate: nothing written, $(tail -1 t/said | cut -c1-80)" || bad "repair, block 0: $c $(cat t/said)"
broken gate; fresh; echo "1 2 3" >t/lost; rep; [ $c = 4 ] && ok "repair that does not go in: code 4, the gate goes on with ours" || bad "repair lost: $c"; keep oursonly "repair that did not go in"; rm -f t/half t/stock.img; good; echo 06280168 >t/lpgr
fresh; echo x >$G/trial-open; run - - clear; [ ! -e $G/trial-open ] && ok "clear takes the open trial away as well" || bad "clear leaves the open trial"; [ $c = 0 ] && grep -q "the mark was: 06280168 failed" t/said && [ "$(cat t/lpgr)" = 00000000 ] && ok "clear, after a trial that failed" || bad "clear: $(cat t/said)"
cp /gate $D; good; fresh; : >t/stuck; step trial; is "trial, the register takes nothing" 4 "did not take the mark" gate; [ ! -s t/reboots ] && [ ! -e $G/trial-open ] && ok "then no restart and no open trial" || bad "restart after a mark that was not taken"; good
# two writers at once; a lock of one that died; the caller's own lock
cp /none $D; fresh; for i in one two; do chroot $R /bin/sh /t/gate-slot.sh /box $SUM prepare >t/$i 2>&1 </dev/null & one[${#one[@]}]=$!; done; wait ${one[@]}
[ "$(cat t/one t/two | grep -c 'done: prepare')" = 1 ] && [ "$(cat t/one t/two | grep -c 'another write is going on')" = 1 ] && [ ! -e var/run/kos-slot ] && ok "two writers at once: one writes, the other is refused, the lock is gone after it" || bad "two writers: $(cat t/one t/two)"
mkdir var/run/kos-slot; echo 999999 >var/run/kos-slot/pid; cp /prepared $D; fresh; step switch; is "the lock of a writer that died" 0 "done: switch" gate
mkdir var/run/kos-slot; echo 'echo $$ >/var/run/kos-slot/pid; /bin/sh /t/gate-slot.sh "$@"; exit $?' >t/caller; cp /prepared $D; fresh; chroot $R /bin/sh /t/caller /box $SUM switch >t/said 2>&1; c=$?; is "called by a program that has the lock" 0 "done: switch" gate
[ -e var/run/kos-slot/pid ] && ok "the caller's lock is left to it" || bad "the caller's lock is gone"; rm -f var/run/kos-slot/pid; rmdir var/run/kos-slot
# the real program without the made-up one, and what it asks the kernel for
cp /o/box/* box/; cp /prepared $D; good; fresh; run /box $REAL switch; is "switch with the real kos-sector" 0 "done: switch" gate
cp /prepared $D; chroot $R /usr/bin/qemu-arm-static -strace /box/kos-sector /dev/mmcblk0 520 <box/gate.4k >t/said 2>&1; c=$?
w=$(grep -aE 'write|sync' t/said); [ $c = 0 ] && [ "$(grep -ac . <<<"$w")" = 1 ] && grep -aqE 'pwrite64\(3,.*,512,' <<<"$w" && grep -aq 'O_DIRECT' t/said && ok "kos-sector writes once, 512 bytes, past the cache" || bad "kos-sector: $c $(cat t/said)"
cmp -s $D /gate && ok "and nothing but that sector changes" || bad "kos-sector wrote something else"
chroot $R /box/kos-sector /dev/mmcblk0 520 </dev/null >/dev/null 2>&1; [ $? = 3 ] && cmp -s $D /gate && ok "kos-sector without 512 bytes writes nothing" || bad "kos-sector with nothing to write"
cp $D dev/other; for x in "/dev/mmcblk0 0" "/dev/mmcblk0 519" "/dev/mmcblk0 521" "/dev/mmcblk0 0520" "/dev/mmcblk0 -520" "/dev/mmcblk0" "/dev/other 520" "/dev/../dev/mmcblk0 520"; do
	chroot $R /box/kos-sector $x <box/amazon.4k >t/said 2>&1; [ $? = 3 ] && cmp -s $D /gate && cmp -s dev/other /gate && ok "kos-sector $x: refused, nothing written" || { bad "kos-sector takes $x"; cp /gate $D; cp /gate dev/other; }
done; rm dev/other

[ $fail = 0 ] && echo "WRITER CASES PASSED" || echo "WRITER CASES FAILED"
exit $fail
