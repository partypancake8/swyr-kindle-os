#!/bin/bash
# In a throwaway kindle-os-tools container (check.sh starts it). Runs the rescue ramdisk taken out of a
# uImage as the first program of a real 2.6.31 on QEMU's Cortex-A8 board, with a storage chip laid out like
# the Kindle's and a small stand-in for the system on partition 1.
# The guest's clock is its own: while nothing happens in it, QEMU jumps to the next timer. So the
# 10 and 30 minutes are the real ones of the shipped script, and take seconds here.
# Mounts: /ramdisk.cpio, /zImage (test/build-board.sh), /o (logs, kept). Standard input: the private half of the
# spare key, which so never lies in a file outside its folder. PANIC: the words about crashes in the uImage's own command line
# usage: cases.sh [case ...]     NEXT=1: also the cases that came with rescue 5 to 7, next_*. Those fail on rescue 4
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
M=1048576
mkdir -p /m/r /m/sys && cd /m
( cd r && cpio -idm --quiet --no-absolute-filenames bin/busybox </ramdisk.cpio 2>/dev/null )
( umask 077; cat >/m/spare )

# ---- the parts of the storage chip
mkdir -p sys/{bin,sbin,usr/sbin,proc,sys,run,data,dev,p3}; cp r/bin/busybox sys/bin/; ln -s busybox sys/bin/sh
mknod sys/dev/console c 5 1; mknod sys/dev/null c 1 3; mknod sys/dev/mmcblk0p3 b 179 3
printf '#!/bin/sh\n' >sys/usr/sbin/kos-health; chmod 755 sys/usr/sbin/kos-health
cat >sys/sbin/init <<'IN'
#!/bin/sh
b=/bin/busybox
$b mount -t proc proc /proc
echo "SYSTEM: up"
if [ "$board_sys" = hang ]; then while :; do $b sleep 1000; done; fi
$b mount -t sysfs sysfs /sys
F=/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed; [ ! -e $F ] || echo always >$F
if [ "$board_sys" = switch ]; then	# what swyr's boot switch does in Amazon's system
	$b mount -t ext3 /dev/mmcblk0p3 /p3 && $b rm -f /p3/kindle-os/unheard && $b umount /p3 && echo "SYSTEM: the boot switch was reached"
fi
if [ "$board_sys" = nap ]; then
	for i in 1 2 3; do $b sleep 400; echo mem >/sys/power/state && echo "SYSTEM: slept"; done
	$b sleep 900; echo "SYSTEM: ran on after sleeping"
fi
[ -s /run/rescue/settings-in-ram ] && echo "SYSTEM: was told that the settings are in RAM"
$b grep -q '^tmpfs /data tmpfs rw' /proc/mounts && echo hello >/data/x && echo "SYSTEM: /data is in RAM and can be written"
if [ "$board_sys" = good ]; then
	$b mount -t ext3 /dev/mmcblk0p3 /p3 && $b rm -f /p3/kindle-os/tries && echo "2026-12-26 12:00:00 310 s after power on: ran 300 s with KOReader, counter cleared" >>/p3/kindle-os/log/boot.log && $b umount /p3 && echo "SYSTEM: proved good, counter cleared"
fi
if [ "$board_sys" = stay ]; then $b sleep 1200; echo "SYSTEM: ran for 20 minutes"; fi
echo "SYSTEM: restarting"
$b reboot -f
IN
chmod 755 sys/sbin/init
OURS=6b6f732d-7077-4131-8000-000000000001 AMAZON=380c7f4e-6e00-41a1-a03f-9af1686e2334	# the numbers of the file systems
mke2fs -q -F -t ext3 -U $OURS -d sys sys.img 12M 2>/dev/null
mkdir empty; mke2fs -q -F -t ext3 -U $OURS -d empty empty.img 12M 2>/dev/null
mkdir -p p3/kindle-os/log; for i in $(seq 60); do head -c 3000 /dev/urandom >p3/kindle-os/log/$i; done
mke2fs -q -F -t ext3 -I 128 -O ^resize_inode,^dir_index -d p3 p3.img 64M 2>/dev/null
truncate -s 512M card
printf 'label: dos\nstart=131072,size=358400,type=83\nstart=491520,size=65536,type=83\nstart=557056,size=131072,type=83\nstart=688128,size=262144,type=c\n' | sfdisk -q card
dd if=sys.img of=card bs=$M seek=64 conv=notrunc,sparse 2>/dev/null
dd if=p3.img of=card bs=$M seek=272 conv=notrunc,sparse 2>/dev/null
truncate -s 128M p4.img; printf 'label: dos\nstart=16,type=c\n' | sfdisk -q p4.img
truncate -s $((128 * M - 8192)) fat.img; mkfs.fat -F 32 fat.img >/dev/null
dd if=fat.img of=p4.img bs=8192 seek=1 conv=notrunc,sparse 2>/dev/null
dd if=p4.img of=card bs=$M seek=336 conv=notrunc,sparse 2>/dev/null

