#!/bin/sh
# prove-kernel.sh --rescue | --system | --clean | --status   [--kernel FILE] [--modules FOLDER] [--kexec FOLDER] [--image FILE]
#                 [--rounds N] [--cable-only] [--clear-count] [--here] [login options, see lib.sh]
# Starts our kernel from Amazon's running system by kexec and logs in to it over the cable. The kernel slot is not written:
# every restart, also one by the chip's watchdog, is Amazon's kernel again. The halves can run at different times, all
# results go to SAVE_ROOT/kernel-proof.txt. install-b.sh flashes only a file with 3 of both, "guard", "hang", "crash" and "alone".
#
# --rescue and --system take an hour or more. They run on their own, apart from the window or session they were started in, and keep this Mac
# awake until they end. The command comes back after a few seconds and says where the log is. --here runs in the window instead.
#
# --rescue   first "chip", with no jump and no kernel of ours: on Amazon's kernel everything is done as before a jump, then the chip's watchdog has to
#            restart the Kindle (kexec-boot --chip). No jump is made before this Kindle has passed that with the same kexec-boot.
#            Then "guard": the drivers are hidden, so rescue has to refuse to start Amazon's system, and its test whose partition 1 is runs on
#            the real one, with the writer replaced by one that writes nothing.
#            N starts (3) into the rescue system. Each time: a login with each of the two keys, the text on the screen, the
#            cable sensing and the timers as rescue itself has them, then out of rescue by its own normal start.
#            Then once each: "hang", nobody feeds the chip's watchdog any more and it has to restart the Kindle. "crash", the kernel crashes on
#            purpose and has to restart after 10 seconds. "alone", nobody logs in, rescue has to leave by itself after its 10 minutes.
#            swyr is not started and does not have to be confirmed. About 1 hour 25 minutes.
# --system   N starts of swyr under our kernel, each until swyr itself has cleared its counter. It must have said its word to the chip's watchdog,
#            wifi (a login over it), screen, touch, light and battery must work, all in one and the same start, and the ordered restart at its end too.
#            Needs all of --rescue passed (it leans on the chip, on the restart after a crash and on rescue leaving by itself), stage A confirmed and an
#            image made for this kernel and its rescue system, the same one on the Kindle and here. Older images are refused.
#            Each round goes on until our kernel has run for 25 minutes: one that dies after 8, or only now and then, would restart again and again once it is in the
#            slot. More is not possible, the chip ends each start 30 minutes after swyr's word. Three rounds take about two hours.
#            --cable-only: no saved network is in reach. Only when swyr itself says so (device/wifi-state.sh, lib.sh wifi_away), on Amazon's kernel first and
#            again in each round under ours: driver, chip and wpa_supplicant well, other networks heard, none of the saved ones. The record says "wifi=heard N networks,
#            no login (cable only)". It does not show joining a network, its address and traffic, so install-b.sh still wants one round with a login over wifi.
#            "restart=N" in the record is how long the ordered restart took, not that it was clean. It is judged as well: a kernel that crashes in it comes back too, but 10 seconds later (panic=10), or without the
#            last step of swyr's shutdown, and then Amazon's kernel has to repair partition 3 ("recovery"). Both are compared with the restart out of swyr on Amazon's
#            kernel with which the run begins (17 s on this Kindle), so it has to begin in swyr. The record has restart=N first=N disk=clean|repaired, and a line of the
#            kind "restart": FAIL when every round shows one of the two. install-b.sh wants a PASS there. A single one is a warning.
# Both halves read the first 8192 bytes of partition 4 before the first stage and after each one, and stop at once when they have changed or when rescue left its count of
#            crashes there (REVIEW-GATE4). Nothing here writes to that partition. --rescue --clear-count: an earlier start left a count, rescue itself takes it away first.
# --clean    takes away what a proof that was cut off left on the Kindle. The others do that themselves at the end.
#            It refuses while a start is on its way.
# --status   where the run is, without a login. Code 0: passed, 1: failed or cut off, 5: still running
#
# What makes every start come back without a hand (all cases with their times: STATUS.txt, ITEM 4):
# - no file RESCUE. It would hold rescue for ever when nobody can log in. Rescue stays because the start counter is at 3, and then
#   its own way out works. For that Amazon's partition gets an empty /usr/sbin/kos-health (device/proof-net.sh mark)
# - the image's .sha256 is put away, so rescue cannot write the image over Amazon's partition 1 (device/image-sum.sh)
# - our kernel's drivers beside Amazon's, and a start-up job that restarts if Amazon's start-up hangs under our kernel
# - BOOT_STOCK on the drive during --rescue, so every return ends in Amazon's system, which the keep-awake job holds awake.
#   In --system it cannot be there before the start, the boot switch would turn back at once. The restart job puts it there when swyr has said its
#   word. A start that ends before that (1 to 2 minutes, or 10 when rescue refuses to go on) comes back as swyr on Amazon's kernel
# - no sleep while the proof runs (device/no-sleep.sh), in every system that comes, and sleep as before when it ends. Awake is not the same as reachable: a swyr
#   that comes back without power from the cable answers over wifi for the 15 minutes of its reader's own timer. Then, or at the button or the cover, it switches wifi off
#   for the sleep it does not get, and no login works until the cable has power again, somebody uses the Kindle, or it is restarted
# - a crash restarts after 10 seconds, and a start that hangs before its login is ended by the chip's watchdog (kernel/RESCUE.txt)
# - when rescue hands over, the chip gives the start 300 seconds to get as far as swyr's services. Amazon's start-up that hangs under our
#   kernel before its first job is ended that way too, within 430 seconds
# - once swyr runs, the restart job gives it 30 minutes, again by the chip, and restarts at once when the cable gives no power any more. The first
#   command of the first login to rescue is the order to leave by itself after 25 minutes
# A kernel without "panic=" in its command line can also stand still after a crash, and nothing would end that. It is refused.
set -eu
SELF=$0

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
W=/dev/shm/kos-proof		# in memory
B=/var/local/kindle-os; [ ! -e /run/kos/boot.env ] || B=/data
P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock	# where Amazon's system is
US=/mnt/us
CABLE=/sys/devices/platform/aplite_charger.0/connected
WDT=/sys/devices/platform/mxc_wdt.0
d_guard() {	# $1: rescue or full
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] && [ ! -e /run/kos/boot.env ] || no "Amazon's system on Amazon's kernel is not what runs"
	[ "$(cat /sys/block/mmcblk0/mmcblk0p1/start)" = 65536 ] || no "the storage is divided differently"
	grep -q 'only started for a test' $B/boot/stage.sh || no "the boot switch on the Kindle is older than this script, run install-a.sh again"
	grep -q 'swyr boot hook' /var/local/system/fixup || no "swyr's boot hook is not in Amazon's start-up, rescue would not start that under our kernel"
	grep -q ' /mnt/us ' /proc/mounts || no "the books drive is not there"
	! ls $US | grep -qi -e '^RESCUE$' -e '^RESCUE\.txt$' || no "a file RESCUE is on the books drive, it would hold our kernel in rescue for ever. Delete it"
	s=/var/local/kindle-owner-spare
	[ -x $s/stay-awake ] && grep -qF "$s/start" /etc/crontab/root || no "nothing keeps Amazon's system awake. Run make-persistent.sh --add-awake first"
	[ "$(cat $CABLE 2>/dev/null || echo 1)" = 1 ] || no "no power from the cable"
	c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
	[ "${c:-0}" -ge 30 ] || no "battery at ${c:-?} %, 30 needed"
	[ "$1" = rescue ] || { [ -f $B/boot/enabled ] && [ -e $B/trust-boot ]; } || no "stage A is not confirmed and healthy"
	echo "device is right, battery $c %"
}
d_slot() { [ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ]; }
d_first() {	# only before the first start: later the counter is the proof's own
	[ ! -e $B/tries ] || no "the last start of swyr did not prove good ($B/tries is there). First start swyr once, with a login"
}
d_up() { cut -d. -f1 /proc/uptime; }
# Amazon's system falls asleep 10 minutes after its start unless the keep-awake job (device/stay-awake) has run, at 300 to 420 seconds
d_awake() { if grep -q 'code 0' /var/run/kindle-owner-awake 2>/dev/null; then echo yes; else echo no; fi; }
d_by_hand() {
	timeout -t 20 lipc-set-prop com.lab126.powerd preventScreenSaver 1 >/dev/null 2>&1
	if [ "$(timeout -t 20 lipc-get-prop com.lab126.powerd preventScreenSaver 2>/dev/null)" = 1 ]; then echo yes; else echo no; fi
}
d_where() { echo $B; }
d_image() { sha256sum $US/kindle-os/kindle-os.img | cut -d' ' -f1; }
d_folder() { mkdir -p $W; }
d_check() {	# $1: checksum
	[ "$(sha256sum $W/uImage | cut -d' ' -f1)" = "$1" ] || no "the kernel on the Kindle is not the one that was sent"
	sh $W/kexec-boot --check $W/uImage || no "kexec-boot does not accept this kernel here"
}
d_go() {	# $1: rescue or full. Looks at every part of the net once more, then starts.
	[ "${2:-}" = clear ] || no_note || no "rescue has counted crashes in front of the books volume and might stay in front of this start. Only rescue itself takes that away: --rescue --clear-count"
	[ ! -e $US/kindle-os/kindle-os.img.sha256 ] || no "kindle-os.img.sha256 is on the drive, rescue could write over partition 1"
	[ -s /etc/upstart/kos-proof.conf ] || no "the restart job is not there"
	rm -f $B/rescue-dark $B/unheard $B/looking
	if [ "$1" = rescue ]; then
		: >$US/BOOT_STOCK
		echo 3 >$B/tries
		sync; echo 3 >/proc/sys/vm/drop_caches
		[ -e $US/BOOT_STOCK ] && [ "$(cat $B/tries)" = 3 ] && [ -e /usr/sbin/kos-health ] || no "rescue would not stay, nothing was started"
	else
		[ ! -e /usr/sbin/kos-health ] || no "the stand-in for kos-health is still there, run --clean"
		rm -f $US/BOOT_STOCK $B/tries $B/kernel-starts
		sync
	fi
	# --system: without it kexec-boot would put a file RESCUE on the drive. It returns before the start.
	sh $W/kexec-boot --system $W/uImage || { : >$US/BOOT_STOCK; sync; no "the start was refused"; }
}
# Is a start on its way? kexec-boot goes on for a minute and more after its login has ended.
d_moving() {
	for q in /proc/[0-9]*; do
		case "$(tr '\000' ' ' <$q/cmdline 2>/dev/null)" in *kexec-boot\ *|*'--on-device d_go '*|*'--on-device d_chip '*) echo yes; return ;; esac
	done
	echo no
}
d_who() { sha256sum </proc/board_id | cut -c1-12; }	# which Kindle this is, without its number
d_chip() {
	# Not needed for this test itself, Amazon's kernel is all that can start. But it is the first step of a run that goes on to jumps
	[ ! -e $US/kindle-os/kindle-os.img.sha256 ] || no "kindle-os.img.sha256 is on the drive, it has to be away for the whole proof"
	[ -s /etc/upstart/kos-proof.conf ] || no "the restart job is not there"
	: >$US/BOOT_STOCK
	sync
	[ -e $US/BOOT_STOCK ] || no "BOOT_STOCK is not on the drive, nothing was started"
	sh $W/kexec-boot --chip || no "the test of the chip was refused"
}
d_stock() { : >$US/BOOT_STOCK; sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }
d_disk() {	# did the shutdown before this start get to its last step, partition 3 read only? If not, the kernel says so when it mounts it
	if dmesg | grep -q 'EXT3-fs: recovery complete'; then echo repaired; else echo clean; fi
}
d_restart() { sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }
d_seen() {
	sys=other
	grep -q '^Kindle ' /etc/prettyversion.txt 2>/dev/null && sys=amazon
	[ ! -e /run/kos/boot.env ] || sys=swyr
	[ "$(hostname)" != kindle-rescue ] || sys=rescue
	good=no; [ ! -e /run/kos/healthy ] || good=yes
	echo "host=$(hostname) system=$sys good=$good release=$(uname -r) uptime=$(cut -d. -f1 /proc/uptime) boot=$(cat /proc/sys/kernel/random/boot_id)"
}
d_rescue_state() {	# in rescue: its reason, what it sees of the cable, who feeds the watchdog, and its limits as they stand in the /init that runs
	# The login is there before rescue has looked at the storage, and only then it has a reason. A step that hangs is left out after 90 seconds
	i=0; while [ ! -s /run/why ] && [ $i -lt 200 ]; do sleep 1; i=$((i + 1)); done
	w=other; [ -s /run/why ] || w=none
	case "$(cat /run/why 2>/dev/null)" in
	"the last three starts did not prove good") w=counter ;;
	"Amazon's system cannot run under this kernel, it has no drivers for "*) w=drivers ;;
	"Amazon's system hung in its last three starts"*) w=unheard ;;
	esac
	f=none; [ ! -e /run/asked ] || f=RESCUE
	r=no; [ ! -e /run/rewrote ] || r=YES
	k=/proc/sys/kernel
	q=no; [ ! -e /run/leaving ] || q=yes
	echo "why=$w leaves=$q flag=$f cable=$(cat $CABLE 2>/dev/null || echo unknown) rewrote=$r panic=$(cat $k/panic) oops=$(cat $k/panic_on_oops) feed=$(cat $WDT/mxc_wdt_kernel_feed)" \
		$(grep -oE '^(RETRY|AFTER_LOGIN|DARK|WINDOW|STALE|REWRITES)=[0-9]+' /init)
}
# Rescue's own test whether it may write partition 1 again (whose and copy_back in /init), run on the real partition 1. It cannot write: the only
# program copy_back writes with is flash-root, and the one found first here only says that it was called.
d_whose() {
	[ "$(hostname)" = kindle-rescue ] || no "only in rescue"
	x=/run/proof
	mkdir -p $x
	printf '#!/bin/sh\n: >%s/called\nexit 1\n' $x >$x/flash-root
	chmod 755 $x/flash-root
	{
		grep -E '^(P1|P3|D|IMG|REWRITES|OURS)=' /init
		echo "LOG=$x/log"
		grep -E '^(say|mounted|number|busy)\(\)' /init
		sed -n '/^whose() {/,/^}/p; /^copy_back() {/,/^}/p' /init
		echo "[ \"\$(command -v flash-root)\" = $x/flash-root ] || { echo 'the stand-in for the writer is not in place'; exit 1; }"
		echo 'echo "$(whose)"; note=; if copy_back; then echo "IT WOULD GO ON"; else echo "$note"; fi'
	} >$x/test
	PATH=$x:$PATH /bin/sh $x/test 2>&1 | tr '\n' ' '
	[ ! -e $x/called ] || echo "IT CALLED THE WRITER"
}
d_screen() {	# what stands on the screen, as raw grey bytes. The first line says how it is laid out.
	g=/sys/class/graphics/fb0
	i=0; while [ ! -e /run/screen.done ] && [ ! -e /run/kos/boot.env ] && [ $i -lt 40 ]; do sleep 1; i=$((i + 1)); done	# only rescue makes that file
	s=$(cat $g/stride); y=$(cut -d, -f2 $g/pan 2>/dev/null || echo 0)
	echo "$s 1024"
	dd if=/dev/fb0 bs=$s skip=$y count=1024 2>/dev/null
}
d_word() {	# in swyr: did it say its word, does the chip limit this start now, and did the boot switch take rescue's count away?
	l=no; case "$(cat $WDT/mxc_wdt_kernel_feed)" in ''|0|*[!0-9]*) ;; *) l=yes ;; esac
	echo "word=$(cat /run/kos/proof-word 2>/dev/null || echo none) limit=$l unheard=$(cat $B/unheard 2>/dev/null || echo none)"
}
d_button() { : >/run/button; }	# what rescue's on-event does at a press of the power button: a normal start at once
# Rescue's feeder (init, feeder) is the one that keeps the chip's watchdog quiet once the login listens. Without it nobody feeds, although
# the clock and everything else go on: the case that Amazon's driver would never have ended.
d_hang() {
	[ "$(hostname)" = kindle-rescue ] || no "only in rescue"
	[ "$(cat $WDT/mxc_wdt_kernel_feed)" = 0 ] || no "the kernel feeds the watchdog itself"
	i=0; feeder=
	while [ -z "$feeder" ] && [ $i -lt 50 ]; do	# its pause between two feedings is a program of its own
		for q in /proc/[0-9]*; do
			[ "$(tr '\000' ' ' <$q/cmdline 2>/dev/null)" != "usleep 10000000 " ] || feeder=$(sed -n 's/^PPid:[^0-9]*//p' $q/status)
		done
		i=$((i + 1))
	done
	[ "${feeder:-0}" -gt 1 ] || no "the feeder was not found"
	kill -9 "$feeder" || no "the feeder did not end"
	echo "nobody feeds the watchdog any more"
}
# A real crash without touching anything that is stored: the kernel is told to crash when memory runs out, then memory is filled.
# (mm/oom_kill.c: panic_on_oom 2.) A driver's crash takes the same road, through panic_on_oops.
d_crash() {
	[ "$(hostname)" = kindle-rescue ] || no "only in rescue"
	[ "$(cat /proc/sys/kernel/panic)" = 10 ] || no "a crash would not restart"
	echo 2 >/proc/sys/vm/panic_on_oom
	[ "$(cat /proc/sys/vm/panic_on_oom)" = 2 ] || no "the kernel does not take the setting"
	sync
	( sleep 2; dd if=/dev/zero bs=1048576 count=400 >/run/fill ) </dev/null >/dev/null 2>&1 &
}
d_still() {	# in one login: which start answers, on which kernel, is Amazon's system what comes next, and is its counter cleared?
	b=no; [ ! -e $US/BOOT_STOCK ] || b=yes
	echo "$(d_seen) stock=$b tries=$(d_tries)"; cat /proc/version
}
# The front light: is there a file that says a number? Amazon's kernel says "FrontLight(Intensity) = 1". Under ours neither the place nor the form has been seen yet, so
# all known ones are taken, and what was found is said. Like the battery that is a number read, not a light seen.
light() {
	w=none
	for f in $k/fl_tps6116x/fl_tps6116x0/fl_intensity $k/*/*/fl_intensity /sys/class/backlight/*/brightness; do
		[ -f $f ] || continue
		v=$(cat $f 2>/dev/null); w=plain
		case "$v" in "FrontLight(Intensity) = "*) w=named; v=${v##* } ;; esac
		q=${f%/*}; q=${q##*/}
		case "$v" in ''|*[!0-9]*) w=unknown@$q ;; *) echo "light=yes light-read=$w@$q"; return ;; esac
	done
	echo "light=no light-read=$w"
}
d_parts() {	# in swyr: what of it works. The wifi address first
	k=/sys/devices/system
	a=$(ip addr show dev wlan0 2>/dev/null | sed -n 's/^ *inet \([0-9.]*\).*/\1/p' | head -1)
	[ ! -e /run/kos/wifi-failed ] || a=failed
	e=no; [ ! -e /dev/fb0 ] || ! grep -q '^mxc_epdc_fb ' /proc/modules || e=yes
	t=no; ! grep -q '^cyttsp ' /proc/modules || ! grep -q cyttsp /proc/bus/input/devices || t=yes
	b=no; case "$(cat $k/yoshi_battery/yoshi_battery0/battery_capacity 2>/dev/null)" in [0-9]*) b=yes ;; esac
	echo "wifi=${a:-no} screen=$e touch=$t battery=$b $(light) complaints=$(dmesg | grep -cE 'BUG|Oops|WARNING|Call trace|I/O error')"
}
d_why() {	# in rescue or in swyr: what is only in memory and gone with the next start. No line that could name a wifi network or its key leaves the Kindle
	{
		for f in /run/why /run/rescue.log /run/kos/wifi-failed /run/kos/boot-order /run/kos/init.log; do
			[ ! -s $f ] || { echo "== $f"; tail -n 200 $f; }
		done
		echo "== the kernel's messages"; dmesg
	} 2>/dev/null | grep -viE 'ssid|psk|passphrase|password|network='
}
d_left() { echo "tries=$(cat $B/tries 2>/dev/null || echo none) dark=$(cat $B/rescue-dark 2>/dev/null || echo none)"; }
d_tries() { cat $B/tries 2>/dev/null || echo none; }
d_kept() {	# what kexec-boot wrote down, on partition 3. That is /var/local only in Amazon's system. In swyr that system lies below $P, in stage C the partition is below /run/kos/p3
	for f in $P/var/local /run/kos/p3; do [ ! -s $f/kexec-boot.log ] || { cat $f/kexec-boot.log; return; }; done
}
d_log() { d_kept; tail -5 $B/log/boot.log; }
no_note() { case "$(dd if=/dev/mmcblk0p4 bs=512 skip=8 count=3 2>/dev/null | tr -d '\000')" in *swyr*) return 1 ;; esac; }
# The first 8192 bytes of partition 4: its table, zeros, and from 8192 on the books volume. Rescue counts in the gap, bytes 4096 to 5631, what crashed while it was looked at
# (kernel/next/root/sbin/start-note). It takes that away itself as soon as it has decided and once its screen stands, so after each stage there are zeros again: "hang", "crash"
# and "alone" act later than that. What is left comes from a start that died before, and at three rescue would stay. READ ONLY, always: nothing in install/ writes to this partition.
d_p4() {
	d=/dev/mmcblk0p4; o=0
	num() { dd if=$d bs=512 skip=$1 count=$2 2>/dev/null | tr -d '\000' | wc -c; }
	for s in 8 9 10; do	# is it a note of rescue, or somebody else's?
		x=$(dd if=$d bs=512 skip=$s count=1 2>/dev/null | tr -d '\000\n' | tr -c 'A-Za-z0-9 ' '?' | cut -c1-40)
		case "$x" in ''|"swyr note "*) x=${x#"swyr note "} ;; swyr*) x=torn ;; *) o=$((o + 1)) ;; esac	# torn: cut off while rescue wrote it. Only rescue takes that away, too
		eval "n$s=\$x"
	done
	# does it begin like a volume? Then the books are at the start and rescue writes no note. The four signs of start-note
	h=$(hexdump -v -n 96 -e '1/1 "%02x"' $d 2>/dev/null); a=no
	case "$h" in eb??90*|e9*) a=yes ;; esac
	case "$(echo "$h" | cut -c109-114) $(echo "$h" | cut -c165-170)" in *464154*) a=yes ;; esac
	case "$(echo "$h" | cut -c23-26)" in 0002|0004|0008|0010) a=yes ;; esac
	f=no; [ ! -e $B/start-note-off ] || f="$(head -n 1 $B/start-note-off | tr -c 'A-Za-z0-9 ,\n' '?' | cut -c1-120)"
	echo "p4: read=$(($(dd if=$d bs=512 skip=1 count=15 2>/dev/null | wc -c))) gap=$(($(num 1 15))) foreign=$(($(num 1 7) + $(num 11 5) + o))" \
		"begins=$(hexdump -v -s 454 -n 4 -e '1/4 "%u"' $d 2>/dev/null) table=$(hexdump -v -s 450 -n 62 -e '1/1 "%02x"' $d 2>/dev/null) volume=$(hexdump -v -s 8192 -n 3 -e '1/1 "%02x"' $d 2>/dev/null)" \
		"volume-sum=$(dd if=$d bs=512 skip=16 count=1 2>/dev/null | sha256sum | cut -c1-64) sum-8192=$(dd if=$d bs=4096 count=2 2>/dev/null | sha256sum | cut -c1-64) note-off=\"$f\" like-a-volume=$a count: looks=\"$n8\" screen=\"$n9\" dark=\"$n10\""
}
d_p4_copy() { dd if=/dev/mmcblk0p4 bs=4096 count=2 2>/dev/null; }
d_clear() {	# add-drivers.sh and its archive are only used in the moment they are sent. No start looks at them. "looking" is the same count in rescue 5's form, a file
	rm -f $US/BOOT_STOCK $B/tries $B/unheard $B/rescue-dark $B/rescue-rewrites $B/looking $B/kernel-starts $B/boot/add-drivers.sh $B/boot/modules.tar; sync
	echo "counter, notes of rescue, BOOT_STOCK and the script for the drivers away"
	no_note || echo "rescue's own count of crashes still stands in front of the books volume. Only rescue itself takes it away, nothing here writes there"
}

