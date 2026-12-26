# check-amazon.sh: what the scripts run on the Kindle under Amazon's system, tried with Amazon's own shell and programs (BusyBox 1.17.1).
# Started by check.sh (part 21) in a throwaway container without any privilege: bash check-amazon.sh. Built on the script of REVIEW-PROOF2.
#   /S   the build folder, read only: Amazon's root (fw/stock-rootfs.tar), its kernel, our drivers, and for stage C and D the image and rescue's BusyBox
#   /P   this project, read only
#   $1   the programs with the options they are called with, as check.sh found them in the scripts: FILE <tab> COMMAND <tab> OPTIONS
# /proc, /sys and the storage are plain files that say what the real Kindle says. Every "2>/dev/null" of the tried copies goes to a file
# instead, so a word a program does not know is seen although the script hides it. A guard only counts when it refused the thing it is for.
# In Amazon's shell the programs inside BusyBox come before the ones in PATH, so what must not really happen (sleep, losetup, pivot_root, pidof, ifconfig)
# is a function at the top of each copy, and mount, reboot, initctl, iptables and lipc-* are files in /usr/local/bin. Their options are looked at in part 1.
[ -e /.dockerenv ] && [ ! -e /dev/mmcblk0 ] || { echo "FAIL  check-amazon.sh runs only in its container"; exit 1; }
R=/w; K=$R/var/local/kindle-os; I=/P/install
mkdir -p $R && tar xf /S/fw/stock-rootfs.tar -C $R 2>/dev/null; cp "$(command -v qemu-arm-static)" $R/usr/bin/
export QEMU_UNAME=2.6.31-rt11-lab126 QEMU_CPU=cortex-a8 PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
[ -x $R/bin/busybox ] && [ "$(chroot $R /bin/busybox 2>&1 | grep -c 'BusyBox v1.17.1')" = 1 ] || { echo "FAIL  Amazon's own BusyBox 1.17.1 does not run here"; exit 1; }
bad=0
ok() { echo "ok    $*"; }
fail() { echo "FAIL  $*"; bad=$((bad + 1)); }
WORDS='invalid option|unrecognized option|unknown option|not found|Usage:|bad number|syntax error|bad substitution|unknown op|invalid number|invalid mode|illegal'

# 1. every command and every option in the scripts, one by one
n=0; miss=
while IFS="$(printf '\t')" read -r where cmd opts; do
	[ -n "$cmd" ] || continue
	n=$((n + 1))
	if [ -z "$opts" ]; then
		chroot $R /bin/sh -c "type $cmd" >/dev/null 2>&1 </dev/null || { miss=1; fail "$where: Amazon's system has no program \"$cmd\""; }
	else
		w=$(timeout 20 chroot $R /bin/sh -c "$cmd $opts" 2>&1 </dev/null | grep -aE "invalid option|unrecognized option|unknown option|illegal option|invalid argument|can't execute" | head -1)
		[ -z "$w" ] || { miss=1; fail "$where: \"$cmd $opts\" on Amazon's system: $w"; }
	fi
done <<<"$1"
[ $n -gt 60 ] || fail "only $n commands were found in the scripts"
[ -n "$miss" ] || ok "Amazon's system knows every one of the $n commands and options the scripts use there"

# 2. the Kindle
put() { mkdir -p "$(dirname "$R$1")"; printf '%b' "$2" >"$R$1"; }
STUBS='sleep() { /bin/busybox usleep ${NAP:-300000}; }
busybox() { echo "busybox $*" >>/tmp/called; exit 0; }
losetup() { echo "losetup $*" >>/tmp/called; case "$1" in -o) : >/tmp/loop${4##*/}${3##*/} ;; -d) ;; *) [ $# = 2 ] ;; esac; }
pivot_root() { echo "pivot_root $*" >>/tmp/called; return 1; }
pidof() { echo 999999; }
kill() { echo "kill $*" >>/tmp/called; }
ifconfig() { echo "ifconfig $*" >>/tmp/called; [ $# != 1 ] || echo "          inet addr:10.55.0.2  Bcast:10.55.0.255  Mask:255.255.255.0"; }'
copy() {	# $1 script, $2 where: the tried copy
	mkdir -p "$(dirname "$R$2")"
	{ head -1 "$1"; echo "$STUBS"; tail -n +2 "$1" | sed -e 's#>/dev/null 2>&1#>/dev/null 2>>/tmp/words#g' -e 's#2>/dev/null#2>>/tmp/words#g'; } >"$R$2"; chmod 755 "$R$2"
}
stub() { printf '#!/bin/sh\necho "%s $*" >>/tmp/called\n%s\n' "$1" "$2" >$R/usr/local/bin/$1; chmod 755 $R/usr/local/bin/$1; }
mkdir -p $R/usr/local/bin $R/tmp $R/dev/loop $R/dev/shm/kos-proof $R/mnt/us/kindle-os $R/mnt/us/documents $R/mnt/rwfs $R/var/run $R/proc/77 $R/lib/modules/2.6.31-rt11-lab126 $R/sys/class/net/usb0
for m in iptables-restore fsck.vfat udevadm; do stub $m; done
stub reboot 'kill -9 $PPID'
stub mount '[ ! -e /tmp/mount-refuses ] || { echo "mount: permission denied"; exit 1; }; case "$1 $2 $3" in "-o bind /dev/null") echo "null $4 devtmpfs rw 0 0" >>/proc/mounts ;; esac'
stub umount 'if [ "$1" = -l ]; then shift; elif [ -e /tmp/busy ]; then echo "umount: can not umount $1: Device or resource busy" >&2; exit 1; fi; grep -v " $1 " /proc/mounts >/tmp/mounts.new; cat /tmp/mounts.new >/proc/mounts'
stub initctl 'case "$1 $2" in "status framework") cat /tmp/framework ;; status*) echo "$2 stop/waiting" ;; esac'
stub iptables 'case "$*" in "-n -L INPUT") echo "KINDLE_OWNER_SPARE  tcp" ;; "-n -L KINDLE"*) exit 1 ;; esac'
stub lipc-set-prop 'exit $(cat /tmp/lipc)'; stub lipc-get-prop 'cat /tmp/prevent'
stub lipc-hash-prop "printf 'essid = \"Test Net\"\\nsecured = \"yes\"\\nsmethod = \"wpa2\"\\npsk = \"not a real one\"\\n'"
put /tmp/framework 'framework start/running, process 1\n'; put /tmp/lipc '0\n'; put /tmp/prevent '1\n'
WD=/sys/devices/platform/mxc_wdt.0; CHG=/sys/devices/platform/aplite_charger.0/connected; BAT=/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity
put /proc/board_id 00A41TEST; put /proc/cpuinfo 'Hardware\t: Freescale MX50 YOSHIME Board\n'; put $WD/mxc_wdt_timeout '127\n'; put $CHG '1\n'; put $BAT '100%%\n'; put /sys/block/mmcblk0/mmcblk0p1/start '65536\n'
put /sys/class/rtc/rtc0/since_epoch '5000400\n'; put /proc/uptime '400.00 100.00\n'; put /proc/sys/kernel/random/boot_id 'id1\n'; put /proc/sys/vm/drop_caches ''; put /proc/cmdline 'root=/dev/mmcblk0p1 rw\n'
put /proc/sys/kernel/panic '0\n'; put /proc/sys/kernel/softlockup_panic '0\n'; put /proc/77/cmdline '/usr/bin/sleep\0'; put /etc/prettyversion.txt 'Kindle 5.6.1.1 (1234)\n'; mkdir -p $R/proc/net
MOUNTS='/dev/mmcblk0p1 / ext3 ro 0 0\nfsp /mnt/us fuse.fsp rw 0 0\n'; put /proc/mounts "$MOUNTS"; put /proc/modules 'cyttsp4 1 0\n'
put /proc/net/tcp '  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n   0: 00000000:08B0 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 1 1 0 100 0 0 10 -1\n'
BS=$(KOS_STORE=/S python3 -I /P/kernel/gate/slot.py /box /S/kernel/out-next/uImage) && [ ${#BS} = 64 ] || fail "slot.py makes no box for the gate"
zero() { head -c $(($1 * 4096)) /dev/zero; }
slot() {	# amazon | ours (anything that is not Amazon's) | gate WORD [damaged | copy]: the layout of kernel/gate/GATE.txt, damaged: one byte of Amazon's kernel behind the gate, copy: its first sector
	{ zero 65; case $1 in
	amazon) cat /S/fw/uImage; zero 2400 ;;
	ours) head -c 4849664 /dev/urandom; zero 1425 ;;
	gate) cat /box/gate.4k; tail -c +4097 /S/fw/uImage; cat /box/copy.4k; zero 79; cat /box/choice-$2.4k; zero 15; cat /box/ours.img ;;
	esac; } >$R/dev/mmcblk0
	case "${3:-}" in damaged) printf x | dd of=$R/dev/mmcblk0 bs=1 seek=$((266240 + 900000)) conv=notrunc 2>/dev/null ;; copy) printf x | dd of=$R/dev/mmcblk0 bs=1 seek=$((266240 + 4849664 + 100)) conv=notrunc 2>/dev/null ;; esac
}
slot amazon; head -c 4096 /dev/zero >$R/dev/mmcblk0p1; { head -c 454 /dev/zero; printf '\020\0\0\0'; head -c 638 /dev/zero; } >$R/dev/mmcblk0p4
copy $I/device/stage.sh /var/local/kindle-os/boot/stage.sh; copy $I/device/fixup /var/local/system/fixup; copy $I/device/restore-kernel.sh /var/local/kindle-os/boot/restore-kernel.sh
SP=/var/local/kindle-owner-spare; copy $I/device/stay-awake $SP/stay-awake; copy $I/device/spare-login $SP/start; put $SP/dropbear '#!/bin/sh\necho "dropbear $*" >>/tmp/called\n'; chmod 755 $R$SP/dropbear
mkdir -p $R/etc/crontab.d; [ -d $R/etc/crontab ] || mkdir -p $R/etc/crontab; echo "*/2 * * * * $SP/start" >>$R/etc/crontab/root
put /var/run/kindle-owner-awake '400 s after power on: preventScreenSaver set, code 0\n'
put /dev/shm/kos-proof/kexec-boot '#!/bin/sh\necho "kexec-boot $*" >>/tmp/called\n'
IMG=/mnt/us/kindle-os/kindle-os.img; put $IMG 'an image\n'; SUM=$(sha256sum <$R$IMG | cut -d' ' -f1); put $IMG.sha256 "$SUM  kindle-os.img\n"
copy $I/prove-kernel.sh /tmp/pk; copy $I/install-a.sh /tmp/ia; copy $I/uninstall-a.sh /tmp/ua; copy $I/device/proof-net.sh /tmp/net; copy $I/device/no-sleep.sh /tmp/ns; copy $I/device/image-sum.sh /tmp/sum; copy $I/device/add-drivers.sh /tmp/drv

