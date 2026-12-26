#!/bin/bash
# Runs inside the tools container (see check.sh). Pass 6: the system has to work for years
# without anyone looking after it. One group of checks per item of that pass, by its number;
# each was seen failing on the pass 5 image first. Items 1 and 17 have more in real-kernel.sh.
#   /out     the image to check (any pass)      /proj    this repository
# The pretend Kindle is the one of check-boot.sh. KOReader is a stand-in script, except in the
# last group, where the real one runs with a pretend screen. "finding N" is one of REVIEW-A6, seen
# failing on the pass 6 image first.
# ONLY="long books" runs just these groups, for working on one of them.
set -u
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
want() { local t="$1"; shift; if "$@"; then ok "$t"; else bad "$t"; fi; }
group() { case " ${ONLY:-$1} " in *" $1 "*) echo "info  --- $2"; return 0 ;; esac; return 1; }
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126 MTOOLS_SKIP_CHECK=1
W=/w; mkdir -p $W/pristine /run/netns /img
tar -C $W/pristine -xzf /out/kindle-os-core.tar.gz
P=$W/pristine
mount -t ext2 -o ro,loop /out/kindle-os.img /img || bad "the image does not mount"
eval "$(sed -n '/^# --- a pretend Kindle/,/^HANG=/p' /proj/tests/check-boot.sh | grep -v '^mcopy .*/kindle-os.img$')"	# the image on the drive only where it is needed
done_with() { stop; truncate -s 0 $W/$N.p4; }		# room on the Mac's drive
[ "$(type -t stand_in_reader)" = function ] || { bad "check-boot.sh has no pretend Kindle to borrow"; exit 1; }
[ -e /dev/fb0 ] || mknod /dev/fb0 c 29 0		# only so that scripts believe in a screen

stage_c() {	# after prepare: the layout of the finished system, confirmed. KOReader is part of it, $1 is what it does
	: >$R/data/trust-boot
	sed -i 's/^KOS_STAGE=.*/KOS_STAGE=C/; s/^KOS_IMAGE=.*/KOS_IMAGE=/; s/^KOS_IMGLOOP=.*/KOS_IMGLOOP=/' $R/run/kos/boot.env
	printf '#!/bin/sh\n%s\n' "$1" >$R/opt/koreader/reader.lua
	cp /img/opt/koreader/luajit $R/opt/koreader/; echo stand-in >$R/opt/koreader/git-rev; echo x >$R/opt/koreader/sftp-server
	chmod 755 $R/opt/koreader/reader.lua $R/opt/koreader/luajit
	screen_log
}
screen_log() { printf '#!/bin/sh\necho "$*" >>/run/kos/screen.log\n' >$R/usr/sbin/fbink; chmod 755 $R/usr/sbin/fbink; : >$R/run/kos/screen.log; }
conf() { printf '%s\n' "$@" >$R/etc/kos/probation.conf; }
stub() { rm -f "$R/$1"; { echo '#!/bin/sh'; cat; } >"$R/$1"; chmod 755 "$R/$1"; }
drive() { mmd -i $W/$N.p4@@$OFF "$@" 2>/dev/null; }
put() { mcopy -o -i $W/$N.p4@@$OFF "$1" "::/$2"; }		# put FILE PATH-ON-THE-DRIVE
us() { in_it sh -c "$1" 2>/dev/null; }
# What lies in partition 4 before the books volume. Rescue 6 keeps its note about crashes there (bytes 4096 to 5631, kernel/gate/GATE.txt)
gap_filled() { head -c 1536 /dev/urandom | dd of=$W/$N.p4 bs=4096 seek=1 conv=notrunc 2>/dev/null; head -c $OFF $W/$N.p4 >$W/$N.gap; }
gap_same() { sync; [ $OFF -ge 5632 ] && head -c $OFF $W/$N.p4 | cmp -s - $W/$N.gap; }
# Rescue 7 counts a start as good only when kos-health said so: its line "..., counter cleared" in log/boot.log, behind rescue's own line
# of the same start. The question is asked here with rescue's own words, out of kernel/next/root/init. The form of the line must stay.
ASKS="$(grep '^COUNTED=\|^called_good()' /proj/kernel/next/root/init)"
WORD='^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]+ s after power on: [^,]+, counter cleared$'
rescue_said() { eval "$(echo "$ASKS" | grep '^COUNTED=')"; echo "2026-12-26 12:00:00 9 s after power on: rescue: $COUNTED" >$R/data/log/boot.log; }
rescue_asks() { env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU chroot $R /bin/sh -c "D=/data
$ASKS
called_good"; }
stub_chip() {	# after prepare: a wifi chip of scripts that comes and goes with its driver. In /run/kos: heard = networks
	# a scan returns, none if missing: the chip does not answer; joined = the network is there; slow = unloading takes a while
	stub sbin/modprobe <<'X'
echo "$*" >>/run/kos/modprobe.log
case "$*" in
"-r g_ether") : >/run/kos/net-off ;;
g_ether*) : >/run/kos/net-on ;;
"-r ar6003") : >/run/kos/chip-off ;;
ar6003*) : >/run/kos/chip-on ;;
esac
while [ -e /run/kos/net-off ] || [ -e /run/kos/net-on ] || [ -e /run/kos/chip-off ] || [ -e /run/kos/chip-on ]; do usleep 100000; done
case "$*" in "-r ar6003") [ ! -e /run/kos/slow ] || sleep 4 ;; esac
X
	stub usr/sbin/wpa_supplicant <<'X'
echo start >>/run/kos/sup.log; : >/run/kos/wpa-started
[ ! -e /run/kos/joined ] || ifconfig wlan0 10.9.8.7 netmask 255.255.255.0 up
X
	stub usr/sbin/wpa_cli <<'X'
[ -e /run/kos/wpa-started ] || exit 1
case "$*" in
*ping) echo PONG ;;
*status) if [ -e /run/kos/joined ]; then echo wpa_state=COMPLETED; else echo wpa_state=SCANNING; fi ;;
*terminate) rm -f /run/kos/wpa-started ;;
*) echo OK ;;
esac
X
	stub usr/sbin/kos-wifi-ask <<'X'
cat /run/kos/heard 2>/dev/null
X
	stub usr/sbin/udhcpc <<'X'
exit 0
X
	rm -f $R/bin/dmesg; stub bin/dmesg </dev/null
	# ten times as fast: every round still counts as 10 s
	sed -i 's/^\tsleep 10$/\tsleep 1/' $R/usr/sbin/kos-wifi-keep; grep -q '^	sleep 1$' $R/usr/sbin/kos-wifi-keep || bad "the wifi service has no rounds of 10 s any more"
	echo "686f6d65 -" >$R/data/wifi/networks; : >$R/run/kos/modprobe.log; : >$R/run/kos/sup.log
	ip link set wlan0 down; ip link set wlan0 name wlanx
	( while [ -e $R/run/kos/modprobe.log ]; do
		if [ -e $R/run/kos/chip-on ]; then ip link set wlanx name wlan0 2>/dev/null; rm -f $R/run/kos/chip-on; fi
		if [ -e $R/run/kos/chip-off ]; then ip addr flush dev wlan0; ip link set wlan0 down; ip link set wlan0 name wlanx; rm -f $R/run/kos/chip-off; fi
		sleep 0.1
	done; ip link set wlanx name wlan0 2>/dev/null ) &
	CHIP=$!
}
chip_gone() { done_with; mv $R/run/kos/modprobe.log $R/run/kos/modprobe.old; wait $CHIP; }
wlan0() { ip link show wlan0 >/dev/null 2>&1; }
sups() { [ "$(grep -c . $R/run/kos/sup.log)" -ge "$1" ]; }
unloads() { grep -c -- '-r ar6003' $R/run/kos/modprobe.log; }
starts() { [ "$(grep -c 'starting KOReader stand-in' $R/data/log/reader.log 2>/dev/null || true)" -ge "$1" ] 2>/dev/null; }
screen() { grep -qi -- "$1" $R/run/kos/screen.log; }
told() { grep -qi -- "$1" $R/run/kos/notice; }
gone() { [ ! -e "$1" ]; }
logs() { why; for f in reader.log boot.log; do echo "      $f: $(tail -4 $R/data/log/$f 2>/dev/null | tr '\n' '|')"; done; }
usb0() { ip link show usb0 >/dev/null 2>&1; }

if group long "a finished system (stage C), confirmed, that nobody logs in to, no cable network"; then
prepare long; stage_c "$HANG"
conf TRUST_RUN=40 TEND_EVERY=5 LOGS_EVERY=10 CLOCK_EVERY=10 COPY_AFTER=0
stub sbin/modprobe <<'X'
echo "$*" >>/run/kos/modprobe.log
X
stub usr/sbin/ntpd <<'X'
echo x >>/run/kos/ntp; [ "$(wc -l </run/kos/ntp)" -ge 3 ]
X
rm -f $R/bin/dmesg; stub bin/dmesg <<'X'
cat /run/kos/dmesg.txt 2>/dev/null
X
echo 2 >$R/data/tries
mkdir -p $R/data/zoneinfo; cp -L $P/usr/share/zoneinfo/Asia/Tokyo $R/data/zoneinfo/UTC
# the settings as after a reset in KOReader, the look gone, a setup that once worked, and a drive with an error
: >$R/data/koreader-setup-done
drive ::/koreader ::/koreader/settings ::/koreader/patches ::/documents/Fiction "::/documents/Fiction/My Book.sdr"
echo 'return { ["own_key"] = "kept" }' >$W/t; put $W/t koreader/settings.reader.lua
echo 'return { ["percent_finished"] = 0.5 }' >$W/t; put $W/t "documents/Fiction/My Book.sdr/metadata.epub.lua"
echo 'return {}' >$W/t; put $W/t koreader/history.lua; put $W/t koreader/settings/statistics.lua
python3 - $W/$N.p4 $OFF <<'Y'		# a cluster in use that belongs to no file
import struct, sys
f, off = open(sys.argv[1], 'r+b'), int(sys.argv[2]); f.seek(off); b = f.read(512)
res, nf, sz = struct.unpack_from('<H', b, 14)[0], b[16], struct.unpack_from('<I', b, 36)[0]
c = 60000 if sz * 128 > 60010 else sz * 128 - 10
for i in range(nf):
    f.seek(off + (res + i * sz) * 512 + c * 4); f.write(struct.pack('<I', 0x0fffffff))
