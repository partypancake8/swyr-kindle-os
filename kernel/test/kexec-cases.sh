#!/bin/bash
# In a throwaway kindle-os-tools container (check.sh starts it). Runs kexec/kexec-boot on the emulated board under a
# kernel whose watchdog driver is Amazon's, unchanged: it feeds for ever. The chip behind it is made up (test/build-board.sh).
# Swapped for that board: the board and version checks, the CPU speed files, the clock, a command line for the second kernel.
# Mounts: /ramdisk.cpio, /board (zImage, kos_kexec.ko), /kexec-boot, /kos-kexec, /stock (Amazon's system), /o (logs, kept)
# usage: kexec-cases.sh [case ...]
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
M=1048576
mkdir -p /m/add/x /m/p3 && cd /m
cp /board/kos_kexec.ko /kos-kexec add/x/; cp /board/zImage add/x/kernel
sed -e "s#^CPU=.*#CPU=/tmp/cpu#; s#^RTC=.*#RTC=/tmp/rtc#; s#MX50 YOSHIME#RealView#; s#= 2.6.31-rt11-lab126 \]#= \$(uname -r) ]#" \
	-e "s#--go kernel.img#--go kernel.img --append 'console=ttyAMA0 second=1'#" /kexec-boot >add/x/kexec-boot
cat >add/first <<'IN'
#!/bin/busybox sh
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
mount -t proc proc /proc; mount -t sysfs sysfs /sys
mkdir -p /dev/shm /var/local /tmp/cpu
until mount -t ext3 /dev/mmcblk0p3 /var/local; do usleep 500000; done
echo 0 >/proc/sys/kernel/panic; echo 0 >/proc/sys/kernel/panic_on_oops	# as under Amazon's system
echo 800000 >/tmp/cpu/cpuinfo_max_freq; echo ${test_speed:-800000} >/tmp/cpu/scaling_cur_freq; echo 1000000 >/tmp/rtc
T=/sys/devices/platform/mxc_wdt.0/mxc_wdt_timeout
( l=; while :; do n=$(cat $T); [ "$n" = "$l" ] || { echo "test: watchdog at $n seconds" >/dev/kmsg; [ "$test_do$n" != chipcrash5 ] || echo 1 >/sys/module/core/parameters/crash_now; }; l=$n; usleep 200000; done ) &
if [ "$test_do" = crash ]; then printf '#!/bin/busybox sh\nsleep 1000\n' >/bin/stop; chmod 755 /bin/stop; fi
case $test_do in
chip*) sh /x/kexec-boot --chip ;;
*) sh /x/kexec-boot --system /x/kernel ;;
esac
echo "test: kexec-boot returned $?" >/dev/kmsg
[ "$test_do" != crash ] || { sleep 8; echo 1 >/sys/module/core/parameters/crash_now; }
while :; do sleep 1000; done
IN
chmod 755 add/first add/x/kexec-boot add/x/kos-kexec
{ cat /ramdisk.cpio; ( cd add && find . | cpio -o -H newc --quiet ); } >rd
mke2fs -q -F -t ext3 -I 128 -O ^resize_inode,^dir_index -d p3 p3.img 64M 2>/dev/null
truncate -s 512M card
printf 'label: dos\nstart=131072,size=358400,type=83\nstart=491520,size=65536,type=83\nstart=557056,size=131072,type=83\nstart=688128,size=262144,type=c\n' | sfdisk -q card
dd if=p3.img of=card bs=$M seek=272 conv=notrunc,sparse 2>/dev/null