# run WHAT CODE TEXT COMMAND...: the command must end with CODE, say TEXT, and no program may meet a word it does not know. Input: $IN
runs=0; IN=/dev/null; o=
run() {
	what=$1; code=$2; text=$3; shift 3
	: >$R/tmp/words; o=$(timeout 90 chroot $R "$@" 2>&1 <$IN); c=$?
	w=$(grep -aE "$WORDS" $R/tmp/words | head -2 | tr '\n' ';'); w=$w$(echo "$o" | grep -aE "$WORDS|No such file" | head -2 | tr '\n' ';')
	runs=$((runs + 1))
	[ $c = "$code" ] && [ -z "$w" ] && echo "$o" | grep -qE "$text" && return 0
	fail "$what: code $c instead of $code, says \"$(echo "$o" | head -2 | cut -c1-160 | tr '\n' ' ')\"${w:+, words: $w}"; return 1
}
dev() { s=$1; shift; IN=$R/tmp/$s; case $1 in 0) dc=0; dt=$2; shift 2 ;; *) dc=3; dt="REFUSED: .*$2"; shift 2 ;; esac; run "$s $*" $dc "$dt" /bin/sh -s -- --on-device "$@"; r=$?; IN=/dev/null; return $r; }	# the way lib.sh's dev does it
called() { grep -qE -- "$1" $R/tmp/called || fail "$2 was not called: $(tail -3 $R/tmp/called | tr '\n' ';')"; }
is() { [ "$(cat $R$1 2>/dev/null)" = "$2" ] || fail "$1 is \"$(cat $R$1 2>&1 | head -1)\", not \"$2\""; }
gone() { [ ! -e $R$1 ] || fail "$1 is still there"; }
part() { [ $bad = "$was" ] && ok "$1"; was=$bad; }
was=$bad

# 3. the proof on a healthy Kindle
G='device is right, battery 100 %'
dev pk 0 "$G" d_guard rescue; dev pk 0 '^400$' d_up; dev pk 0 '^yes$' d_awake; dev pk 0 '^yes$' d_by_hand; dev pk 0 '^/var/local/kindle-os$' d_where; dev pk 0 "^$SUM\$" d_image; dev pk 0 '^$' d_folder
dev pk 0 '^no$' d_moving; dev pk 0 '^[0-9a-f]{12}$' d_who; dev pk 0 '^host=.* system=amazon good=no release=2.6.31-rt11-lab126 uptime=400 boot=id1$' d_seen; dev pk 0 '^$' d_first; dev pk 0 '^none$' d_tries
dev pk 0 '^tries=none dark=none$' d_left; dev pk 0 '^$' d_slot; put /var/local/kindle-os/log/boot.log 'the log\n'; dev pk 0 'the log' d_log; put /var/local/kexec-boot.log 'chip: x\n'; dev pk 0 'the log' d_log; rm -f $R/var/local/kexec-boot.log
echo k >$R/dev/shm/kos-proof/uImage; dev pk 0 '^$' d_check "$(sha256sum <$R/dev/shm/kos-proof/uImage | cut -d' ' -f1)"; dev pk 3 'not the one that was sent' d_check 00; called 'kexec-boot --check' 'kexec-boot --check'
put $CHG '1\n'; put /var/local/kindle-os/boot/enabled 'on\n'; put /var/local/kindle-os/trust-boot 'x\n'; dev pk 0 "$G" d_guard full
part "the proof's looks at a healthy Kindle answer the same with Amazon's programs"

# 4. each guard with the thing it must refuse. The change is taken back after each
keep() { cp -a "$R$1" $R/tmp/kept; }; back() { rm -f "$R$1"; cp -a $R/tmp/kept "$R$1"; }
refuse() { keep "$1"; put "$1" "$2"; shift 2; dev "$@"; r=$?; back "$f0"; return $r; }
gu() { f0=$1; refuse "$1" "$2" pk 3 "$3" d_guard "${4:-rescue}"; }
for f in RESCUE RESCUE.txt Rescue rescue.TXT; do put /mnt/us/$f hold; dev pk 3 'a file RESCUE is on the books drive' d_guard rescue; rm -f $R/mnt/us/$f; done
for f in RESCUE.md 'my RESCUE' RESCUEtxt; do put "/mnt/us/$f" x; dev pk 0 "$G" d_guard rescue; rm -f "$R/mnt/us/$f"; done
gu /proc/board_id '01B0TEST' 'board number'; gu /proc/cpuinfo 'MX50 YOSHI\n' 'wrong processor'; gu /sys/block/mmcblk0/mmcblk0p1/start '1\n' 'divided differently'; gu /var/local/kindle-os/boot/stage.sh 'old\n' 'older than this script'
gu /var/local/system/fixup 'x\n' 'boot hook'; gu /proc/mounts '/dev/mmcblk0p1 / ext3 ro 0 0\n' 'books drive is not there'; gu /etc/crontab/root 'x\n' 'keeps Amazon'; gu $CHG '0\n' 'no power'; gu $BAT '9%%\n' 'battery at 9'
gu $BAT 'x\n' 'battery at'; f0=/var/local/kindle-os/trust-boot; mv $R$f0 $R/tmp/tb; dev pk 3 'not confirmed' d_guard full; mv $R/tmp/tb $R$f0
chmod 644 $R$SP/stay-awake; dev pk 3 'keeps Amazon' d_guard rescue; chmod 755 $R$SP/stay-awake
QEMU_UNAME=2.6.31-rt11-kos dev pk 3 'not what runs' d_guard rescue; put /run/kos/boot.env x; dev pk 3 'not what runs' d_guard rescue; rm -f $R/run/kos/boot.env
put /var/local/kindle-os/tries '1\n'; dev pk 3 'did not prove good' d_first; rm -f $R$K/tries $K/tries
slot ours; IN=$R/tmp/pk; run 'd_slot with another kernel' 1 '^$' /bin/sh -s -- --on-device d_slot; IN=/dev/null; slot amazon
printf '/bin/sh\0/dev/shm/kos-kexec/kexec-boot\0--now\0' >$R/proc/77/cmdline; dev pk 0 '^yes$' d_moving; printf '/bin/sh\0-s\0--\0--on-device\0d_go\0rescue\0' >$R/proc/77/cmdline; dev pk 0 '^yes$' d_moving; printf 'sleep\0' >$R/proc/77/cmdline
put /var/run/kindle-owner-awake '400 s after power on: preventScreenSaver set, code 1\n'; dev pk 0 '^no$' d_awake; rm -f $R/var/run/kindle-owner-awake; dev pk 0 '^no$' d_awake; put /tmp/prevent '0\n'; dev pk 0 '^no$' d_by_hand; put /tmp/prevent '1\n'
part "every guard of the proof refuses what it is there for, with Amazon's programs: RESCUE in four spellings, board, kernel, storage, boot switch, hook, drive, cron, power, battery, trust, counter, slot"

