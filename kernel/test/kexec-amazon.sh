#!/bin/bash
# Runs both halves of kexec/kexec-boot, unchanged, in Amazon's own root with Amazon's shell and programs (BusyBox 1.17.1,
# emulated CPU), and gives every guard the thing it must refuse. It also looks for any word those programs do not know.
# The board of kexec-cases.sh cannot see that: it has another BusyBox.
# /proc and /sys are plain files with what the real Kindle says. Made up: insmod, rmmod, mount, sync, stop, initctl, reboot,
# setsid, dmesg, kos-kexec (its --quiet does to /proc/mounts what the real one did), and sleep, which does not wait but moves the clock (the last case has the real one).
# usage: kexec-amazon.sh [KEXEC-BOOT]     starts its own throwaway container, about 2 minutes
# KOS_LATE=1: also the cases that kexec-boot fails and kexec-boot.next passes
if [ ! -f /.dockerenv ]; then
	HERE=$(cd "$(dirname "$0")/.." && pwd); . "$HERE/../engine.sh"
	PATH="/usr/local/bin:$PATH" exec docker run --rm --network none -e KOS_LATE="${KOS_LATE:-}" -v "${1:-$HERE/kexec/kexec-boot}:/kexec-boot:ro" -v "$HERE/test/kexec-amazon.sh:/cases.sh:ro" \
		-v "${KOS_STOCK:-/Users/owner/kindle-build/fw}/stock-rootfs.tar:/stock-rootfs.tar:ro" kindle-os-tools bash /cases.sh
fi
in_root() { R=$1; W=$R/sys/devices/platform/mxc_wdt.0; C=$R/sys/devices/system/cpu/cpu0/cpufreq; K=$R/dev/shm/kos-kexec; L=$R/var/local/kexec-boot.log; P=$R/proc; cd $R || exit 1; }
R=/w; mkdir -p $R; tar xf /stock-rootfs.tar -C $R 2>/dev/null; cp "$(command -v qemu-arm-static)" $R/usr/bin/
in_root /w
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
mkdir -p $W $C $R/sys/class/rtc/rtc0 $P/sys/kernel/random $R/dev/shm $R/var/local $R/tmp $R/mnt/us $R/x $R/t
[ -c $R/dev/null ] || mknod -m 666 $R/dev/null c 1 3
# /proc/mounts of this Kindle under Amazon's system, 2026-12-25. Before kos-kexec --quiet, and after it (CHIP-DIAG1.txt, experiment 1)
cat >/mounts <<'IN'
rootfs / rootfs rw 0 0
/dev/root / ext3 ro,noatime,nodiratime,data=writeback 0 0
none /proc proc rw,nosuid,nodev,noexec,relatime 0 0
none /sys sysfs rw,nosuid,nodev,noexec,relatime 0 0
tmpfs /dev tmpfs rw,relatime,mode=755 0 0
tmpfs /dev/shm tmpfs rw,relatime 0 0
devpts /dev/pts devpts rw,relatime,gid=5,mode=620 0 0
tmpfs /var tmpfs rw,relatime,size=32768k 0 0
/dev/loop/2 /lib/firmware/cyttsp cramfs ro,noatime,nodiratime 0 0
/dev/loop/3 /usr/share/X11/xkb cramfs ro,noatime,nodiratime 0 0
/dev/loop/4 /usr/java/lib/fonts cramfs ro,noatime,nodiratime 0 0
/dev/loop/5 /etc/kdb.src cramfs ro,noatime,nodiratime 0 0
/dev/loop/6 /usr/lib/locale cramfs ro,noatime,nodiratime 0 0
/dev/loop/7 /usr/share/keyboard cramfs ro,noatime,nodiratime 0 0
/dev/mmcblk0p3 /var/local ext3 rw,relatime,errors=continue,data=writeback 0 0
/dev/loop/0 /mnt/base-us vfat rw,noexec,noatime,nodiratime,fmask=0000,dmask=0000,allow_utime=0022,codepage=cp437,iocharset=iso8859-1,shortname=mixed,utf8,errors=remount-ro 0 0
fsp /mnt/us fuse.fsp rw,nosuid,nodev,noatime,user_id=0,group_id=0,allow_other 0 0
IN
cat >/mounts.after <<'IN'
rootfs / rootfs rw 0 0
/dev/root / ext3 ro,noatime,nodiratime,data=writeback 0 0
none /proc proc rw,nosuid,nodev,noexec,relatime 0 0
none /sys sysfs rw,nosuid,nodev,noexec,relatime 0 0
tmpfs /dev tmpfs rw,relatime,mode=755 0 0
tmpfs /dev/shm tmpfs rw,relatime 0 0
devpts /dev/pts devpts rw,relatime,gid=5,mode=620 0 0
tmpfs /var tmpfs rw,relatime,size=32768k 0 0
/dev/loop/2 /lib/firmware/cyttsp cramfs ro,noatime,nodiratime 0 0
/dev/loop/3 /usr/share/X11/xkb cramfs ro,noatime,nodiratime 0 0
/dev/loop/4 /usr/java/lib/fonts cramfs ro,noatime,nodiratime 0 0
/dev/loop/5 /etc/kdb.src cramfs ro,noatime,nodiratime 0 0
/dev/loop/6 /usr/lib/locale cramfs ro,noatime,nodiratime 0 0
/dev/loop/7 /usr/share/keyboard cramfs ro,noatime,nodiratime 0 0
/dev/mmcblk0p3 /var/local ext3 ro,relatime,errors=continue,data=writeback 0 0
/dev/loop/0 /mnt/base-us vfat ro,noexec,noatime,nodiratime,fmask=0000,dmask=0000,allow_utime=0022,codepage=cp437,iocharset=iso8859-1,shortname=mixed,utf8,errors=remount-ro 0 0
fsp /mnt/us fuse.fsp rw,nosuid,nodev,noatime,user_id=0,group_id=0,allow_other 0 0
IN
fail=0
ok() { echo "ok    Amazon's programs: $*"; }
bad() { echo "FAIL  Amazon's programs: $*"; fail=1; }
# f NAME TEXT: a made up program in place of Amazon's, wherever that lies. Those are links to BusyBox, so never written through
f() {
	printf '#!/bin/sh\n%s\n' "$2" >t/new; chmod 755 t/new
	for d in bin usr/bin usr/sbin usr/local/bin; do [ ! -L $d/$1 ] && [ ! -e $d/$1 ] || cp --remove-destination t/new $d/$1; done
	cp --remove-destination t/new sbin/$1
}