Y
sync
ip addr add 10.9.8.7/24 dev wlan0; ip link set wlan0 up
start
want "KOReader runs" within 120 starts 1; T1=$SECONDS
yes "a line of a log that grows for months" | head -c 400000 >>$R/data/log/upload.log
want "item 2: the books drive is checked at the start" [ -s $R/data/log/fsck.log ]
want "item 2: and its error is found and repaired" grep -q "Reclaimed 1 unused cluster" $R/data/log/fsck.log		# new files may have taken its place since
want "item 1: 15 s later the counter still stands, nothing has proved good yet" [ $((SECONDS - T1)) -lt 25 -a "$(cat $R/data/tries)" = 2 ]
want "item 1: KOReader ran $(sed -n 's/^TRUST_RUN=//p' $R/etc/kos/probation.conf) s: the counter is deleted, without a login or usb0" within 120 gone $R/data/tries
want "item 1: that was not too early ($((SECONDS - T1)) s)" [ $((SECONDS - T1)) -ge 35 ]
want "item 1: the start counts as good, so the Kindle may sleep" within 10 [ -s $R/run/kos/healthy ]
want "item 1: all this without a cable network or a login" [ ! -e $R/run/kos/login-ok ] && usb0 && bad "usb0 was there after all"
want "item 11: a log over 300 KB is cut while its program goes on writing it" within 30 sh -c "[ \$(stat -c %s $R/data/log/upload.log) -lt 200000 ]"
want "item 11: in place, it is the same file" [ "$(in_it sh -c 'ls -i /proc/$(cat /etc/service/upload/supervise/pid)/fd/ >/dev/null; stat -L -c %i /proc/$(cat /etc/service/upload/supervise/pid)/fd/1')" = "$(stat -c %i $R/data/log/upload.log)" -a "$(stat -c %s $R/data/log/upload.log)" -lt 200000 ]
want "item 4: reading progress and settings are copied to /data" within 30 [ -s $R/data/backup/reading.tar.gz ]
l="$(tar -tzf $R/data/backup/reading.tar.gz 2>/dev/null | tr '\n' ' ')"
want "item 4: all of it: $l" [ "${l#*koreader/settings.reader.lua}" != "$l" -a "${l#*koreader/history.lua}" != "$l" -a "${l#*koreader/settings/statistics.lua}" != "$l" -a "${l#*My Book.sdr/metadata.epub.lua}" != "$l" ]
want "item 4: not again within the week" gone $R/data/backup/reading.old.tar.gz
touch -d '9 days ago' $R/data/backup/reading.tar.gz 2>/dev/null; rm -f $R/run/kos/tend.copy		# which holds the next try back for an hour
want "item 4: a week later again, and the one before is kept" within 30 [ -s $R/data/backup/reading.old.tar.gz -a -s $R/data/backup/reading.tar.gz ]
want "item 12: the swyr look is back in the settings" within 5 us 'grep -q "screensaver_dir.*/usr/share/swyr" /mnt/us/koreader/settings.reader.lua'
want "item 12: with what was there before" us 'grep -q "own_key.*kept" /mnt/us/koreader/settings.reader.lua'
want "item 12: and the two look patches are back" us '[ -s /mnt/us/koreader/patches/1-swyr-fonts.lua ] && [ -s /mnt/us/koreader/patches/2-swyr.lua ]'
tries3() { [ "$(wc -l <$R/run/kos/ntp)" -ge 3 ]; }
want "item 14: the time server is asked again until it answers" within 60 tries3
sleep 25; want "item 14: and then no more ($(wc -l <$R/run/kos/ntp 2>/dev/null) times)" [ "$(wc -l <$R/run/kos/ntp 2>/dev/null)" = 3 ]
want "item 15: a time zone file in /data/zoneinfo is used instead of the image's" [ "$(in_it env TZ=UTC date -d @1798000000 '+%H:%M %Z')" = "$(TZ=JST-9 date -d @1798000000 '+%H:%M %Z')" ]
want "item 15: also without any setting for the program" [ "$(in_it date -d @1798000000 '+%H:%M %Z')" = "$(TZ=JST-9 date -d @1798000000 '+%H:%M %Z')" ]

# hangs that end nothing
while [ $((SECONDS - T1)) -lt 75 ]; do sleep 1; done		# only a KOReader that has run a minute counts as hung
n=$(grep -c 'starting KOReader stand-in' $R/data/log/reader.log)
in_it lipc-set-prop kos request powermenu
want "item 8: a KOReader that does not answer the power button is ended and started again" within 60 starts $((n + 1))
k="$(in_it pidof kosd | cut -d' ' -f1)"; in_it kill -STOP "$k"
kosd_new() { p="$(in_it pidof kosd | cut -d' ' -f1)"; [ -n "$p" ] && [ "$p" != "$k" ] && [ "$(in_it timeout 5 lipc-get-prop com.lab126.powerd state)" = active ]; }
want "item 8: a power service that answers nobody is started again" within 120 kosd_new

# the wifi chip fails after a good start; the kernel's log is small and forgets
echo "ar6000_target_failure: target asserted " >$R/run/kos/dmesg.txt; sleep 15; : >$R/run/kos/dmesg.txt
in_it kos-wifi down 2>/dev/null
want "item 19: a chip that failed is remembered when the kernel's log has forgotten it: no unload" no grep -q -- '-r ar6003' $R/run/kos/modprobe.log
want "item 19: by the mark" [ -e $R/run/kos/wifi-failed ]
[ $fail -eq 0 ] || logs
done_with
fi

if group first "stage C that was never confirmed: a login has to come, as in stage B, or rescue gets the Kindle"; then
for how in reads crashes; do
	prepare first-$how; if [ $how = reads ]; then stage_c "$HANG"; else stage_c 'exit 1'; fi
	rm $R/data/trust-boot; conf TRUST_RUN=5 LOGIN_WINDOW=70; echo 1 >$R/data/tries
	start
	want "P10 the reader $how, nobody logs in" within 60 starts 1
	sleep 20; want "P10 25 s of that prove nothing: no health mark, the counter stands" [ ! -e $R/run/kos/healthy -a "$(cat $R/data/tries)" = 1 ]
	want "P10 after the time for a login it restarts" within 120 has 'clean, reboot now' $R/data/log/shutdown.log
	want "P10 with the counter at 3, so that rescue keeps the Kindle and its login" tries 3
	want "P10 and the reason written down" has 'failed: no root login within 70 s' $R/data/log/boot.log
	sync; mtype -i $W/$N.p4@@$OFF ::/BOOT_STOCK >$W/flag 2>/dev/null
	want "P10 no word about Amazon's system, there is none" [ ! -s $W/flag ]
	[ $fail -eq 0 ] || logs
	done_with
done
prepare first-login; stage_c "$HANG"; rm $R/data/trust-boot; conf TRUST_RUN=20 LOGIN_WINDOW=60; echo 1 >$R/data/tries
start
want "P10 a login comes" within 60 login 10.55.0.2 2223
want "P10 that is a good start" within 10 [ -s $R/run/kos/healthy ]
want "P10 the counter goes when the reader has run" within 60 gone $R/data/tries
sleep 50; want "P10 and it does not restart when the time is over" [ ! -e $R/data/log/shutdown.log ]
done_with
prepare first-ram; stage_c "$HANG"; rm $R/data/trust-boot; conf TRUST_RUN=20 LOGIN_WINDOW=45; mkdir -p $R/run/rescue; : >$R/run/rescue/settings-in-ram
start
want "P10 settings only in RAM: a missing trust-boot is no trouble (kernel/RESCUE.txt), the reader makes the start good" within 120 [ -s $R/run/kos/healthy ]
sleep 50; want "P10 and it does not restart" [ ! -e $R/data/log/shutdown.log ]
done_with
fi

if group books "the books drive does not open; a start that proved nothing"; then
prepare books; stage_c "$HANG"; rm $R/data/trust-boot
conf TRUST_RUN=10
echo 1 >$R/data/tries
dd if=/dev/zero of=$W/$N.p4 bs=512 seek=$((OFF / 512)) count=64 conv=notrunc 2>/dev/null; sync
start
want "item 2: the screen says that the books drive cannot be opened" within 90 screen 'books drive'
want "item 2: KOReader is not started without it" no starts 1
want "item 2: the login works all the same" within 30 login 10.55.0.2 2223
sleep 5		# that login is noted a moment later
sleep 25; want "item 1: waiting for the drive is not running KOReader, the counter stands" tries 1
rm -f $R/run/kos/healthy; echo 1 >$R/data/tries		# as if nobody had logged in
in_it kos-shutdown reboot
want "a clean stop" within 100 has 'clean, reboot now' $R/data/log/shutdown.log
want "item 1: a start that was not good keeps its place in the counter" tries 1
[ $fail -eq 0 ] || logs
done_with
fi