# 5. the net and the two orders
dev pk 3 'sha256 is on the drive' d_go rescue; dev pk 3 'sha256 is on the drive' d_chip
image() { IN=$R/tmp/sum; run "image-sum.sh $1" "$2" "$3" /bin/sh -s -- $1; IN=/dev/null; }; net() { IN=$R/tmp/net; run "proof-net.sh $1" "$2" "$3" /bin/sh -s -- "$1"; IN=/dev/null; }
f0=/proc/mounts; keep $f0; put $f0 'x / ext3 ro 0 0\n'; image away 3 'drive is not there'; back $f0
image state 0 '^there$'; image away 0 '^away:'; gone $IMG.sha256; image state 0 '^away$'
dev pk 3 'restart job is not there' d_go rescue; dev pk 3 'restart job is not there' d_chip
f0=/etc/prettyversion.txt; keep $f0; put $f0 'swyr\n'; net on 3 "Amazon's system is not on partition 1"; back $f0
net on 0 'proof net: on'; dev pk 3 'rescue would not stay' d_go rescue; net mark 0 'proof net: mark'; : >$R/tmp/called
dev pk 0 '^$' d_chip; called '^kexec-boot --chip$' 'kexec-boot --chip'; [ -e $R/mnt/us/BOOT_STOCK ] || fail 'd_chip left no BOOT_STOCK'; rm -f $R/mnt/us/BOOT_STOCK
put /var/local/kindle-os/rescue-dark 5; put /var/local/kindle-os/unheard 1; dev pk 0 '^$' d_go rescue; called '^kexec-boot --system /dev/shm/kos-proof/uImage$' 'kexec-boot --system'; is /var/local/kindle-os/tries 3; gone /var/local/kindle-os/rescue-dark; gone /var/local/kindle-os/unheard; [ -e $R/mnt/us/BOOT_STOCK ] || fail 'd_go left no BOOT_STOCK'
dev pk 0 '^tries=3 dark=none$' d_left; dev pk 3 'stand-in for kos-health is still there' d_go full
# the job itself, under our kernel, by Amazon's shell the way upstart runs it
job() { sed -n '/^script$/,/^end script$/p' $R/etc/upstart/kos-proof.conf | sed '1d;$d' >$R/tmp/job0; { echo '#!/bin/sh'; cat $R/tmp/job0; } >$R/tmp/job1; copy $R/tmp/job1 /tmp/job; : >$R/tmp/called; NAP=20000 QEMU_UNAME=$2 run "the restart job, $1" "$3" "$4" /bin/sh -e /tmp/job; }
job "under Amazon's kernel" 2.6.31-rt11-lab126 0 '^$'; ! grep -q reboot $R/tmp/called || fail "the restart job restarts Amazon's own start"
job 'nobody takes over' 2.6.31-rt11-kos 137 '^'; called '^reboot -n -f$' 'reboot by the restart job'
put $CHG '0\n'; put $WD/mxc_wdt_kernel_feed '300\n'; put /var/run/kos-switch ''; ( /bin/sleep 4; rm -f $R/var/run/kos-switch; put /run/kos/boot.env x; /bin/sleep 1; put $WD/mxc_wdt_kernel_feed 'always\n' ) &	# 4 s are more than 4 minutes here
job 'the boot switch works, and the word comes late' 2.6.31-rt11-kos 0 '^$'; ! grep -q '^reboot' $R/tmp/called || fail 'the restart job restarts although the boot switch works'; called '^busybox reboot -n -f$' 'the restart without power'; is /run/kos/proof-word always; is $WD/mxc_wdt_kernel_feed 1800
[ -e $R/mnt/us/BOOT_STOCK ] || fail "no BOOT_STOCK on the drive after swyr's word, so swyr would come back and sleep on battery"
rm -f $R/mnt/us/BOOT_STOCK $R/run/kos/boot.env $R/run/kos/proof-word $R$WD/mxc_wdt_kernel_feed; put $CHG '1\n'
# device/no-sleep.sh with Amazon's shell and programs
ns() { IN=$R/tmp/ns; run "no-sleep.sh $1" "$2" "$3" /bin/sh -s -- $1; IN=/dev/null; }; held() { grep -q ' /sys/power/state ' $R/proc/mounts; }
ns 'on 60' 0 '^awake for this job, 60 s'; held || fail 'no-sleep.sh on: sleep is not held'; ns off 0 'sleep is again as it was'; ! held || fail 'no-sleep.sh off: sleep is still held'
ns 'on 1' 0 '^awake'; /bin/sleep 3; ! held || fail 'the hold of a job that died does not run out'; put $CHG '0\n'; ns 'on 60' 3 'no power from the cable'; ! held || fail 'held although refused'; ns 'again 60' 0 '^awake'; held || fail 'again: not held'; ns off 0 'sleep is again'; put $CHG '1\n'
: >$R/tmp/mount-refuses; ns 'on 60' 3 'could not be covered'; ! held || fail 'held although the cover was refused'; rm $R/tmp/mount-refuses
ns 'on 60 first' 0 '^awake'; ns 'on 60 second' 0 '^awake'; ns 'off first' 0 'Another one still holds'; held || fail 'the end of one job takes the cover from another'; ns 'off second' 0 'sleep is again'; ! held || fail 'the cover stays after the last job'
: >$R/tmp/busy; ns 'on 60 x' 0 '^awake'; : >$R/tmp/called; ns 'off x' 0 'sleep is again'; called '^umount -l /sys/power/state' 'umount -l'; ! held || fail 'a switch that is in use stays covered'; rm $R/tmp/busy
w=$(timeout 20 chroot $R /bin/umount -l /nowhere 2>&1 | grep -aE "$WORDS"); [ -z "$w" ] || fail "umount -l on Amazon's system: $w"
# the looks of make-persistent.sh after a start of Amazon's system, which gives root's group what root has, and the list of books
OW=/var/local/kindle-owner-ssh; mkdir -p $R$OW/settings/SSH; echo k >$R$OW/settings/SSH/authorized_keys; mkdir -p $R$SP/settings/SSH; [ -e $R$SP/settings/SSH/authorized_keys ] || echo k >$R$SP/settings/SSH/authorized_keys; chmod 600 $R$OW/settings/SSH/authorized_keys $R$SP/settings/SSH/authorized_keys
for f in kindle-owner-ssh kindle-owner-usb cron; do put /etc/upstart/$f.conf 'start on started lab126\nrespawn\n'; done; for f in ssh-start usb-setup; do put $OW/$f 'wlan0 usb0 10.55.0.0/24 10.55.0.2\n'; done
put /proc/stat 'btime 1000\n'; copy $I/make-persistent.sh /tmp/mp; copy $I/remove-amazon-books.sh /tmp/rb; chroot $R /bin/chmod -R g=u $OW $SP/settings; [ "$(stat -c %a $R$OW/settings/SSH/authorized_keys)" = 660 ] || fail "chmod g=u did not do what it does in Amazon's start"
dev mp 0 '^ok +only root can change the key list' d_check; echo "$o" | grep -q '^ok *spare login: only root can change its key list' || fail 'the spare key list counts as open to others after a start'
chmod 666 $R$OW/settings/SSH/authorized_keys; dev mp 0 '^MISSING +only root can change the key list' d_check; rm $R$OW/settings/SSH/authorized_keys
book() { { head -c 60 /dev/zero; printf 'BOOKMOBI'; head -c 10 /dev/zero; printf '\0\0\0\122'; printf '\0\0\0\0\0\0\0\0\0\0\0\0\0%b' "$2"; } >"$R/mnt/us/documents/$1"; }
book 'a locked one.azw3' '\002'; book 'B.MOBI' '\002'; book open.prc '\0'; book 'locked.txt' '\002'
dev rb 0 '^end$' d_list; [ "$(echo "$o" | grep '^p ' | sort | tr '\n' ';')" = 'p documents/B.MOBI;p documents/a locked one.azw3;' ] || [ "$(echo "$o" | grep '^p ' | sort | tr '\n' ';')" = 'p B.MOBI;p a locked one.azw3;' ] || fail "remove-amazon-books.sh --plan: the locked books are not named: $(echo "$o" | grep '^p ' | tr '\n' ';')"
for b in 'a locked one.azw3' B.MOBI open.prc locked.txt; do rm "$R/mnt/us/documents/$b"; done
part "two jobs, a switch in use and a refused cover with Amazon's programs; the key list and the list of locked books are read rightly after a start of Amazon's system"
# our drivers, unpacked and indexed on the Kindle
MD=/S/kernel/out-next/modules; REL=$(ls $MD/lib/modules | head -1); IN=/dev/null
run 'add-drivers.sh without the file' 3 'modules.tar is missing' /bin/sh /tmp/drv "$REL"; run 'add-drivers.sh for another kernel' 3 'not a version of ours' /bin/sh /tmp/drv 2.6.31-rt11-lab126
tar --format ustar -cf $K/boot/modules.tar -C $MD "lib/modules/$REL"; run add-drivers.sh 0 "drivers for $REL are in place" /bin/sh /tmp/drv "$REL"
net nodrivers 0 'nodrivers'; gone /lib/modules/$REL/modules.dep; net off 0 'proof net: off'; gone /etc/upstart/kos-proof.conf; gone /usr/sbin/kos-health; [ -s $R/lib/modules/$REL/modules.dep ] || fail 'the index of our drivers did not come back'
keep $IMG; put $IMG 'another image\n'; image back 3 'the image on the drive is not'; gone $IMG.sha256; back $IMG
slot ours; image back 3 "partition 1 is not swyr's"; slot amazon; image back 0 '^back: '; is $IMG.sha256 "$SUM  kindle-os.img"; gone $IMG.sha256.away
# with a note of the next rescue, and the proof's own files
cp $R/dev/mmcblk0p4 $R/tmp/p4; head -c 12288 /dev/zero | tr '\\0' x >>$R/dev/mmcblk0p4; printf 'swyr note screen 2\n' | dd of=$R/dev/mmcblk0p4 bs=512 seek=9 conv=notrunc 2>/dev/null; cp $R/dev/mmcblk0p4 $R/tmp/p4.want
put /var/local/kindle-os/looking '3\n'; put /var/local/kindle-os/tries '3\n'; put /var/local/kindle-os/boot/add-drivers.sh 'x\n'
dev pk 0 'still stands in front' d_clear; gone /mnt/us/BOOT_STOCK; gone /var/local/kindle-os/tries; gone /var/local/kindle-os/looking; gone /var/local/kindle-os/boot/add-drivers.sh
dev pk 3 'counted crashes' d_go full; cmp $R/dev/mmcblk0p4 $R/tmp/p4.want || fail "the proof wrote onto partition 4"; cp $R/tmp/p4 $R/dev/mmcblk0p4; dev pk 0 'the drivers away$' d_clear
# the first 8192 bytes of partition 4, read with Amazon's own programs: as they are on the Kindle, with a note of rescue, with something that is not rescue's
{ head -c 450 /dev/zero; printf '\013\003\320\377\020\0\0\0\360\257\052\0'; head -c 48 /dev/zero; printf '\125\252'; head -c 7680 /dev/zero; printf '\353\130\220'; head -c 4093 /dev/zero; } >/p4-good
P4T="begins=16 table=0b03d0ff10000000f0af2a00$(printf '%096d' 0)55aa volume=eb5890 volume-sum=$(tail -c +8193 /p4-good | head -c 512 | sha256sum | cut -c1-64) sum-8192"
cp /p4-good $R/dev/mmcblk0p4; dev pk 0 "^p4: read=7680 gap=0 foreign=0 $P4T=$(head -c 8192 /p4-good | sha256sum | cut -c1-64) note-off=\"no\" like-a-volume=no count: looks=\"\" screen=\"\" dark=\"\"\$" d_p4
printf 'swyr note books 2\n' | dd of=$R/dev/mmcblk0p4 bs=512 seek=8 conv=notrunc 2>/dev/null; cp $R/dev/mmcblk0p4 /p4-note; dev pk 0 "^p4: read=7680 gap=18 foreign=0 $P4T=.* count: looks=\"books 2\" screen=\"\" dark=\"\"\$" d_p4
printf 'a\377\001b' | dd of=$R/dev/mmcblk0p4 bs=512 seek=9 conv=notrunc 2>/dev/null; dev pk 0 'gap=22 foreign=1 .* screen="a..b"' d_p4; cp /p4-good $R/dev/mmcblk0p4; printf 'swyr no' | dd of=$R/dev/mmcblk0p4 bs=512 seek=9 conv=notrunc 2>/dev/null
mkdir -p $R/var/local/kindle-os; echo 'no start note: partition 4 cannot be read' >$R/var/local/kindle-os/start-note-off; dev pk 0 'gap=7 foreign=0 .* note-off="no start note. partition 4 cannot be read" like-a-volume=no .* screen="torn"' d_p4; rm $R/var/local/kindle-os/start-note-off
for w in 0:'\353\074\220' 54:FAT16 82:FAT32 11:'\000\002'; do cp /p4-good $R/dev/mmcblk0p4; printf "${w#*:}" | dd of=$R/dev/mmcblk0p4 bs=1 seek=${w%%:*} conv=notrunc 2>/dev/null; dev pk 0 ' like-a-volume=yes ' d_p4; done; cp $R/tmp/p4 $R/dev/mmcblk0p4
dev pk 0 '^$' d_stock; [ -e $R/mnt/us/BOOT_STOCK ] || fail 'd_stock left no BOOT_STOCK'; rm -f $R/mnt/us/BOOT_STOCK; : >$R/tmp/called; dev pk 0 '^$' d_restart; /bin/sleep 2; called '^reboot' 'the restart'
printf 'some file\n' >/tmp/f; IN=/tmp/f; run 'put, first part' 0 '^$' /bin/sh -c "cat >'/tmp/a.new'"; IN=/dev/null; run 'put, second part' 0 "^$(sha256sum </tmp/f | cut -d' ' -f1)" /bin/sh -c "sha256sum '/tmp/a.new'"; run 'put, third part' 0 '^$' /bin/sh -c "mv '/tmp/a.new' '/tmp/a' && sync"
run 'the look at the slot' 0 '^898a5d0d2c0903643b1149c1f134be89' /bin/sh -c 'dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum'
part "the net goes in, holds and goes out with Amazon's programs: checksum, restart job (run in all its cases), no sleep while a job runs, stand-in, drivers, both orders, clean up"