# ---- for one case, in a folder and a process of its own
put_p1() { dd if="$1" of=card bs=$M seek=64 conv=notrunc 2>/dev/null; }
get_p3() { dd if=card of=p3.now bs=$M skip=272 count=64 2>/dev/null; }
# before a change from outside: what the last start left in the journal goes in first, or the next start would put it over the change
replay_p3() { get_p3; e2fsck -p p3.now >/dev/null 2>&1; }
put_p3() { dd if=p3.now of=card bs=$M seek=272 conv=notrunc 2>/dev/null; }
note() { get_p3; e2fsck -fy p3.now >/dev/null 2>&1; debugfs -R "cat /kindle-os/$1" p3.now 2>/dev/null; }
set_tries() { replay_p3; echo "$1" >t; debugfs -w -R "rm /kindle-os/tries" p3.now >/dev/null 2>&1; debugfs -w -R "write t /kindle-os/tries" p3.now >/dev/null 2>&1; put_p3; }
books() { # books FILE NAME: a file on the books drive
	[ -e fat.img ] || cp --sparse=always ../fat.img .
	case $2 in */*) mmd -D s -i fat.img "::${2%/*}" >/dev/null 2>&1 </dev/null ;; esac
	mcopy -o -i fat.img "$1" "::$2"
	cp --sparse=always ../p4.img p4.img; dd if=fat.img of=p4.img bs=8192 seek=1 conv=notrunc 2>/dev/null
	dd if=p4.img of=card bs=8192 skip=1 seek=$((336 * 128 + 1)) conv=notrunc 2>/dev/null	# not over the notes before the volume
}
N=0
more() { # more PATH SCRIPT: the ramdisk, with that program in it replaced
	mkdir -p more/${1%/*}; printf '#!/bin/busybox sh\n%s\n' "$2" >more/$1; chmod 755 more/$1
	{ cat /ramdisk.cpio; ( cd more && echo $1 | cpio -o -H newc --quiet ); } >ramdisk.more
	RD=$PWD/ramdisk.more
}
start() { # start [kernel options]: a power on
	N=$((N + 1)); L=$PWD/start$N.log
	qemu-system-arm -M realview-pb-a8 -m 256 -icount shift=3,align=off,sleep=off -kernel /zImage -initrd ${RD:-/ramdisk.cpio} -display none -no-reboot \
		-audiodev none,id=n -serial file:$L -drive file=card,if=sd,format=raw -nic user,hostfwd=tcp:127.0.0.1:$PORT-:2223 \
		-append "console=ttyAMA0 ip=10.0.2.15::10.0.2.2:255.255.255.0::eth0:off root=/dev/mmcblk0p1 ro KOS_ROOTDEV=/dev/mmcblk0p1 $PANIC $*" 2>>qemu.err &
	Q=$!
}
# waits for a line in the log, at most until the guest's clock shows MINUTE
until_log() { # until_log MINUTE PATTERN
	w=0
	while [ $w -lt 6000 ]; do
		grep -aqE "$2" $L 2>/dev/null && return 0
		grep -aqE "board: minute $1[^0-9]*\$" $L 2>/dev/null && return 1
		grep -aqE 'board: (reset|the watchdog)' $L 2>/dev/null && { grep -aqE "$2" $L; return; }
		kill -0 $Q 2>/dev/null || return 1
		sleep 0.1; w=$((w + 1))
	done; echo "      gave up waiting"; return 1
}
stop() { kill $Q 2>/dev/null; wait $Q 2>/dev/null; }
has() { tr -d '\r\000' <$L | grep -aqE "$1"; }
when() { tr -d '\r\000' <$L | grep -aE "^(<[0-9]>)?\[ *[0-9.]+\] $1" | head -1 | sed -E 's/^(<[0-9]>)?\[ *([0-9]*).*/\2/'; }	# second of a kernel message
between() { [ -n "$1" ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }
# says how the command before it ended, so there must be no $(...) in its text
is() { if [ $? = 0 ]; then echo "ok    $NAME: $1"; else echo "FAIL  $NAME: $1"; fi; }
STAY='staying in rescue'
UP='SYSTEM: up'
login() { ssh -p $PORT -i /m/spare -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=30 root@127.0.0.1 "$@"; }

# ---- the cases. New ones fail on the first rescue system, "kept" ones pass on both.
kept_normal() {
	start; until_log 3 'SYSTEM: restarting'; is "a healthy Kindle starts the system"; stop
	[ "$(note tries)" = 1 ]; is "and the start is counted"
	start board_sys=good; until_log 3 'counter cleared'; until_log 3 'Restarting system'; stop; [ -z "$(note tries)" ]; is "the system can clear the count"
	set_tries 3; start; until_log 3 "$STAY: the last three starts did not prove good"; is "after three starts that were not good the fourth stays"; stop
}
new_retry() {
	set_tries 3
	for round in 1 2 3; do
		start board_sys=bad; until_log 15 'Restarting system'; is "round $round: no login, a normal start is tried"
		s=$(when 'rescue: staying'); t=$(when 'rescue: trying'); between "$((${t:-0} - ${s:-0}))" 598 620; is "round $round: 10 minutes after rescue began (${s:-?} s, ${t:-never} s)"
		stop; start board_sys=bad; until_log 3 'SYSTEM: restarting'; is "round $round: the system is started, and fails"; stop
	done
	start; until_log 15 'Restarting system'; stop
	start board_sys=good; until_log 3 'counter cleared'; is "round 4: this time the start is good"; until_log 3 'Restarting system'; stop
	start; until_log 3 "$UP"; is "after that it starts normally again"; stop
}
new_button() {
	set_tries 3; start board_button=60; until_log 5 'Restarting system'; t=$(when 'rescue: trying'); p=$(when 'board: power button')
	between "${t:-0}" "${p:-1}" "$((${p:-0} + 3))"; is "a press of the power button restarts at once (pressed ${p:-?} s, tried ${t:-never} s)"; stop
	start; until_log 3 "$UP"; is "and the system is started"; stop
}
new_unwritable() {
	set_tries 3; get_p3; debugfs -w -R 'set_inode_field /kindle-os/tries flags 0x10' p3.now >/dev/null 2>&1; put_p3	# a counter that cannot be changed
	start board_sys=bad; until_log 15 'SYSTEM: restarting'; has 'starting from here' && has "$UP"; is "a counter that cannot be written: after 10 minutes the system is started without a restart"; stop
}
BITE='board: the watchdog restarts the board'
kept_no_bite() {
	start board_sys=stay; until_log 25 'SYSTEM: ran for 20 minutes|SYSTEM: restarting'; has 'ran for 20 minutes' && has 'board: minute 19' && ! has "$BITE"
	is "a normal system start is left alone by the watchdog for 20 minutes"; stop
}
new_stuck_init() {
	start rdinit=/bin/cat; until_log 15 "$BITE"; r=$?; t=$(when "$BITE")
	[ $r = 0 ] && between "${t:-0}" 200 250; is "the first program waits for ever before it did anything: watchdog restart (${t:-never} s after the start, promised 250)"; stop
}
new_stuck_later() {
	more sbin/ifconfig 'while :; do sleep 1000; done'
	start; until_log 15 "$BITE"; r=$?; t=$(when "$BITE")
	[ $r = 0 ] && between "${t:-0}" 100 140; is "rescue's init waits for ever before the login is up: watchdog restart (${t:-never} s after the start)"; stop
}
new_stuck_rescue() {
	set_tries 3; start; until_log 3 "$STAY"
	# the program that looks for the cable hangs, and with it process 1, while somebody is logged in
	for t in 1 2 3; do o=$(login 'mv /bin/cat /bin/cat.old; printf "#!/bin/busybox sh\nwhile :; do sleep 1000; done\n" >/bin/cat; chmod 755 /bin/cat; echo in; sleep 900; echo "board: login ends" >/dev/kmsg' 2>&1); case "$o" in in*) break ;; esac; sleep 1; done
	has 'board: login ends' && ! has "$BITE"; is "rescue hangs during a login: no restart as long as somebody is logged in (15 minutes)"
	until_log 40 "$BITE"; r=$?; t=$(when "$BITE"); s=$(when 'board: login ends')
	[ $r = 0 ] && between "$((${t:-0} - ${s:-0}))" 100 260; is "after the login ended the watchdog restarts it (${s:-?} s, ${t:-never} s)"; stop
}
new_crash_init() {
	start rdinit=/bin/false; until_log 15 'board: reset'; r=$?; s=$(when 'Kernel panic'); t=$(when 'board: reset')
	[ $r = 0 ] && between "$((${t:-0} - ${s:-0}))" 9 12; is "a crash before the first program did anything: restart after 10 s (${s:-?} s, ${t:-never} s)"; stop
}
new_crash_driver() {
	set_tries 3; start board_oops=60; until_log 9 'board: reset|Restarting system'; r=$?; s=$(when 'board: a driver crashes'); t=$(when 'board: reset')
	[ $r = 0 ] && between "$((${t:-0} - ${s:-0}))" 9 12; is "a driver crashes in rescue: restart after 10 s (${s:-?} s, ${t:-never} s)"; stop
}
hung() { # one start of a system that hangs: ended by the watchdog within the window and 130 seconds more?
	start board_sys=hang; until_log 15 "$BITE|$STAY"; s=$(when 'rescue: starting /sbin/init'); t=$(when "$BITE")
	has "$UP" && between "$((${t:-0} - ${s:-0}))" 300 430
}
stays_after_hangs() { # stays_after_hangs REASON: the start after three hung ones
	start board_sys=hang; until_log 5 "$STAY|$UP"; has "$STAY: $1"; is "the fourth start stays in rescue"
	for t in 1 2 3; do o=$(login 'cat /run/why; ls /run/screen.lock' 2>&1); case "$o" in *screen.lock*) break ;; esac; sleep 1; done
	case "$o" in "$1"*screen.lock*) true ;; *) false ;; esac; is "with a login, and the reason given to the screen"; stop
	start board_sys=hang; until_log 15 'Restarting system'; s=$(when 'rescue: staying'); t=$(when 'rescue: trying')
	between "$((${t:-0} - ${s:-0}))" 598 620; is "without a login the next try is its own after 10 minutes (${s:-?} s, ${t:-never} s)"; stop
	hung; is "that one hangs as well and is ended"; stop
	start board_sys=hang; until_log 5 "$STAY|$UP"; has "$STAY: $1"; is "and the one after it stays in rescue again"; stop
}
new_system_hangs() {
	for i in 1 2 3; do hung; is "hung start $i of the system: the watchdog ends it (started ${s:-?} s, ended ${t:-never} s)"; stop; done
	stays_after_hangs "the last three starts did not prove good"
}
new_other_hangs() {
	start; until_log 3 "$UP"; v=$(tr -d '\r\000' <$L | sed -nE 's/.*Linux version ([^ ]*) .*/\1/p' | head -1); stop; [ -n "$v" ]; is "(kernel $v)"
	set_tries 0
	cp -a ../sys other; mv other/usr/sbin/kos-health kos-health; mkdir -p other/lib/modules/$v; echo x >other/lib/modules/$v/modules.dep
	mke2fs -q -F -t ext3 -U $AMAZON -d other other.img 12M 2>/dev/null; put_p1 other.img; p3_file '# swyr boot hook' system/fixup
	for i in 1 2 3 4; do start board_sys=switch; until_log 3 'boot switch was reached'; r=$?; until_log 3 'Restarting system'; stop; [ $r = 0 ]; is "Amazon's system, start $i that reaches the boot switch"; done
	[ "$(note tries)" = 0 ]; is "rescue leaves the boot switch's own counter alone"
	for i in 1 2 3; do hung; is "hung start $i before the boot switch: the watchdog ends it (started ${s:-?} s, ended ${t:-never} s)"; stop; done
	stays_after_hangs "Amazon's system hung in its last three starts"
}
kept_sleep() {
	start board_sys=nap; until_log 60 "SYSTEM: ran on after sleeping|$BITE"
	c=$(tr -d '\r\000' <$L | grep -ac 'SYSTEM: slept'); a=$(tr -d '\r\000' <$L | grep -ac 'board: awake')
	has 'SYSTEM: ran on' && ! has "$BITE" && [ "$c" = 3 ] && [ "$a" -ge 3 ]
	is "a system that said the word sleeps three times and runs on, the watchdog leaves it alone"; stop
}
kept_flag() {
	echo x >x; books x RESCUE
	start board_button=60; until_log 45 'Restarting system|power is off|SYSTEM'; [ $? != 0 ] && has "$STAY: a file named RESCUE" && has 'minute 45'
	is "a file RESCUE holds it for 45 minutes on cable power, the power button too, and the watchdog leaves it alone"; stop
}
new_battery() {
	set_tries 3
	for round in 1 2; do
		start board_cable=0; until_log 15 'Restarting system'; stop; start board_cable=0 board_sys=bad; until_log 3 'SYSTEM: restarting'; stop
	done
	d=$(note rescue-dark); between "${d:-0}" 1190 1260; is "without the cable the time in rescue is added up over restarts (${d:-0} s after two rounds)"
	start board_cable=0; until_log 15 'power is off|Restarting system'; t=$(when 'rescue: no cable'); has 'power is off'; is "and after 30 minutes together it switches off, at ${t:-?} s of the third round"; stop
	[ "$(note tries)" = 3 ]; is "the start counter is left as it was"
	get_p3; e2fsck -fn p3.now >/dev/null 2>&1; is "partition 3 is left clean"
}
new_battery_flag() {
	echo x >x; books x RESCUE
	start board_cable=0; until_log 45 'power is off|Restarting system'; has 'power is off'; r=$?; s=$(when 'rescue: staying'); t=$(when 'rescue: no cable')
	[ $r = 0 ] && between "$((${t:-0} - ${s:-0}))" 1795 1830; is "held by a file RESCUE without the cable it switches off after 30 minutes (${s:-?} s, ${t:-never} s)"; stop
}
new_login() {
	set_tries 3; start; until_log 3 "$STAY"
	for t in 1 2 3; do o=$(login 'echo in; cat /run/why' 2>&1); case "$o" in in*) break ;; esac; sleep 1; done
	case "$o" in in*) true ;; *) false ;; esac; is "the spare key logs in"
	until_log 58 'Restarting system'; [ $? != 0 ] && has 'minute 58'; is "after a login no start is tried for a while"
	until_log 90 'Restarting system'; r=$?; t=$(when 'rescue: trying'); [ $r = 0 ] && between "${t:-0}" 3600 3700; is "but an hour after the last login it is (${t:-never} s)"; stop
}
new_hold() {
	set_tries 3; start; until_log 3 "$STAY"
	for t in 1 2 3; do o=$(login 'echo "test: half written" >/run/hold; leave-rescue' 2>&1); case "$o" in not*) break ;; esac; sleep 1; done
	case "$o" in "not restarting"*) true ;; *) false ;; esac; is "leave-rescue refuses while a kernel is half written"
	until_log 90 'Restarting system|power is off'; [ $? != 0 ] && has 'minute 90'; is "and nothing restarts or switches off by itself"; stop
}
new_settings_damaged() {
	get_p3; debugfs -w -R 'clri /kindle-os/log' p3.now >/dev/null 2>&1; debugfs -w -R 'ssv state 2' p3.now >/dev/null 2>&1; put_p3
	e2fsck -p p3.now >/dev/null 2>&1; [ $? -ge 4 ]; is "(the test's damage is more than e2fsck -p repairs)"
	start; until_log 10 "SYSTEM: restarting|$STAY"; has "$UP"; is "damaged settings partition: the system is started"; stop
	get_p3; e2fsck -p p3.now >/dev/null 2>&1; e2fsck -fn p3.now >fsck.log 2>&1; is "and the partition is repaired"
	start; until_log 3 "$UP"; is "and the next start is a normal one"; stop
}
new_settings_gone() {
	dd if=/dev/urandom of=card bs=$M seek=272 count=64 conv=notrunc 2>/dev/null
	start; until_log 10 "SYSTEM: restarting|$STAY"; has "$UP"; is "settings partition beyond repair: the system is started anyway"
	has 'SYSTEM: was told that the settings are in RAM'; is "it is told so"
	has 'SYSTEM: /data is in RAM and can be written'; is "it has a /data in RAM"; stop
}
sums() { sha256sum "$1" | sed "s/ .*/  kindle-os.img/" >sum; books "$1" kindle-os/kindle-os.img; books sum kindle-os/kindle-os.img.sha256; }
garbage() { head -c 12582912 /dev/urandom >garbage; dd if=/dev/zero of=garbage bs=4096 count=1 conv=notrunc 2>/dev/null; put_p1 garbage; }	# no file system to be seen
p3_file() { replay_p3; echo "$1" >t; debugfs -w -R "mkdir /${2%/*}" p3.now >/dev/null 2>&1; debugfs -w -R "write t /$2" p3.now >/dev/null 2>&1; put_p3; }	# p3_file TEXT PATH
mark() { p3_file yes kindle-os/system-is-swyr; }
same_p1() { dd if=card bs=$M skip=64 count=12 2>/dev/null | cmp -s - "$1"; }
new_system() {
	sums ../sys.img; garbage; mark; set_tries 3
	start; until_log 10 "SYSTEM: restarting|$STAY"; has "$UP"; is "bad system partition: written again from the books drive and started"; stop
	dd if=card bs=$M skip=64 count=12 2>/dev/null | cmp -s - ../sys.img; is "partition 1 is the image, byte for byte"
	[ "$(note tries)" = 1 ]; is "its starts are counted from one"
	start board_sys=good; until_log 3 'Restarting system'; stop; start; until_log 3 'SYSTEM: restarting'; is "it goes on starting"; stop
	get_p3; e2fsck -p p3.now >/dev/null 2>&1; ! debugfs -R 'stat /kindle-os/rescue-rewrites' p3.now 2>/dev/null | grep -q Inode; is "after a good start the note about it is gone"
}
new_system_badsum() {
	sums ../sys.img; echo "$(printf '%064d' 0)  kindle-os.img" >sum; books sum kindle-os/kindle-os.img.sha256; garbage; mark
	start; until_log 10 "SYSTEM: up|$STAY"; has "$STAY: partition 1.*The copy on the books drive is damaged"; is "a copy with a wrong checksum is refused, and rescue says so"; stop
	dd if=card bs=$M skip=64 count=12 2>/dev/null | cmp -s - garbage; is "nothing was written"
}
new_system_once() {
	sums ../empty.img; garbage; mark
	start; until_log 9 'Restarting system'; [ $? != 0 ] && has "$STAY: partition 1.*did not help"; is "a rewrite that does not help: rescue says so and waits"
	[ "$(tr -d '\r\000' <$L | grep -acE '^(<[0-9]>)?\[.*rescue: system written and read back')" = 1 ]; is "it was written once"; until_log 15 'Restarting system'; stop
	for i in 2 3; do start; until_log 15 'Restarting system'; stop; done
	start; until_log 10 "$STAY"; has 'written again 3 times' && ! has 'system written and read back'; is "over several restarts it is written three times and then left alone"; stop
}
new_other_damaged() {
	mke2fs -q -F -t ext3 -U $AMAZON -d ../empty other.img 12M 2>/dev/null; put_p1 other.img; sums ../sys.img
	for m in no a; do
		[ $m = no ] || mark
		start; until_log 10 "$UP|$STAY"; has "$STAY: .*Partition 1 is not swyr's, it is left alone"; is "Amazon's damaged system, good copy and .sha256, $m mark: rescue stays and says why"; stop
		same_p1 other.img; is "and nothing was written over it"
	done
}
kept_ours_damaged() {
	put_p1 ../empty.img; sums ../sys.img; start; until_log 10 "$UP|$STAY"; has "$UP"; is "our own damaged system, no mark: written again and started"; stop
	same_p1 ../sys.img; is "partition 1 is the image"
}
new_blank() {
	sums ../sys.img; garbage; start; until_log 10 "$UP|$STAY"; has "$STAY: .*Nothing says that partition 1 was swyr's"; is "no file system on partition 1 and no mark: rescue stays and says why"; stop
	same_p1 garbage; is "and nothing was written"
	mark; start; until_log 10 "$UP|$STAY"; has "$UP"; is "the same with the mark: written and started"; stop
}
new_blank_no_settings() {
	sums ../sys.img; garbage; dd if=/dev/urandom of=card bs=$M seek=272 count=64 conv=notrunc 2>/dev/null
	start; until_log 10 "$UP|$STAY"; has "$STAY: .*Nothing says that"; is "no file system on partition 1 and no partition 3: rescue stays"; stop
	same_p1 garbage; is "and nothing was written"
}
new_other_system() {
	start; until_log 3 "$UP"; v=$(tr -d '\r\000' <$L | sed -nE 's/.*Linux version ([^ ]*) .*/\1/p' | head -1); stop
	cp -a ../sys other; mke2fs -q -F -t ext3 -U $AMAZON -d other bare.img 12M 2>/dev/null
	mkdir -p other/lib/modules/$v; echo x >other/lib/modules/$v/modules.dep; mke2fs -q -F -t ext3 -U $AMAZON -d other drivers.img 12M 2>/dev/null
	put_p1 drivers.img; start; until_log 3 "$UP|$STAY"; has "$STAY: Amazon's system cannot run under this kernel, swyr's start script"; is "Amazon's system with our drivers, without the hook: stays"; stop
	p3_file '# swyr boot hook' system/fixup
	put_p1 bare.img; start; until_log 3 "$UP|$STAY"; has "$STAY: Amazon's system cannot run under this kernel, it has no drivers for $v"; is "with the hook, without our drivers: stays"; stop
	put_p1 drivers.img; start; until_log 3 "$UP|$STAY"; [ -n "$v" ] && has "$UP"; is "with both: started"; stop
	set_tries 3; start; until_log 3 "$UP|$STAY"; has "$STAY: the last three starts"; is "with the stand-in for kos-health and the counter at 3: stays, as the kernel proof needs it"; stop
}
kept_broken() {
	garbage; start; until_log 10 "$STAY"; has "$STAY: partition 1"; is "bad system partition and no copy: stays"; stop
	truncate -s 0 card; truncate -s 512M card; start; until_log 5 "$STAY"; has "$STAY: the storage chip"; is "an empty storage chip: stays"; stop
}