fresh() { # everything as on a healthy Kindle, and no trace of the case before
	( cd t && rm -f rebooted mounts kk calls noinsmod normmod noremount noload late again during60 writable mountfail )
	rm -f var/local/kexec-boot.log 2>/dev/null; [ ! -d var/local/kexec-boot.log ] || rmdir var/local/kexec-boot.log
	if [ -d dev/shm/kos-kexec ]; then ( cd dev/shm/kos-kexec && rm -f log saved kernel.img kexec-boot kos-kexec kos_kexec.ko ); rmdir dev/shm/kos-kexec; else rm -f dev/shm/kos-kexec; fi
	[ -d mnt/us ] || { rm -f mnt/us; mkdir mnt/us; }; rm -f mnt/us/RESCUE
	echo 127 >$W/mxc_wdt_timeout; : >$W/wdog_rst; echo 800000 >$C/cpuinfo_max_freq; echo 800000 >$C/scaling_cur_freq; : >$C/scaling_governor
	echo 0 >$P/sys/kernel/panic; echo 0 >$P/sys/kernel/panic_on_oops; echo old-boot >$P/sys/kernel/random/boot_id
	echo 5000000 >$R/sys/class/rtc/rtc0/since_epoch; echo '400.00 100.00' >$P/uptime; printf 'Hardware\t: Freescale MX50 YOSHIME Board\n' >$P/cpuinfo
	cat /mounts >$P/mounts; rm -f dev/kmsg var/log/messages
	printf 'cyttsp4 1 0\ng_ether 1 0\nar6003 1 0\n' >$P/modules
	cp ${KB:-/kexec-boot} $R/x/kexec-boot; echo module >$R/x/kos_kexec.ko; echo kernel >$R/x/uImage
	cat >$R/x/kos-kexec <<'IN'
#!/bin/sh
echo "$*" >>/t/kk
[ "$1" != --load ] || [ ! -e /t/noload ] || exit 1
[ "$1" = --quiet ] && [ -e /proc/mounts ] || exit 0
[ ! -e /t/again ] || [ "$(grep -c quiet /t/kk)" != 2 ] || echo /var/local >/t/writable
w=$(cat /t/writable 2>/dev/null)
while read d m x; do case "$d" in /dev/*) [ "$m" = "$w" ] || x=$(echo "$x" | sed 's/^\([a-z0-9]*\) rw,/\1 ro,/') ;; esac; echo "$d $m $x"; done </proc/mounts >/t/m; cat /t/m >/proc/mounts
IN
	chmod 755 $R/x/kos-kexec
}
f insmod '[ ! -e /t/noinsmod ] || exit 1; echo "kos_kexec 1 0" >>/proc/modules'
f rmmod 'echo "rmmod $1" >>/t/calls; [ ! -e /t/normmod ] || exit 1; grep -v "^$1 " /proc/modules >/t/m; cat /t/m >/proc/modules'
# Amazon's mount, given only the folder, hands ext3 the old options of /proc/mounts and is refused, as on the real Kindle
read -r -d '' MOUNT <<'IN'
echo "$*" >>/t/mounts; [ ! -e /t/noremount ] || exit 1
for m in "$@"; do :; done
case " $* " in *' /dev/mmcblk0p3 /var/local ') ;; *) echo "mount: $m not mounted already, or bad option" >&2; exit 32 ;; esac
sed 's#^\(/dev/mmcblk0p3 /var/local ext3\) ro,#\1 rw,#' /proc/mounts >/t/m; cat /t/m >/proc/mounts
IN
f mount "$MOUNT"
f sync 'exit 0'; f dmesg 'exit 0'; f reboot 'echo "$*" >>/t/rebooted'
f stop 'echo "stop $*" >>/t/calls'; f initctl 'echo "initctl $*" >>/t/calls'; f setsid 'echo "setsid $*" >>/t/calls'
# Short waits and the chip's minute move the clock. The long ones belong to the guard: they last until the case is over.
read -r -d '' FAST <<'IN'
case "$1" in *[!0-9]*|'') echo "sleep: invalid number '$1'"; exit 1 ;; esac
if [ "$1" -ge 10 ] && [ "$1" != 60 ]; then until [ -e /t/over ]; do usleep 300000; done; kill $PPID; exit; fi
[ "$1" != 60 ] || [ -e /t/during60 ] || cp /sys/devices/platform/mxc_wdt.0/mxc_wdt_timeout /t/during60
u=$(cut -d. -f1 /proc/uptime); [ ! -s /t/word ] || [ $u -lt 60 ] || { cat /t/word >>/var/log/messages; rm -f /t/word; }	# the kernel's late word on the restart
if [ -s /t/due ]; then read -r at line </t/due; [ $((u + $1)) -lt $at ] || { echo "$line" >>/var/log/messages; rm -f /t/due; }; fi	# a word that comes at that second
[ ! -e /t/late ] || u=$((u + 100)); echo "$((u + $1)).00 1.0" >/proc/uptime
usleep 20000
IN
f sleep "$FAST"
# Amazon's shell has sleep inside and never looks for a file of that name. In this copy the word inside is another one
cp bin/busybox /busybox; LC_ALL=C sed -i 's/\x00sleep\x00/\x00sleeq\x00/' bin/busybox
! cmp -s /busybox bin/busybox || bad "the made up sleep is not used"
: >/words
# what a program says to a word it does not know. Never right in here
WORDS='invalid option|illegal option|unrecognized|not found|Usage:|bad number|invalid number|syntax error|unknown op|bad regex'
words() { cat "$@" 2>/dev/null | grep -aE "$WORDS" >>/words; }
sh_() { chroot $R /bin/sh "$@" >$R/t/said 2>&1 </dev/null; c=$?; sleep 0.3; words $R/t/said; return $c; }

# ---- first half: what it must refuse before anything is stopped
first() { # first WHAT TEXT ARGUMENT...
	m=$1; x=$2; shift 2; sh_ /x/kexec-boot "$@"; c=$?
	if [ $c != 0 ] && grep -aqF -- "$x" t/said && ! grep -aq setsid t/calls 2>/dev/null; then ok "refused, $m: $(grep -aF -- "$x" t/said | head -1)"; else bad "$m: code $c, $(head -2 t/said | tr '\n' ' ')"; fi
}
fresh; echo other >$P/cpuinfo; first "another machine" "this is not a Paperwhite 1" --chip
fresh; QEMU_UNAME=2.6.31-rt11-kos first "another kernel" "fits kernel 2.6.31-rt11-lab126 only" --chip
fresh; first "no such kernel file" "no file /x/none" /x/none
fresh; rm -f sys/devices/platform/mxc_wdt.0/wdog_rst; first "no wdog_rst" "the watchdog is not where it should be" --chip
fresh; rm -f sys/devices/platform/mxc_wdt.0/mxc_wdt_timeout; first "no time limit of the watchdog" "the watchdog is not where it should be" --chip
fresh; rm -f sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq; first "no CPU speed" "the CPU speed cannot be set" --chip
fresh; echo x >$K; first "no folder in memory" "no room in memory" --chip
fresh; : >t/noinsmod; first "a module that does not load" "the module does not load" --chip
fresh; : >t/noload; first "a kernel the module refuses" "see above" --system /x/uImage
fresh; echo 0 >$R/sys/class/rtc/rtc0/since_epoch; first "--chip without a clock" "there is no clock" --chip
fresh; mkdir $L; first "--chip with an old record that stays" "cannot be removed" --chip
fresh; rmdir mnt/us; echo x >mnt/us; first "no file RESCUE possible" "no RESCUE file could be made" /x/uImage
fresh; first "--chip with a kernel" "usage" --chip /x/uImage; first "no word at all" "usage"; first "an unknown word" "usage" --chop /x/uImage
fresh; chroot --userspec=1000:1000 $R /bin/sh /x/kexec-boot --chip >t/said 2>&1 </dev/null; words t/said
grep -q "only root can do this" t/said && ok "refused, another user" || bad "another user: $(head -1 t/said)"
# and what it must not refuse
goes() { m=$1; x=$2; shift 2; sh_ /x/kexec-boot "$@"; c=$?; [ $c = 0 ] && grep -q -- "kexec-boot $x\$" t/calls && ok "goes on, $m" || bad "$m: code $c, $(head -2 t/said | tr '\n' ' ')"; }
fresh; echo "kos_kexec 1 0" >>$P/modules; echo x >$L; goes "--chip on a healthy Kindle" --now-chip --chip
if grep -q load t/kk 2>/dev/null || [ -e $K/kernel.img ] || [ -e $L ]; then bad "--chip has a kernel or an old record"; else ok "--chip has no kernel with it and the old record is gone"; fi
fresh; goes "--system" --now --system /x/uImage; [ ! -e mnt/us/RESCUE ] && ok "no file RESCUE" || bad "a file RESCUE"
fresh; goes "a kernel for rescue" --now /x/uImage; [ -e mnt/us/RESCUE ] && ok "with a file RESCUE" || bad "no file RESCUE"
fresh; sh_ /x/kexec-boot --check /x/uImage && grep -q "check passed" t/said && [ "$(cat t/calls)" = "rmmod kos_kexec" ] && ok "--check, nothing was stopped" || bad "--check: $(cat t/said)"

# ---- after the restart
result() { # result WHAT TEXT CODE CLOCK RECORD
	fresh; echo new-boot >$P/sys/kernel/random/boot_id; echo '30.00 1.0' >$P/uptime; echo $4 >$R/sys/class/rtc/rtc0/since_epoch; [ -z "$5" ] || printf '%b\n' "$5" >$L
	mkdir -p var/log; printf '%b\n' "261225:072927 boot: ${6-C def:rst:reset=hard:version=268989}" "$7" >var/log/messages
	sh_ /x/kexec-boot --chip-result; c=$?; [ $c = $3 ] && grep -qF -- "$2" t/said && ok "--chip-result, $1: $(tail -1 t/said)" || bad "--chip-result, $1: code $c, $(head -2 t/said | tr '\n' ' ')"
}
A='chip: armed rtc=5000 boot=old-boot'
result "20 s" PASSED 0 5050 "$A"
result "60 s, a crash" "began 60 seconds" 1 5090 "$A"
result "a clock that went back" "began -3 seconds" 1 5027 "$A"
result "gave up" "the script restarted" 1 5050 "$A\ngave up: x"
result "no restart" "no restart yet" 1 5050 "chip: armed rtc=5000 boot=new-boot"
result "not armed" "did not get as far" 1 5050 "drivers unloaded"
result "no record" "there is no" 1 5050 ""
result "ordered or crashed" "an ordered restart or a crash" 1 5050 "$A" "I def:rbt:reset=user_reboot,version=268989:"
result "not said within 90 s" "did not say how" 1 5050 "$A" ""
result "the words are only in the kernel's memory" "last words in the kernel's memory: gave up: chip: no record" 1 5050 "drivers unloaded" "C def:rst:reset=hard:version=268989" "# [  312.6] kos: gave up: chip: no record could be written"
# the real kernel says how it was restarted 20 seconds after its start and later. Here after 60
late() { echo "261225:072927 boot: $1" >t/word; shift; result "$@" ""; [ ! -e t/word ] || { bad "--chip-result did not wait for the kernel's word"; rm -f t/word; }; }
late "C def:rst:reset=hard:version=268989" "the chip, said after 60 s" "reset=hard, this start began 20 seconds" 0 5050 "$A"
late "I def:rbt:reset=user_reboot,version=268989:" "ordered, said after 60 s" "an ordered restart or a crash" 1 5050 "$A"
# and this test sees it when the wait is not there
grep -v '^	while w=$(said ' /kexec-boot >/nowait; [ "$(($(wc -l </kexec-boot) - $(wc -l </nowait)))" = 1 ] || bad "the wait is not one line any more, the next case proves nothing"
echo "261225:072927 boot: C def:rst:reset=hard:version=268989" >t/word; KB=/nowait
result "a copy of kexec-boot without that wait does not know" "NOT PROVEN" 1 5050 "$A" ""; KB=; rm -f t/word
result "gave up after the record, in the kernel's memory only" "the script restarted" 1 5050 "$A" "C def:rst:reset=hard:version=268989" "# [  312.6] kos: gave up: x"

# "gave up" out of the kernel's memory comes after its word on the restart. t/due: the second it comes at (this start's 30th is the first look)
if [ -n "${KOS_LATE:-}" ]; then
	G='261225:072927 kernel: # [  312.6] kos: gave up: x'; H="C def:rst:reset=hard:version=268989"
	for d in 32 33; do echo "$d $G" >t/due; result "gave up, said $((d - 30)) s after the kernel's word" "the script restarted" 1 5050 "$A" "$H"; done
	echo "261225:072927 boot: $H" >t/word; echo "64 $G" >t/due; result "both late, gave up 4 s after the word" "the script restarted" 1 5050 "$A" ""
	rm -f t/word t/due; result "the chip, and nobody gave up" PASSED 0 5050 "$A"
fi

# ---- second half
fresh; chroot $R /bin/sh /x/kos-kexec --quiet; cmp -s $P/mounts /mounts.after && ok "the made up --quiet leaves the same list of disks as the real one did" || bad "the made up --quiet: $(diff $P/mounts /mounts.after | head -4)"
second() { # second WHAT MODE TEXT-IN-LOG JUMP(yes|no): runs until it gives up
	mkdir -p $K; cp x/kexec-boot x/kos-kexec x/kos_kexec.ko $K/; rm -f t/over
	chroot $R /bin/sh /dev/shm/kos-kexec/kexec-boot $2 >t/said 2>&1 </dev/null & p=$!
	n=0; while [ $n -lt 400 ] && kill -0 $p 2>/dev/null && ! grep -q '^restarting into' $K/log 2>/dev/null; do sleep 0.1; n=$((n + 1)); done
	sleep 0.7; kill $p 2>/dev/null; wait $p 2>/dev/null; : >t/over; sleep 1
	words t/said $K/log
	j=no; ! grep -q -e --go t/kk 2>/dev/null || j=yes
	if grep -aqF -- "$3" $K/log && [ $j = $4 ]; then ok "$1: $(grep -aF -- "$3" $K/log | head -1), jump: $j"; else bad "$1: jump: $j, $(tail -2 $K/log | tr '\n' ' ')"; fi
}
G='gave up: '
fresh; second "a healthy Kindle, its own list of disks" --now "${G}the start was refused" yes	# the made up jump comes back
grep -q '^gave up: the start was refused' $L && grep -q '^/dev/mmcblk0p3 /var/local ext3 rw' $P/mounts && ok "the last words are on partition 3 after it was read only" || bad "last words: $(tail -1 $L), $(tail -1 t/mounts)"
[ "$(head -1 t/calls)" = "initctl stop cron" ] && ok "cron is stopped before anything else" || bad "cron: $(head -1 t/calls)"
grep -q '^stop x' t/calls && grep -q '^stop lab126' t/calls && ok "x and lab126 are stopped" || bad "services: $(tr '\n' ';' <t/calls)"
[ "$(cat $P/sys/kernel/panic) $(cat $P/sys/kernel/panic_on_oops) $(cat $W/mxc_wdt_timeout)" = "10 1 90" ] && ok "a crash restarts after 10 s, the chip has 90 s at the jump" || bad "panic or time limit"
for m in g_ether g_file_storage ar6003; do fresh; : >t/normmod; echo "$m 1 0" >$P/modules; second "the driver $m stays" --now "${G}a driver could not be unloaded" no; done
fresh; echo 160000 >$C/scaling_cur_freq; second "a slow CPU" --now "${G}the CPU did not go to full speed" no
for x in /var/local /mnt/base-us /; do
	for m in --now --now-chip; do fresh; sed 's#^\(/dev/root / ext3\) ro#\1 rw#' /mounts >$P/mounts; echo $x >t/writable; second "$x stays writable, $m" $m "${G}still writable: $x" no; done
done
fresh; rm -f proc/mounts; second "the list of disks cannot be read" --now "${G}still writable: the list" no
fresh; second "--chip with a chip that does nothing" --now-chip "${G}chip: 60 seconds and no restart" no
l="$(cat t/during60) $(cat $W/mxc_wdt_timeout) $(cat $P/sys/kernel/panic)"
[ "$l" = "5 127 60" ] && ok "the chip had 5 s, then 127 again, and a crash 60 s" || bad "limits: $l, not 5 127 60"
grep -q '^chip: armed rtc=5000000 boot=old-boot$' $L && grep -q '^gave up' $L && ok "the record has both lines" || bad "record: $(cat $L)"
fresh; : >t/again; second "--chip, writable again after the record" --now-chip "${G}still writable: /var/local" no
fresh; : >t/late; second "--chip after slow steps" --now-chip "${G}chip: too late" no
fresh; rm -f sys/class/rtc/rtc0/since_epoch; second "--chip without a clock" --now-chip "${G}chip: no clock" no
fresh; : >t/noremount; second "--chip without a place for the record" --now-chip "${G}chip: no record could be written" no
grep -q '^kos: gave up: chip: no record' dev/kmsg && ok "then the last words are with the kernel" || bad "kmsg: $(cat dev/kmsg)"
fresh; ln -sf /dev/null proc/sys/kernel/panic; second "--chip, the wait after a crash cannot be set" --now-chip "${G}chip: a crash could be taken for the chip" no; rm -f proc/sys/kernel/panic

# ---- the way back with the real sleep: 10 s, and 20 more. The chip first when partition 3 did not take the last words
ends() { # ends WHAT FIRST(reboot|chip)
	echo 160000 >$C/scaling_cur_freq; mkdir -p $K; cp x/kexec-boot x/kos-kexec $K/; rm -f t/over
	chroot $R /bin/sh /dev/shm/kos-kexec/kexec-boot --now >t/said 2>&1 </dev/null & p=$!
	n=0; a=; b=; while [ $n -lt 100 ] && { [ -z "$a" ] || [ -z "$b" ]; }; do sleep 0.5; n=$((n + 1)); [ -n "$a" ] || [ ! -s t/rebooted ] || a=$n; [ -n "$b" ] || [ ! -s $W/wdog_rst ] || b=$n; done
	kill $p 2>/dev/null; words t/said $K/log
	d=$((${b:-999} - ${a:-0})); [ $2 = chip ] && { [ $d -ge -2 ] && [ $d -le 1 ]; } || { [ $2 = reboot ] && [ $d -ge 34 ] && [ $d -le 44 ]; }
	[ $? = 0 ] && [ "$(cat t/rebooted)" = "-n -f" ] && ok "$1: reboot -n -f after ${a:-never}, wdog_rst after ${b:-never} half seconds" || bad "$1: reboot after ${a:-never}, wdog_rst after ${b:-never} half seconds"
}
fresh; cp /busybox bin/busybox; ln -sf busybox bin/sleep; ln -sf ../bin/busybox sbin/sleep
cp -a /w /w2	# the first one's last process goes on writing
ends "giving up, the words are on partition 3" reboot
in_root /w2; fresh; : >t/noremount; ends "giving up, partition 3 does not come back" chip

[ ! -s /words ] && ok "no word that they do not know" || { bad "words they do not know:"; sort -u /words | head -20; }
[ $fail = 0 ] && echo "AMAZON CASES PASSED" || echo "AMAZON CASES FAILED"
exit $fail