start() { # start [kernel options]
	L=$PWD/start.log
	qemu-system-arm -M realview-pb-a8 -m 256 -icount shift=3,align=off,sleep=off -kernel /board/zImage -initrd ../rd -display none -no-reboot \
		-audiodev none,id=n -serial file:$L -drive file=card,if=sd,format=raw -nic none -append "console=ttyAMA0 rdinit=/first $*" 2>>qemu.err &
	Q=$!
}
END='board: (reset|the watchdog restarts|the chip was told)|second=1'
over() { # waits until the board restarted, or the second kernel is up, or 8 minutes passed on its clock
	w=0
	while [ $w -lt 6000 ]; do
		grep -aqE "$END" $L 2>/dev/null && break
		grep -aqE 'board: minute 8' $L 2>/dev/null && break
		kill -0 $Q 2>/dev/null || break
		sleep 0.1; w=$((w + 1))
	done
	kill $Q 2>/dev/null; wait $Q 2>/dev/null
	dd if=card of=p3.now bs=$M skip=272 count=64 2>/dev/null; e2fsck -fy p3.now >/dev/null 2>&1
	debugfs -R "cat /kexec-boot.log" p3.now >kept 2>/dev/null
}
has() { tr -d '\r\000' <$L | grep -aqE "$1"; }
kept() { grep -q "$1" kept; }
when() { tr -d '\r\000' <$L | grep -aE "^(<[0-9]>)?\[ *[0-9.]+\] $1" | tail -1 | sed -E 's/^(<[0-9]>)?\[ *([0-9]*).*/\2/'; }
between() { [ -n "$1" ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }
is() { if [ $? = 0 ]; then echo "ok    $NAME: $1"; else echo "FAIL  $NAME: $1"; fi; }
WD='board: the watchdog restarts the board'; TOLD='board: the chip was told to restart the board'; JUMP='kos_kexec: starting the new kernel|second=1'

new_chip() {
	start test_do=chip; over; s=$(when 'test: watchdog at 5 seconds'); t=$(when "$WD")
	has "$WD" && between "$((${t:-0} - ${s:-0}))" 1 16; is "--chip: the chip restarts the board within 16 s (5 seconds set at ${s:-never}, restart at ${t:-never})"
	kept '^chip: armed rtc=1000000 boot=' && ! kept '^gave up'; is "the record is on partition 3 and has no \"gave up\""
	has 'kexec-boot returned 0' && ! has "$JUMP"; is "no jump"
}
new_chip_deaf() {
	start test_do=chip board_deaf=1; over; s=$(when 'test: watchdog at 5 seconds'); u=$(when 'test: watchdog at 127 seconds'); t=$(when 'board: reset')
	has 'board: reset' && between "$((${u:-0} - ${s:-0}))" 59 63; is "--chip with a chip that does nothing: after 60 s back to 127 and an ordinary restart (${s:-never} s, ${u:-never} s, ${t:-never} s)"
	kept '^gave up: chip: 60 seconds and no restart'; is "the record says \"gave up\""
	has 'kexec-boot returned 0' && ! has "$JUMP"; is "no jump"
}
new_chip_late() {
	start test_do=chip test_speed=160000; over
	kept '^gave up: the CPU' && ! kept '^chip: armed' && has 'board: reset' && ! has 'watchdog at 5 seconds' && ! has "$JUMP"; is "--chip with a step that fails before the test: restarts, not armed, no jump"
}
new_chip_crash() {
	start test_do=chipcrash board_deaf=1; over; s=$(when 'board: a driver crashes'); t=$(when 'board: reset')
	kept '^chip: armed' && has 'board: reset' && between "$((${t:-0} - ${s:-0}))" 55 65; is "--chip, a chip that does nothing and a driver that crashes after the record: the restart comes too late to count (${s:-never} s, ${t:-never} s)"
}
new_back_stuck() {
	start test_do=go test_speed=160000 board_stuck=1; over; s=$(when "board: a driver's shutdown is stuck"); t=$(when "$TOLD")
	has "$TOLD" && between "$((${t:-0} - ${s:-0}))" 15 25; is "giving up, and a driver's shutdown hangs the restart: the chip is told 20 s later (${s:-never} s, ${t:-never} s)"
}
new_jump_stuck() {
	start test_do=go board_stuck=1; over; s=$(when 'test: kexec-boot returned'); t=$(when "$TOLD")
	has "$TOLD" && between "$((${t:-0} - ${s:-0}))" 230 250; is "a driver's shutdown hangs the jump: the guard tells the chip after 240 s (${s:-never} s, ${t:-never} s)"
}
new_crash() {
	start test_do=crash; over; s=$(when 'board: a driver crashes'); t=$(when 'board: reset')
	has 'board: reset' && between "$((${t:-0} - ${s:-0}))" 9 12; is "a driver crashes before the jump: restart after 10 s (${s:-never} s, ${t:-never} s)"
}
kept_jump() {
	start test_do=go; over; has 'second=1'; is "--now still starts a kernel"
}
new_result() { # --chip-result with the Kindle's own shell and programs
	mkdir -p r; sed -e "s#^RTC=.*#RTC=$PWD/r/rtc#; s#^KEPT=.*#KEPT=$PWD/r/log#; s#/proc/uptime#$PWD/r/up#g; s#/var/log/messages#$PWD/r/messages#; s#{ dmesg; #{ #; s#/proc/sys/kernel/random/boot_id#$PWD/r/id#g" /kexec-boot >r/kb
	mkdir -p r/bin; for a in sh cat cut grep tail sed; do printf '#!/bin/sh\nexec qemu-arm-static -L /stock /stock/bin/busybox %s "$@"\n' $a >r/bin/$a; done; chmod 755 r/bin/*
	export QEMU_LD_PREFIX=/stock
	echo new-boot >r/id; echo 33.40 12.00 >r/up; echo '261225:072927 boot: C def:rst:reset=hard:version=268989' >r/messages
	one() { # one RTC TEXT-IN-ANSWER CODE SAYS [LOG LINE...]
		n=$1; a=$2; c=$3; m=$4; shift 4; rm -f r/log; [ $# = 0 ] || printf '%s\n' "$@" >r/log; echo $n >r/rtc
		o=$(PATH=$PWD/r/bin:$PATH qemu-arm-static -L /stock /stock/bin/busybox sh r/kb --chip-result 2>&1); k=$?
		[ $k = $c ] && case "$o" in *"$a"*) true ;; *) false ;; esac; is "--chip-result, $m"; echo "      $o" >&2
	}
	A='chip: armed rtc=5000 boot=old-boot'
	one 5053 PASSED 0 "restart 20 s after the record: passed" "drivers unloaded" "$A"
	one 5113 'began 80 seconds' 1 "restart 80 s after it, so by the guard or by hand: not proven" "$A"
	one 5030 'began -3 seconds' 1 "a clock that went back: not proven" "$A"
	one 5053 'the script restarted' 1 "\"gave up\": not proven" "$A" "gave up: chip: 60 seconds and no restart"
	one 5053 'no restart yet' 1 "still the same start: not proven" "chip: armed rtc=5000 boot=new-boot"
	one 5053 'did not get as far' 1 "no line of the test: not proven" "drivers unloaded"
	one 5053 'there is no' 1 "no record at all: not proven"
	echo '261225:072927 boot: I def:rbt:reset=user_reboot,version=268989:' >r/messages
	one 5053 'an ordered restart or a crash' 1 "Amazon's kernel calls it user_reboot: not proven" "$A"
}

run() { NAME=$1; mkdir -p /m/$1 && cd /m/$1 && cp --sparse=always ../card card; $1 >out 2>err; echo done >>out; mkdir -p /o/$1; cp out err start.log kept /o/$1/ 2>/dev/null; rm -f card p3.now; }
all=${*:-$(sed -nE 's/^((new|kept)_[a-z_]+)\(\) \{.*/\1/p' "$0")}
for c in $all; do
	while (( $(jobs -r | wc -l) >= 4 )); do wait -n; done
	run $c &
done
wait
fail=0
for c in $all; do
	grep -v '^done$' /m/$c/out; ! grep -q '^FAIL' /m/$c/out || fail=1
	[ "$(tail -1 /m/$c/out)" = done ] || { echo "FAIL  $c did not finish"; fail=1; }
done
[ $fail = 0 ] && echo "KEXEC CASES PASSED" || echo "KEXEC CASES FAILED"
exit $fail