# ---- with rescue 5 to 7. Its notes about crashes lie in the gap of partition 4, outside of every file system
raw() { dd if=card bs=512 skip=$((688128 + ${1:-8})) count=1 2>/dev/null | tr -d '\0'; }
crash_on() { more $1 "case \"\$*\" in $2) echo 1 >/sys/module/core/parameters/crash_now; sleep 1000 ;; esac; exec /bin/busybox ${1##*/} \"\$@\""; }	# crash_on PROGRAM WORDS
# three starts that crash, the fourth stays with a login; three_crashes THING REASON WORD
three_crashes() {
	for i in 1 2 3; do start; until_log 5 "board: reset|$STAY|$UP"; has 'board: reset'; is "$1 crashes the kernel, start $i: restart"; stop; done
	start; until_log 5 "$STAY|board: reset"; has "$STAY: $2 crashed or hung 3 times"; is "the fourth start leaves it alone and stays, and says why"
	enter 'echo in'; is "with a login"; stop
}
# sys2: another system of ours than the one on the card, as after an update
set_note() { replay_p3; echo "$2" >t; debugfs -w -R "rm /kindle-os/$1" p3.now >/dev/null 2>&1; debugfs -w -R "write t /kindle-os/$1" p3.now >/dev/null 2>&1; put_p3; }	# set_note NAME TEXT
sys2() { cp -a ../sys two; echo two >two/two; mke2fs -q -F -t ext3 -U $OURS -d two two.img 12M 2>/dev/null; }
crashing() { more sbin/mount 'case "$*" in *mmcblk0p1*) echo 1 >/sys/module/core/parameters/crash_now; sleep 1000 ;; esac; exec /bin/busybox mount "$@"'; }	# partition 1 crashes the kernel
enter() { for t in 1 2 3; do o=$(login "$1" 2>&1); case "$o" in in*) return 0 ;; esac; sleep 1; done; return 1; }	# the command must begin with: echo in
next_version() {
	set_tries 3; start; until_log 3 "$STAY"; has 'rescue: rescue 7, kernel'; is "it says which one it is"; stop
}
next_flag_first() {
	crashing; echo x >x; books x RESCUE
	start; until_log 5 "$STAY|board: reset|Restarting system"; has "$STAY: a file named RESCUE"; is "a partition 1 that crashes the kernel, and a file RESCUE: it stays, partition 1 was not touched"
	enter 'echo in'; is "with a login"; stop
	has 'keys that lie only there are not taken in'; is "its log says that keys on partition 1 are not taken in"
	[ -z "$(raw)" ]; is "and nothing stays noted"
}
next_crash_loop() {
	crashing; for i in 1 2 3; do start; until_log 5 "board: reset|$STAY"; has 'board: reset'; is "partition 1 crashes the kernel, start $i: restart"; stop; done
	start; until_log 5 "$STAY|board: reset"; has "$STAY: looking at partition 1 .the system. crashed or hung 3 times"; is "the fourth start leaves partition 1 alone and stays"
	enter 'echo in'; is "with a login"; stop
	start; until_log 15 'Restarting system|board: reset'; has 'Restarting system'; is "without a login it tries once more after 10 minutes"; stop; [ "$(raw)" = "swyr note system 2" ]; is "with one look left"
	start; until_log 5 "board: reset|$STAY"; stop; start; until_log 5 "$STAY|board: reset"; has "$STAY: looking at partition 1"; is "and when that crashes as well it stays again"; stop
	sums ../sys.img; RD=; start; until_log 10 "$UP|$STAY"; has "$UP" && has 'system written and read back'; is "with a copy on the books drive it writes partition 1 again and starts it"; stop
	[ -z "$(raw)" ]; is "and the note is gone"
}
next_crash_books() {
	crash_on sbin/mount '*vfat*loop6*'; three_crashes "the books drive" "looking at the books drive"; [ "$(raw)" = "swyr note books 3" ]; is "it is noted"
	start; until_log 15 'Restarting system|board: reset'; has 'Restarting system'; is "without a login it tries once more after 10 minutes"; stop
	start; until_log 5 "board: reset|$STAY"; has 'board: reset'; is "and when that crashes as well"; stop
	start; until_log 5 "$STAY|board: reset"; has "$STAY: looking at the books drive"; is "it stays again"; enter 'echo in; leave-rescue'; until_log 5 'Restarting system|board: reset'; has 'Restarting system'; is "leave-rescue does not touch the books drive either"; stop
	[ -z "$(raw)" ]; is "and clears the note"; RD=; start; until_log 3 "$UP|$STAY"; has "$UP"; is "once it is repaired the system starts"; stop
}
next_crash_settings() {
	crash_on sbin/mount '*mmcblk0p3*'; three_crashes "partition 3" "looking at partition 3 .settings."; [ "$(raw)" = "swyr note settings 3" ]; is "it is noted"
	start; until_log 15 'Restarting system|board: reset'; has 'Restarting system'; is "without a login it tries once more after 10 minutes"; stop; [ "$(raw)" = "swyr note settings 2" ]; is "with one look left"
	RD=; start; until_log 3 "$UP|$STAY"; has "$UP"; is "a fault that is gone by then: the system starts"; stop; [ -z "$(raw)" ]; is "and the note is gone"
}
next_crash_copy() {	# the books drive can be mounted, and crashes when the copy of the system is read
	sums ../sys.img; garbage; mark; more usr/bin/sha256sum 'mounted=$(grep -c " /mnt/us " /proc/mounts); [ "$mounted" = 0 ] || { echo 1 >/sys/module/core/parameters/crash_now; sleep 1000; }; exec /bin/busybox sha256sum "$@"'
	three_crashes "reading the copy of the system" "looking at the books drive"
}
next_crash_screen() {
	set_tries 3; crash_on sbin/insmod '*'; for i in 1 2 3; do start; until_log 5 'board: reset'; has "$STAY" && has 'board: reset'; is "the screen's driver crashes the kernel, start $i: restart"; stop; done
	start; until_log 5 'the screen crashed or hung 3 times|board: reset'; has 'the screen crashed or hung 3 times'; is "the fourth start leaves the screen alone"; until_log 5 'board: minute 3|board: reset'
	enter 'echo in'; is "and stays, with a login"; stop
}
next_unsaved_hangs() {	# partition 3 is gone, so "tries" cannot be counted, and the system hangs without it
	dd if=/dev/urandom of=card bs=$M seek=272 count=64 conv=notrunc 2>/dev/null
	for i in 1 2 3; do hung; is "no partition 3, hung start $i: the watchdog ends it (started ${s:-?} s, ended ${t:-never} s)"; stop; done
	start; until_log 5 "$STAY|$UP"; has "$STAY: partition 3 .settings. cannot be written"; is "the fourth start stays"; enter 'echo in'; is "with a login"; stop
	start board_cable=0; until_log 15 'Restarting system'; has 'Restarting system'; is "without a login and without the cable it goes on after 10 minutes"; stop; between "$(raw 10 | tr -dc 0-9)" 590 640; is "and the time on the battery is noted ($(raw 10))"
	start; until_log 3 "$UP|$STAY"; has "$UP"; is "the next one is a normal start"; stop
}
next_note_foreign() {	# something else in the gap of partition 4
	printf 'somebody' | dd of=card bs=512 seek=$((688128 + 9)) conv=notrunc 2>/dev/null
	start; until_log 6 "$UP|$STAY"; has "$UP" && has 'no start note: bytes 4096 to 5631'; is "something else in the gap before the books volume: said in the log, the system starts"; stop
	open_first; case "$(note start-note-off)" in *"not ours"*) true ;; *) false ;; esac; is "the reason stands on partition 3 for kos-health and the proof"
	[ "$(raw 9)" = somebody ] && [ -z "$(raw 8)" ]; is "and nothing is written there"
	dd if=/dev/zero of=card bs=512 seek=$((688128 + 9)) count=1 conv=notrunc 2>/dev/null; start; until_log 3 "$UP|$STAY"; has "$UP"; stop; [ -z "$(note start-note-off)" ]; is "once the gap is empty that word goes again, and the start does not wait"
}
open_first() { s=$(when 'rescue: Crashes of this start cannot be counted'); t=$(when 'rescue: starting /sbin/init|board: a driver crashes|board: reset'); between "$((${t:-0} - ${s:-0}))" 119 140; is "a login was open for two minutes before anything was looked at (${s:-?} s, ${t:-never} s)"; }
books_whole() { dd if=card bs=$M skip=336 count=128 2>/dev/null; }
no_table() {	# partition 4 as a computer formats it without a table: one FAT16 volume from byte 0, with something at 454 that reads as a start at 63
	truncate -s 128M p4.flat; mkfs.fat -F 16 -R 1 p4.flat >/dev/null; printf '\077\0\0\0' | dd of=p4.flat bs=1 seek=454 conv=notrunc 2>/dev/null
	head -c 3000000 /dev/urandom >book; mcopy -i p4.flat book ::book.epub; dd if=p4.flat of=card bs=$M seek=336 conv=notrunc 2>/dev/null
}
next_books_no_table() {
	no_table; for i in 1 2; do start board_sys=good; until_log 6 'SYSTEM: restarting'; is "a books partition without a table, start $i: the system starts"; stop; done
	open_first; has 'no start note: partition 4 begins with a volume'; is "its log says why nothing is noted"
	books_whole | cmp -s - p4.flat; is "not a byte of the volume is changed"; set_tries 3; start; until_log 6 "$STAY"; stop; books_whole | cmp -s - p4.flat; is "nor when rescue stays"
}
next_books_no_table_crash() {	# no note is possible, and partition 3 crashes the kernel at every start
	no_table; crash_on sbin/mount '*mmcblk0p3*'
	for i in 1 2 3 4 5; do start; until_log 1 'rescue: Crashes of this start cannot be counted'; enter 'echo in'; is "every start has its login first, start $i"; until_log 9 'board: reset'; has 'board: reset'; is "and then crashes"; stop; done
	start; until_log 1 'rescue: Crashes of this start cannot be counted'; enter 'echo in; sleep 400; echo "board: still in" >/dev/kmsg'; has 'board: still in'; is "whoever is in stays in, 400 s"; stop
	books_whole | cmp -s - p4.flat; is "not a byte of the volume is changed"
}
next_note_torn() {
	printf 'swyr n' | dd of=card bs=512 seek=$((688128 + 8)) conv=notrunc 2>/dev/null
	start; until_log 3 "$UP|$STAY"; has "$UP" && has 'one of ours was cut off'; is "a note of ours that was cut off is said and taken away, the system starts"; stop; [ -z "$(raw)" ]; is "nothing is left of it"
	printf 'swyr n' | dd of=card bs=512 seek=$((688128 + 9)) conv=notrunc 2>/dev/null; crash_on sbin/mount '*mmcblk0p3*'; three_crashes "partition 3, after another one," "looking at partition 3 .settings."
}
next_good_starts() {
	for i in 1 2 3; do start board_sys=good; until_log 3 'Restarting system'; stop; done; g=$(note kernel-starts); v=$(tr -d '\r\000' <$L | sed -nE 's/.*rescue: rescue [0-9]+, kernel [^ ]+ (#.*)$/\1/p' | head -1)
	[ -n "$v" ] && [ "$g" = "2 started $v" ]; is "good starts of this kernel are counted: $g"
	start; until_log 3 'SYSTEM: restarting'; stop; start; until_log 3 'SYSTEM: restarting'; stop; case "$(note kernel-starts)" in "3 started #"*) true ;; *) false ;; esac; is "one that was not good does not count"
	set_note tries 0; start; until_log 3 'SYSTEM: restarting'; stop; case "$(note kernel-starts)" in "3 started #"*) true ;; *) false ;; esac; is "nor one whose counter somebody else took away: nobody called it good"
	set_tries 3; start; until_log 3 "$STAY"; stop; case "$(note kernel-starts)" in "0 left #"*) true ;; *) false ;; esac; is "three of those take the count back to 0"
	set_note tries 0; set_note kernel-starts "7 started #1 another kernel"; start; until_log 3 'SYSTEM: restarting'; stop; [ "$(note kernel-starts)" = "0 started $v" ]; is "the count of another kernel does not carry over"
	set_note kernel-starts "7 started $v"; echo x >x; books x RESCUE; start; until_log 3 "$STAY"; enter 'echo in; leave-rescue'; until_log 5 'Restarting system'; stop
	start; until_log 3 'SYSTEM: restarting'; stop; [ "$(note kernel-starts)" = "7 started $v" ]; is "the counter that leave-rescue clears is not taken for a good start"
}
next_writer_killed() {	# flash-root is killed hard, its mark /run/writing stays
	set_tries 3; start; until_log 3 "$STAY"
	enter 'echo in; { head -c 65536 /dev/zero; sleep 3; } | KOS_ROOTDEV=/dev/mmcblk0p1 flash-root - >/dev/null 2>&1 & sleep 1; kill -9 $(pidof flash-root); sleep 5; ls /run/writing; leave-rescue'
	case "$o" in *"not restarting"*) false ;; *"/run/writing"*restarting*) true ;; *) false ;; esac; is "flash-root was killed and left its mark: leave-rescue restarts all the same ($(echo $o))"; until_log 5 'Restarting system'; has 'Restarting system'; is "and it does"; stop
}
next_half_system() {
	cp -a ../sys half; mv half/usr/sbin/kos-health kos-health; mke2fs -q -F -t ext3 -U $OURS -d half half.img 12M 2>/dev/null; put_p1 half.img
	for i in 1 2 3; do start; until_log 3 'SYSTEM: restarting'; is "a system of ours without kos-health, start $i"; stop; done
	start; until_log 3 "$STAY|SYSTEM: restarting"; has "$STAY: the last three starts did not prove good"; is "its starts are counted, the fourth stays"; stop
}
WRITE='KOS_ROOTDEV=/dev/mmcblk0p1 flash-root - >/run/fr.log 2>&1; echo "board: $(tail -1 /run/fr.log)" >/dev/kmsg'
next_cut_off() {
	sys2; sums two.img; set_tries 3
	for n in 4096 65536 6000000; do
		start; until_log 3 "$STAY"; enter "echo in; mount-books ro; { head -c $n /mnt/us/kindle-os/kindle-os.img; sleep 40; sync; echo 'board: cut here' >/dev/kmsg; sleep 1000; } | { $WRITE; }" &
		e=$!; until_log 30 'board: cut here'; is "(flash-root got $n bytes, then the power goes)"; stop; wait $e
		dd if=card of=now.img bs=$M skip=64 count=12 2>/dev/null; ! debugfs -R 'ls /' now.img 2>/dev/null | grep -q sbin; is "$n bytes: what stands there cannot be mounted"
		start; until_log 10 "$UP|$STAY"; has "$UP" && has 'system written and read back'; is "$n bytes: the next start writes it from the books drive and starts it"; stop
		same_p1 two.img; is "$n bytes: partition 1 is the image"; put_p1 ../sys.img; set_note rescue-rewrites 0; set_tries 3
	done
}
next_button_writing() {
	sys2; sums two.img; set_tries 3
	start; until_log 3 "$STAY"; enter "echo in; mount-books ro; I=/mnt/us/kindle-os/kindle-os.img; { head -c 65536 \$I; sleep 5; : >/run/button; sleep 60; leave-rescue >/run/lr.log; tail -c +65537 \$I; } | { $WRITE; }; echo \"board: \$(cat /run/lr.log)\" >/dev/kmsg; [ -e /run/writing ] || echo 'board: nothing holds it' >/dev/kmsg; sleep 5" &
	e=$!; until_log 30 'board: nothing holds it|Restarting system'; ! has 'trying a normal start' && ! has 'Restarting system' && has 'board: system written and read back'; is "the button while flash-root writes: it writes on to the end"
	has 'board: not restarting: flash-root is writing'; is "leave-rescue refuses meanwhile"
	has 'board: nothing holds it'; is "afterwards nothing holds rescue any more"; stop; wait $e; same_p1 two.img; is "partition 1 is the image"
}
next_image_cut() {
	sys2; head -c 6000000 two.img >cut.img; books cut.img cut.img; set_tries 3
	start; until_log 3 "$STAY"; enter "echo in; mount-books ro; cat /mnt/us/cut.img | { $WRITE; }; sleep 5" & e=$!
	until_log 30 'board: (system|THE)'; has 'board: THE SYSTEM PARTITION IS NOT GOOD'; is "an image that is cut short is not called good"; stop; wait $e
	dd if=card of=now.img bs=$M skip=64 count=12 2>/dev/null; ! debugfs -R 'ls /' now.img 2>/dev/null | grep -q sbin; is "and cannot be mounted"
}