# ---------------------------------------------------------------- on the Mac
record() {	# $1 kind, $2 PASS or FAIL, $3 what was seen, $4 version text
	say "$(date '+%F %T') | $KERNEL_SUM | $1 | $2 | $3 | $4" >>"$SAVE_ROOT/kernel-proof.txt"
	say "$1: $2, $3"
}
p4_is() { x=${P4#* $1=}; echo "${x%% *}"; }
p4_read() { P4=$(dev d_p4) || P4=; case "$P4" in "p4: read=7680 gap="*' count: looks="'*'" dark="'*'"') return 0 ;; esac; P4="p4: no answer (${P4:-nothing})"; return 1; }
# Before the first stage: is partition 4 as rescue needs it (start-note, REVIEW-GATE4, reads a to e)? A copy comes to the Mac, everything later is compared with this
p4_first() {
	p4_read || no "partition 4 could not be read, so nobody would see what rescue counts there. Nothing was started. $P4"
	say "$P4"
	x=$(p4_is table); z=${x#????????????????????????}; w=
	case "$x" in 0[bc]*) ;; *) w="its table names no FAT volume" ;; esac
	[ "$z" = "$(printf '%096d' 0)55aa" ] || w="its table has more than one entry or no end"
	[ "$(p4_is begins)" = 16 ] || w="the books volume does not begin at byte 8192"
	case "$(p4_is volume)" in eb??90) ;; *) w="no books volume begins at byte 8192" ;; esac
	[ "$(p4_is like-a-volume)" = no ] || w="it begins like a volume with files, not like a table"
	[ "$(p4_is foreign)" = 0 ] || w="something that is not rescue's stands between its table and the books volume"
	[ -z "$w" ] || no "partition 4 is not as rescue needs it: $w. It would not count what crashes. Nothing was started"
	[ "$(p4_is gap)" = 0 ] || [ -n "$CLEAR" ] || no "a count of rescue stands in front of the books volume, ${P4##* count: }: that is what an earlier start died at. Nothing was started. When that is understood, --rescue --clear-count lets rescue itself take it away first"
	dev d_p4_copy >"$SHOTS/partition4-first-8192.bin" && [ "$(sum "$SHOTS/partition4-first-8192.bin")" = "$(p4_is sum-8192)" ] || no "the copy of the first 8192 bytes of partition 4 is not what the Kindle read. Nothing was started"
	P4_SUM=$(p4_is sum-8192); P4_TABLE="$(p4_is begins) $(p4_is table)"; P4_VOLUME="$(p4_is volume) $(p4_is volume-sum)"
}
# After each stage, on Amazon's kernel again: the same 8192 bytes. If not, that stage is a FAIL, the run ends there and cleans up as always
p4_same() {	# $1 kind for the record
	w=
	if ! p4_read; then w="partition 4 could not be read"
	elif [ "$(p4_is begins) $(p4_is table)" != "$P4_TABLE" ]; then w="the table of partition 4 has changed"
	elif [ "$(p4_is volume) $(p4_is volume-sum)" != "$P4_VOLUME" ]; then w="the first sector of the books volume has changed"
	elif [ "$(p4_is gap)" != 0 ] && [ -z "$CLEAR" ]; then w="a count is left in front of the books volume, so a start died while rescue looked at something"
	elif [ "$(p4_is note-off)" != '"no"' ]; then w="rescue found no place for its count, so nothing would end a row of crashes (start-note-off)"
	elif [ "$(p4_is sum-8192)" != "$P4_SUM" ]; then w="the first 8192 bytes of partition 4 have changed"; fi
	say "$P4"
	[ -z "$w" ] || { record "$1" FAIL "$w, $P4" "${VERSION:-none}"; die "$w. Nothing more is started. The copy from before is $SHOTS/partition4-first-8192.bin"; }
}
# reach_kernel KIND: waits for a login of a new start and looks at what answered. 0 only if it is this kernel and this system.
reach_kernel() {
	SEEN='no login'; VERSION=
	if [ "$1" = rescue ]; then use_rescue; limit=300; else use_system; KOS_HOSTS=$KOS_CABLE; limit=720; fi
	end=$(($(clock) + limit))
	while [ "$(clock)" -lt $end ]; do
		sleep 3
		if ! try_login; then
			[ "$1" = full ] || continue
			# rescue may have stayed instead of starting swyr. Then it is not waited for: failed() asks it why and lets it go. Every good start passes through
			# rescue as well, and its login is open for the seconds of that. Only a rescue that stays has written down why
			use_rescue
			if try_login && kssh 'test -s /run/why' </dev/null && s=$(dev d_seen) && VERSION=$(kssh 'cat /proc/version' </dev/null); then SEEN=$s; return 1; fi
			use_system; KOS_HOSTS=$KOS_CABLE
			continue
		fi
		s=$(dev d_seen 2>/dev/null) || continue
		case "$s" in ''|*"boot=$BEFORE"*) continue ;; esac	# still the old start
		SEEN=$s
		VERSION=$(kssh 'cat /proc/version' </dev/null) || continue
		[ "$VERSION" = "$BANNER" ] || return 1			# some other kernel came up
		case "$s" in
		*" system=rescue "*) [ "$1" = rescue ]; return ;;
		*" system=swyr good=yes "*) [ "$1" = full ]; return ;;
		esac
	done
	return 1
}
# back [any]: until a new start of Amazon's kernel answers, with Amazon's system. any: or with swyr
back() {
	use_system	# the cable first, then wifi: this Mac's USB may be what stopped
	end=$(($(clock) + LOGIN_WAIT))
	while [ "$(clock)" -lt $end ]; do
		sleep 5
		try_login || continue
		s=$(dev d_seen 2>/dev/null) || continue
		case "$s" in *"boot=$BEFORE"*) continue ;; esac
		case "${1:-} $s" in *" system=amazon "*" release=2.6.31-rt11-lab126 "*|any*" system=swyr "*" release=2.6.31-rt11-lab126 "*) say "back on Amazon's kernel: $s"; BACK=$s; [ -z "$JUMP" ] || keep_log "$SHOTS/$JUMP"; return 0 ;; esac
	done
	return 1
}
# kexec-boot's own log is on the Kindle, below another path in each system, and the next start writes over it. So it comes here after each one
keep_log() {	# $1: where to
	JUMP=
	{ dev d_kept 2>/dev/null || :; } | { grep -viE 'ssid|psk|passphrase|password|network=' || :; } >"$1"
	if [ -s "$1" ]; then say "kexec-boot's log of that start: $1"; else rm -f "$1"; say "kexec-boot left no log on the Kindle"; fi
}
# swyr clears the failed start counter only after its reader has run 300 seconds without a break (TRUST_RUN in the image). A
# restart before that would count as a failed start.
counter_cleared() {
	say "waiting until swyr has cleared its start counter, about 5 minutes with KOReader up"
	end=$(($(clock) + 900))
	while [ "$(clock)" -lt $end ]; do
		[ "$(dev d_tries 2>/dev/null)" != none ] || return 0
		sleep 15
	done
	return 1
}
quiet() {	# Amazon's reader program needs the first minutes for itself (DRYRUN.txt), and then something has to keep the system awake
	no_sleep again || :
	u=$(dev d_up)
	[ "$u" -ge 300 ] || { say "leaving the Kindle alone until it has run for 5 minutes"; sleep $((300 - u)); }
	case "$(dev d_seen)" in *" system=amazon "*) ;; *) return 0 ;; esac
	while :; do
		[ "$(dev d_awake)" != yes ] || return 0
		u=$(dev d_up)
		[ "$u" -lt 425 ] || break
		sleep 10
	done
	say "the keep-awake job has not run after $u seconds, setting it by hand"
	[ "$(dev d_by_hand)" != yes ] || return 0
	ASLEEP=1	# left() goes back to swyr then, before the 10 minutes are over
	return 1
}
rest() { quiet || die "nothing keeps Amazon's system awake, it would be gone 10 minutes after its start. Nothing more was started"; }
TOOLS='kexec-boot kos-kexec kos_kexec.ko'
tools_sum() { for f in $TOOLS; do cat "$KEXEC/$f"; done | shasum -a 256 | cut -c1-12; }
# on this Kindle, with this kexec-boot
chip_proven() { grep -qE " \| chip \| PASS \| .*kindle=$KINDLE tools=$(tools_sum)( |\$)" "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null; }
ready() {	# $1: rescue or full. The start needs the cable, coming back does not
	rest
	KOS_HOSTS=$KOS_CABLE
	try_login || die "there is no login over the cable any more, so nothing was started"
	dev d_guard "$1"
	dev d_folder
	for f in $TOOLS; do put "$KEXEC/$f" $W/$f; done
}
start_kernel() {	# $1: rescue or full
	chip_proven || no "no jump before the chip's watchdog has shown on this Kindle, on Amazon's kernel, that it restarts it. Run --rescue, it begins with that"
	ready "$1"
	put "$KERNEL" $W/uImage
	dev d_check "$KERNEL_SUM"
	BEFORE=$(boot_id)
	[ -n "$BEFORE" ] || die "the login broke off, nothing was started"
	say "starting the kernel by kexec, try for: $2"
	step "$2"
	JUMPS=$((JUMPS + 1)); JUMP=kexec-boot-$JUMPS-$2.log
	GOING=1		# if the login breaks off in here, the start may go on all the same
	dev d_go "$1" "$2"
	GOING=
	say "That path is right in Amazon's system only. The log comes to $SHOTS/$JUMP as soon as the Kindle is back"
}
# No jump, no kernel of ours: does the chip restart this Kindle when nobody feeds it? If not, Amazon's kernel is still there and restarts.
attempt_chip() {
	ready rescue
	BEFORE=$(boot_id)
	[ -n "$BEFORE" ] || die "the login broke off, nothing was started"
	say "the chip's watchdog on Amazon's kernel, no jump"
	step chip
	JUMP=kexec-boot-chip.log
	VERSION="Amazon's kernel"; GOING=1
	dev d_chip
	GOING=
	back || { WAITED=1; record chip FAIL "no login afterwards" "$VERSION"; die "nothing answers after the test of the chip, neither over the cable nor over wifi. No jump was made, the kernel in the slot is Amazon's. Look at the cable and this Mac first, then run prove-kernel.sh --clean"; }
	# Asked at the first login, in one connection and without a file: the answer compares two times of the Kindle's clock, and Amazon's system
	# sets that clock about 48 s after power on
	for i in 1 2 3; do	# again only when the login broke off without an answer
		r=$(kssh /bin/sh -s -- --chip-result <"$KEXEC/kexec-boot") || r="$r (refused)"
		case "$r" in *'chip: '*) break ;; esac
		sleep 2
	done
	at=${BACK##* uptime=}; at=${at%% *}
	case "$r" in
	*refused*|*'NOT PROVEN'*) ;;
	*'chip: PASSED'*) p4_same chip; record chip PASS "$(say "$r" | tail -1), asked $at s after power on, kindle=$KINDLE tools=$(tools_sum) $P4" "$VERSION"; rest; return 0 ;;
	esac
	record chip FAIL "$(say "$r" | tr '\n' ' '), asked $at s after power on" "$VERSION"
	dev d_log || :
	die "the chip did not show that it restarts this Kindle. No jump was made and none will be"
}
fetch_why() {	# $1 kind. What the Kindle knows about a failed start and forgets with the next one
	f=$SHOTS/failed-$1-$(date +%H%M%S).txt
	dev d_why >"$f" 2>/dev/null || :
	say "what the Kindle says about this start: $f"
	sed -n '/^== .*\/run\/why$/{n;s/^/rescue stays because: /p;}' "$f"
}
# The start is over and was not what it should be. Wait until the Kindle is back by itself, the end of the script cleans up.
failed() {	# $1 kind, $2 what was wrong
	record "$1" FAIL "$2, $SEEN" "${VERSION:-none}"
	use_rescue	# after a login rescue would stay for an hour, so it is told to go now
	if try_login; then fetch_why "$1"; dev d_button || :
	else	# and swyr would stay for up to 30 minutes
		use_system
		if try_login; then case "$(dev d_seen)" in *" release=2.6.31-rt11-kos"*) fetch_why "$1"; dev d_stock || : ;; esac; fi
	fi
	WAITED=1
	say "waiting for the Kindle to come back by itself, up to $((LOGIN_WAIT / 60)) minutes"
	if back any; then
		dev d_log || :
		p4_read || :
		say "$P4"	# its count names what a start died at
		die "this try failed ($2). The kernel slot is untouched, the Kindle is back on Amazon's kernel"
	fi
	die "this try failed ($2) and nothing answers, neither over the cable nor over wifi. By now the Kindle has restarted into Amazon's kernel by itself, and nobody has to do anything at it. Look again in an hour. What is needed is power on the cable and this Mac. Then run prove-kernel.sh --clean"
}
# seconds from $1 until the Kindle started again, from the uptime it had at the first login (d_seen)
started_after() { u=${BACK##*uptime=}; echo $(($(clock) - ${u%% *} - $1)); }
right_screen() {	# $1: number of the start, $2: the reason. Takes a picture and reads it
	dev d_screen >"$SHOTS/$1.raw" || { WRONG="the screen could not be read"; return 1; }
	python3 -I "$HERE/screen-read.py" "$FONT" "$SHOTS/$1.raw" "$SHOTS/$1.png" >"$SHOTS/$1.txt" 2>&1 || { WRONG="the text on the screen could not be read, see $SHOTS/$1.png"; return 1; }
	for t in 'swyr rescue' "$2" 'normal start by itself after 10 minutes' 'switches off after 30 minutes'; do
		grep -qF "$t" "$SHOTS/$1.txt" || { WRONG="the screen does not say \"$t\", see $SHOTS/$1.png"; return 1; }
	done
}
rescue_facts() {	# $1: number of the start, $2: why rescue has to stay, $3: the same as on the screen. The login with the first key works already. Says in WRONG what is not as it should be.
	WRONG=
	if ! ( KOS_KEY=$KOS_KEY2; kssh true ) </dev/null >/dev/null 2>&1; then WRONG="the spare key does not log in"; return 1; fi
	FACTS=$(dev d_rescue_state) || { WRONG="rescue's state could not be read"; return 1; }
	say "rescue says: $FACTS"
	[ "$FACTS" = "why=$2 leaves=yes flag=none cable=1 rewrote=no panic=10 oops=1 feed=0 RETRY=600 AFTER_LOGIN=3600 DARK=1800 WINDOW=300 STALE=120 REWRITES=3" ] || { WRONG="rescue's state is not the expected one: $FACTS"; return 1; }
	end=$(($(clock) + 30))		# rescue may still show, or be drawing, what it said while it looked at the storage
	while ! right_screen "$1" "$3"; do
		[ "$(clock)" -lt $end ] || return 1
		sleep 3
	done
	WRONG=
	say "the screen says what it should: $SHOTS/$1.png"
}
in_rescue() {	# $1 kind for the record, $2 name of the pictures, $3 and $4 the reason, if it is not the counter. Starts, logs in, compares.
	start_kernel rescue "$1"
	reach_kernel rescue || failed "$1" "rescue did not answer"
	rescue_facts "$2" "${3:-counter}" "${4:-the last three starts did not prove good}" || failed "$1" "$WRONG"
	BEFORE=${SEEN##*boot=}
}
# Both guards of partition 1, on the real one. B: without this kernel's drivers rescue must not start Amazon's system. If it did not
# notice, the counter at 3 would still hold it, and behind that the restart job. A: see d_whose.
attempt_guard() {
	in_rescue guard guard drivers "Amazon's system cannot run under this kernel"
	facts=$SEEN; a=$(dev d_whose) || a="the test did not run"
	say "rescue about writing partition 1: $a"
	dev d_button
	back || { SEEN=$facts; failed guard "rescue's own normal start did not lead back to Amazon's kernel"; }
	p4_same guard
	case "$a" in "other Partition 1 is not swyr's, it is left alone "*) ;; *) record guard FAIL "$a" "$VERSION"; die "rescue does not see that partition 1 is Amazon's. Do not flash this kernel" ;; esac
	case "$a" in *"IT "*) record guard FAIL "$a" "$VERSION"; die "rescue would write over Amazon's partition 1. Do not flash this kernel" ;; esac
	left_well guard "tries=3 dark=0"	# not a start that counts
	record guard PASS "no start of Amazon's system without drivers, $a, $facts, $P4" "$VERSION"
}
left_well() {	# $1 kind, $2 what partition 3 must say now. Rescue itself wrote that, or nobody did
	i=0; l=
	while [ "$l" != "$2" ] && [ $i -lt 12 ]; do	# the boot switch counts this start too, and puts the number back when it sees BOOT_STOCK
		[ $i = 0 ] || sleep 10
		i=$((i + 1)); l=$(dev d_left) || :
	done
	[ "$l" = "$2" ] || { SEEN="afterwards: $l, expected $2"; record "$1" FAIL "$SEEN" "${VERSION:-none}"; die "rescue left something else behind than expected ($l, not $2)"; }
}
attempt_rescue() {	# $1: number
	in_rescue rescue "rescue-$1"
	facts=$SEEN; dev d_button
	back || { SEEN=$facts; failed rescue "its own normal start did not lead back to Amazon's kernel"; }
	p4_same rescue
	left_well rescue "tries=2 dark=0"	# both written by rescue: one more start allowed, and no time without cable power
	record rescue PASS "$facts, $P4" "$VERSION"
}
attempt_hang() {
	in_rescue hang hang
	facts=$SEEN
	say "ending rescue's feeder, now the chip's watchdog has to restart the Kindle"
	t=$(clock)
	dev d_hang || failed hang "nobody could be kept from feeding the watchdog"
	port_wait closed 200 || failed hang "the watchdog did not restart the Kindle within 200 seconds"
	back || { SEEN=$facts; failed hang "the watchdog did not bring Amazon's kernel back"; }
	t=$(started_after "$t")
	p4_same hang
	left_well hang "tries=3 dark=none"	# rescue had no say in this restart
	record hang PASS "restarted by the watchdog after about $t s, 127 is its limit, $facts, $P4" "$VERSION"
}
attempt_crash() {
	in_rescue crash crash
	facts=$SEEN
	say "crashing the kernel on purpose"
	t=$(clock)
	dev d_crash || failed crash "the crash could not be prepared"
	port_wait closed 200 || failed crash "the kernel did not crash"
	back || { SEEN=$facts; failed crash "no restart after the crash"; }
	t=$(started_after "$t")
	p4_same crash
	left_well crash "tries=3 dark=none"
	[ "$t" -lt 100 ] || { record crash FAIL "restarted only after $t s, so by the watchdog" "$VERSION"; die "the crash itself did not restart the Kindle, only the watchdog behind it, after $t s"; }
	record crash PASS "restarted about $t s after the order to crash, $facts, $P4" "$VERSION"
}
port_wait() {	# $1 open or closed, $2 seconds. Looks at the port only, no login: a login would change rescue's timer
	end=$(($(clock) + $2))
	while [ "$(clock)" -lt $end ]; do
		if port_open; then [ "$1" = closed ] || return 0; else [ "$1" = open ] || return 0; fi
		sleep 3
	done
	return 1
}
attempt_alone() {
	SEEN='no login was made'; VERSION=
	start_kernel rescue alone
	{ port_wait closed 200 && port_wait open 300; } || failed alone "rescue did not open its port"
	t=$(clock)
	say "rescue is there. Nobody logs in now, for about 10 minutes"
	port_wait closed 900 || failed alone "rescue did not leave by itself within 15 minutes"
	t=$(($(clock) - t))
	back || failed alone "Amazon's kernel did not come back"
	p4_same alone
	left_well alone "tries=2 dark=0"
	[ $t -ge 580 ] && [ $t -le 720 ] || { record alone FAIL "left after $t s, 600 expected" none; die "rescue left after $t seconds, not after about 600"; }
	record alone PASS "rescue left by itself $t s after its port opened, $P4" none
}
# Only with --clear-count, when an earlier start died and left its count. Rescue starts, stays in any case, and its own leave-rescue takes the count away, as the last
# thing before it restarts. The button would not do: with a count at three it writes a new one first
attempt_clear() {
	say "a count is there, ${P4##* count: }. Rescue starts once to take it away"
	start_kernel rescue clear
	reach_kernel rescue || failed clear "rescue did not answer"
	BEFORE=${SEEN##*boot=}
	kssh leave-rescue </dev/null || :
	back || failed clear "leave-rescue did not lead back to Amazon's kernel"
	CLEAR=
	p4_first
}
wifi_works() {	# $1: what d_parts said. A login over wifi, at the address the Kindle has now
	a=${1#*wifi=}; a=${a%% *}
	case "$a" in [0-9]*.*.*.*) ;; *) return 1 ;; esac
	i=0
	until ( KOS_HOSTS=$a; KOS_PORTS='2223 22'; try_login ); do
		i=$((i + 1)); [ $i -lt 4 ] || return 1
		sleep 5
	done
}
# One login says which start answers, with which kernel, and whether its counter is cleared (TRIES). 1: no answer. Any other start than the one of the
# first login ends the try: after a crash the Kindle comes back by itself, and what answers then is not the kernel under test.
same_start() {
	x=$(dev d_still 2>/dev/null) || return 1
	l=$(say "$x" | head -1)
	case "$l" in *" tries="*) ;; *) return 1 ;; esac
	TRIES=${l##* tries=}
	case "$l" in *" stock=yes tries="*) STOCK=yes ;; *) STOCK=no ;; esac	# the restart job puts BOOT_STOCK there once swyr has said its word (system-2)
	case "$l" in *" system=swyr good=yes "*" boot=$ID stock="*) SEEN=${l% stock=*} ;; *) SEEN="then boot=$ID, now $l"; failed full "our kernel did not stay up" ;; esac
	[ "$(say "$x" | sed 1d)" = "$BANNER" ] || failed full "another kernel answers"
}
attempt_full() {
	start_kernel full full
	reach_kernel full || failed full "swyr did not answer under our kernel"
	ID=${SEEN##*boot=}; i=0; w=
	while [ "$w" != "word=always limit=yes unheard=none" ] && [ $i -lt 12 ]; do
		[ $i = 0 ] || sleep 5
		i=$((i + 1)); w=$(dev d_word) || :
	done
	[ "$w" = "word=always limit=yes unheard=none" ] || failed full "swyr or the boot switch did not say what the watchdog and rescue have to hear ($w)"
	no_sleep again || failed full "swyr could fall asleep"
	say "waiting until swyr has cleared its start counter in this same start, about 5 minutes with KOReader up"
	end=$(($(clock) + 900)); TRIES=
	until same_start && [ "$TRIES" = none ]; do
		[ "$(clock)" -lt $end ] || failed full "swyr's counter was not cleared within 15 minutes, or its login went. Is KOReader running?"
		sleep 15
	done
	say "this round goes on until our kernel has run for $((LONG / 60)) minutes"	# the restart job gives a start 30 minutes from swyr's word on, by the chip
	end=$(($(clock) + LONG + 120))
	until u=${SEEN##* uptime=}; [ "${u%% *}" -ge $LONG ]; do
		[ "$(clock)" -lt $end ] || failed full "swyr's login went before our kernel had run for $((LONG / 60)) minutes"
		sleep 45
		same_start || :
	done
	[ "$STOCK" = yes ] || failed full "BOOT_STOCK is not on the books drive, so a crash would not end in Amazon's system. Is the drive read only?"
	p=$(dev d_parts) || p=
	say "swyr's parts: $p"
	wifi=login
	if ! wifi_works "$p"; then
		[ -n "$CABLE_ONLY" ] || failed full "no login over wifi (${p:-no answer})"
		l=$(wifi_state) || l=
		say "${l:-wifi: no answer}"
		wifi_away "$l" || failed full "no login over wifi, and $WHY_NOT"
		wifi="heard $HEARD networks, no login (cable only)"
	fi
	u=
	for k in screen touch battery light; do
		case "$p" in *" $k=yes "*) continue ;; esac
		case "$BASE" in *" $k=no "*) u="$u $k"; continue ;; esac	# swyr did not see it on Amazon's kernel either: no fault of ours, but no proof
		failed full "$k does not work (${p:-no answer})"
	done
	[ -z "$u" ] || { UNPROVEN=$u; u=" WARNING: NOT PROVEN, no under Amazon's kernel too:$u,"; say "${u# }"; }
	shot=full-$ROUND
	dev d_screen >"$SHOTS/$shot.raw" || failed full "the screen could not be read"
	python3 -I "$HERE/screen-read.py" "$FONT" "$SHOTS/$shot.raw" "$SHOTS/$shot.png" >/dev/null 2>&1 || :	# for the picture, KOReader's letters are not read
	python3 -I -c 'import sys; sys.exit(len(set(open(sys.argv[1], "rb").read().split(b"\n", 1)[1])) < 2)' "$SHOTS/$shot.raw" 2>/dev/null || failed full "nothing stands on the screen"
	dev d_why >"$SHOTS/$shot.kernel.txt" || :
	same_start && [ "$TRIES" = none ] && [ "$STOCK" = yes ] || failed full "swyr's login or BOOT_STOCK went at the end"
	facts="$SEEN, $w, wifi=$wifi ${p#* }$u"
	# How it ends counts too: in stage B every way back to Amazon's kernel begins with a restart out of ours
	BEFORE=$ID; t=$(clock)
	dev d_stock
	back || { WAITED=1; record full FAIL "the ordered restart did not end in Amazon's system within 35 minutes, $facts" "$VERSION"
		die "swyr ran well under our kernel, but Amazon's system did not answer within 35 minutes after the restart. The chip has restarted the Kindle by then, and nobody has to do anything at it. Look again in an hour. What is needed is power on the cable and this Mac. Then run prove-kernel.sh --clean"; }
	t=$(started_after "$t")
	p4_same full
	[ "$t" -le 120 ] || { record full FAIL "the ordered restart took $t s, so something else had to end it, $facts" "$VERSION"; die "our kernel does not restart when it is told to"; }
	disk=$(dev d_disk) || disk=unknown
	record full PASS "$facts restart=$t first=${FIRST:-none} disk=$disk $P4 image=$IMAGE_SUM" "$VERSION"
	say "the ordered restart took $t s, partition 3 was $disk after it. Out of Amazon's kernel: ${FIRST:-not measured} s, $FIRST_DISK. A quick one is no proof that it was clean, a slow one or a repair is a sign that it was not"
	[ -n "$FIRST" ] || return 0
	if [ "$t" -ge $((FIRST + 8)) ] || [ "$disk $FIRST_DISK" = "repaired clean" ]; then
		ODD=$((ODD + 1)); TIMES="$TIMES $t/$disk!"
		say "WARNING: that looks like a crash in the restart. Its last words before it are in $SHOTS/$shot.kernel.txt"
	else TIMES="$TIMES $t/$disk"; fi
}
# After the last round. One bad restart of three may be chance, one in every round is not
judge_restarts() {
	if [ -z "$FIRST" ]; then
		say "the ordered restarts were not judged, because this run did not begin in swyr. The flash asks for that: one round, begun in swyr"
	elif [ "$ODD" = "$ROUNDS" ]; then
		record restart FAIL "each ordered restart looks like a crash: first=$FIRST/$FIRST_DISK then$TIMES, $SEEN" "$VERSION"
		CRASHES=1
	else record restart PASS "first=$FIRST/$FIRST_DISK then$TIMES, $SEEN" "$VERSION"; fi
}
net() { kssh /bin/sh -s -- "$1" <"$HERE/device/proof-net.sh"; }
clean() {	# only on Amazon's kernel: everything the proof put there goes away again
	case "$(dev d_seen)" in *" release=2.6.31-rt11-lab126 "*) ;; *) return 1 ;; esac
	[ "$(dev d_moving)" = no ] || { say "a start may be on its way on the Kindle, so nothing is taken away under it. Nothing was changed, try again in a few minutes"; return 1; }
	dev d_slot || { say "the kernel slot does not hold Amazon's kernel, so this is no proof to clean up after. Nothing was changed"; return 1; }
	quiet || :
	[ -z "$JUMP" ] || keep_log "${SHOTS:-$SAVE_ROOT}/$JUMP"
	net off && image_sum back && dev d_clear
}
left() {	# runs at every end of a proof, also after a signal
	rc=$?
	trap - EXIT
	trap '' TERM INT HUP
	if [ -n "$OPEN" ]; then
		use_system
		if [ -n "$GOING" ] && [ -z "$WAITED" ]; then	# the login broke off while a start was being ordered. Wait for its end, whatever it is
			m=; ! try_login || m=$(dev d_moving) || m=
			[ "$m" = no ] || { say "the start may be on its way, waiting until the Kindle is back from it, up to $((LOGIN_WAIT / 60)) minutes"; back any || :; }
		fi
		# swyr under our kernel, the script was ended in the middle: it would run on for up to 30 minutes, and clean() refuses under our kernel
		if try_login; then case "$(dev d_seen)" in *" system=swyr "*" release=2.6.31-rt11-kos"*)
			say "swyr still runs under our kernel, restarting into Amazon's system"
			BEFORE=$(boot_id); dev d_stock; back || : ;;
		esac; fi
		if try_login && clean; then say "what the proof had put on the Kindle is away again. The next start is swyr"
			if [ -n "$ASLEEP" ]; then
				say "Amazon's system would fall asleep, so swyr is started again"
				if restart_and_wait; then say "$(dev d_seen)"; else say "no login came back"; fi
			fi
		else say "NOT CLEANED UP: once Amazon's system answers, run prove-kernel.sh --clean"; [ $rc != 0 ] || rc=1; fi
	fi
	[ -z "$HOLDING" ] || no_sleep off || say "no login to give sleep back over: the hold ends with a restart, or by itself within the hour"
	[ -z "$AWAKE" ] || kill "$AWAKE" 2>/dev/null || :
	if [ $rc = 0 ]; then status passed "at the end"; else status failed "last step: $STEP"; fi
	[ -z "$RUN" ] || echo $rc >"$RUN/code"
	exit $rc
}
# Where the run is, for prove-kernel.sh --status from any later session: SAVE_ROOT/proof-status
status() {	# $1: running, passed or failed. $2: details
	printf 'state: %s\nwhat: --%s, %s\npid: %s\nbegan: %s\nsince: %s\nlog: %s\n' "$1" "$HALF" "$2" $$ "$BEGAN" "$(date '+%F %T')" "${RUN:+$RUN/log.txt}" >"$SAVE_ROOT/proof-status.new"
	mv -f "$SAVE_ROOT/proof-status.new" "$SAVE_ROOT/proof-status"
}
step() { STEP=$1; status running "$1"; }
noted() { sed -n "s/^$1: //p" "$SAVE_ROOT/proof-status" 2>/dev/null || :; }
alive() { ps -o command= -p "${1:-0}" 2>/dev/null | grep -q 'prove-kernel\.sh'; }
running() { PID=$(noted pid); [ "$(noted state)" = running ] && alive "$PID"; }
show_status() {
	[ -s "$SAVE_ROOT/proof-status" ] || { say "no proof was started yet"; return 1; }
	rc=1
	if running; then rc=5
	else case "$(noted state)" in
		passed) rc=0 ;;
		running) say "CUT OFF: process $PID is gone and did not end by itself. Once Amazon's system answers, run prove-kernel.sh --clean" ;;
		esac; fi
	cat "$SAVE_ROOT/proof-status"
	l=$(noted log)
	[ ! -s "$l" ] || { say "last lines of the log:"; tail -5 "$l"; }
	say "record:"; cut -d'|' -f1,3,4 "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null | tail -12
	return $rc
}
# Starts this script again in a session of its own, with a log. What ends the window, the tool call or the session does not end that.
launch() {
	! running || no "a proof is running already (process $PID), see prove-kernel.sh --status"
	RUN=$SAVE_ROOT/proof-$(date +%Y%m%d-%H%M%S)
	mkdir -p "$RUN"
	PID=$(KOS_RUN=$RUN python3 -I -c 'import subprocess, sys
log = open(sys.argv[1], "ab")
print(subprocess.Popen(sys.argv[2:], stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True).pid)' "$RUN/log.txt" /bin/sh "$SELF" --here "$@")
	i=0; while [ $i -lt 16 ] && alive "$PID"; do /bin/sleep 0.5; i=$((i + 1)); done		# most refusals come at once
	cat "$RUN/log.txt"
	alive "$PID" || { say "it has ended already. Log: $RUN/log.txt"; return "$(cat "$RUN/code" 2>/dev/null || echo 1)"; }
	say "it runs on by itself, process $PID. This window is not needed any more"
	say "log: $RUN/log.txt"
	say "where it is: $SELF --status"
}
# The image under test: the file here, its MANIFEST.txt, all drivers of this kernel in it, and it knows what rescue hands over.
right_system() {
	[ -s "$IMAGE" ] || die "no image at $IMAGE"
	m=$(dirname "$IMAGE")/MANIFEST.txt
	IMAGE_SUM=$(sum "$IMAGE")
	[ "$(awk '$1 == "sha256" {print $2; exit}' "$m")" = "$IMAGE_SUM" ] || no "$m does not describe $IMAGE"
	n=0
	for f in $(cd "$MODULES" && find "lib/modules/$REL" -name '*.ko'); do
		grep -qF " $(sum "$MODULES/$f") /$f" "$m" || no "the image is too old: this kernel's driver /$f is not in it"
		n=$((n + 1))
	done
	[ $n -ge 8 ] || no "only $n drivers in $MODULES"
	lacks=$(knows_rescue "$IMAGE") || no "the image is too old for this kernel: $lacks (kernel/RESCUE.txt, WHAT THE SYSTEM MUST DO). Pass 6 or newer is needed"
	say "image $IMAGE_SUM holds the $n drivers of this kernel and knows what rescue hands over"
}
add_drivers() {	# our kernel's drivers beside Amazon's, with an index made on the Kindle
	rest
	boot=$(dev d_where)/boot
	COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --format ustar -cf "$WORK/modules.tar" -C "$MODULES" "lib/modules/$REL"
	put "$WORK/modules.tar" "$boot/modules.tar"
	put "$HERE/device/add-drivers.sh" "$boot/add-drivers.sh"
	kssh "/bin/sh $boot/add-drivers.sh $REL" </dev/null || die "the drivers did not go in"
}
slot_is_amazons() { [ "$(kssh 'dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum' </dev/null | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] || no "the kernel in the slot is not Amazon's, so a restart would not be the way back"; }
sum_away() {	# the first change of a proof. From here on left() cleans up
	OPEN=1
	image_sum away || die "the image's checksum is still on the drive, nothing was started"
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/prove-kernel.sh
	. "$HERE/lib.sh"
	# After a login rescue would stay for an hour, and without power from the cable switch off after 30 minutes. If the Mac goes away then,
	# somebody would have to switch it on. So the button is pressed after 25 minutes in any case: a normal start, and every start is Amazon's
	# kernel. try_login (lib.sh) sends this as the first command of every login. Only rescue does something with it, and only once.
	FIRST_WORDS='[ "$(hostname)" != kindle-rescue ] || [ -e /run/leaving ] || { : >/run/leaving; ( sleep 1500; : >/run/button ) </dev/null >/dev/null 2>&1 & }'
	LOGIN_WAIT=2100		# 35 minutes: rescue leaves 25 minutes after a login, swyr is ended after 32 at the latest, and then Amazon's system starts
	KERNEL=$KOS_BUILD/kernel/out-next/uImage; MODULES=$KOS_BUILD/kernel/out-next/modules; KEXEC=$(dirname "$HERE")/kernel/kexec; ROUNDS=3
	IMAGE=$KOS_BUILD/out/kindle-os.img; FONT=$KOS_BUILD/kernel/rescue/font/font_8x16.c; HALF=; OPEN=; FIRST=; FIRST_DISK=; ODD=0; TIMES=; CRASHES=; UNPROVEN=; CLEAR=; JUMP=; JUMPS=0; SHOTS=; BEFORE=none
	LONG=1500; CABLE_ONLY=; BASE=; WAY=; RUN=; GOING=; WAITED=; ASLEEP=; AWAKE=; STEP=beginning; BEGAN=$(date '+%F %T'); KINDLE=none
	for a in "$@"; do case "$a" in --here|--clean|--status) WAY=here ;; esac; done
	[ -n "$WAY" ] || set -- "$@" --launch "$@"	# everything is read once here, what follows --launch goes to the run
	while [ $# -gt 0 ]; do
		[ "$1" != --launch ] || { shift; break; }
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --rescue ] || [ "$1" = --system ] || [ "$1" = --clean ] || [ "$1" = --status ]; then [ -z "$HALF" ] || die "one of --rescue, --system, --clean, --status"; HALF=${1#--}; shift
		elif [ "$1" = --kernel ]; then KERNEL=$2; shift 2
		elif [ "$1" = --modules ]; then MODULES=$2; shift 2
		elif [ "$1" = --kexec ]; then KEXEC=$2; shift 2
		elif [ "$1" = --image ]; then IMAGE=$2; shift 2
		elif [ "$1" = --rounds ]; then ROUNDS=$2; shift 2
		elif [ "$1" = --here ]; then shift
		elif [ "$1" = --cable-only ]; then CABLE_ONLY=1; shift
		elif [ "$1" = --clear-count ]; then CLEAR=1; shift
		else die "unknown option $1"; fi
	done
	[ -n "$HALF" ] || die "say which half: --rescue or --system (or --clean, --status)"
	[ -z "$CABLE_ONLY" ] || [ "$HALF" = system ] || die "--cable-only goes with --system"
	[ -z "$CLEAR" ] || [ "$HALF" = rescue ] || die "--clear-count goes with --rescue"
	mkdir -p "$SAVE_ROOT"
	[ "$HALF" != status ] || { show_status; return; }
	[ -n "$WAY" ] || { launch "$@"; return; }
	if [ "$HALF" = clean ]; then
		! running || no "a proof is running (process $PID), see prove-kernel.sh --status"
		KOS_HOSTS="$KOS_CABLE $KOS_WIFI"; find_login
		keep_awake anyway
		JUMP=kexec-boot-$(date +%Y%m%d-%H%M%S).log	# of the proof that was cut off. Its folder, if it is known
		SHOTS=$(dirname "$(noted log)"); [ "$SHOTS" != . ] && [ -d "$SHOTS" ] || SHOTS=$SAVE_ROOT
		clean || die "not cleaned up. Amazon's kernel has to run for that: $(dev d_seen)"
		return 0
	fi
	! running || no "a proof is running already (process $PID), see prove-kernel.sh --status"
	RUN=${KOS_RUN:-}
	trap left EXIT
	trap 'exit 143' TERM INT HUP
	step beginning
	[ "$HALF" = rescue ] || stage_done A || no "stage A is not confirmed (install-a.sh --confirm)"
	right_kernel
	case "$ROUNDS" in ''|0*|*[!0-9]*) die "--rounds needs a number from 1 on" ;; esac
	if [ "$HALF" = system ]; then	# the same list as install-b.sh: this half leans on all of it
		[ "$(proof_row "$KERNEL_SUM")" -ge 3 ] || no "3 starts into rescue have not passed since the last failure of that half, or they are older than 7 days or than the file. Run --rescue first"
		for k in guard hang crash alone; do proof_last $k "$KERNEL_SUM" || no "\"$k\" is not proven, too old, or failed the last time, and --system leans on it. Run --rescue first"; done
	fi
	( use_rescue ) || exit 1	# it can fail here, on this Mac: not for the first time when a start is on its way
	for f in kexec-boot kos-kexec kos_kexec.ko; do [ -s "$KEXEC/$f" ] || die "$KEXEC/$f is missing, kernel/kexec/build.sh makes it"; done
	[ -s "$FONT" ] || die "no $FONT, the text on the screen cannot be read without it"
	[ -r "$KOS_KEY2" ] || die "the spare key is not at $KOS_KEY2"
	WORK=$(mktemp -d)
	REL=$(check_kernel "$KERNEL" "$WORK/padded.img") || die "$KERNEL is not usable"
	case "$REL" in 2.6.31-rt11-kos*) ;; *) die "unexpected kernel version $REL" ;; esac
	BANNER=$(banner "$KERNEL")
	[ -n "$BANNER" ] || die "no version text in $KERNEL"
	[ -s "$MODULES/lib/modules/$REL/modules.dep" ] || die "no drivers for $REL in $MODULES"
	LC_ALL=C grep -a -o 'consoleblank=0[ -~]*' "$KERNEL" | grep -q 'panic=[1-9]' ||
		no "if this kernel crashes before its rescue system has a login, it stands still and nothing ends that. It needs panic=10 in its command line"
	[ "$HALF" = rescue ] || right_system
	SHOTS=${RUN:-$SAVE_ROOT/proof-$(date +%Y%m%d-%H%M%S)}
	mkdir -p "$SHOTS"
	caffeinate -ims -w $$ &		# this Mac stays awake until this script ends, however it ends: the cable's power and the timing need it
	AWAKE=$!

	KOS_HOSTS=$KOS_CABLE		# the proof is about the cable, wifi counts only for coming back and cleaning up
	find_login
	no_sleep on || exit 3
	HOLDING=1
	KINDLE=$(dev d_who)
	p4_first
	[ "$HALF" = rescue ] || chip_proven || no "the chip's watchdog is not proven on this Kindle with this kexec-boot. Run --rescue first"
	WAS=amazon
	case "$(dev d_seen)" in *" system=swyr "*)
		WAS=swyr
		counter_cleared || die "swyr has not cleared its start counter within 15 minutes. Is KOReader running? Nothing was restarted"
		if [ "$HALF" = system ]; then
			BASE=$(dev d_parts) || BASE=
			say "swyr's parts on Amazon's kernel: $BASE"
			for k in screen touch battery light; do case "$BASE" in *" $k=no "*) say "WARNING: $k is \"no\" already on Amazon's kernel, so this run cannot prove it" ;; esac; done
			if [ -z "$CABLE_ONLY" ]; then
				wifi_works "$BASE" || no "swyr has no login over wifi now, on Amazon's kernel, so a start under ours could not show it. Is this Mac in the same network? If no saved network is in reach: --cable-only"
			else
				l=$(wifi_state) || l=
				say "${l:-wifi: no answer}"
				wifi_away "$l" || no "--cable-only is for a Kindle with no saved wifi network in reach: $WHY_NOT"
			fi
		fi
		slot_is_amazons
		sum_away
		say "swyr runs, restarting into Amazon's system first"
		BEFORE=$(boot_id); t=$(clock)
		dev d_stock
		sleep 10
		back || die "Amazon's system did not come up"
		FIRST=$(started_after "$t"); FIRST_DISK=$(dev d_disk) || FIRST_DISK=unknown ;;	# what the restarts out of our kernel are compared with
	esac
	[ -z "$CABLE_ONLY" ] || [ $WAS = swyr ] || no "--cable-only has to ask swyr about its wifi first, but Amazon's system runs. Restart into swyr, then run this again"
	rest
	dev d_guard "$(half_kind)"
	dev d_first
	slot_is_amazons
	if [ "$HALF" = system ]; then [ "$(dev d_image)" = "$IMAGE_SUM" ] || no "the image on the Kindle is not $IMAGE, install that one first (install-a.sh)"; fi

	sum_away
	net on || die "the restart job did not go in, nothing was started"
	[ "$HALF" = system ] || net mark || die "the stand-in for kos-health did not go in, nothing was started"

	[ "$HALF" = system ] || chip_proven || attempt_chip
	if [ -n "$CLEAR" ]; then if [ "$(p4_is gap)" = 0 ]; then CLEAR=; say "there is no count to take away"; else attempt_clear; fi; fi
	if [ "$HALF" = rescue ] && ! proof_has guard "$KERNEL_SUM"; then
		net nodrivers || die "the drivers could not be hidden, nothing was started"
		attempt_guard
	fi
	add_drivers
	ROUND=0
	while [ "$ROUND" -lt "$ROUNDS" ]; do
		ROUND=$((ROUND + 1))
		say "round $ROUND of $ROUNDS"
		if [ "$HALF" = rescue ]; then attempt_rescue "$ROUND"; else attempt_full; fi
	done
	if [ "$HALF" = rescue ]; then
		proof_has hang "$KERNEL_SUM" || attempt_hang
		proof_has crash "$KERNEL_SUM" || attempt_crash
		proof_has alone "$KERNEL_SUM" || attempt_alone
	else judge_restarts; fi
	clean || die "the proof is done, but the Kindle was not cleaned up"
	OPEN=
	p4_same "$(half_kind)"
	say "the first 8192 bytes of partition 4 are the same as before the first start"
	say "kernel $KERNEL_SUM: $(proof_good "$KERNEL_SUM" "$(sum "$IMAGE" 2>/dev/null)") proofs of both kinds since the last failure, with the image in the build folder, 3 needed. Record: $SAVE_ROOT/kernel-proof.txt"
	[ -z "$UNPROVEN" ] || say "WARNING: not proven by this run, because swyr did not see it on Amazon's kernel either:$UNPROVEN"
	[ -z "$CABLE_ONLY" ] || proof_wifi "$KERNEL_SUM" "$IMAGE_SUM" || say "still missing for the flash: one round of --system with a login over wifi, without --cable-only, on the Kindle's own network"
	if [ $WAS = swyr ]; then
		restart_and_wait || die "the proof is done, but swyr did not come back within 35 minutes"
		say "swyr runs again: $(dev d_seen)"
	fi
	[ -z "$CRASHES" ] || die "our kernel seems to crash at every ordered restart, see the line \"restart\" in the record. The rounds themselves were good and count, but install-b.sh refuses until a run has a PASS there"
}
half_kind() { if [ "$HALF" = rescue ]; then echo rescue; else echo full; fi; }

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