# 6. kexec-boot: the answer of the chip test, asked the way the proof asks it, and the two looks before a jump
KB=/P/kernel/kexec/kexec-boot; A=/var/local/kexec-boot.log; copy $KB /tmp/kb
chip() { IN=$R/tmp/kb; run "kexec-boot --chip-result, $1" "$2" "$3" /bin/sh -s -- --chip-result; IN=/dev/null; }
LM=/var/log/messages; put $LM '261225:072927 boot: C def:rst:reset=hard:version=268989\n'
rm -f $R$A; chip 'no record' 1 'NOT PROVEN'; put $A 'chip: armed rtc=4999983 boot=id0\n'; chip 'the chip' 0 "^chip: PASSED, Amazon's kernel says reset=hard, this start began 17 seconds"; put $LM '261225:072927 boot: I def:rbt:reset=user_reboot,version=268989:\n'; chip 'an ordered restart' 1 'an ordered restart or a crash'; put $LM 'x\n'; chip 'no word of the kernel' 1 'did not say how it was restarted'; put $LM '261225:072927 boot: C def:rst:reset=hard:version=268989\n'; put $A 'chip: armed rtc=4999983 boot=id1\n'; chip 'the same start' 1 'NOT PROVEN'
put $A 'chip: armed rtc=4999935 boot=id0\n'; chip 'too late' 1 'NOT PROVEN'; put $A 'chip: armed rtc=4999983 boot=id0\ngave up: x\n'; chip 'given up' 1 'NOT PROVEN'; put $A 'chip: x\n'; chip 'not armed' 1 'NOT PROVEN'; rm -f $R$A $R$LM
L=$(grep '^rw_disks()' $KB); D=$(grep 'back "a driver could not be unloaded"' $KB | head -1); [ -n "$L" ] && [ -n "$D" ] || fail 'kexec-boot has no look at the disks or the drivers'
printf '#!/bin/sh\nback() { echo "gave up: $*"; }\n%s\necho "disks [$(rw_disks | tr "\\n" " ")]"\n%s\necho end\n' "$L" "$D" >/tmp/look; copy /tmp/look /tmp/look
look() { put /proc/mounts "$2"; put /proc/modules "$3"; run "kexec-boot's looks, $1" 0 'end' /bin/sh /tmp/look; [ "$(echo "$o" | tr '\n' ' ')" = "$4 end " ] || fail "kexec-boot's looks, $1: $(echo "$o" | head -3 | tr '\n' ' ')"; }
look 'nothing left' '/dev/mmcblk0p1 / ext3 ro 0 0\n/dev/mmcblk0p3 /var/local ext3 ro,noatime 0 0\ntmpfs /tmp tmpfs rw 0 0\n' 'cyttsp4 1 0\n' 'disks []'
look 'both disks writable' '/dev/mmcblk0p1 / ext3 ro 0 0\n/dev/mmcblk0p3 /var/local ext3 rw,noatime 0 0\n/dev/loop/0 /mnt/us vfat noatime,rw 0 0\n' 'cyttsp4 1 0\n' 'disks [/var/local /mnt/us ]'
for m in g_ether g_file_storage ar6003; do look "$m still there" '/dev/mmcblk0p1 / ext3 ro 0 0\n' "cyttsp4 1 0\n$m 1 0\n" 'disks [] gave up: a driver could not be unloaded'; done
put /proc/mounts "$MOUNTS"; put /proc/modules 'cyttsp4 1 0\n'
part "kexec-boot: --chip-result says PASSED only for the chip, and the looks at writable disks and loaded drivers see them, with Amazon's programs"

# 7. the keep-awake job and the spare login's job
awake() { rm -f $R/var/run/kindle-owner-awake; : >$R/tmp/called; put /proc/uptime "$2 1\n"; put /tmp/framework "framework $3\n"; put /tmp/lipc "$4\n"; run "stay-awake, $1" 0 '^$' /bin/sh $SP/stay-awake; [ "$(cat $R/var/run/kindle-owner-awake 2>/dev/null)" = "$5" ] || fail "stay-awake, $1: $(cat $R/var/run/kindle-owner-awake 2>&1)"; }
awake 'too early' 299.9 'start/running' 0 ''; awake 'at 300 s' 300.1 'start/running' 0 '300 s after power on: preventScreenSaver set, code 0'; called 'lipc-set-prop com.lab126.powerd preventScreenSaver 1' lipc-set-prop
awake 'the reader is not up' 350.0 'stop/waiting' 0 ''; awake 'the reader never comes up' 420.0 'stop/waiting' 0 '420 s after power on: preventScreenSaver set, code 0'; awake 'the order fails' 400.0 'start/running' 1 '400 s after power on: preventScreenSaver set, code 1'; put /tmp/lipc '0\n'
put /run/kos/boot.env x; awake 'in swyr' 400.0 'start/running' 0 ''; rm -f $R/run/kos/boot.env
login() { : >$R/tmp/called; put /proc/uptime "$2 1\n"; run "spare login, $1" 0 '^$' /bin/sh $SP/start; /bin/sleep 1; }
login 'too early' 100.0; [ ! -s $R/tmp/called ] || fail 'the spare login does something in the first two minutes'
login 'its server runs' 400.0; called '^iptables -N KINDLE_OWNER_SPARE' 'the firewall rule'; called 'preventScreenSaver 1' stay-awake; ! grep -q '^dropbear' $R/tmp/called || fail 'the spare login starts a second server'
keep /proc/net/tcp; put /proc/net/tcp '  sl  local_address\n   0: 00000000:08AF 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 1 1 0 100 0 0 10 -1\n'; login 'its server is gone' 400.0; called '^dropbear .*0.0.0.0:2224' 'the spare login server'; back /proc/net/tcp
part "the keep-awake job and the spare login's job do the right thing at every time, with Amazon's programs"

# 8. install-a.sh, the part on the Kindle
mkdir -p $R/tmp/o; put /proc/uptime '400.0 1\n'; O=/var/local/kindle-owner-ssh/settings/SSH; put $O/dropbear_ed25519_host_key 'host key\n'; put $O/authorized_keys 'ssh-ed25519 AAAATEST mac\n'
sed -i 's#( set +eu; . /etc/upstart/functions; "$1" )#( set +eu; f_platform() { echo yoshime3; }; f_board() { echo celeste; }; "$1" )#' $R/tmp/ia	# what Amazon's file says rests on its hardware
sed -i 's#^\. */etc/upstart/functions.*##' $R/tmp/ia
A8='device is right: Paperwhite 1'; dev ia 0 "$A8" d_guard
ga() { f0=$1; refuse "$1" "$2" ia 3 "$3" d_guard; }
ga /proc/board_id '01B0' 'board number'; ga /proc/cpuinfo 'x\n' 'wrong processor'; ga /etc/prettyversion.txt 'Kindle 5.6.5 (1)\n' 'firmware'; ga /proc/cmdline 'root=/dev/mmcblk0p3\n' 'main system'; QEMU_UNAME=2.6.31-rt11-kos dev ia 3 'stock kernel' d_guard; slot ours; dev ia 3 'kernel slot' d_guard; slot amazon
put /run/kos/boot.env x; dev ia 3 'swyr is running' d_guard; rm -f $R/run/kos/boot.env
dev ia 0 '^room: [0-9]+ MB free' d_room 1; dev ia 3 'needed' d_room 99999999; dev ia 0 'stays awake' d_awake; f0=/etc/crontab/root; keep $f0; put $f0 'x\n'; dev ia 3 'keeps Amazon' d_awake; back $f0
keep /var/local/system/fixup; put /var/local/system/fixup '#!/bin/sh\n# the old hook\n'; dev ia 0 '^saved ' d_backup; is /var/local/kindle-os/backup/stage-a/fixup.orig "$(printf '#!/bin/sh\n# the old hook')"; back /var/local/system/fixup; dev ia 0 'already in place' d_backup
dev ia 0 '^$' d_prepare; dev ia 0 'copied and read back' d_keys AAAATEST; dev ia 3 "not in the key list" d_keys AAAAOTHER
dev ia 0 'wifi: 1 saved network' d_wifi; is /var/local/kindle-os/wifi/wpa_supplicant.conf "$(printf 'network={\n\tssid="Test Net"\n\tpsk="not a real one"\n}')"; stub lipc-hash-prop 'exit 1'; dev ia 0 'no usable saved wifi' d_wifi
dev ia 0 '^$' d_sum_away; gone $IMG.sha256; cp $R/var/local/system/fixup $K/boot/fixup; put /mnt/us/BOOT_STOCK ''; dev ia 3 'not the one that was sent' d_activate 00 AAAATEST; dev ia 0 'the next start is swyr' d_activate "$SUM" AAAATEST; is $IMG.sha256 "$SUM  kindle-os.img"; gone /mnt/us/BOOT_STOCK; [ -s $K/boot/enabled ] || fail 'd_activate did not switch on'
dev ia 0 '^system=amazon stage=none kernel=2.6.31-rt11-lab126 good=no up=400 boot=id1 failed=0 wlan=' d_state; dev ia 0 "^$SUM\$" d_image; put /var/local/kindle-os/log/boot.log 'the log\n'; dev ia 0 'the log' d_why
dev ia 3 'not proved good' d_count; dev ua 0 '^' d_guard; slot ours; dev ua 3 'kernel slot' d_guard; slot amazon
part "install-a.sh: its part on the Kindle works and refuses with Amazon's programs, from the guard to the switch"