one() {
	NAME=$1; PORT=$2; RD=; mkdir -p /m/$1 && cd /m/$1 && cp --sparse=always ../card card
	$1 >out 2>err; echo done >>out
	mkdir -p /o/$1; cp out err qemu.err start*.log /o/$1/ 2>/dev/null; rm -f card p3.now p4.img p4.flat book fat.img garbage ramdisk.more other.img bare.img drivers.img two.img half.img now.img cut.img
}
kinds='new|kept'; [ -z "${NEXT:-}" ] || kinds='new|kept|next'
all=${*:-$(sed -nE "s/^(($kinds)_[a-z_]+)\(\) \{.*/\1/p" "$0")}
p=2300
for c in $all; do
	while (( $(jobs -r | wc -l) >= 4 )); do wait -n; done
	p=$((p + 1)); one $c $p &
done
wait
fail=0
for c in $all; do
	grep -v '^done$' /m/$c/out; grep -q '^FAIL' /m/$c/out && fail=1
	[ "$(tail -1 /m/$c/out)" = done ] && grep -q '^ok' /m/$c/out || { echo "FAIL  $c did not finish"; fail=1; }
done
[ $fail = 0 ] && echo "RESCUE CASES PASSED" || echo "RESCUE CASES FAILED"
exit $fail