if group part4 "stage C on the system partition, and the first sector of the books partition cannot be read"; then
# init finds the offset of the books by itself there (finding stage-d-7). Its own lines are used, but for the kernel settings and
# device files of the real Kindle, which would be those of this machine, and the loop device, which may be somebody's here.
prepare part4; stage_c "$HANG"
sed -i '/^if \[ -e \/run\/kos\/on-device \]; then$/,/^fi$/d; s#KOS_USERLOOP=/dev/loop0#KOS_USERLOOP=/dev/loop'$UL'#' $R/sbin/init
want "P11 d-7 the check starts init with its own lines for the system partition" [ "$(grep -c 'mount --bind /run/kos/etc\|KOS_USERLOOP=/dev/loop'$UL $R/sbin/init)" = 2 -a "$(grep -c 'proc/sys' $R/sbin/init)" = 0 ]
stub usr/sbin/kos-shutdown <<'X'
echo "$*" >>/run/kos/shut
X
rm $R/run/kos/boot.env; : >$R/run/kos/on-device; gap_filled
truncate -s 24M $W/p3; mkfs.ext3 -q -F $W/p3; P3=$(losetup -f --show $W/p3); mkdir -p $W/p3m; mount $P3 $W/p3m
mkdir $W/p3m/kindle-os; cp -a $R/data/. $W/p3m/kindle-os/; umount $W/p3m
rm -f /dev/mmcblk0p3 /dev/mmcblk0p4; mknod /dev/mmcblk0p3 b 7 ${P3#/dev/loop}		# and no p4 yet
start
want "P11 d-7 the login comes all the same" within 90 login 10.55.0.2 2223
want "P11 d-7 it is known which stage this is" us '. /run/kos/boot.env && [ "$KOS_STAGE" = C ] && [ "$KOS_USEROFF" = 0 ]'
want "P11 d-7 the settings are the ones on partition 3" us 'grep -q " /data ext" /proc/mounts && [ -s /data/ssh/authorized_keys ]'
want "P11 d-7 the screen says that the books drive cannot be opened" within 60 screen 'books drive'
mknod /dev/mmcblk0p4 b 7 ${P4#/dev/loop}
want "P11 d-7 the partition answers after all: the books are there, at the right place" within 150 us '[ -d /mnt/us/documents ]'
want "P11 d-7 and the reader starts" within 60 us 'grep -q "starting KOReader stand-in" /data/log/reader.log'
want "P12 partition 4 before the books is as it was, with init's own way to it" gap_same
[ $fail -eq 0 ] || logs
done_with; losetup -d $P3; rm -f /dev/mmcblk0p3 /dev/mmcblk0p4
fi

if group gate "both kernels in the slot: who says that a start of ours proved good (kernel/gate/GATE.txt)"; then
# The gate's own order "passed" is used, with a stand-in for the chip's register and for the line that names the Kindle.
want "P11 gate: only kos-health calls it" [ "$(grep -rl 'gate-slot' $P/sbin $P/etc $P/usr/sbin $P/usr/bin $P/usr/share/kos 2>/dev/null | sed "s#$P##" | tr '\n' ' ')" = "/usr/sbin/kos-health " ]
gated() {	# gated NAME READER FILES SLOT: FILES yes: what a trial puts into /data/gate. SLOT gate: the gate is in the first sector
	prepare gate-$1; stage_c "$2"; echo 1 >$R/data/tries; conf TRUST_RUN=30 LOGIN_WINDOW=600
	mkdir -p $R/data/gate $R/usr/local/bin; echo "MARK: job A" >$R/data/gate/job-a.txt
	if [ $3 = yes ]; then
		sed 's#/proc/cpuinfo#/run/kos/cpuinfo#; s#^M=.*#M=/run/kos/kos-gate#; s#^clear() .*#clear() { echo cleared >>/run/kos/gate.did; echo "00000000 none" >$M; [ "$(cat $M)" = "00000000 none" ]; }#' /proj/kernel/gate/gate-slot.sh >$R/data/gate/gate-slot.sh
		: >$R/data/gate/kos_gate-ours.ko
	fi
	echo 'Hardware : Amazon.com MX50 YOSHIME Board' >$R/run/kos/cpuinfo
	printf '#!/bin/sh\necho "loaded $1" >>/run/kos/gate.did; echo "06240168 trying" >/run/kos/kos-gate\n' >$R/usr/local/bin/insmod
	printf '#!/bin/sh\nrm -f /run/kos/kos-gate\n' >$R/usr/local/bin/rmmod; chmod 755 $R/usr/local/bin/insmod $R/usr/local/bin/rmmod
	truncate -s 1M $W/slot; dd if=/dev/zero of=$W/slot bs=1M count=1 conv=notrunc 2>/dev/null
	[ $4 != gate ] || printf 'swyr gate 1 2.6.31-rt11-lab126' | dd of=$W/slot bs=1 seek=$((266240 + 32)) conv=notrunc 2>/dev/null
	SLOT=$(losetup -f --show $W/slot); rm -f /dev/mmcblk0; mknod /dev/mmcblk0 b 7 ${SLOT#/dev/loop}
}
ungated() { [ $fail -eq 0 ] || logs; done_with; losetup -d $SLOT; rm -f /dev/mmcblk0; }
did() { has "$1" $R/run/kos/gate.did; }
untouched() { [ ! -e $R/run/kos/gate.did ]; }
silent() { untouched && ! grep -qi gate $R/data/log/boot.log && [ ! -e $R/data/log/gate.log ]; }
OURS=2.6.31-rt11-kos; AMAZON=$QEMU_UNAME

QEMU_UNAME=$OURS; gated trial "$HANG" yes gate; rm $R/data/trust-boot; echo "gate=aa ours=bb" >$R/data/gate/trial-open
start; within 60 starts 1; sleep 50
want "P11 gate: a trial, the reader runs and nobody logs in: the mark stays" untouched
login 10.55.0.2 2223
want "P11 gate: a login: the mark goes" within 30 did cleared
want "P11 gate: with the record that this kernel passed" within 10 has '^PASSED gate=aa ours=bb' $R/data/gate/trials
want "P11 gate: the trial is closed, the module is out again" within 10 [ ! -e $R/data/gate/trial-open -a ! -e $R/run/kos/kos-gate ]
n=$(grep -c loaded $R/run/kos/gate.did); login 10.55.0.2 2223; sleep 8
want "P11 gate: once in a start is enough" [ "$n" = 1 -a "$(grep -c loaded $R/run/kos/gate.did)" = 1 ]
want "P11 gate: it is written down" has 'gate: .*done: passed' $R/data/log/boot.log
ungated

gated daily "$HANG" yes gate; rescue_said
start; within 90 test -s $R/run/kos/healthy
want "P11 gate: a trusted start that is good because its login answers: the mark stays" untouched
want "P11 gate: when the reader has run for its time the mark goes, without any login" within 120 did cleared
want "P11 gate: and not before the counter of starts" [ ! -e $R/data/tries ]
want "P13 rescue 7 takes a start in which the reader ran for its time for good: $(tail -1 $R/data/log/boot.log)" rescue_asks
ungated

gated broken 'exit 1' yes gate; rescue_said
start; within 90 test -s $R/run/kos/healthy; sleep 60
want "P11 gate: a trusted start whose reader does not run: the mark stays" untouched
want "P13 rescue 7 does not count that start" no rescue_asks
ungated

for how in "nothing no none" "removed yes none" "nofiles no gate"; do
	set -- $how; gated $1 "$HANG" $2 $3
	start; within 60 login 10.55.0.2 2223; within 90 gone $R/data/tries; sleep 6
	want "P11 gate: $1 (files $2, slot $3): no module, no register, not a word, a good start" silent
	want "P11 gate: $1: and kos-health says healthy" us 'kos-health status | grep -q "^healthy"'
	ungated
done
QEMU_UNAME=$AMAZON; gated amazon "$HANG" yes gate
start; within 60 login 10.55.0.2 2223; within 90 gone $R/data/tries; sleep 6
want "P11 gate: under Amazon's kernel: nothing at all" silent
ungated
fi

if group space "the check of the drive hangs, the drive is full, settings have little room, then the drive turns read only"; then
prepare space; stage_c "$HANG"
mount -t tmpfs -o size=6m tmpfs $R/data; mkdir -p $R/data/ssh $R/data/log $R/data/wifi; cp $W/key.pub $R/data/ssh/authorized_keys
conf TEND_EVERY=5 COPY_AFTER=0
echo 'FSCK_LIMIT=5' >$R/etc/kos/storage.conf
stub usr/sbin/fsck.fat <<'X'
echo started >/run/kos/fsck-started; exec tail -f /dev/null
X
drive ::/koreader ::/koreader/cache ::/koreader/cache/cr3cache
head -c 20000000 /dev/zero >$W/t; put $W/t koreader/cache/cr3cache/big.cr3
free() { mdir -i $W/$N.p4@@$OFF ::/ | sed -n 's/bytes free//p' | tr -d ' '; }
head -c $(($(free) - 5000000)) /dev/zero >$W/t; put $W/t documents/big.bin; rm $W/t; sync
echo "info  free on the drive: $(free) bytes"
start
want "item 2: a check that hangs is ended, KOReader starts" within 90 starts 1
want "item 2: it had been started" [ -e $R/run/kos/fsck-started ]
want "item 3: the book cache is emptied when there is little room" us '[ -d /mnt/us/koreader ] && [ ! -e /mnt/us/koreader/cache/cr3cache/big.cr3 ]'
want "item 3: that was enough, so nothing is said" no told 'full'
us 'head -c 12000000 /dev/zero >/mnt/us/documents/more.bin'
in_it sv force-restart /etc/service/reader >/dev/null 2>&1
want "item 3: when it is not enough, it is said" within 60 told 'full'
sleep 10; want "item 4: no copy when /data has less than 10 MB free" [ ! -e $R/data/backup/reading.tar.gz ]
nsenter -t $I -m sh -c "mount -o remount,ro $R/mnt/us"
want "item 2: a drive that turned read only is noticed while it runs" within 40 told 'read only'
[ $fail -eq 0 ] || logs
done_with; umount $R/data
fi

if group crash "KOReader dies of a bad setting"; then
prepare crash; stage_c 'grep -q broken /mnt/us/koreader/settings.reader.lua && exit 1
exec tail -f /dev/null'
drive ::/koreader ::/koreader/plugins ::/koreader/plugins/own.koplugin ::/koreader/patches
echo 'return { ["broken"] = true }' >$W/t; put $W/t koreader/settings.reader.lua; put $W/t koreader/settings.reader.lua.old
echo '-- own' >$W/t; put $W/t koreader/plugins/own.koplugin/main.lua; put $W/t koreader/patches/2-own.lua
start
steady() { [ "$(grep -c 'starting KOReader stand-in' $R/data/log/reader.log)" -ge 5 ] && us '[ -e /run/kos/reading ]' && sleep 6 && [ "$(tail -1 $R/data/log/reader.log | grep -c ended)" = 0 ]; }
want "item 5: after four crashes KOReader is started without them and stays" within 200 steady
want "item 5: settings, plugins and patches are kept beside it" us 'cd /mnt/us/koreader/set-aside* && grep -q broken settings.reader.lua && [ -s plugins/own.koplugin/main.lua ] && [ -s patches/2-own.lua ]'
want "item 5: the screen says so" screen 'set-aside'
[ $fail -eq 0 ] || logs
done_with
prepare crash2; stage_c 'exit 1'
drive ::/koreader ::/koreader/plugins ::/koreader/plugins/own.koplugin
echo 'return { ["own_key"] = "kept" }' >$W/t; put $W/t koreader/settings.reader.lua; put $W/t koreader/plugins/own.koplugin/main.lua
start
want "item 5: when it dies without them too, they are put back" within 300 has 'put back' $R/data/log/reader.log
want "item 5: all in their places" us 'grep -q own_key /mnt/us/koreader/settings.reader.lua && [ -s /mnt/us/koreader/plugins/own.koplugin/main.lua ] && [ ! -e /mnt/us/koreader/set-aside* ]'
[ $fail -eq 0 ] || logs
done_with
fi

if group keys "the key list in /data is damaged"; then
l="$(ssh-keygen -lf $P/etc/kos/authorized_keys 2>/dev/null | cut -d' ' -f2 | tr '\n' ' ')"
want "item 6: the image has two keys, the second is the spare: $l" [ "$(echo "$l" | wc -w)" = 2 -a "${l#*SHA256:the-fingerprint-of-your-spare-key}" != "$l" ]
want "item 6: only public halves" no grep -rq 'PRIVATE KEY' $P/etc
prepare keys; stage_c "$HANG"
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
cp $W/key.pub $R/etc/kos/authorized_keys
head -c 3000 /dev/urandom >$R/data/ssh/authorized_keys
start
want "item 6: the built in key opens it all the same" within 60 login 10.55.0.2 2223
[ $fail -eq 0 ] || logs
done_with
prepare keys2; stage_c "$HANG"
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
ssh-keygen -q -t ed25519 -N '' -f $W/key2; cp $W/key2.pub $R/etc/kos/authorized_keys
printf '%s' "$(cat $W/key.pub)" >$R/data/ssh/authorized_keys		# no line end, as a cut off file has
mount --bind $R/data $R/data; mount -o remount,bind,ro $R/data
start
want "a key from /data still works" within 60 login 10.55.0.2 2223
mv $W/key $W/key.1; mv $W/key.pub $W/key.1.pub; cp $W/key2 $W/key; cp $W/key2.pub $W/key.pub
want "item 6: and so does the built in one, also when /data cannot be written" login 10.55.0.2 2223
mv $W/key.1 $W/key; mv $W/key.1.pub $W/key.pub
done_with; umount $R/data
fi

if group half "stage A, trusted: a KOReader update on which swyr's patch stops half way"; then
prepare half; mcopy -i $W/$N.p4@@$OFF /out/kindle-os.img ::/kindle-os/kindle-os.img; stand_in_reader ': >/run/kos/fitting
exec tail -f /dev/null'
screen_log; : >$R/data/trust-boot
start
want "KOReader runs" within 90 reader_runs
want "item 13: the update is dropped" within 150 has 'going back to the built in one' $R/data/log/reader.log
in_it kos-shutdown reboot
want "a clean stop" within 100 has 'clean, reboot now' $R/data/log/shutdown.log
want "in stage A a clean stop leaves the counter as it is, as before" tries 1
[ $fail -eq 0 ] || logs
done_with
fi

if group drive "stage C, trusted: the Kindle is switched off while a computer has the drive"; then
prepare drive; stage_c "$HANG"
: >$R/data/trust-boot; echo "4 started #6 x" >$R/data/kernel-starts
gap_filled
start
want "the start counts as good" within 90 [ -e $R/run/kos/healthy ]
want "KOReader runs" within 90 starts 1
want "item 1: the counter still stands, it has not run long enough" tries 1
nsenter -t $I -m -p sh -c "mount -t tmpfs tmpfs $R/sys/devices/platform; cd $R/sys/devices/platform; mkdir -p aplite_charger.0 fsl-usb2-udc/gadget/gadget-lun0
	echo 1 >aplite_charger.0/connected; echo >fsl-usb2-udc/gadget/gadget-lun0/file"
LUN=/proc/$I/root$R/sys/devices/platform/fsl-usb2-udc/gadget/gadget-lun0/file
[ -e "$LUN" ] || LUN=/proc/$I/root/sys/devices/platform/fsl-usb2-udc/gadget/gadget-lun0/file
offered() { [ "$(cat "$LUN")" = "$P4" ]; }
in_it kos-usb mode drive
want "the drive is offered" within 90 offered
c="$(grep -c . $R/data/log/fsck.log 2>/dev/null)"
# a slow check of the drive, so that a race shows
mv $R/usr/sbin/fsck.fat $R/usr/sbin/fsck.real
stub usr/sbin/fsck.fat <<'X'
echo "fsck began" >>/data/log/fsck.log; sleep 4; echo "fsck ended" >>/data/log/fsck.log
X
in_it kos-shutdown poweroff
want "a clean stop" within 100 has 'clean, poweroff now' $R/data/log/shutdown.log
sleep 6
want "item 16: the drive was not checked and mounted again on the way down" [ "$(grep -c . $R/data/log/fsck.log 2>/dev/null)" = "$c" ]
want "item 16: nor KOReader started" no has 'back to reading' $R/run/kos/log/usb.log
want "item 16: the drive is let go" no mounted mnt/us
want "item 1: a clean stop of a good start deletes the counter" [ ! -e $R/data/tries ]
want "P12 N5 nobody logged in and the reader ran less than its time: rescue does not count this start as proven: $(cat $R/data/kernel-starts)" [ "$(cat $R/data/kernel-starts)" = "4 left #6 x" ]
want "P12 partition 4 before the books (rescue's note about crashes) is as it was, after a start, the drive for a computer and a stop" gap_same
[ $fail -eq 0 ] || { logs; tail -5 $R/run/kos/log/usb.log; }
done_with
fi

if group single "single programs with stand-ins"; then
R=$W/single; mkdir -p $R; cp -a $P/. $R/; mkdir -p $R/{stubs,data/wifi,data/log,run/kos,proc,mnt/us,tmp,sys}
mount --bind /dev $R/dev; mount -t proc proc $R/proc
one() { env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot $R "$@"; }
# Rescue's init takes a missing "tries" as the word that a start was good, and counts these in kernel-starts for its last resort
# (REVIEW-GATE4 N5, kernel/gate/GATE.txt): only a login from another machine or 300 s of the reader may count.
stopped() {	# stopped STAGE HEALTHY LOGIN TRIES STARTS: what is left of "tries" and kernel-starts after a clean stop ("-": not there)
	printf 'KOS_STAGE=%s\n' $1 >$R/run/kos/boot.env; rm -f $R/run/kos/healthy $R/run/kos/login-ok $R/data/tries $R/data/kernel-starts
	[ $2 = - ] || echo $2 >$R/run/kos/healthy; [ $3 = - ] || echo $3 >$R/run/kos/login-ok
	[ $4 = - ] || echo $4 >$R/data/tries; [ "$5" = - ] || echo "$5" >$R/data/kernel-starts
	one kos-health stopping >/dev/null 2>&1; echo "$(cat $R/data/tries 2>/dev/null || echo -) $(cat $R/data/kernel-starts 2>/dev/null || echo -)"
}
is() { [ "$1" = "$2" ]; }
r="$(stopped C trusted - 1 '4 started #6 x')"; want "P12 N5 stopped early, trusted, nobody logged in: no start for the last resort: $r" is "$r" "- 4 left #6 x"
r="$(stopped C login 10.55.0.1 1 '4 started #6 x')"; want "P12 N5 stopped after a login: it counts: $r" is "$r" "- 4 started #6 x"
r="$(stopped C ran - - '4 started #6 x')"; want "P12 N5 stopped after 300 s of the reader: it counts: $r" is "$r" "- 4 started #6 x"
r="$(stopped C - - 1 '4 started #6 x')"; want "P12 N5 stopped before it was any good: nothing is touched: $r" is "$r" "1 4 started #6 x"
r="$(stopped C trusted - 1 -)"; want "P12 N5 with a rescue that does not count, no such file is made: $r" is "$r" "- -"
r="$(stopped A trusted - 1 '4 started #6 x')"; want "P12 N5 in stage A and B a stop touches neither: $r" is "$r" "1 4 started #6 x"
want "P13 rescue's own question is known here" [ "$(echo "$ASKS" | wc -l)" = 2 ]
rescue_said; want "P13 rescue 7: a start that nobody called good is none" no rescue_asks
r="$(stopped C login 10.55.0.1 1 '4 started #6 x')"; want "P13 rescue 7: stopped after a login, it takes kos-health's line for the word" rescue_asks
want "P13 that line has its form: $(tail -1 $R/data/log/boot.log)" [ "$(tail -1 $R/data/log/boot.log | grep -cE "$WORD")" = 1 ]
rescue_said; r="$(stopped C - - 1 '4 started #6 x')"; want "P13 rescue 7: stopped before it was any good, there is no such line" no rescue_asks
rm -f $R/data/log/boot.log
rm -f $R/run/kos/boot.env $R/run/kos/healthy $R/run/kos/login-ok $R/data/tries $R/data/kernel-starts
want "P12 N5 only kos-health touches the counter of starts or rescue's file: $(cd $P && grep -rl 'data/tries\|kernel-starts' sbin etc usr/sbin usr/bin usr/share/kos 2>/dev/null | tr '\n' ' ')" \
	is "$(cd $P && grep -rl 'data/tries\|kernel-starts' sbin etc usr/sbin usr/bin usr/share/kos 2>/dev/null | tr '\n' ' ')" "usr/sbin/kos-health "
raw() { (cd $P && grep -rnIE '(of=|>[ ]*|mk[a-z.]*fs.* |sfdisk.* |start-note.*)"?(/dev/mmcblk|\$\{?KOS_USERDEV)' sbin etc usr/sbin usr/bin usr/share/kos 2>/dev/null); }
want "P12 nothing in the image writes to the flash past a file system: $(raw)" is "$(raw)" ""

# wifi list on a full /data
mount -t tmpfs -o size=40k,mode=755 tmpfs $R/data; mkdir -p $R/data/wifi
i=0; while [ $i -lt 120 ]; do printf '%064d 70617373776f7264\n' $i; i=$((i + 1)); done >$R/data/wifi/networks
cp $R/data/wifi/networks $W/nets
cat /dev/zero 2>/dev/null >$R/data/fill; one kos-wifi save 686f6d65 70617373 2>$W/save.err; rc=$?
want "item 7: a new network that does not fit does not cost the saved ones ($(wc -l <$R/data/wifi/networks) of 120 left)" cmp -s $W/nets $R/data/wifi/networks
want "item 7: and it is not taken for saved: $(tail -1 $W/save.err)" [ $rc -ne 0 -a -s $W/save.err ]
rm $R/data/fill; one kos-wifi save 686f6d65 70617373 2>/dev/null
want "item 7: with room it is" [ "$(wc -l <$R/data/wifi/networks)" = 121 -a "$(tail -1 $R/data/wifi/networks)" = "686f6d65 70617373" ]
umount $R/data; mkdir -p $R/data/log $R/data/wifi

# clock
printf '#!/bin/sh\n' >$R/stubs/hwclock; printf '#!/bin/sh\ncase "$1" in -s) echo "$2" >>/tmp/set ;; +%%s) cat /tmp/now ;; esac\n' >$R/stubs/date
printf '#!/bin/sh\n[ ! -e /tmp/shut ] && { [ "$1" = 5 ] || echo "sync, counter $(cat /data/tries 2>/dev/null)" >>/tmp/order; }\nexit 0\n' >$R/stubs/sync
printf '#!/bin/sh\necho "shutdown $*" >>/tmp/order; : >/tmp/shut\n' >$R/usr/sbin/kos-shutdown
chmod 755 $R/stubs/*
clock() { rm -f $R/tmp/set; echo "$1" >$R/tmp/now; if [ -n "$2" ]; then echo "$2" >$R/data/last-time; else rm -f $R/data/last-time; fi; one kos-time start 2>/dev/null; cat $R/tmp/set 2>/dev/null; }
r="$(clock 86400 1800000000)"; want "item 14: a dead clock starts from the time of the last sleep or stop: $r" [ "$r" = @1800000000 ]
r="$(clock 86400 '')"; want "item 14: or from the fixed date: $r" [ "$r" = @1798000000 ]
r="$(clock 86400 1700000000)"; want "item 14: whichever is newer: $r" [ "$r" = @1798000000 ]
r="$(clock 86400 nonsense)"; want "item 14: a damaged time file does no harm: $r" [ "$r" = @1798000000 ]
r="$(clock 1810000000 1800000000)"; want "item 14: a good clock is left alone ($r)" [ -z "$r" ]
echo 1810000500 >$R/tmp/now; one kos-time stop 2>/dev/null
want "item 14: the time is written at a stop" [ "$(cat $R/data/last-time 2>/dev/null)" = 1810000500 ]

# giving up on a start
printf 'KOS_STAGE=A\n' >$R/run/kos/boot.env; echo 1 >$R/data/tries; rm -f $R/tmp/order
one kos-health failed "a test" >/dev/null 2>&1
want "item 20: the mark is on the chip before the shutdown begins: $(tr '\n' '|' <$R/tmp/order)" [ "$(head -1 $R/tmp/order)" = "sync, counter 3" ]

# a setup that fails, and one that works
rm -f $R/run/kos/boot.env		# no drive to wait for here
S='if [ -e /data/koreader-setup-done ]; then echo noted; else echo open; fi'
mkdir -p $R/opt/koreader $R/mnt/us/koreader; printf '#!/bin/sh\nexit 0\n' >$R/opt/koreader/reader.lua; echo x >$R/opt/koreader/git-rev; echo x >$R/opt/koreader/sftp-server
printf '#!/bin/sh\ncase "$*" in *koreader-brand*) exit 1 ;; esac\n' >$R/opt/koreader/luajit; chmod 755 $R/opt/koreader/*
timeout 60 env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU chroot $R kos-reader >/dev/null 2>&1
want "item 12: a setup whose look failed is not noted as done: $(one sh -c "$S")" [ "$(one sh -c "$S")" = open ]
printf '#!/bin/sh\nexit 0\n' >$R/opt/koreader/luajit
timeout 60 env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU chroot $R kos-reader >/dev/null 2>&1
want "one that worked is: $(one sh -c "$S")" [ "$(one sh -c "$S")" = noted ]
# A network's name in the reader's log from before 2-kos.lua left it out, and in the copy on the books drive (finding S4)
line='11/12/26-10:11:12 INFO  NetworkMgr: stale DHCP lease detected (lease_ssid= Old Name ), forcing re-DHCP for current network'
mkdir -p $R/mnt/us/kindle-os $R/run/kos; echo "$line" >$R/data/log/reader.log; echo "$line" >$R/mnt/us/kindle-os/reader-failed.log
reader_once() { timeout 60 env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU chroot $R kos-reader >/dev/null 2>&1; }
clean() { grep -q 'stale DHCP lease' $1 && ! grep -q 'Old Name' $1; }
reader_once; want "P11 S4 the next start of the reader takes a network's name out of its log" clean $R/data/log/reader.log
want "P11 S4 and out of the copy on the books drive" clean $R/mnt/us/kindle-os/reader-failed.log
printf '#!/bin/sh\necho "%s"\necho "11/12/26-10:11:13 DEBUG NetworkMgr: Connected to network Old Name"\nexit 1\n' "$line" >$R/opt/koreader/reader.lua
printf '#!/bin/sh\nexit 0\n' >$R/stubs/sleep; chmod 755 $R/stubs/sleep; rm -f $R/run/kos/crashes $R/mnt/us/kindle-os/reader-failed.log
for i in 1 2 3 4; do reader_once; done
want "P11 S4 a reader that fails four times: the copy on the books drive has its last lines" has 'keeps failing' $R/mnt/us/kindle-os/reader-failed.log
want "P11 S4 without the name" clean $R/mnt/us/kindle-os/reader-failed.log
umount $R/proc $R/dev

# drivers: the set is chosen by the running kernel's name, for each kernel, as the scripts ask for them
sum="$(sha256sum /uImage 2>/dev/null | cut -d' ' -f1)"
want "item 17: the image says which kernel its drivers belong to: $(sed -n 's/^KERNEL=//p' $P/etc/kos-release)" [ -n "$sum" -a "$(sed -n 's/^KERNEL=//p' $P/etc/kos-release)" = "$sum" ]
same=1; for f in $(cd /kmods/lib/modules && find . -name '*.ko'); do cmp -s /kmods/lib/modules/$f $P/lib/modules/$f || same=; done
want "item 17: they are the drivers of that build, byte for byte" [ -n "$same" ]
O=/lib/modules/2.6.31-rt11-kos; S=/lib/modules/2.6.31-rt11-lab126
for u in 2.6.31-rt11-lab126 2.6.31-rt11-kos; do
	R=$W/mod-$u; mkdir -p $R; cp -a $P/. $R/; mkdir -p $R/proc $R/run/kos; mount -t proc proc $R/proc; QEMU_UNAME=$u
	# as the boot switch (stage.sh) does it for a kernel without a set in the image, then init's own lines
	if [ ! -s $R/lib/modules/$u/modules.dep ]; then mkdir -p $R/lib/modules/$u; mount --bind /stock/lib/modules/$u $R/lib/modules/$u; fi
	: >$R/run/kos/on-device; sed -n '/^M=\/lib\/modules/,/^fi/p' $P/sbin/init >$R/tmp/m; one sh /tmp/m
	names="eink_fb_waveform mxc_epdc_fb cyttsp ar6003 g_file_storage"; [ $u = 2.6.31-rt11-kos ] || names="$names g_ether"
	r=; for m in $names; do
		f="$(one modprobe -D $m 2>/dev/null | tail -1 | sed 's/^insmod //; s/ .*//')"
		case "$f" in /*) ;; ?*) f="/lib/modules/$u/$f" ;; esac
		v="$(grep -a -o 'vermagic=[^ ]*' "$R$f" 2>/dev/null | cut -d= -f2)"
		[ "$v" = "$u" ] || r="$r $m:'$f' $v"
	done
	want "item 17: under kernel $u all of ($names) come from its own set$r" [ -z "$r" ]
	umount $R/proc; grep -q " $R/lib/modules/$u " /proc/mounts && { umount $R/lib/modules/$u; umount $R/lib/modules/$u 2>/dev/null; }
done
QEMU_UNAME=2.6.31-rt11-lab126
want "item 17: with our kernel the cable network is no driver to load, kos-usb switches it on" grep -q '\[ -e \$ETHER \]; then echo 1 >\$ETHER' $P/usr/sbin/kos-usb
fi

if group wifi "wifi that lost its connection, in a start that is long good"; then
prepare wifi; stage_c "$HANG"
echo "686f6d65 -" >$R/data/wifi/networks
# The supplicant as it was on the Kindle: it answers, has given up, and only a freshly loaded driver helps.
stub sbin/modprobe <<'X'
echo "$*" >>/run/kos/modprobe.log
case "$*" in
"-r g_ether") : >/run/kos/net-off ;;
g_ether*) : >/run/kos/net-on ;;
"-r ar6003") : >/run/kos/chip-fresh ;;
esac
while [ -e /run/kos/net-off ] || [ -e /run/kos/net-on ]; do usleep 100000; done
X
stub usr/sbin/wpa_supplicant <<'X'
echo start >>/run/kos/sup.log; : >/run/kos/wpa-started
[ ! -e /run/kos/chip-fresh ] || ifconfig wlan0 10.9.8.7 netmask 255.255.255.0 up
X
stub usr/sbin/wpa_cli <<'X'
[ -e /run/kos/wpa-started ] || exit 1
case "$*" in
*ping) echo PONG ;;
*status) if [ -e /run/kos/chip-fresh ]; then echo wpa_state=COMPLETED; else echo wpa_state=DISCONNECTED; fi ;;
*terminate) rm -f /run/kos/wpa-started ;;
*) echo OK ;;
esac
X
rm -f $R/bin/dmesg; stub bin/dmesg <<'X'
cat /run/kos/dmesg.txt 2>/dev/null
X
stub usr/sbin/kos-wifi-ask <<'X'
echo 3
X
start
want "root login over the cable, the start is good" within 60 login 10.55.0.2 2223
want "the supplicant runs" within 30 [ -e $R/run/kos/sup.log ]
want "item 21: a network that was given up: the supplicant is started afresh" within 70 sups 2
want "item 21: that alone first, the driver stays" [ "$(unloads)" = 0 ]
want "item 21: when that does not help, the driver is loaded afresh too" within 70 sups 3
want "item 21: once ($(unloads))" [ "$(unloads)" = 1 ]
want "item 21: and wifi is there again" within 30 has 'wifi has an address again' $R/data/log/wifi.log
sleep 45; want "item 21: then it is left alone" [ "$(grep -c . $R/run/kos/sup.log)" = 3 -a "$(unloads)" = 1 ]
in_it kos-wifi down 2>/dev/null; rm -f $R/run/kos/chip-fresh; n=$(unloads)
sleep 50; want "switched off by hand it stays off" [ "$(grep -c . $R/run/kos/sup.log)" = 3 -a "$(unloads)" = "$n" ]
in_it kos-wifi up 2>/dev/null; echo "ar6000_target_failure: target asserted " >$R/run/kos/dmesg.txt
sleep 100; want "a chip that has failed is left alone: no unload, no new start" [ "$(grep -c . $R/run/kos/sup.log)" = 4 -a "$(unloads)" = "$n" ]
[ $fail -eq 0 ] || { logs; tail -8 $R/data/log/wifi.log; cat $R/run/kos/modprobe.log; }
done_with
fi

if group away "the access point stays out of reach; a sleep that begins in the middle of a driver load"; then
prepare away; stage_c "$HANG"; stub_chip; echo 3 >$R/run/kos/heard
start
want "root login over the cable, the start is good" within 60 login 10.55.0.2 2223
want "no connection: supplicant afresh, then the driver, once" within 120 sups 3
want "once ($(unloads))" [ "$(unloads)" = 1 ]
want "finding 3: later again" within 240 sups 4; sleep 5
want "finding 3: but as a scan hears networks only the supplicant, not the driver ($(unloads) unloads)" [ "$(unloads)" = 1 ]
echo 0 >$R/run/kos/heard; : >$R/run/kos/slow; had=$(unloads)
more() { [ "$(unloads)" -gt "$had" ] && ! wlan0; }
want "finding 3: a scan that hears nothing at all: the driver too" within 400 more
in_it kos-wifi suspend 2>/dev/null
sleep 15
want "finding 2: a sleep that began right then: the supplicant is off" gone $R/run/kos/wpa-started
want "finding 2: and the mark to come back is there" [ -e $R/run/kos/wifi-resume ]
rm -f $R/run/kos/slow; n=$(grep -c . $R/run/kos/sup.log)
in_it kos-wifi resume 2>/dev/null
want "finding 2: after waking wifi is on again" within 20 sups $((n + 1))
in_it kos-wifi down 2>/dev/null; in_it kos-wifi suspend 2>/dev/null; in_it kos-wifi resume 2>/dev/null
want "switched off by hand it stays off over a sleep" gone $R/run/kos/wpa-started
in_it kos-wifi up 2>/dev/null
for i in 1 2 3 4 5 6; do in_it kos-wifi renew deaf 2>/dev/null; done
want "finding 3: not more than 4 driver loads a day by itself ($(($(unloads) - 1)), the one by hand left out)" [ "$(($(unloads) - 1))" = 4 ]
[ $fail -eq 0 ] || { logs; tail -12 $R/data/log/wifi.log; cat $R/run/kos/modprobe.log; }
chip_gone
fi

if group silent "the wifi chip dies without a word"; then
prepare silent; stage_c "$HANG"; stub_chip
start
want "root login over the cable, the start is good" within 60 login 10.55.0.2 2223
want "no connection: the supplicant afresh first" within 90 sups 2
want "finding 1: then the chip is asked, does not answer, and that is remembered" within 90 [ -e $R/run/kos/wifi-failed ]
sleep 20
want "finding 1: its driver was not unloaded" [ "$(unloads)" = 0 ]
in_it kos-wifi down 2>/dev/null
want "finding 1: nor when wifi is switched off by hand" [ "$(unloads)" = 0 ]
[ $fail -eq 0 ] || { logs; tail -8 $R/data/log/wifi.log; cat $R/run/kos/modprobe.log; }
chip_gone
fi

# "S N" is one of REVIEW-A7. S2 and S3 are seen failing on the pass 7 image; S1 and S4 are in real-kernel.sh,
# here only what must stay as it is at a restart
if group asked "the wifi chip misses one answer; a restart while it is silent; a driver change that never ends"; then
prepare asked; stage_c "$HANG"; stub_chip; echo 3 >$R/run/kos/heard; : >$R/run/kos/joined
stub usr/sbin/kos-wifi-ask <<'X'
echo "${2:-0}" >>/run/kos/asked
[ ! -e /run/kos/deaf ] || { usleep ${2}000000; exit 1; }
[ -e /run/kos/missed ] || { : >/run/kos/missed; exit 1; }
[ ! -e /run/kos/thinks ] || sleep 5
echo 3
X
start
want "root login over the cable, the start is good" within 60 login 10.55.0.2 2223
want "wifi has an address" within 60 sh -c 'ip addr show dev wlan0 | grep -q "inet "'
in_it kos-wifi down 2>/dev/null
want "S2: one missing answer: asked again ($(grep -c . $R/run/kos/asked 2>/dev/null) times)" [ "$(grep -c . $R/run/kos/asked)" = 2 ]
want "S2: the chip is not taken for dead" [ ! -e $R/run/kos/wifi-failed ]
want "S2: and off means off, its driver is unloaded" [ "$(unloads)" = 1 ]
rm -f $R/run/kos/wifi-failed; in_it kos-wifi up 2>/dev/null; want "on again" within 20 test -e $R/run/kos/wpa-started
: >$R/run/kos/deaf; : >$R/run/kos/stopping; n=$(unloads); t=$SECONDS
in_it timeout 20 /etc/rc.d/S50wifi stop 2>/dev/null; r=$?; t=$((SECONDS - t))
want "S1: a silent chip at a restart: done before kos-shutdown ends it after 20 s (code $r, $t s)" [ $r = 0 -a $t -lt 19 ]
want "S1: nothing half done: the supplicant is off, the driver stays" [ ! -e $R/run/kos/wpa-started -a "$(unloads)" = "$n" ]
# Review 8, N1: an order under way when the restart begins. Seen failing on the pass 8 image.
again() { rm -f $R/run/kos/deaf $R/run/kos/thinks $R/run/kos/stopping $R/run/kos/wifi-failed; in_it kos-wifi up 2>/dev/null; within 20 test -e $R/run/kos/wpa-started; }
loads() { grep -c '^ar6003' $R/run/kos/modprobe.log; }
under_way() {	# under_way VERB...: the order, and 2 s later a restart. What it did to the driver is in $did
	n=$(unloads); l=$(loads); t=$SECONDS; : >$R/run/kos/asked
	in_it kos-wifi "$@" 2>$W/n1.log & sleep 2; : >$R/run/kos/stopping; wait $!
	t=$((SECONDS - t)); did="$(($(unloads) - n)) out, $(($(loads) - l)) in"
}
again; : >$R/run/kos/deaf; under_way down
want "N1: a restart begins while a silent chip is asked: not asked a second time ($(grep -c . $R/run/kos/asked) times, $t s)" [ "$(grep -c . $R/run/kos/asked)" = 1 -a $t -le 25 ]
want "N1: the driver stays: $did" [ "$did" = "0 out, 0 in" ]
want "N1: the supplicant is off" [ ! -e $R/run/kos/wpa-started ]
again; : >$R/run/kos/thinks; under_way renew
want "N1: a restart begins while the driver is to be loaded afresh: neither out nor in any more: $did" [ "$did" = "0 out, 0 in" ]
want "N1: and it says so" has 'a restart has begun' $W/n1.log
in_it timeout 20 /etc/rc.d/S50wifi stop 2>/dev/null; r=$?
want "N1: the restart's own order then switches off as usual (code $r)" [ $r = 0 -a "$(unloads)" = $((n + 1)) ]
l=$(loads); in_it kos-wifi up 2>/dev/null; in_it kos-wifi renew 2>/dev/null
want "N1: no order that comes later loads the driver again" [ "$(loads)" = "$l" ]
again; : >$R/run/kos/deaf; : >$R/run/kos/stopping
flock $R/run/kos/wifi.lock sleep 3 & sleep 0.3; t=$SECONDS
in_it timeout 20 /etc/rc.d/S50wifi stop 2>/dev/null; r=$?; t=$((SECONDS - t))
want "N2: a dead chip at a restart, the lock held for 3 s before: 16 s at most (code $r, $t s)" [ $r = 0 -a $t -le 16 ]
rm -f $R/run/kos/deaf $R/run/kos/thinks $R/run/kos/stopping $R/run/kos/wifi-failed
# the lock is held for good. Limits on the wait for it 60 times as short
stub usr/bin/timeout <<'X'
[ "$2" != flock ] || { n=$((($1 + 59) / 60)); shift; set -- $n "$@"; }
exec busybox timeout "$@"
X
exec 6>$R/run/kos/wifi.lock; flock 6; t=$SECONDS
in_it timeout 20 kos-wifi suspend 2>$W/s3.log; r=$?
want "S3: a sleep's order gives up waiting for a change that never ends (code $r, $((SECONDS - t)) s for 60 times as many)" [ $r = 1 ]
want "S3: and says so" has 'does not end, nothing done' $W/s3.log
flock -u 6; exec 6>&-
in_it timeout 20 kos-wifi suspend 2>/dev/null; want "S3: with the lock free it does its work" [ $? = 0 ]
[ $fail -eq 0 ] || { logs; tail -12 $R/data/log/wifi.log; cat $R/run/kos/modprobe.log; }
chip_gone
fi

if group still "a system at rest writes nothing"; then
prepare still; mount --bind $R/data $R/data; stage_c "$HANG"; conf TRUST_RUN=10 TEND_EVERY=5 CLOCK_EVERY=5; stub_chip; echo 3 >$R/run/kos/heard; : >$R/run/kos/joined
stub usr/sbin/ntpd <<'X'
echo "ntpd: no server answers" >&2; exit 1
X
start
want "root login over the cable, the start is good" within 60 login 10.55.0.2 2223
want "wifi has an address" within 60 sh -c 'ip addr show dev wlan0 | grep -q "inet "'
want "the counter is cleared" within 90 gone $R/data/tries
sleep 15; touch $W/mark; written() { awk '{ print $7 }' /sys/block/loop$UL/stat; }; n=$(written)
sleep 60
w="$(find $R/data -newercm $W/mark | sed "s#^$R##" | tr '\n' ' ')"
want "finding 7: nothing in /data is written in 60 s: $w" [ -z "$w" ]
want "finding 7: nor on the books drive ($(($(written) - n)) sectors)" [ "$(written)" = "$n" ]
n=$(grep -c 'asking again' $R/data/log/wifi.log); ip addr flush dev wlan0
sleep 60; n=$(($(grep -c 'asking again' $R/data/log/wifi.log) - n))
want "finding 7: connected to a network that gives no address: not a line in the log every 30 s ($n in 60 rounds or fewer)" [ $n -ge 1 -a $n -le 3 ]
[ $fail -eq 0 ] || logs
chip_gone; umount $R/data
prepare still2; stage_c "$HANG"; conf TRUST_RUN=10
sed -i 's/sleep 60/sleep 1/' $R/usr/sbin/kos-reader
dd if=/dev/zero of=$W/$N.p4 bs=512 seek=$((OFF / 512)) count=64 conv=notrunc 2>/dev/null; sync
start
want "the screen says that the books drive cannot be opened" within 90 screen 'books drive'
sleep 60; n=$(grep -c 'check ended' $R/data/log/fsck.log)
want "finding 7: a drive that does not open is not checked every minute for ever ($n times in 60 rounds or fewer)" [ $n -le 8 ]
done_with
fi

if group copy "settings that have become too big for the weekly copy"; then
prepare copy; mount --bind $R/data $R/data; stage_c "$HANG"; conf TRUST_RUN=10 TEND_EVERY=5 COPY_AFTER=0
drive ::/koreader ::/koreader/settings
echo 'return { ["own_key"] = "kept" }' >$W/t; put $W/t koreader/settings.reader.lua
head -c 7000000 /dev/urandom >$W/t; put $W/t koreader/settings/big.bin; rm $W/t; sync
start
big() { [ "$(grep -c 'is over' $R/data/log/boot.log)" -ge "$1" ]; }
hour() { echo $(($(cut -d. -f1 /proc/uptime) - 7200)) >$R/run/kos/tend.copy; }
want "the copy is over the limit" within 90 big 1
want "finding 8: the owner is told" within 10 told 'copy'
hour; sleep 30; want "finding 8: it is not packed again every hour" no big 2
[ ! -d $R/data/backup ] || find $R/data/backup -type f -exec touch -d '8 days ago' {} +
hour; want "finding 8: but a week later" within 40 big 2
[ $fail -eq 0 ] || logs
done_with; umount $R/data
fi

if group setup "the look at the settings when KOReader's interpreter cannot run"; then
R=$W/setup; mkdir -p $R; cp -a $P/. $R/; mkdir -p $R/mnt/us/koreader $R/opt/koreader; [ -e $R/dev/null ] || mknod -m 666 $R/dev/null c 1 3
mknod -m 666 $R/dev/urandom c 1 9		# without it LuaJIT says "not enough memory" and ends with 1
S=$R/mnt/us/koreader/settings.reader.lua
first() { env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot $R /usr/sbin/kos-first-run >$W/first.log 2>&1; }
echo 'return { ["own_key"] = "kept" }' >$S
first; want "finding 6: it is not there at all: the settings stay" grep -q own_key $S
mv -f $S.damaged $S 2>/dev/null; mount --bind /img/opt/koreader $R/opt/koreader; mv $R/dev/urandom $R/dev/away
first; want "finding 6: it cannot start for want of memory: they stay" grep -q own_key $S
umount $R/opt/koreader; mv $R/dev/away $R/dev/urandom
mv -f $S.damaged $S 2>/dev/null
printf '#!/bin/sh\nkill -9 $$\n' >$R/opt/koreader/luajit; chmod 755 $R/opt/koreader/luajit
first; want "finding 6: it is killed: they stay" grep -q own_key $S
want "finding 6: nothing was put away" gone $S.damaged
mv -f $S.damaged $S 2>/dev/null; rm $R/opt/koreader/luajit; mount --bind /img/opt/koreader $R/opt/koreader
first; want "it runs: the setup is done, the owner's own stays" sh -c "grep -q own_key $S && grep -q screensaver_dir $S"
fixed() { grep -q '"screensaver_type"\] = "random_image"' $S && grep -q '"screensaver_dir"\] = "/usr/share/swyr/koreader-sleep"' $S; }
want "P10 a new setup sleeps with the one swyr picture" fixed
echo 'return { ["own_key"] = "kept", ["screensaver_type"] = "cover" }' >$S; first; want "P10 so does one that had the cover of the last book" fixed
echo 'return { ["own_key"] = "kept", ["screensaver_type"] = "disable" }' >$S; first; want "P10 and one that had no picture" fixed
want "P10 that folder holds one picture, the logo with the name" sh -c "[ \$(ls $R/usr/share/swyr/koreader-sleep | wc -l) = 1 ] && cmp $R/usr/share/swyr/sleep.png $R/usr/share/swyr/boot.png"
echo first >$S.damaged; echo 'return { ["own_key"] = ' >$S; rm -f $S.old
first; want "finding 6: really damaged: put away, the one put away before is kept" [ "$(cat $S.damaged)" = first -a "$(grep -l 'own_key.*= $' $S.damaged?* 2>/dev/null | wc -l)" = 1 ]
want "and new ones are made" grep -q screensaver_dir $S
umount $R/opt/koreader
fi

# The power service and the real KOReader, with pretend kernel files and a pretend screen.
if group power "the power service, then the real KOReader with a pretend screen"; then
R=$W/power; mkdir -p $R; cp -a $P/. $R/; mkdir -p $R/{stubs,data/log,data/wifi,run/kos,tmp,proc.real,proc,mnt/us/documents,mnt/us/koreader/patches,sys/class/net,sys/power,opt/koreader}
mount --bind /img/opt/koreader $R/opt/koreader
for d in "null 1 3" "zero 1 5" "full 1 7" "random 1 8" "urandom 1 9"; do set -- $d; [ -e $R/dev/$1 ] || mknod -m 666 $R/dev/$1 c $2 $3; done
mkdir -p $R/dev/input; mkfifo $R/dev/input/event0 $R/dev/input/event1; exec 7<>$R/dev/input/event0 8<>$R/dev/input/event1
 mount -t proc proc $R/proc.real
for e in $(ls $R/proc.real); do ln -s "/proc.real/$e" "$R/proc/$e" 2>/dev/null; done
rm -f $R/proc/cpuinfo; printf 'Hardware\t: Amazon.com MX50 YOSHIME Board\n' >$R/proc/cpuinfo
printf 'B024000000000000' >$R/proc/usid; printf '00A0400000000000' >$R/proc/board_id
f() { mkdir -p "$(dirname "$R$1")"; printf '%s\n' "$2" >"$R$1"; }
f /sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity 0; f /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 87%
f /sys/devices/platform/aplite_charger.0/connected 0; f /sys/devices/platform/aplite_charger.0/charging 0; f /sys/power/state ""
f /sys/devices/system/yoshime_hall/yoshime_hall0/hall_detect 1; f /sys/devices/platform/mxc_rtc.0/wakeup_enable 0
echo good >$R/run/kos/healthy
for n in kos-usb kos-shutdown; do printf '#!/bin/sh\necho "%s $*" >>/tmp/did\n' $n >$R/usr/sbin/$n; done
printf '#!/bin/sh\necho "kos-wifi $*" >>/tmp/did\n[ "$1" != suspend ] || [ ! -e /tmp/held ] || { exec 9>/run/kos/wifi.lock; flock 9; echo $$ >/tmp/held.pid; exec tail -f /dev/null; }
[ "$1" != suspend ] || [ ! -e /tmp/stuck ] || exec tail -f /dev/null\n' >$R/usr/sbin/kos-wifi
chmod 755 $R/usr/sbin/kos-{usb,shutdown,wifi}
E="PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root KOS_ROOT=/. QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME LC_ALL=en_US.UTF-8"
kosd() { env -i $E KOS_SLEEP_DELAY=2 KOS_READY_DELAY=1 KOS_RETRY_DELAY=1 KOS_WIFI_WAIT=5 chroot $R /usr/sbin/kosd >>$W/kosd.log 2>&1 & KOSD=$!; within 15 test -S $R/run/kosd.sock; }
do_() { env -i $E chroot $R "$@"; }
button() { do_ kosd uevent online /devices/virtual/misc/yoshibutton; }
kosd; button
slept() { grep -q mem $R/sys/power/state; }
want "it sleeps" within 20 slept
want "item 14: the time is written at every sleep" [ "$(($(date +%s) - $(cat $R/data/last-time 2>/dev/null || echo 0)))" -lt 60 ]
button; : >$R/sys/power/state; : >$R/tmp/stuck; button
want "item 9: a wifi job that never ends holds the sleep up only for its time" within 30 slept
kill $KOSD; rm -f $R/tmp/stuck $R/run/kosd.sock; pkill -P $KOSD 2>/dev/null
# the same with a change of the wifi driver under way: kos-wifi holds its lock for that long
: >$R/sys/power/state; : >$R/tmp/held; kosd; button
want "finding 5: the wifi job has the driver in hand" within 30 test -s $R/tmp/held.pid
sleep 15; want "finding 5: no sleep in the middle of that, however long it takes" no slept
rm -f $R/tmp/held; kill $(cat $R/tmp/held.pid)
want "finding 5: when it is done it sleeps" within 60 slept
# and with a change that never ends, against the image's own kos-wifi, its wait for the lock 60 times as short
kill $KOSD; rm -f $R/run/kosd.sock $R/data/sleep-refused $R/run/kos/wifi-resume; : >$W/kosd.log; : >$R/sys/power/state
mv $R/usr/sbin/kos-wifi $W/kos-wifi.standin; cp -a $P/usr/sbin/kos-wifi $R/usr/sbin/
mv $R/usr/bin/timeout $W/timeout.link
printf '#!/bin/sh\n[ "$2" != flock ] || { n=$((($1 + 59) / 60)); shift; set -- $n "$@"; }\nexec busybox timeout "$@"\n' >$R/usr/bin/timeout; chmod 755 $R/usr/bin/timeout
exec 6>$R/run/kos/wifi.lock; flock 6
env -i $E KOS_SLEEP_DELAY=2 KOS_READY_DELAY=1 KOS_RETRY_DELAY=1 KOS_WIFI_WAIT=2 chroot $R /usr/sbin/kosd >>$W/kosd.log 2>&1 6>&- & KOSD=$!; within 15 test -S $R/run/kosd.sock
button; orders() { [ "$(grep -c '^.*wifi suspend' $W/kosd.log)" -ge "$1" ]; }
want "S3: a driver change that hangs for good: kosd's wifi orders go on, each ends in its time" within 40 orders 3
want "S3: each sleep in that time is refused ($(grep -c 'suspend refused' $W/kosd.log) times), none carried out" [ "$(grep -c 'suspend refused' $W/kosd.log)" -ge 2 -a ! -s $R/sys/power/state ]
flock -u 6; exec 6>&-
want "S3: the change ends after all: it sleeps" within 60 slept
want "S3: and wifi was switched off for it" [ -e $R/run/kos/wifi-resume ]
rm -f $R/usr/bin/timeout $R/usr/sbin/kos-wifi $R/run/kos/wifi-resume; mv $W/timeout.link $R/usr/bin/timeout; mv $W/kos-wifi.standin $R/usr/sbin/kos-wifi
kill $KOSD; rm -f $R/run/kosd.sock $R/data/sleep-refused; : >$W/kosd.log
rm $R/sys/power/state; ln -s /dev/full $R/sys/power/state; : >$R/tmp/did
refusals() { grep -c 'suspend refused' $W/kosd.log; }
refused() { [ "$(refusals)" -ge "$1" ]; }
kosd; button; within 60 refused 12; button; sleep 1; n=$(refusals); button; within 60 refused $((n + 12))
want "finding 4: 12 refused sleeps, the button used, 12 more: that is not 20 in a row" no has kos-shutdown $R/tmp/did
echo 1 >$R/sys/devices/platform/aplite_charger.0/connected; do_ kosd uevent add /devices/platform/aplite_charger.0; sleep 2
echo 0 >$R/sys/devices/platform/aplite_charger.0/connected; do_ kosd uevent remove /devices/platform/aplite_charger.0; n=$(refusals); within 90 refused $((n + 12))
want "finding 4: the same with the cable" no has kos-shutdown $R/tmp/did
kill $KOSD; rm -f $R/run/kosd.sock $R/data/sleep-refused; : >$W/kosd.log; : >$R/tmp/did
kosd; button
want "item 9: a sleep refused 20 times in a row: one clean restart" within 90 has 'kos-shutdown reboot' $R/tmp/did
want "item 9: not before the 20th ($(grep -c 'suspend refused' $W/kosd.log) times)" [ "$(grep -c 'suspend refused' $W/kosd.log)" -ge 20 ]
kill $KOSD; rm -f $R/run/kosd.sock; : >$R/tmp/did; kosd; button		# the start after it
want "finding 4: refused again after that restart: the owner is told" within 90 has 'does not go to sleep' $R/run/kos/notice
sleep 25; n=$(refusals); sleep 40; n=$(($(refusals) - n))
want "finding 4: it is tried less and less often ($n times in 40 s)" [ $n -le 4 ]
want "finding 4: and it stays on, no power off and no second restart: $(grep kos-shutdown $R/tmp/did | tr '\n' ' ')" no has kos-shutdown $R/tmp/did
rm -f $R/run/kos/notice
kill $KOSD; rm -f $R/run/kosd.sock $R/sys/power/state; f /sys/power/state ""; : >$R/tmp/did; kosd; button
want "a sleep that works" within 30 slept
want "item 9: makes the next trouble a first one again" [ ! -e $R/data/sleep-refused ]
button

# A deep sleep with power on the cable is ended by the button only (2026-12-25, brand/SLEEP-SCREEN.txt): kosd's refusal is
# what keeps the Kindle in reach. No single reading, wrong or changing, may talk it out of that. Every case also has to end in a
# sleep once the cable is really out, or the battery would pay for it.
CB=$R/sys/devices/platform/aplite_charger.0
kosd6() { kill $KOSD; rm -f $R/run/kosd.sock $R/data/sleep-refused; : >$R/sys/power/state; : >$W/kosd.log; : >$R/tmp/did
	env -i $E ${KE:-} KOS_SLEEP_DELAY=2 KOS_READY_DELAY=$1 KOS_RETRY_DELAY=2 KOS_WIFI_WAIT=5 chroot $R /usr/sbin/kosd >>$W/kosd.log 2>&1 & KOSD=$!; within 15 test -S $R/run/kosd.sock; }
awake_for() { local i=0; while [ $i -lt $1 ]; do slept && return 1; sleep 1; i=$((i + 1)); done; }
kosd6 1; echo 1 >$CB/charging; button
want "P10 the cable is in and its reading says no, but it charges: no sleep" awake_for 14
echo 0 >$CB/charging; want "P10 the cable is out: it sleeps" within 60 slept
kosd6 1; f /sys/class/net/usb0/carrier 1; button
want "P10 the reading says no, but the network over the cable is up: no sleep" awake_for 14
echo 0 >$R/sys/class/net/usb0/carrier; want "P10 the cable is out: it sleeps" within 60 slept
kosd6 1; : >$R/tmp/flap; ( while [ -e $R/tmp/flap ]; do echo 1 >$CB/connected; sleep 0.4; echo 0 >$CB/connected; sleep 1.1; done ) & FLAP=$!
button; want "P10 the reading changes all the time: no sleep" awake_for 25
rm $R/tmp/flap; wait $FLAP; want "P10 it stays at no: it sleeps" within 60 slept
kosd6 8; button; within 20 has 'event readyToSuspend' $W/kosd.log
echo 1 >$CB/connected; do_ kosd uevent add /devices/platform/aplite_charger.0
want "P10 the cable comes in the last seconds before the sleep: no sleep" awake_for 16
echo 0 >$CB/connected; do_ kosd uevent remove /devices/platform/aplite_charger.0; want "P10 the cable is out: it sleeps" within 60 slept
want "P10 none of this was taken for a sleep that fails: no restart" no has kos-shutdown $R/tmp/did
# The network's sign alone (finding S1 of REVIEW-A10): believed for a limited time, and never when the battery is empty.
KE=KOS_NET_ALONE=15; kosd6 1; echo 1 >$R/sys/class/net/usb0/carrier; button
want "P11 S1 the cable is out and the network's sign hangs at yes: no sleep at first" awake_for 10
want "P11 S1 then it is not believed any more: it sleeps" within 60 slept
want "P11 S1 that was no sleep that fails: no restart" no has kos-shutdown $R/tmp/did
button; sleep 1; : >$R/sys/power/state; button
want "P11 S1 the next time it is believed again, for as long" awake_for 10
want "P11 S1 and no longer" within 60 slept
CAP=$R/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity; echo 2% >$CAP
KE=KOS_BATT_EVERY=3; kosd6 1; echo 1 >$CB/connected; do_ kosd uevent add /devices/platform/aplite_charger.0
sleep 14; want "P11 S1 battery at 2 percent with power on the cable: it stays on" no has 'kos-shutdown poweroff' $R/tmp/did
echo 0 >$CB/connected; do_ kosd uevent remove /devices/platform/aplite_charger.0
want "P11 S1 the power is gone, only the network's sign is left: it is switched off" within 200 has 'kos-shutdown poweroff' $R/tmp/did
KE=; echo 0 >$R/sys/class/net/usb0/carrier; echo 87% >$CAP
# The button in the last half second before the sleep, when kosd only looks and does not listen (finding S6). Sent as the
# kernel sends it. /data/last-time is what is written right before.
cat >$W/press.py <<'Y'
import os, socket, sys, time
end = time.time() + 60
while time.time() < end and not os.path.exists(sys.argv[1]): time.sleep(0.002)
s = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, 15); s.bind((0, 0))
p = b'/devices/virtual/misc/yoshibutton'
s.sendto(b'online@' + p + b'\0ACTION=online\0DEVPATH=' + p + b'\0', (0, 1))
Y
state_is() { [ "$(do_ lipc-get-prop com.lab126.powerd state)" = "$1" ]; }
kosd6 1; rm -f $R/data/last-time; python3 $W/press.py $R/data/last-time & PRESS=$!; button; wait $PRESS
want "P11 S6 the button in the last half second before a sleep: no sleep" awake_for 10
want "P11 S6 and the reader is back" state_is active
rm -f $R/data/last-time; button; want "P11 S6 without it, it sleeps" within 40 slept

# A job over the login may hold the Kindle awake for its own length (kos-hold). Every way to a sleep is tried with the
# hold and without it, and without it is how the image comes.
HS=com.lab126.powerd
by_button() { button; }
by_cover() { do_ kosd uevent change "/devices/x HALLSENSOR=closed"; }
by_reader() { do_ lipc-set-prop -i $HS powerButton 1; }		# what the reader does at the end of its own timer and in its menus
by_login() { do_ sh -c 'echo mem >/sys/power/state' 2>$W/order; }
picture() { [ "$(do_ lipc-get-prop $HS state)" = screenSaver ]; }
quiet() { no has 'suspend (timed\|readyToSuspend\|wifi suspend' $W/kosd.log && no has 'kos-wifi suspend' $R/tmp/did && no has kos-shutdown $R/tmp/did; }
on() { do_ kos-hold on ${1:-600} a check >/dev/null 2>&1; }; off() { do_ kos-hold off >/dev/null 2>&1; }
want "hold: there is a command for it" test -x $R/usr/sbin/kos-hold
for cable in 0 1; do
	echo $cable >$CB/connected; w=$([ $cable = 1 ] && echo "on the cable" || echo "on battery")
	for way in button cover reader; do
		on; kosd6 1; by_$way
		want "hold, $w, by the $way: the picture is shown" within 5 picture
		want "hold, $w, by the $way: it does not sleep, wifi and all programs stay" awake_for 12
		want "hold, $w, by the $way: nothing was even begun" quiet
		by_button; want "hold, $w, by the $way: the button brings it back" within 5 no picture
	done
	on; kosd6 1; by_login; want "hold, $w, an order over the login: refused, $(tail -1 $W/order | sed 's/.*: //')" [ -s $W/order -a -z "$(grep mem $R/sys/power/state)" ]
	off
done
echo 0 >$CB/connected
for way in button cover reader login; do
	on; off; kosd6 1; by_$way; want "without the hold, by the $way: it sleeps" within 30 slept
done
off; kosd6 1; by_button; on; want "hold put on while the picture is up: no sleep" awake_for 12
off; want "hold taken off while the picture is up: it sleeps" within 30 slept
kosd6 8; by_button; within 20 has 'event readyToSuspend' $W/kosd.log; on
want "hold put on in the last seconds before a sleep: no sleep" awake_for 14
want "hold: and wifi is switched on again" has 'kos-wifi resume' $R/tmp/did
off; kosd6 1; on 12; want "hold: the command says that it is on" sh -c "env -i $E chroot $R kos-hold status | grep -q '^on: .*a check'"
by_button; want "hold: a job that forgets it: no sleep in its time" awake_for 7
want "hold: then it runs out by itself, and it sleeps" within 40 slept
want "hold: the mark and the cover are gone" sh -c "[ ! -e $R/run/kos/hold ] && ! grep -q '$R/sys/power/state' /proc/mounts"
want "hold: the command says that it is off" sh -c "env -i $E chroot $R kos-hold status | grep -q '^off'"
want "hold: not without a time, and not for a day" sh -c "! env -i $E chroot $R kos-hold on 2>/dev/null && ! env -i $E chroot $R kos-hold on 86400 2>/dev/null && [ ! -e $R/run/kos/hold ]"
# Two jobs at the same time, each with its own mark (S2 of REVIEW-A10, S3 of REVIEW-PROOF6): kos-hold on NAME SECONDS WHY, kos-hold off NAME.
job() { do_ kos-hold "$@" >$W/job 2>&1; }
covered() { grep -q "$R/sys/power/state" /proc/mounts; }
marks() { ls $R/run/kos/hold 2>/dev/null | tr '\n' ' '; }
open_again() { while covered; do umount $R/sys/power/state || umount -l $R/sys/power/state || break; done; }
kosd6 1; job on proof-7 600 a long proof; job on copy-8 600 a short copy; do_ kos-hold status >$W/job
want "P11 S2 two jobs: both are named" [ "$(grep -c '^on: .*a long proof.*proof-7\|^on: .*a short copy.*copy-8' $W/job)" = 2 ]
button; job off copy-8
want "P11 S2 the second job ends: the first still holds it awake" awake_for 12
by_login; want "P11 S2 and an order over the login is still refused" [ -s $W/order -a -z "$(grep mem $R/sys/power/state)" ]
job on copy-9 4 a job that is killed; sleep 12
want "P11 S2 a short hold runs out: its mark goes, the first one's stays: $(marks)" [ "$(marks)" = "proof-7 " ]
want "P11 S2 and still no sleep" sh -c "grep -q '$R/sys/power/state' /proc/mounts && ! grep -q mem $R/sys/power/state"
off; want "P11 S2 an off without a name ends no job that has one" awake_for 8
job off proof-7; want "P11 S2 the last one is gone: it sleeps" within 30 slept
want "P11 S2 and nothing is left" sh -c "[ ! -e $R/run/kos/hold ] && ! grep -q '$R/sys/power/state' /proc/mounts"
kosd6 1; on 600; on 5; button; want "P11 S2 without names, as before: a second one does not shorten the first" awake_for 20
off; want "P11 S2 off, as before: it sleeps" within 30 slept
job on ../x 60; a=$?; job on -x 60; b=$?; job on '' 60; want "P11 S2 a name is letters, digits, dot, line: others are refused" [ $? -ne 0 -a $a -ne 0 -a $b -ne 0 -a ! -e $R/run/kos/hold ]
# A program has the covered switch open when the hold ends (S5 of REVIEW-A10, S4 of REVIEW-PROOF6).
on 600; exec 5<$R/sys/power/state; off
want "P11 S5 a program has the switch open at the end of the hold: the cover goes all the same" no covered
exec 5<&-; open_again
kosd6 1; on 10; exec 5<$R/sys/power/state; button
want "P11 S5 the same when it runs out by itself: it sleeps" within 60 slept
want "P11 S5 and that was not refused before: $(refusals)" [ "$(refusals)" = 0 ]
exec 5<&-; off; open_again
# Two jobs that both forget their hold, the second runs out between the look that cleaned up after the first and the next one (N1 of
# REVIEW-A11). kosd looks every 5 s with the picture up, and every KOS_BATT_EVERY while a book is read.
cleaned() { [ "$(grep -c 'a hold ran out' $W/kosd.log)" -ge 1 ]; }
nothing_held() { [ ! -e $R/run/kos/hold ] && ! covered; }
for left in 1 2 3; do
	kosd6 1; job on proof-7 4; job on copy-8 600; button; within 40 cleaned; job on copy-8 $left
	want "P12 N1 the second forgotten hold runs out $left s after the first was cleaned up: it sleeps" within 60 slept
	want "P12 N1 ($left s) no sleep was refused before: $(refusals)" [ "$(refusals)" = 0 ]
	want "P12 N1 ($left s) neither a mark nor the cover is left: $(marks)" nothing_held
	job off proof-7; job off copy-8; open_again
done
KE=KOS_BATT_EVERY=10; kosd6 1; job on proof-7 4; job on copy-8 600; within 40 cleaned; job on copy-8 3
want "P12 N1 the same while a book is read: neither a mark nor the cover is left: $(marks)" within 40 nothing_held
button; want "P12 N1 and then it sleeps" within 60 slept
want "P12 N1 without a refusal: $(refusals)" [ "$(refusals)" = 0 ]
KE=; job off proof-7; job off copy-8; open_again
# and a hold that cannot be cleaned up does not keep it awake for good
mv $R/usr/sbin/kos-hold $W/kos-hold.real; printf '#!/bin/sh\necho "kos-hold $*" >>/tmp/did\n' >$R/usr/sbin/kos-hold; chmod 755 $R/usr/sbin/kos-hold
mkdir -p $R/run/kos/hold; echo "1 a mark that stays" >$R/run/kos/hold/stuck; kosd6 1; button
want "P12 N1 a mark that nobody can take away: it sleeps all the same" within 90 slept
rm -f $R/run/kos/hold/stuck $R/usr/sbin/kos-hold; rmdir $R/run/kos/hold; mv $W/kos-hold.real $R/usr/sbin/kos-hold
# The light's file as this Kindle answers it, under Amazon's kernel and ours: "FrontLight(Intensity) = 1"
FLF=/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity
kosd6 1; echo "FrontLight(Intensity) = 126" >$R$FLF; button; within 5 picture
want "P12 light: the picture is up, the light is off" [ "$(head -1 $R$FLF)" = 0 ]
button; within 5 no picture
want "P12 light: back in the reader it is as it was, read out of \"FrontLight(Intensity) = 126\": $(head -1 $R$FLF)" [ "$(head -1 $R$FLF)" = 126 ]
light() { do_ lipc-get-prop -i $HS flIntensity; }
echo "FrontLight(Intensity) = 0" >$R$FLF; want "P12 light: \"... = 0\" is off: $(light)" [ "$(light)" = 0 ]
echo "FrontLight(Intensity) = 1" >$R$FLF; want "P12 light: \"... = 1\" is on: $(light)" [ "$(light)" -gt 0 ]
echo 0 >$R$FLF
kosd6 1

cp $R/usr/share/kos/2-kos.lua $R/mnt/us/koreader/patches/; cp /proj/tests/robust.lua $R/mnt/us/koreader/patches/2-zz-robust.lua
cp /proj/services/tests/fakefb.lua $R/tmp/
printf 'return { ["home_dir"]="/mnt/us/documents", ["lastdir"]="/mnt/us/documents", ["start_with"]="filemanager", ["quickstart_shown_version"]=999999999999 }\n' >$R/mnt/us/koreader/settings.reader.lua
echo "The books drive is almost full (test)." >$R/run/kos/notice
env -i $E KO_HOME=/mnt/us/koreader chroot $R sh -c 'cd /opt/koreader && exec ./luajit -e "dofile([[/tmp/fakefb.lua]])" reader.lua' >$W/ko.log 2>&1 & KO=$!
within 120 test -e $R/tmp/ko-done || { bad "KOReader did not get to the end of the test: $(grep -v "^ *\[C\]" $W/ko.log | tail -12)"; }
cat $R/tmp/ko.log 2>/dev/null; grep -q ^FAIL $R/tmp/ko.log 2>/dev/null && fail=1
want "item 10: its button restarts the Kindle" within 10 has 'kos-shutdown reboot' $R/tmp/did
kill $KO; wait $KO 2>/dev/null
rm -f $R/mnt/us/koreader/patches/2-zz-robust.lua $R/tmp/ko-done
timers() {	# timers SLEEP POWEROFF: the real reader with these two of its own timers, in seconds
	kosd6 1
	printf 'return { ["home_dir"]="/mnt/us/documents", ["lastdir"]="/mnt/us/documents", ["start_with"]="filemanager", ["quickstart_shown_version"]=999999999999, ["auto_suspend_timeout_seconds"]=%s, ["autoshutdown_timeout_seconds"]=%s }\n' $1 $2 >$R/mnt/us/koreader/settings.reader.lua
	env -i $E KO_HOME=/mnt/us/koreader chroot $R sh -c 'cd /opt/koreader && exec ./luajit -e "dofile([[/tmp/fakefb.lua]])" reader.lua' >$W/ko.log 2>&1 & KO=$!
}
over() { kill $KO; wait $KO 2>/dev/null; }
on; timers 5 -1; want "hold, the reader's own timer: the picture is shown" within 120 picture
want "hold, the reader's own timer: it does not sleep" awake_for 12; want "hold, the reader's own timer: nothing was even begun" quiet; over
off; timers 5 -1; want "without the hold, the reader's own timer: it sleeps" within 120 slept; over
kill $KOSD 2>/dev/null
fi

if group hold "nothing in the image holds the Kindle awake"; then
prepare hold1; stand_in_reader "$HANG"; start
want "hold: a start, with a login" within 60 login 10.55.0.2 2223
want "hold: no mark, and the kernel's switch is open" sh -c "[ ! -e $R/run/kos/hold ] && ! grep -q ' [^ ]*/sys/power/state ' /proc/$I/mounts"
stop
want "hold: nobody in the image puts it on" [ -z "$(grep -rn 'kos-hold *on\|/run/kos/hold' $P/sbin $P/etc $P/usr/sbin $P/usr/share/kos 2>/dev/null | grep -v '^[^:]*usr/sbin/kos-hold:\|^Binary file .*kosd')" ]
fi

[ $fail -eq 0 ]