# 9. the hook and the boot switch, the whole way: Amazon's start-up runs the hook, that runs the switch
W=/mnt/rwfs
boot() { : >$R/tmp/called; rm -f $R/var/run/kos-switch $K/log/boot.log $R/tmp/loop*; put /proc/uptime '12.0 1\n'; printf '%b' "$2" >$K/tries.t; if [ -s $K/tries.t ]; then mv $K/tries.t $K/tries; else rm -f $K/tries $K/tries.t; fi; NAP=${5:-300000} run "the hook, $1" "$3" '^' /bin/sh /var/local/system/fixup; grep -q "$4" $K/log/boot.log || fail "the hook, $1: the log says $(cat $K/log/boot.log 2>&1 | tail -2 | cut -c1-200)"; }
rm -f $K/backup/stage-a/fixup.orig $K/boot/trial; mkdir -p $R$W
mkdir -p $R$W/mnt/us/kindle-os $R$W/run/kos/img/{sbin,bin,opt/koreader,opt/tools,etc,usr/share/zoneinfo,lib/modules/2.6.31-rt11-lab126}; echo x >$R$W/mnt/us/kindle-os/kindle-os.img; for f in sbin/init bin/busybox lib/modules/2.6.31-rt11-lab126/modules.dep opt/tools/x etc/x; do echo "$f" >$R$W/run/kos/img/$f; done; chmod 755 $R$W/run/kos/img/bin/busybox; printf 'TZif2\nUTC0\n' >$R$W/run/kos/img/usr/share/zoneinfo/UTC
boot 'the third start' '2\n' 0 'changing roots failed'; is /var/local/kindle-os/tries 3; called '^losetup -o 8192 /dev/loop/0 /dev/mmcblk0p4$' 'losetup with the right place'; called '^udevadm settle --timeout=5' udevadm; called '^initctl stop cron' 'the stop of cron'; called '^kill -STOP 999999' 'the pause of udevd'; called '^pivot_root \. run/kos/stock' pivot_root
[ -s $R$W/etc/x ] && [ -s $R$W/opt/tools/x ] && [ ! -e $R$W/opt/koreader/x ] && grep -q '^KOS_USEROFF=8192$' $R$W/run/kos/boot.env && grep -q '^UTC0' $K/boot/tz-rule || fail 'the boot switch did not copy the system or write boot.env'
touch $R$W/mnt/us/BOOT_STOCK; boot 'BOOT_STOCK' '' 0 'BOOT_STOCK is on the drive'; gone /var/local/kindle-os/tries; rm -f $R$W/mnt/us/BOOT_STOCK
boot 'three failed starts' '3\n' 0 'did not prove good'; boot 'a damaged counter' 'xx\n' 0 'did not prove good'; : >$K/boot/trial; boot 'a trial' '' 0 'changing roots failed'; is /var/local/kindle-os/tries 3; rm -f $K/boot/trial
f0=/dev/mmcblk0p4; keep $f0; head -c 1024 /dev/zero >$R$f0; boot 'no volume' '' 0 'no volume found'; back $f0
head -c 200001 /dev/zero | tr '\0' x >$K/log/boot.log.t; run 'the length of the log' 0 '^200001$' /bin/sh -c 'wc -c </var/local/kindle-os/log/boot.log.t'
part "the hook and the boot switch, under Amazon's kernel: the whole way up to the change of roots, BOOT_STOCK, three failed starts, a damaged counter, a trial start, no volume"
export QEMU_UNAME=2.6.31-rt11-kos; put $WD/mxc_wdt_kernel_feed '0\n'; put /var/local/kindle-os/unheard 1; mkdir -p $R$W/kindle-os; cp $R$IMG.sha256 $R$W/kindle-os/kindle-os.img.sha256
AM='^898a5d0d2c0903643b1149c1f134be89'; first() { dd if=$R/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum; }
boot 'our kernel, only tried' '3\n' 0 "Amazon's is whole in the slot, restarting" 50000; called '^reboot -n -f$' 'the restart'; gone /var/local/kindle-os/unheard
cp /S/fw/uImage $K/boot/stock-kernel.img; sha256sum $K/boot/stock-kernel.img >$K/boot/stock-kernel.img.sha256; put /var/local/kindle-os/gate/gate-slot.sh 'echo "THE GATE WAS CALLED" >>/tmp/called\n'
for w in amazon ours; do slot gate $w; was1=$(sha256sum <$R/dev/mmcblk0); boot "the gate, word $w, all whole" '3\n' 0 "Amazon's is whole in the slot, restarting" 50000; [ "$was1" = "$(sha256sum <$R/dev/mmcblk0)" ] || fail 'the boot switch wrote although all was whole behind the gate'; done
for w in damaged copy; do slot gate amazon $w; boot "the gate, Amazon's kernel $w" '3\n' 0 'stock kernel is back, restarting' 50000; first | grep -q "$AM" || fail "$w behind the gate: Amazon's kernel is not back"; ! grep -q 'whole in the slot' $K/log/boot.log || fail "$w behind the gate counts as whole"; done
slot amazon; printf x | dd of=$R/dev/mmcblk0 bs=1 seek=1166240 conv=notrunc 2>/dev/null; boot "Amazon's kernel damaged, no gate" '3\n' 0 'stock kernel is back, restarting' 50000; first | grep -q "$AM" || fail "a damaged kernel of Amazon's is not put right"
! grep -q 'THE GATE WAS CALLED' $R/tmp/called || fail "the boot switch touches the gate's mark"; grep -q 'can only be cleared in Amazon' $K/log/boot.log || fail 'nobody says that the mark is still there'; rm -f $K/gate/gate-slot.sh; mv $R$W/kindle-os/kindle-os.img.sha256.away $R$W/kindle-os/kindle-os.img.sha256
part "the boot switch under our kernel tells a gate with all of Amazon's kernel behind it from a damaged one by all 1184 blocks: whole, it only restarts, damaged or without the copy of the first sector, Amazon's kernel is written back"
slot ours; cp /S/fw/uImage $K/boot/stock-kernel.img; sha256sum $K/boot/stock-kernel.img >$K/boot/stock-kernel.img.sha256
boot 'our kernel in the slot' '3\n' 0 'stock kernel is back, restarting' 50000; grep -q 'kernel written and read back: 1184 blocks' $K/log/boot.log || fail 'restore-kernel.sh did not write and read back'; is $WD/mxc_wdt_kernel_feed always; called '^mount -o remount,rw /mnt/rwfs' 'the checksum put away'; [ -e $R$W/kindle-os/kindle-os.img.sha256.away ] || fail 'the boot switch did not put the checksum away'
export QEMU_UNAME=2.6.31-rt11-lab126; run 'the slot afterwards' 0 '^898a5d0d2c0903643b1149c1f134be89' /bin/sh -c 'dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum'
slot ours; echo x >>$K/boot/stock-kernel.img; run 'restore-kernel.sh with a damaged file' 3 'is damaged' /bin/sh /var/local/kindle-os/boot/restore-kernel.sh
part "the boot switch under our kernel: a start that was only tried restarts, and Amazon's kernel is written back and read back, with Amazon's programs"
# 10. REVIEW-B1: a kernel is written apart from the login, by a chip that keeps wrong bytes when it is told to, and the boot switch's own limit keeps still meanwhile
BO=/var/local/kindle-os/boot; WS=$BO/write-slot.sh; BC=/bin/busybox; GA=/var/local/kindle-os/gate; GO=/P/kernel/gate
# the module of the mark is a file /proc/kos-gate, whose word is taken over when it is read (as in kernel/test/gate-writer.sh). Its insmod, rmmod and cat, and the dd that counts and spoils
# writes, are functions: Amazon's shell has its own before any file. The first $(cat /tmp/spoil) writes come out wrong
cat >/module <<'IN'
cat() { [ "$*" = /proc/kos-gate ] || { /bin/busybox cat "$@"; return; }; read -r a b </proc/kos-gate; n=$(/bin/busybox cat /tmp/lpgr); case $a in once) [ ! -e /var/run/kos-gate-trial ] || n=06200168 ;; clear) n=00000000 ;; esac; echo $n >/tmp/lpgr; case $n in 00000000) w=none ;; 06200168) w=once ;; 06240168) w=trying ;; 06280168) w=failed ;; *) w=other ;; esac; echo "$n $w" >/proc/kos-gate; echo "$n $w"; }
insmod() { case $(uname -r):$1 in *lab126:*/kos_gate-amazon.ko|*-kos:*/kos_gate-ours.ko) [ -s $1 ] && echo x >/proc/kos-gate ;; *) return 1 ;; esac; }
rmmod() { rm /proc/kos-gate; }
dd() { case "$*" in *seek=*) m=$(/bin/busybox cat /tmp/n); echo $((m + 1)) >/tmp/n; for q in "$@"; do case $q in seek=*) at=${q#seek=} ;; if=*) fi=$q ;; esac; done; /bin/busybox dd $fi bs=4096 seek=$at 1<>/dev/mmcblk0; [ $m -ge $(/bin/busybox cat /tmp/spoil) ] || echo BAD | /bin/busybox dd bs=4096 seek=$at 1<>/dev/mmcblk0 2>/dev/null ;; *) /bin/busybox dd "$@" ;; esac; }
IN
with_module() { sed -i '/^kill() {/d' "$R$1"; sed -i '1r /module' "$R$1"; }
copy $I/device/write-slot.sh $WS; with_module $WS
mkdir -p $K/gate/box; copy $GO/gate-slot.sh $GA/gate-slot.sh; with_module $GA/gate-slot.sh; cp $GO/*.ko $K/gate/; echo 00000000 >$R/tmp/lpgr
printf '#!/bin/sh\n/bin/busybox cat >/tmp/sector.in; m=$(cat /tmp/n); echo $((m + 1)) >/tmp/n; /tmp/kos-sector "$@" </tmp/sector.in; [ $m -ge $(cat /tmp/spoil) ] || echo BAD | /bin/busybox dd bs=512 seek=$2 1<>/dev/mmcblk0 2>/dev/null\n' >/kos-sector; cp $GO/kos-sector $R/tmp/; chmod 755 /kos-sector $R/tmp/kos-sector; cp /kos-sector $K/gate/
box() { cp /box/* $K/gate/box/; cp /kos-sector $K/gate/box/; while read -r a b; do [ $b != kos-sector ] || a=$(sha256sum </kos-sector | cut -d' ' -f1); echo "$a  $b"; done </box/SUMS >$K/gate/box/SUMS; BS=$(sha256sum <$K/gate/box/SUMS | cut -d' ' -f1); }; box
want() { awk -v n="$1" '$2 == n {print $1}' /box/SUMS; }
printf 'REGISTER: 00000000 none, free\ntried with gate.4k %s\nBOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 9\n' $(want gate.4k) >$K/gate/job-a.txt; { echo "sha256 $(zero 2400 | sha256sum | cut -d' ' -f1), 9830400 bytes, slot bytes 4849664 to 14680063"; echo 'REST: UNUSED, 00'; } >$K/gate/job-b.txt; echo '12:00:00 MARK: HOLDS over: ordered chip timeout' >$K/gate/job-c.txt; echo "chip: PASSED, Amazon's kernel says reset=hard" >$K/gate/chip.txt
cp /S/fw/uImage $K/boot/stock-kernel.img; cp /S/kernel/out-next/uImage $K/boot/swyr-kernel.img; truncate -s %4096 $K/boot/swyr-kernel.img; NB=$(($(stat -c %s $K/boot/swyr-kernel.img) / 4096))
for f in stock swyr; do sha256sum <$K/boot/$f-kernel.img | cut -d' ' -f1 >$K/boot/$f-kernel.img.sha256; done; OURS=$(cat $K/boot/swyr-kernel.img.sha256); cp $K/boot/swyr-kernel.img /ours.img
rm -f $R$IMG.sha256; put /proc/uptime '400.00 1\n'; put /var/run/kindle-owner-awake '400 s after power on: preventScreenSaver set, code 0\n'; put $BAT '100%%\n'; put $CHG '1\n'
holds() {	# ours: from the start of the slot. gate WORD: the gate and all the rest right
	f=${1:-$R/dev/mmcblk0}; h() { dd if=$f bs=4096 skip=$((65 + $1)) count=$2 2>/dev/null | sha256sum | cut -d' ' -f1; }
	if [ "$(h 0 $NB)" = $OURS ]; then echo ours; elif [ "$(h 0 1184)" = $(want whole-amazon) ]; then echo amazon
	elif [ "$(h 0 1184) $(h 1184 1) $(h 1280 $NB)" = "$(want whole-gate) $(want copy.4k) $OURS" ]; then case "$(h 1264 1)" in $(want choice-ours.4k)) echo gate-ours ;; $(want choice-amazon.4k)) echo gate ;; *) echo gate-other ;; esac; else echo neither; fi
}
writer() {	# the first $1 writes come out wrong
	copy $I/device/restore-kernel.sh $BO/restore-kernel.sh; with_module $BO/restore-kernel.sh; echo $1 >$R/tmp/spoil
}
jn=0
start() { jn=$((jn + 1)); L=$K/log/slot-t$jn.log; runs=$((runs + 1)); echo 0 >$R/tmp/n; : >$R/tmp/words; chroot $R /bin/sh -c "setsid /bin/sh $WS t$jn $* </dev/null >/dev/null 2>&1 &" </dev/null; }
job() {	# WHAT CODE SLOT WRITES TEXT ORDER...: started the way lib.sh does it, by a login that is gone at once
	what=$1; code=$2; want=$3; writes=$4; text=$5; shift 5; start "$@"
	i=0; while ! grep -q "^END t$jn " $L 2>/dev/null && [ $i -lt 450 ]; do sleep 0.2; i=$((i + 1)); done
	w=$(grep -ahE "$WORDS" $R/tmp/words $L | head -2 | tr '\n' ';')
	[ "$(tail -n 1 $L)" = "END t$jn $code" ] && [ "$(holds)" = $want ] && [ "$(cat $R/tmp/n)" = $writes ] && grep -q "$text" $L && [ -z "$w" ] && [ ! -e $R/proc/kos-gate ] && return 0
	fail "write-slot.sh, $what: $(tail -n 2 $L | tr '\n' ' '), $(cat $R/tmp/n) writes, the slot holds: $(holds) ${w:+, words: $w}"
}
gate() { what=$1; code=$2; h=$3; w=$4; text=$5; step=$6; job "$what" $code $h $w "$text" gate $GA/box $BS $step; }
free() { [ ! -e $R/var/run/kos-slot ] || fail "write-slot.sh left its lock"; }
lpgr() { is /tmp/lpgr $1; }
writer 0; slot amazon; job 'our kernel from the start of the slot' 3 amazon 0 'only through the gate' ours $OURS
cp $K/boot/swyr-kernel.img $K/boot/other.img; cp $K/boot/swyr-kernel.img.sha256 $K/boot/other.img.sha256; slot ours; run 'restore-kernel.sh with our kernel' 3 "is not Amazon's" /bin/sh $BO/restore-kernel.sh $BO/other.img; [ "$(cat $R/tmp/n)" = 0 ] || fail 'restore-kernel.sh writes another kernel than Amazon'"'"'s'; slot amazon
part 'no order and no file brings our kernel to the start of the slot'
gate 'prepare' 0 amazon 3 'done: prepare' prepare; gate 'switch' 0 gate 1 'done: switch' switch; free; gate 'state' 0 gate 0 'the slot starts with: gate' state
echo x >$K/trust-boot; echo 3 >$K/tries; : >$R/mnt/us/BOOT_STOCK; put /proc/mounts "$MOUNTS"; stub reboot 'kill -9 $(cat /var/run/kos-slot/pid) $PPID'; : >$R/tmp/called; start gate $GA/box $BS trial
i=0; while ! grep -q '^reboot' $R/tmp/called && [ $i -lt 300 ]; do sleep 0.2; i=$((i + 1)); done; sleep 1; lpgr 06200168; tail -n 1 $L | grep -q 'done: trial' && [ "$(holds)" = gate ] && [ "$(cat $R/tmp/n)" = 0 ] || fail "the trial: $(tail -n 2 $L)"
[ -e $K/boot/trial ] && [ ! -e $K/trust-boot ] && [ ! -e $K/tries ] && [ ! -e $R/mnt/us/BOOT_STOCK ] || fail 'the trial did not take away what would hold it'
rm -f $R/proc/kos-gate $R/var/run/kos-slot/pid $R/var/run/kos-gate-trial; rmdir $R/var/run/kos-slot; stub reboot 'kill -9 $PPID'
echo 06280168 >$R/tmp/lpgr; job 'the mark' 0 gate 0 '^mark: 06280168 failed$' mark; lpgr 06280168
part "the gate's steps through write-slot.sh, with Amazon's shell and programs: prepare, switch, state, the trial up to its restart, and the mark that is only read"
for step in trial default-ours; do mv $R/lib/modules/$REL/modules.dep /md; gate "$step without our drivers" 3 gate 0 "not in Amazon's system" $step; mv /md $R/lib/modules/$REL/modules.dep; done
gate 'default-ours' 3 gate 0 'no trial of this kernel' default-ours; job 'clear' 0 gate 0 'done: clear' gate - - clear; lpgr 00000000; echo "PASSED gate=$(want gate.4k) ours=$(want ours.img) x" >$K/gate/trials; gate 'default-ours' 0 gate-ours 1 'done: default-ours' default-ours; gate 'default-amazon' 0 gate 1 'done: default-amazon' default-amazon
job 'remove' 0 amazon 1 'done: remove' gate - - remove; echo 06280168 >$R/tmp/lpgr; job "Amazon's kernel, whole already" 0 amazon 0 'already in the slot' amazon; lpgr 00000000; free
slot gate ours; echo 06240168 >$R/tmp/lpgr; writer 1; job "Amazon's kernel over a gate" 0 amazon 2 'kernel written and read back: 1184 blocks' amazon; lpgr 00000000; free
slot gate amazon damaged; echo 06280168 >$R/tmp/lpgr; writer 0; run 'restore-kernel.sh by itself' 0 'the mark was: 06280168 failed' /bin/sh $BO/restore-kernel.sh; [ "$(holds)" = amazon ] || fail 'restore-kernel.sh left the gate'; lpgr 00000000; free
part "the way back, with Amazon's programs: clear, default-amazon, remove, and restore-kernel.sh over a gate, whole or damaged. Each time there is no gate afterwards, Amazon's kernel is whole and the mark is cleared"
slot amazon; echo 0 >$R/tmp/spoil; gate 'prepare' 0 amazon 3 'done: prepare' prepare; echo 3 >$R/tmp/spoil; gate 'the switch, three tries not good' 4 amazon 4 "putting Amazon's first sector back" switch
echo 9 >$R/tmp/spoil; gate 'the switch, nothing good' 5 neither 9 'NOT GOOD' switch; echo 0 >$R/tmp/spoil; gate 'a step on a bad first sector' 5 neither 0 'NOT GOOD' state; gate 'another switch on it' 5 neither 0 'NOT GOOD' switch
slot gate amazon; echo 06240168 >$R/tmp/lpgr; echo 1 >$R/tmp/spoil; job 'remove, the first try not good' 0 amazon 2 'done: remove' gate - - remove; gone /var/run/kos-gate-bad
part 'the steps of the gate go on without the login: repeated when the chip kept wrong bytes, Amazon'"'"'s first sector put back when three tries were bad, and code 5 as long as the first sector is not good'
slot amazon; echo 0 >$R/tmp/spoil
for step in prepare switch; do
	f0=$CHG; keep $f0; put $f0 '0\n'; gate "$step, no power" 3 amazon 0 'no power from the cable' $step; back $f0
	f0=$BAT; keep $f0; put $f0 '49%%\n'; gate "$step, the battery" 3 amazon 0 'battery at 49 %' $step; back $f0
	f0=/proc/uptime; keep $f0; put $f0 '299.9 1\n'; gate "$step, just started" 3 amazon 0 'less than 5 minutes' $step; back $f0
	f0=/var/run/kindle-owner-awake; keep $f0; put $f0 '400 s after power on: preventScreenSaver set, code 1\n'; gate "$step, not kept awake" 3 amazon 0 "keeps Amazon's system awake" $step; back $f0
	put $IMG.sha256 x; gate "$step, the checksum on the drive" 3 amazon 0 'second lock' $step; rm -f $R$IMG.sha256
	cp $K/boot/stock-kernel.img /stock; echo x >>$K/boot/stock-kernel.img; gate "$step, no way back on the Kindle" 3 amazon 0 "copy of Amazon's kernel" $step; cp /stock $K/boot/stock-kernel.img
	job "$step, another box" 3 amazon 0 'not the one that was asked for' gate $GA/box $(echo x | sha256sum | cut -d' ' -f1) $step
	echo x >>$K/gate/box/ours.img; gate "$step, a damaged file" 3 amazon 0 'ours.img is damaged' $step; box
	mv $K/gate/job-b.txt /job; gate "$step, no result of job b" 3 amazon 0 'job-b.txt' $step; mv /job $K/gate/job-b.txt
done
rm -f $K/gate/prepare-begun; printf x | dd of=$R/dev/mmcblk0 bs=1 seek=$((266240 + 9000000)) conv=notrunc 2>/dev/null; gate "prepare, somebody's data in the rest of the slot" 3 amazon 0 'not what job B read' prepare; slot amazon
IN=$R$WS; run 'write-slot.sh ready' 0 '^$' /bin/sh -s -- ready; IN=/dev/null
mkdir -p $R/var/run/kos-slot; echo $$ >$R/var/run/kos-slot/pid; job 'another write goes on' 3 amazon 0 'another write is going on' amazon; echo 999999 >$R/var/run/kos-slot/pid; job 'the lock of a dead one' 0 amazon 0 'already in the slot' amazon
look() { slot $1 ${2:-} ${3:-}; IN=$R$WS; run "write-slot.sh look, $*" 0 "^$want\$" /bin/sh -s -- look; IN=/dev/null; }
want='first=amazon word=amazon rest=none' look amazon; want='first=other word=amazon rest=none' look ours; want='first=gate word=ours rest=ours' look gate ours; want='first=gate word=amazon rest=ours' look gate amazon; want='first=damaged word=amazon rest=ours' look gate amazon damaged; want='first=damaged word=amazon rest=ours' look gate amazon copy
part 'a refusal before the write leads to no write: power, battery, 5 minutes, keep-awake, the checksum on the drive, no way back, another box, a damaged file, no result, a write that goes on already. And write-slot.sh says what lies in the slot'
sleep 1; writer 1; echo 0 >$R/tmp/n; slot ours; { chroot $R /bin/sh $BO/restore-kernel.sh; echo $? >$R/tmp/code; } 2>&1 </dev/null | true; [ "$(cat $R/tmp/code) $(holds) $(cat $R/tmp/n)" = '0 amazon 2' ] || fail "restore-kernel.sh ends when nobody reads its words: code $(cat $R/tmp/code), $(cat $R/tmp/n) writes, the slot holds: $(holds)"
part 'the kernel writer goes on when nobody reads its words any more'
# the boot switch under our kernel, with real waits: its limit is 8 s here, the restart comes 4 s after the order. A slow repair of the drive ($1 s), then Amazon's kernel, whose write takes 10 s
export QEMU_UNAME=2.6.31-rt11-kos
copy $I/device/stage.sh $BO/stage.sh; sed -i -e '/^sleep() {/d' -e 's/^TAKEOVER=300/TAKEOVER=8/' -e 's/sleep 5$/sleep 1/' -e 's/s=$((s + 5))/s=$((s + 1))/' -e 's/sleep 10$/sleep 4/' -e 's/sleep 60$/sleep 1/' $R$BO/stage.sh
copy $I/device/restore-kernel.sh $BO/restore-kernel.sh; sed -i '/^sleep() {/d' $R$BO/restore-kernel.sh
sed -i "2i dd() { case \"\$*\" in *seek=*) echo \"write begins, panic \$(cat /proc/sys/kernel/panic) \$(cat /proc/sys/kernel/softlockup_panic)\" >>/tmp/time; $BC dd if=\"\$FILE\" of=\"\$DISK\" bs=4096 seek=65 count=600; sleep 10; $BC dd if=\"\$FILE\" of=\"\$DISK\" bs=4096 seek=665 skip=600; echo 'write ends' >>/tmp/time ;; *) $BC dd \"\$@\" ;; esac; }" $R$BO/restore-kernel.sh
stub reboot '[ -e /tmp/atreboot ] || { dd if=/dev/mmcblk0 of=/tmp/atreboot 2>/dev/null; echo restart >>/tmp/time; }; kill -9 $PPID'; stub fsck.vfat "$BC sleep \$(cat /tmp/slow); exit 4"
limit() {	# WHAT, seconds of the repair, the slot at the first restart, what happened
	runs=$((runs + 1)); rm -f $K/tries $K/boot/trial $K/log/boot.log $R/tmp/time $R/tmp/atreboot $R/var/run/kos-switch; echo $2 >$R/tmp/slow; put /proc/sys/kernel/panic '0\n'; put /proc/sys/kernel/softlockup_panic '0\n'
	{ head -c 266240 /dev/zero; cat /ours.img; } >$R/dev/mmcblk0; : >$R/tmp/words
	timeout 90 chroot $R /bin/sh $BO/stage.sh </dev/null >/dev/null 2>&1; i=0; while [ ! -e $R/tmp/atreboot ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
	[ "$(holds $R/tmp/atreboot)" = $3 ] && [ "$(tr '\n' ';' <$R/tmp/time)" = "$4" ] || fail "the boot switch, $1: at the restart the slot holds: $(holds $R/tmp/atreboot), $(tr '\n' ';' <$R/tmp/time)"
}
limit 'the limit falls into the write' 5 amazon 'write begins, panic 0 0;write ends;restart;'
sleep 6; limit 'the limit has ordered the restart' 10 ours 'restart;'; grep -q 'so no kernel is written now' $K/log/boot.log || fail "the boot switch wrote although its limit had ordered the restart: $(tail -2 $K/log/boot.log)"
part "the boot switch's own limit never restarts the Kindle in the middle of writing Amazon's kernel back, the switches for a restart after a crash are off by then, and no write begins once the limit has ordered its restart"
# the device halves of stage C and D, which never run under Amazon's programs: with swyr's own root (out/kindle-os.img) and with rescue's own BusyBox
S=/swyr; Q=/rescue; mkdir -p $S $Q/bin; debugfs -R "rdump / $S" /S/out/kindle-os.img >/dev/null 2>&1; cp /S/kernel/rescue/bin/busybox $Q/bin/busybox; chmod 755 $Q/bin/busybox
export QEMU_UNAME=2.6.31-rt11-kos
for r in $S $Q; do
	mkdir -p $r/usr/bin $r/usr/sbin $r/sbin; cp "$(command -v qemu-arm-static)" $r/usr/bin/
	mkdir -p $r/dev $r/tmp/kos-diags $r/run/kos $r/data $r/p3/kindle-os $r/mnt/us/kindle-os $r/proc/sys/vm $r/lib/modules/2.6.31-rt11-kos $r/sys/block/mmcblk0/mmcblk0p1 $r/sys/block/mmcblk0/mmcblk0p2 $r$(dirname $BAT) $r$(dirname $CHG)
	rm -f $r/dev/null $r/dev/zero; mknod -m 666 $r/dev/null c 1 3; mknod -m 666 $r/dev/zero c 1 5
	echo 'Hardware : Freescale MX50 YOSHIME Board' >$r/proc/cpuinfo; printf 00A41TEST >$r/proc/board_id; echo '/dev/loop /mnt/us vfat rw 0 0' >$r/proc/mounts; : >$r/proc/sys/vm/drop_caches
	echo 65536 >$r/sys/block/mmcblk0/mmcblk0p1/start; echo 716800 >$r/sys/block/mmcblk0/mmcblk0p1/size; echo 782336 >$r/sys/block/mmcblk0/mmcblk0p2/start; echo 131072 >$r/sys/block/mmcblk0/mmcblk0p2/size; echo '90%' >$r$BAT; echo 1 >$r$CHG; echo x >$r/lib/modules/2.6.31-rt11-kos/modules.dep
	head -c 3000000 /dev/urandom >$r/dev/mmcblk0p1; head -c 1000000 $r/dev/mmcblk0p1 | head -c 999424 >$r/mnt/us/kindle-os/kindle-os.img; : >$r/run/kos/healthy; echo x >$r/data/trust-boot; echo x >$r/data/system-is-swyr; echo x >$r/p3/kindle-os/trust-boot
done
chroot $Q /bin/busybox --install -s /bin; for r in $S $Q; do printf '#!/bin/sh\nexit 0\n' >$r/bin/mount-books; chmod 755 $r/bin/mount-books; done; IS=$(sha256sum <$S/mnt/us/kindle-os/kindle-os.img | cut -c1-64); IQ=$(sha256sum <$Q/mnt/us/kindle-os/kindle-os.img | cut -c1-64); KS=$(sha256sum </S/kernel/out-next/uImage | cut -c1-64)
echo "$IS  kindle-os.img" >$S/mnt/us/kindle-os/kindle-os.img.sha256
{ head -c 266240 /dev/zero; cat /S/kernel/out-next/uImage; } >/slot-ours; { head -c 266240 /dev/zero; cat /S/fw/uImage; } >/slot-amazon; head -c 40000000 /dev/urandom >/disk; head -c 67108864 /dev/urandom >/part2
for r in $S $Q; do dd if=/slot-ours of=$r/dev/mmcblk0 2>/dev/null; done
dev() {	# ROOT, code wanted, words wanted, SCRIPT, the function and its words
	runs=$((runs + 1)); r=$1; cw=$2; ww=$3; f=$4; shift 4
	x=$({ echo 'df() { echo "tmpfs 32768 0 32768 0% /tmp"; }; mount() { echo "mount $*" >>/run/mounts; }; hostname() { echo kindle-rescue; }'; cat $I/$f; } | PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot $r /bin/sh -s -- --on-device "$@" 2>&1); c=$?
	[ $c = $cw ] && echo "$x" | grep -q "$ww" && ! echo "$x" | grep -qaE "$WORDS" || fail "$f $* in $r: code $c instead of $cw, says: $x"
}
echo KOS_STAGE=B >$S/run/kos/boot.env
cp /p4-good $S/dev/mmcblk0p4; dev $S 0 "^p4: read=7680 gap=0 foreign=0 $P4T=" prove-kernel.sh d_p4; cp /p4-note $S/dev/mmcblk0p4; dev $S 0 'gap=18 foreign=0 .*looks="books 2" screen="" dark=""$' prove-kernel.sh d_p4
part "the proof reads the first 8192 bytes of partition 4 rightly with Amazon's programs and with swyr's, and tells rescue's notes from something else"
# device/wifi-state.sh with swyr's own shell and awk, and names as wpa_supplicant writes them. What is saved: Cafe with an accent, a name with a quote and a backslash, and Home
mkdir -p $S/sys/class/net/wlan0; echo 'ar6003 1 0' >$S/proc/modules; rm -f $S/usr/sbin/kos-wifi
cat >$S/usr/sbin/kos-wifi <<'END'
#!/bin/sh
case $1 in saved) echo "436166c3a9 0"; echo "22415c42 1"; echo "486F6D65 0" ;; results) cat /run/results ;; failed) exit 1 ;; status) echo wpa_state=SCANNING ;; esac
END
chmod 755 $S/usr/sbin/kos-wifi
near() {	# what is heard, and the end of the line that should come
	runs=$((runs + 1)); { echo 'bssid / frequency / signal level / flags / ssid'; e=0; while IFS= read -r l; do e=$((e + 1)); printf '02:00:00:00:00:0%s\t2412\t-60\t[ESS]\t%s\n' $e "$l"; done; } >$S/run/results
	x=$({ echo 'ip() { :; }'; cat $I/device/wifi-state.sh; } | PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot $S /bin/sh -s -- 2>&1)
	[ "$x" = "wifi: address=none switched=on driver=yes chip=well supplicant=yes $1" ] || fail "wifi-state.sh says \"$x\", not \"$1\""
}
printf '%s\n' Other 'Home 2' '' >/heard; near 'saved=3 heard=3 reach=0' </heard; printf '%s\n' Home Home >/heard; near 'saved=3 heard=2 reach=1' </heard; printf '%s\n' 'Caf\xc3\xa9' '\"A\\B' >/heard; near 'saved=3 heard=2 reach=2' </heard; near 'saved=3 heard=0 reach=0' </dev/null
# kos-wifi-keep starts wpa_supplicant again, or the driver, just when it is asked: gone for the first looks. And one that stays away
cat >$S/usr/sbin/kos-wifi <<'END'
#!/bin/sh
case $1 in saved) echo "486F6D65 0" ;; results) cat /run/results ;; failed) exit 1 ;; status)
	n=$(($(cat /run/looks) + 1)); echo $n >/run/looks; [ $n != "$(cat /run/driver)" ] || echo 'ar6003 1 0' >/proc/modules; [ $n -lt $(cat /run/from) ] || echo wpa_state=SCANNING ;; esac
END
again() {	# FROM DRIVER WORDS: wpa_supplicant answers from that look on, the driver is there after that one (0: from the beginning)
	runs=$((runs + 1)); echo 0 >$S/run/looks; echo $1 >$S/run/from; echo $2 >$S/run/driver; if [ $2 = 0 ]; then echo 'ar6003 1 0'; fi >$S/proc/modules
	x=$({ echo 'ip() { :; }; sleep() { :; }'; cat $I/device/wifi-state.sh; } | PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot $S /bin/sh -s -- 2>&1)
	[ "$x" = "wifi: address=none switched=on $3 saved=1 heard=1 reach=0" ] || fail "wifi-state.sh with wpa_supplicant from look $1 and the driver after look $2 says \"$x\", not \"$3\""
}
printf 'bssid\n02:00:00:00:00:01\t2412\t-60\t[ESS]\tOther\n' >$S/run/results
again 1 0 'driver=yes chip=well supplicant=yes'; again 4 0 'driver=yes chip=well supplicant=yes'; again 6 5 'driver=yes chip=well supplicant=yes'; again 2 8 'driver=yes chip=well supplicant=yes'
again 999 0 'driver=yes chip=well supplicant=no'; again 1 999 'driver=no chip=well supplicant=yes'; again 999 999 'driver=no chip=well supplicant=no'
part "proof7 S1: wifi-state.sh looks again when wpa_supplicant or the driver is only gone for some seconds, and one that stays away is a no"
part "device/wifi-state.sh compares saved and heard networks in swyr's own shell, also names with accents, quotes and backslashes, and says numbers only"
dev $S 0 'stage B runs' install-c.sh d_guard B $IS $KS; dev $Q 0 '^$' install-c.sh d_rescue_guard $IQ $KS; dev $Q 0 '^ours$' install-c.sh d_slot $KS
for r in $S $Q; do dd if=/slot-amazon of=$r/dev/mmcblk0 2>/dev/null; done
dev $S 3 'but Amazon' install-c.sh d_guard B $IS $KS; dev $Q 3 'but Amazon' install-c.sh d_rescue_guard $IQ $KS; dev $Q 0 "^Amazon's$" install-c.sh d_slot $KS; dev $Q 0 '^$' install-c.sh d_rescue_guard
slot gate ours; for r in $S $Q; do cp $R/dev/mmcblk0 $r/dev/mmcblk0; done
dev $S 3 'stage C is forbidden' install-c.sh d_guard B $IS $KS; dev $Q 3 'stage C is forbidden' install-c.sh d_rescue_guard $IQ $KS; dev $Q 0 '^the gate$' install-c.sh d_slot $KS; dev $Q 0 '^$' install-c.sh d_rescue_guard
for r in $S $Q; do runs=$((runs + 1)); [ "$(PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot $r /bin/sh -s -- look <$I/device/write-slot.sh 2>&1)" = 'first=gate word=ours rest=ours' ] || fail "write-slot.sh look in $r"; done
part "install-c.sh refuses with the gate in the slot, in swyr and in rescue, and says why. Its way back does not"
# "passed", the way install-b.sh orders it in swyr: write-slot.sh in /data/boot, with swyr's own shell
mkdir -p $S/data/boot $S/data/gate $S/data/log $S/usr/local/bin; cp $I/device/write-slot.sh $S/data/boot/; cp $GO/gate-slot.sh $GO/*.ko $S/data/gate/; echo "gate=g ours=o" >$S/data/gate/trial-open; echo 06240168 >$S/tmp/lpgr; echo 0 >$S/tmp/n
sed -i '1r /module' $S/data/gate/gate-slot.sh; sed -i '1r /module' $S/data/boot/write-slot.sh; runs=$((runs + 2)); mkdir -p $S/run
chroot $S /bin/sh /data/boot/write-slot.sh p1 gate - - passed; grep -q '^END p1 3$' $S/data/log/slot-p1.log && [ "$(cat $S/tmp/lpgr)" = 06240168 ] && [ ! -e $S/data/gate/trials ] || fail "passed without a login: $(cat $S/data/log/slot-p1.log)"
echo mac >$S/run/kos/login-ok; chroot $S /bin/sh /data/boot/write-slot.sh p2 gate - - passed; grep -q '^END p2 0$' $S/data/log/slot-p2.log && [ "$(cat $S/tmp/lpgr)" = 00000000 ] && grep -q '^PASSED gate=g ours=o ' $S/data/gate/trials || fail "passed after a login: $(cat $S/data/log/slot-p2.log)"
part "\"passed\" through write-slot.sh in swyr: only after a real login, then the trial is counted and the mark is gone"
cp /slot-amazon $Q/dev/mmcblk0
printf x | dd of=$Q/dev/mmcblk0 bs=1 seek=900000 conv=notrunc 2>/dev/null; dev $Q 0 'an unknown one' install-c.sh d_slot $KS
dev $Q 0 '^$' install-c.sh d_hold; [ -e $Q/mnt/us/RESCUE ] && [ -e $Q/run/asked ] || fail "d_hold left no file RESCUE"
dev $Q 0 '^$' install-c.sh d_untrust; [ ! -e $Q/p3/kindle-os/trust-boot ] || fail "d_untrust left trust-boot"
part "install-c.sh's device half with swyr's own shell and with rescue's: it knows the kernel in the slot byte by byte, refuses the way forward with Amazon's and holds rescue before the write"
echo KOS_STAGE=C >$S/run/kos/boot.env; dev $S 0 'what it needs for a repair' install-d.sh d_guard 10; dev $S 0 'swyr runs' install-d.sh d_board 20; dev $S 3 'only 32 MB' install-d.sh d_board 75
echo 0 >$S$CHG; dev $S 3 'no power from the cable' install-d.sh d_board 20; echo 1 >$S$CHG; echo x >>$S/mnt/us/kindle-os/kindle-os.img; dev $S 3 'does not fit' install-d.sh d_guard 10
diags() { runs=$((runs + 1)); cw=$1; ww=$2; shift 2; x=$(chroot $S /bin/sh /tmp/kos-diags/$RD "$@" 2>&1); c=$?; [ $c = $cw ] && echo "$x" | grep -q "$ww" || fail "$RD $*: code $c instead of $cw, says: $x"; }
area() { dd if=$1 bs=4096 skip=3649 count=3584 2>/dev/null; }
RD=replace-diags.sh; W=$S/tmp/kos-diags; cp $I/device/$RD $W/; cp /disk $S/dev/mmcblk0; cp /part2 $S/dev/mmcblk0p2; k=$W/kernel.img
cp /S/kernel/out-next/uImage $k; truncate -s $((($(stat -c %s $k) + 4095) / 4096 * 4096)) $k; sha256sum <$k | cut -c1-64 >$k.sha256; { cat $k; head -c 14680064 /dev/zero; } | head -c 14680064 >/area-want
diags 0 'written and read back' kernel /tmp/kos-diags/kernel.img; diags 0 'written and read back' part-empty
{ head -c 14946304 /disk; cat /area-want; tail -c +29626369 /disk; } | cmp - $S/dev/mmcblk0 || fail "a byte beside the diagnostics kernel area changed, or one in it is wrong"
head -c 67108864 /dev/zero | cmp - $S/dev/mmcblk0p2 || fail "partition 2 is not empty"
diags 3 'usage' part /tmp/kos-diags/kernel.img; [ ! -e $W/part.img ] || fail "partition 2 went through /tmp"
runs=$((runs + 1)); (cat /part2; sleep 1) | chroot $S /bin/sh /tmp/kos-diags/$RD part - $(sha256sum </part2 | cut -c1-64) | grep -q 'written and read back' && cmp /part2 $S/dev/mmcblk0p2 || fail "partition 2 does not come back out of the login"
cat /dev/null >$S/proc/sys/vm/drop_caches; diags 0 'written' part-empty; runs=$((runs + 1)); head -c 9000000 /part2 | chroot $S /bin/sh /tmp/kos-diags/$RD part - $(sha256sum </part2 | cut -c1-64) >/words; [ $? = 1 ] && [ "$(grep -c DIFFERS /words)" = 1 ] || fail "a partition 2 that was cut off on its way counts as good"
sed 's/dd if=\/dev\/zero of="$DISK"/false/' $W/$RD >$W/broken.sh; RD=broken.sh; diags 1 'WRITING FAILED' kernel /tmp/kos-diags/kernel.img; RD=replace-diags.sh
echo '/dev/mmcblk0p2 /x ext3 rw 0 0' >>$S/proc/mounts; diags 3 'in use' part-empty; dev $S 3 'in use' install-d.sh d_board 20
part "install-d.sh's device half and replace-diags.sh with swyr's own programs: exactly the two areas change, partition 2 comes back through the login without a file in /tmp, and a write that fails or is cut off is said"
[ $runs -ge 235 ] || fail "only $runs trials ran"
echo "AMAZON $([ $bad = 0 ] && echo PASSED || echo FAILED), $n words, $runs trials"
[ $bad = 0 ]
