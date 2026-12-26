#!/bin/bash
# Runs inside the tools container (see check.sh). Emulating only the programs hides what the
# Kindle's old kernel refuses: the container's own, modern kernel answers. So here a real
# 2.6.31 runs, on the Cortex-A8 board QEMU has, started the way stage A does it: the system in
# RAM, the image and the books on the drive, /data on partition 3. The board has no e-ink
# screen, no wifi and no USB plug; what needs those is left out, everything else is the image.
#   /k      kernel for that board, from the Kindle's kernel source (tests/build-test-kernel.sh)
#   /out    the image
set -u
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
want() { local t="$1"; shift; if "$@"; then ok "$t"; else bad "$t"; fi; }
M=1048576 W=/w; mkdir -p $W/i $W/p3/kindle-os/ssh $W/p3/kindle-os/log $W/p3/kindle-os/wifi; cd $W
[ -s /k/zImage ] || { bad "no test kernel in /k"; exit 1; }

# The image itself, with two changes: init takes this board for the Kindle, and the Kindle's
# drivers, which would touch hardware that is not here, are away.
cp --sparse=always /out/kindle-os.img test.img
mount -t ext3 -o loop test.img i || exit 1
grep -q "'MX50 YOSHIME'" i/sbin/init || bad "init no longer looks for MX50 YOSHIME"
sed -i "s/MX50 YOSHIME/RealView PB-A8/" i/sbin/init
for m in i/lib/modules/*; do find "$m" -type f -delete; echo >"$m/modules.dep"; done
# In their place one that says which kernel it was made for: in the image the one for our kernel, and
# for Amazon's kernel where the boot switch takes the drivers from (not in the image, no modules.dep).
cp /k/kostest-kos.ko i/lib/modules/2.6.31-rt11-kos/kostest.ko; echo kostest.ko: >i/lib/modules/2.6.31-rt11-kos/modules.dep
mkdir p3/stock-modules; cp /k/kostest-lab126.ko p3/stock-modules/kostest.ko
cp i/bin/busybox bb; mkdir ld
for f in ld-linux.so.3 libc.so.6 libpthread.so.0 $(arm-linux-gnueabi-objdump -p bb | awk '/NEEDED/ {print $2}'); do cp -L i/lib/$f ld/; done
cp i/etc/kos-release release
mount --bind /dev i/dev; mount -t tmpfs none i/tmp; QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-kos chroot i dropbearkey -t ed25519 -f /tmp/host >/dev/null 2>&1
cp i/tmp/host p3/kindle-os/ssh/host_ed25519		# the installer brings one along too
umount i/tmp i/dev i

ssh-keygen -q -t ed25519 -N '' -f key; cp key.pub p3/kindle-os/ssh/authorized_keys
echo 1 >p3/kindle-os/tries
# as Amazon's system leaves it
chmod 2775 p3/kindle-os; chmod 2770 p3/kindle-os/ssh; chmod 660 p3/kindle-os/ssh/*
mke2fs -q -F -t ext3 -I 128 -O ^resize_inode,^dir_index -d p3 p3.img 64M

# The card, laid out like the Kindle's: books on partition 4, behind a table of their own.
truncate -s 1G card
printf 'label: dos\nstart=131072,size=358400,type=83\nstart=491520,size=65536,type=83\nstart=557056,size=131072,type=83\nstart=688128,size=786432,type=c\n' | sfdisk -q card
dd if=test.img of=card bs=$M seek=64 conv=notrunc 2>/dev/null		# for the second start
dd if=p3.img of=card bs=$M seek=272 conv=notrunc 2>/dev/null
truncate -s 384M p4; printf 'label: dos\nstart=16,type=c\n' | sfdisk -q p4
mkfs.fat -F 32 --offset 16 p4 $((384 * 1024 - 8)) >/dev/null
# KOReader cannot run without a screen and would soon send the system back to stock. A stand-in,
# put there like an update from its own menu, keeps running. The real one is tried separately.
mkdir app; printf '#!/bin/sh\nexec tail -f /dev/null\n' >app/reader.lua; printf '#!/bin/sh\nexit 0\n' >app/luajit
echo stand-in >app/git-rev; cp release app/.for; echo stand-in >app/sftp-server
mmd -i p4@@8192 ::/kindle-os ::/documents ::/koreader-app; mcopy -i p4@@8192 app/reader.lua app/luajit app/git-rev app/sftp-server app/.for ::/koreader-app/
mcopy -i p4@@8192 test.img ::/kindle-os/kindle-os.img
dd if=p4 of=card bs=$M seek=336 conv=notrunc,sparse 2>/dev/null

# What the boot switch does, in short (install/ tests its own script itself).
mkdir -p r/bin r/lib r/proc r/sys r/dev r/n r/d; cp bb r/bin/busybox; cp ld/* r/lib/
cat >r/init <<'I'
#!/bin/busybox sh
b=/bin/busybox
$b mount -t proc proc /proc; $b mount -t sysfs sysfs /sys; $b mount -t tmpfs tmpfs /dev
$b mknod /dev/console c 5 1; $b mknod /dev/null c 1 3; exec </dev/console >/dev/console 2>&1
echo "test: $($b uname -r), memory $($b head -1 /proc/meminfo)"
for i in 1 2 3 4; do $b mknod /dev/mmcblk0p$i b 179 $i; $b mknod /dev/loop$i b 7 $i; done
$b mknod /dev/loop0 b 7 0; $b mknod /dev/mmcblk0 b 179 0
i=0; while ! $b grep -q mmcblk0p4 /proc/partitions; do $b usleep 200000; i=$((i + 1)); [ $i -lt 100 ] || break; done
if $b grep -q stage=C /proc/cmdline; then	# stage C: partition 1 is the root, nothing else is prepared
	$b mount -t ext3 -o ro,noatime /dev/mmcblk0p1 /n || echo "test: partition 1 did not mount"
	if $b grep -q settings=ram /proc/cmdline; then	# as our kernel's rescue system does when partition 3 does not open
		$b mount -t tmpfs -o mode=755,size=16m tmpfs /n/run; $b mkdir /n/run/rescue; : >/n/run/rescue/settings-in-ram
		$b mount -t tmpfs -o mode=755,size=8m tmpfs /n/data; $b mkdir /n/data/ssh; $b cp /key.pub /n/data/ssh/authorized_keys
	fi
	$b umount /sys; $b umount /dev; echo "test: starting partition 1"; exec $b switch_root /n /sbin/init
fi
$b mount -t ext3 -o rw,noatime /dev/mmcblk0p3 /d || echo "test: no partition 3"
$b mount -t tmpfs -o size=100m,mode=755 tmpfs /n
$b mkdir -p /n/mnt/us /n/run/kos/img
OFF=$(( $($b od -An -tu4 -j454 -N4 /dev/mmcblk0p4) * 512 ))
$b losetup -o $OFF /dev/loop0 /dev/mmcblk0p4 && $b mount -t vfat -o rw,noatime,nodiratime,utf8,shortname=mixed,umask=0 /dev/loop0 /n/mnt/us || echo "test: books did not mount"
$b losetup /dev/loop1 /n/mnt/us/kindle-os/kindle-os.img && $b mount -t ext2 -o ro,noatime /dev/loop1 /n/run/kos/img || echo "test: image did not mount"
for e in /n/run/kos/img/*; do case "${e##*/}" in opt|mnt|run|proc|sys|dev|data|tmp|lost+found) ;; *) $b cp -a $e /n/ || echo "test: copy failed" ;; esac; done
$b mkdir -p /n/opt/koreader /n/proc /n/sys /n/dev /n/data /n/tmp
for e in /n/run/kos/img/opt/*; do [ "${e##*/}" = koreader ] || $b cp -a $e /n/opt/ || echo "test: copy failed"; done
case "$($b uname -r)" in *-lab126) m=/n/lib/modules/$($b uname -r); $b mkdir -p $m; $b mount --bind /d/stock-modules $m || echo "test: stock drivers did not mount" ;; esac
$b mount --bind /n/run/kos/img/opt/koreader /n/opt/koreader; $b mount --bind /d/kindle-os /n/data
$b mount -t proc proc /n/proc; $b mount -t sysfs sysfs /n/sys; $b mount --bind /dev /n/dev
printf 'KOS_STAGE=A\nKOS_USERDEV=/dev/mmcblk0p4\nKOS_USEROFF=%s\nKOS_USERLOOP=/dev/loop/0\nKOS_IMGLOOP=/dev/loop/1\nKOS_IMAGE=kindle-os/kindle-os.img\n' $OFF >/n/run/kos/boot.env
$b free | $b head -2
echo "test: starting the image's init"
exec $b switch_root -c /dev/console /n /sbin/init
I
cp key.pub r/; chmod 755 r/init; (cd r && find . | cpio -o -H newc --quiet) | gzip -1 >initrd

start() {	# start [MORE KERNEL OPTIONS]
	rm -f serial.log; qemu-system-arm -M realview-pb-a8 -m 256 -kernel ${K:-/k/zImage} -initrd initrd -display none -no-reboot -audiodev none,id=n -serial file:serial.log \
		-drive file=card,if=sd,format=raw -nic user,hostfwd=tcp::2223-:2223,hostfwd=tcp::8080-:80 \
		-append "console=ttyAMA0 ip=10.0.2.15::10.0.2.2:255.255.255.0::eth0:off $*" 2>qemu.err &
	Q=$!
}
within() { local n=$1 t=$SECONDS; shift; until "$@" 2>/dev/null; do [ $((SECONDS - t)) -lt "$n" ] && kill -0 $Q 2>/dev/null && ! grep -aq 'Kernel panic' serial.log 2>/dev/null || return 1; sleep 1; done; }
k() { timeout ${KT:-90} ssh -q -i key -p 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10 root@127.0.0.1 "$@"; }
login() { [ "$(k 'id -u')" = 0 ]; }
has() { grep -aq -- "$1" "$2"; }
no() { ! "$@"; }

echo "info  --- a real 2.6.31 kernel starts the image, in RAM as in stage A"
start
want "init runs, and all mounts before it worked" within 240 has 'init: login services started' serial.log
want "nothing the test did before init failed" no has '^test: .*\(not\|failed\|no part\)' serial.log
want "root login with the Mac's key, which Amazon's system left group writable" within 90 login
echo "info  kernel $(k 'uname -r; cat /proc/loadavg' | tr '\n' ' ')"
want "nobody but root can write to the key files any more" k '[ -z "$(find /data /data/ssh /data/ssh/authorized_keys -prune \( -perm -020 -o -perm -002 \))" ]' 
want "the login counts: the start is good and the counter is gone" within 30 k '[ -s /run/kos/healthy ] && [ ! -e /data/tries ]'
want "init got to its end" within 60 has 'init: starting the other services' serial.log
want "this board's cable network has both addresses" within 40 k 'ip addr show dev usb0 | grep -q 192.168.15.244/24 && ip addr show dev usb0 | grep -q 10.55.0.2/24'
want "books, the image and KOReader's folder are mounted" [ "$(k 'grep -c -e " /mnt/us " -e " /run/kos/img " -e " /opt/koreader " /proc/mounts')" = 4 ]
sleep 10
r="$(k 'sv status /etc/service.first/cable /etc/service.first/sshd /etc/service.first/wifi /etc/service.first/probation /etc/service/*')"
want "every service runs: $(echo "$r" | sed -n 's/^run: [^ ]*\/\([a-z]*\): (pid [0-9]*) \([0-9]*s\).*/\1 \2/p' | tr '\n' ' ')" [ "$(echo "$r" | grep -c '^run: .*) [0-9]*[0-9]s')" = 7 ]
want "a host key can be made here too" k 'rm -f /tmp/hk; dropbearkey -t ed25519 -f /tmp/hk >/tmp/hk.log 2>&1 || { cat /tmp/hk.log >&2; false; }'
want "the power service answers" [ "$(k 'lipc-get-prop com.lab126.powerd state')" = active ]
sw() { k "echo $1 >/sys/power/state" 2>&1 | tail -1 | sed 's/.*: //'; }
r="$(sw x)"; want "the kernel's way to a sleep is open: a word it does not know is an $r" [ "$r" = "Invalid argument" ]
k 'kos-hold on 600 a check' >/dev/null; r="$(sw mem)"; want "a job holds it awake: this kernel refuses an order to sleep: $r" [ "$r" = "Read-only file system" ]
k 'kos-hold off' >/dev/null; r="$(sw x)"; want "the job is done: open again: $r" [ "$r" = "Invalid argument" ]
k 'kos-hold on job-1 600 a check; kos-hold on job-2 600 another; kos-hold off job-1' >/dev/null; r="$(sw mem)"; want "P11 S2 one of two jobs is done: still refused: $r" [ "$r" = "Read-only file system" ]
k 'exec 5</sys/power/state; kos-hold off job-2' >/dev/null; r="$(sw x)"; want "P11 S5 the last one is done while a program has the switch open: open again: $r" [ "$r" = "Invalid argument" ]
want "it gets the kernel's device messages" k 'grep -q . /proc/net/netlink && ls -l /proc/$(pidof kosd | cut -d" " -f1)/fd | grep -q socket'
dd if=/dev/urandom of=book.pdf bs=1M count=3 2>/dev/null; printf '%%PDF-1.4\n' | dd of=book.pdf conv=notrunc 2>/dev/null
want "the page for sending books answers" within 20 sh -c 'curl -s http://127.0.0.1:8080/ | grep -q "<h1>swyr</h1>"'
want "and takes a book" [ "$(curl -s -o /dev/null -w '%{http_code}' -T book.pdf http://127.0.0.1:8080/documents/book.pdf)" = 201 ]
want "which arrives whole" [ "$(k 'sha256sum </mnt/us/documents/book.pdf')" = "$(sha256sum <book.pdf)" ]
timeout 60 scp -q -O -i key -P 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null book.pdf root@127.0.0.1:/mnt/us/documents/scp.pdf
want "scp works" [ "$(k 'sha256sum </mnt/us/documents/scp.pdf')" = "$(sha256sum <book.pdf)" ]

# Firmware: a driver built into the test kernel asks for the wifi chip's calibration file by its
# full path, as the wifi driver does. The kernel starts mdev, mdev hands the file over.
want "the image has the folder /lib/firmware" k '[ -d /run/kos/img/lib/firmware ] && [ -d /lib/firmware ]'
CAL=/opt/ar6k/target/AR6003/hw2.1.1/bin/yoshime3/celeste/wfo/AR6003_wfo_calfile.bin
k "cat $CAL" >cal.bin
sum="$(python3 -c 'import sys; s = 0
for b in open("cal.bin", "rb").read(): s = (s * 31 + b) & 0xffffffff
print(s)')"
k "echo $CAL >/sys/module/fwtest/parameters/get"
r="$(k 'dmesg' | sed -n 's/.*fwtest: //p' | tail -1)"
want "a driver gets the calibration file by its full path: $r" [ "$r" = "got $(stat -c %s cal.bin) bytes sum $sum" -a -s cal.bin ]
t=$SECONDS; k 'echo /opt/ar6k/nothing.bin >/sys/module/fwtest/parameters/get'
r="$(k 'dmesg' | sed -n 's/.*fwtest: //p' | tail -1)"
want "and a quick no for a file that does not exist ($r, $((SECONDS - t)) s)" [ "${r%% *}" = refused -a $((SECONDS - t)) -lt 20 ]

# Waking from sleep the wifi driver asks again before the kernel may start programs, so the call of
# mdev is lost. The same here: no program for device messages, only the messages themselves.
r="$(k "echo >/proc/sys/kernel/hotplug; echo $CAL >/sys/module/fwtest/parameters/get; echo /sbin/mdev >/proc/sys/kernel/hotplug; dmesg" | sed -n 's/.*fwtest: //p' | tail -1)"
want "a request whose call of mdev was lost is still served: $r" [ "$r" = "got $(stat -c %s cal.bin) bytes sum $sum" ]
k 'sv -w 5 force-restart /etc/service.first/wifi; kill $(cat /run/kos/uevent.pid)' >/dev/null; sleep 15
want "by one listener, also after the wifi service or the listener ended" [ "$(k 'ps | grep -c "[u]event kos-firmware"')" = 1 ]

# KOReader has an SSH server of its own, with the name of ours. The owner's settings may start it on 2222.
KS='cd /mnt/us/koreader && /run/kos/img/opt/koreader/dropbear -E -R -s -P /tmp/dropbear_koreader.pid'
ours() { k 'sv status /etc/service.first/sshd | sed "s/.*(pid \([0-9]*\)).*/\1/"'; }
before="$(ours)"
k "mkdir -p /mnt/us/koreader/settings/SSH; cd /; $KS -p2222" >ks.log 2>&1
want "KOReader's own SSH server runs beside ours on 2222" k 'netstat -ltn | grep -q ":2222 " && [ -d /proc/$(cat /tmp/dropbear_koreader.pid) ]'
k "$KS -p2223" >>ks.log 2>&1
want "set to our port it does not get it, ours stays (process $before)" [ -n "$before" -a "$(ours)" = "$before" -a "$(k 'netstat -ltnp | grep -c ":2223 .*'"$before"'/"')" -ge 1 ]
k 'killall -9 dropbear'; sleep 2
want "the way KOReader ends its server by force does not end ours" [ "$(ours)" = "$before" ]
want "and it did end KOReader's" no k 'netstat -ltn | grep -q ":2222 "'
want "the login still works" login

# Item 21: wpa_supplicant with a chip that answers it like the Kindle's (tests/koswifi.c), join after
# join, the access point answering faster or slower. A good join must not look like a failed one:
# that is what left the network alone for good on the Kindle.
k 'cat >/tmp/koswifi.ko' </k/koswifi.ko
cat >join.sh <<'J'
insmod /tmp/koswifi.ko || exit 1
printf 'ctrl_interface=/tmp/join\nap_scan=1\nnetwork={\n ssid="swyr-test"\n scan_ssid=1\n key_mgmt=NONE\n}\n' >/tmp/join.conf
P=/sys/module/koswifi/parameters
join() {	# join DELAY REFUSALS LIMIT: one line, "DELAY tenths-of-a-second failed-tries"
	echo $1 >$P/delay; echo $2 >$P/refuse
	wpa_supplicant -D wext -i join0 -c /tmp/join.conf >/tmp/join.log 2>&1 & p=$!
	i=0; until wpa_cli -p /tmp/join -i join0 status 2>/dev/null | grep -q wpa_state=COMPLETED; do
		i=$((i + 1)); [ $i -lt $(($3 * 5)) ] || { i=never; break; }; usleep 200000; done
	echo "$1 $i $(grep -c -e 'driver failed' -e EVENT-DISCONNECTED -e TEMP-DISABLED /tmp/join.log)"
	wpa_cli -p /tmp/join -i join0 terminate >/dev/null; wait $p
}
for n in 1 2 3 4; do for d in 120 400 900 1500 2500; do join $d 0 12; done; done
echo refused; join 120 1 25
J
KT=400 k 'cat >/tmp/join.sh; sh /tmp/join.sh' <join.sh >join.out 2>&1
j="$(sed '/refused/,$d' join.out)"
want "item 21: 20 joins in a row all connect: $(echo "$j" | awk '{ printf "%s ms/%s ", $1, $2 }')" [ "$(echo "$j" | grep -c '^[0-9]* [0-9]* ')" = 20 ]
want "item 21: and none of them is taken for a failed one ($(echo "$j" | awk '{ n += $3 } END { print n + 0 }') times)" [ "$(echo "$j" | grep -c '^[0-9]* [0-9]* 0$')" = 20 ]
r="$(tail -1 join.out)"; want "a join that the access point turns down is tried again: $r" [ -n "$(echo "$r" | grep '^120 [0-9]')" ]

# Review 6, findings 1, 2 and 10: now with that chip as the Kindle's wifi, under the image's own
# scripts, supplicant and wifi service. It dies without a word, the way the real one may.
k 'rmmod koswifi; m=/lib/modules/$(uname -r); cat >$m/ar6003.ko && echo ar6003.ko: >>$m/modules.dep' </k/pretend-ar6003.ko
C=/sys/module/ar6003/parameters
hex() { printf %s "$1" | od -An -v -tx1 | tr -d ' \n'; }
key() { k "kos-wifi save $(hex swyr-lock) $(hex "$1")"; }
joined() { k 'kos-wifi status | grep -q wpa_state=COMPLETED'; }
key 'swyr password 1'
want "finding 10: wifi service, driver, supplicant and a network with a password: joined" within 90 joined
want "finding 10: the access point checked the password" k "[ \$(cat $C/keyed) -ge 1 ] && [ \$(cat $C/badkey) = 0 ]"
key 'swyr password 2'
want "finding 10: with a wrong one it is found out" within 60 k "[ \$(cat $C/badkey) -ge 1 ]"
want "finding 10: and there is no connection" no joined
key 'swyr password 1'
want "finding 10: the right one again" within 90 joined
# A sleep that begins while the wifi service takes the driver out and loads it again.
k "echo 1000 >$C/refuse; echo 1 >$C/drop"
KT=200 k 'i=0; while [ -d /sys/class/net/wlan0 ] && [ $i -lt 700 ]; do i=$((i + 1)); usleep 200000; done; [ $i -lt 700 ] && kos-wifi suspend'
want "finding 2: the driver was loaded afresh, and the sleep's order came in the middle of it" [ $? = 0 ]
sleep 15
want "finding 2: wifi is off for the sleep all the same" no k 'pidof wpa_supplicant'
want "finding 2: and marked to come back after it" k '[ -e /run/kos/wifi-resume ]'
k 'kos-wifi resume'
want "finding 2: after waking it connects again" within 60 joined
# Review 7, S1 and S4: scans of all lengths, by a chip that begins anew when the driver's counter lets a
# request through to it, and by one that does not. S2: one missed answer. Those of 5 and 8 s and the missed answer are seen failing on the pass 7 image.
k 'kill $(cat /run/kos/udhcpc.pid); ip addr add 10.9.8.7/24 dev wlan0'		# else the wifi service starts it afresh in the middle
cat >scans.sh <<'J'
P=/sys/module/ar6003/parameters
for anew in 1 0; do for ms in 1300 3500 5000 8000; do
	echo $anew >$P/anew; echo $ms >$P/scan
	a=$(cut -d' ' -f1 /proc/uptime); n=$(kos-wifi-ask wlan0); r=$?
	echo "$anew $ms $r ${n:-none} $(cut -d' ' -f1 /proc/uptime | awk -v a=$a '{ printf "%.1f", $1 - a }')"
	sleep 9			# until the chip is at rest, also after a scan nobody waited for
done; done
echo 1300 >$P/scan; echo 1 >$P/anew
J
KT=400 k 'cat >/tmp/scans.sh; sh /tmp/scans.sh' <scans.sh >scans.out 2>&1
for anew in 1 0; do for ms in 1300 3500 5000 8000; do
	r="$(grep "^$anew $ms " scans.out)"; set -- $r
	want "S1: a scan of $ms ms, the chip $([ $anew = 1 ] && echo begins anew at || echo ignores) the 5th request: answered after ${5:-?} s" [ "${3:-1}" = 0 -a "${4:-none}" != none ]
done; done
want "S4: the pretend chip counts as the driver does: four requests swallowed, the 5th begins an 8 s scan anew" k sh <<'J'
P=/sys/module/ar6003/parameters; echo 8000 >$P/scan
a=$(cut -d. -f1 /proc/uptime)
for i in 1 2 3 4; do kos-wifi-ask wlan0 1; done >/dev/null
kos-wifi-ask wlan0 20 >/dev/null; r=$?; b=$(($(cut -d. -f1 /proc/uptime) - a)); echo 1300 >$P/scan
[ $r = 0 ] && [ $b -ge 11 ] && [ $b -le 15 ]
J
KT=120 k "echo 1 >$C/mute; { sleep 15; echo 0 >$C/mute; } >/dev/null 2>&1 & kos-wifi down"
want "S2: a chip that says nothing for 15 s and then answers is not taken for dead" k '[ ! -e /run/kos/wifi-failed ]'
want "S2: and its driver is taken out as asked" k "[ ! -d $C ]"
k 'rm -f /run/kos/wifi-failed; kos-wifi up'
want "S2: switched on again it connects" within 60 joined
# Review 8, N2: the end of an earlier scan was lost, the driver swallows the next three requests. Connected
# (then nobody else scans) and not. Seen failing on the pass 8 image. And the other way round: no scan that
# runs, own or begun by somebody else just before, is begun anew.
k 'kill $(cat /run/kos/udhcpc.pid); ip addr add 10.9.8.7/24 dev wlan0'
cat >lost.sh <<'J'
P=/sys/module/ar6003/parameters
up() { cut -d' ' -f1 /proc/uptime; }
line() { a=$1; shift; echo "$* $r ${n:-none} $(up | awk -v a=$a '{ printf "%.1f", $1 - a }')"; sleep 9; }
for state in on off; do
	[ $state = on ] || { kos-wifi disconnect; sleep 3; }
	for ms in 1300 2700; do
		echo $ms >$P/scan; echo 1 >$P/lost; kos-wifi-ask wlan0 1; sleep 4
		b=$(up); n=$(kos-wifi-ask wlan0); r=$?; line $b lost $state $ms
	done
	for ms in 5000 8000 14000; do echo $ms >$P/scan; b=$(up); n=$(kos-wifi-ask wlan0); r=$?; line $b own $state $ms; done
done
echo 8000 >$P/scan; b=$(up); kos-wifi-ask wlan0 1; n=$(kos-wifi-ask wlan0); r=$?; line $b other off 8000
echo 1300 >$P/scan
J
KT=600 k 'cat >/tmp/lost.sh; sh /tmp/lost.sh' <lost.sh >lost.out 2>&1
answered() {	# answered "WHAT STATE MS" SECONDS: in at most so many
	set -- $(grep "^$1 " lost.out) "$2"
	[ $# = 7 ] && [ "$4" = 0 ] && [ "$5" != none ] && awk -v t="$6" -v m="$7" 'BEGIN { exit !(t <= m) }'
}
took() { awk -v w="$1" 'index($0, w " ") == 1 { print $NF; exit }' lost.out; }
for ms in 1300 2700; do
	want "N2: the end of an earlier scan was lost, connected: a scan of $ms ms is answered in a few seconds ($(took "lost on $ms") s)" answered "lost on $ms" 8
	want "N2: the same while not connected, before a restart's time is over ($(took "lost off $ms") s)" answered "lost off $ms" 13
done
for ms in 5000 8000 14000; do for state in on off; do
	want "N2: a scan of $ms ms of its own is not begun anew, connected: $state ($(took "own $state $ms") s)" answered "own $state $ms" $((ms / 1000 + 1))
done; done
want "N2: nor one of 8 s that somebody else had just begun ($(took "other off 8000") s)" answered "other off 8000" 9.5
[ "$(grep -c . lost.out)" = 11 ] || cat lost.out
k "kos-wifi connect $(hex swyr-lock)"; want "N2: connected again" within 60 joined
# The worst case of a restart: another change holds the lock for 3 s more, and the end of a scan was lost.
k 'cat >/tmp/worst.sh; sh /tmp/worst.sh' >worst.out 2>&1 <<'J'
P=/sys/module/ar6003/parameters
echo 2700 >$P/scan; echo 1 >$P/lost; kos-wifi-ask wlan0 1; sleep 4
: >/run/kos/stopping; flock /run/kos/wifi.lock sleep 3 & sleep 1
a=$(cut -d. -f1 /proc/uptime); timeout 20 /etc/rc.d/S50wifi stop; r=$?
echo "code $r after $(($(cut -d. -f1 /proc/uptime) - a)) s"; rm -f /run/kos/stopping
J
r="$(tail -1 worst.out)"
want "N2: at a restart, the lock held for a while and an end lost: in time and with the driver out: $r" k "echo '$r' | grep -q '^code 0 ' && [ ! -d $C ]"
k 'rm -f /run/kos/wifi-failed; kos-wifi up'; want "N2: and on again" within 60 joined
# At a restart it has the 20 s of kos-shutdown.
k "echo 8000 >$C/scan; : >/run/kos/stopping; timeout 20 /etc/rc.d/S50wifi stop; echo \$? >/tmp/s50; rm -f /run/kos/stopping"
r="$(k 'cat /tmp/s50')"; want "S1: at a restart a scan of 8 s fits in the 20 s there: ended by itself (code $r)" [ "$r" = 0 ]
want "S1: the supplicant is off" within 10 k '! pidof wpa_supplicant'
want "S1: with the driver out" k "[ ! -d $C ]"
k 'kos-wifi up'; want "and on again" within 60 joined
# The chip dies: no answer to a join or a scan, nothing in the kernel's log.
k 'kill $(cat /run/kos/udhcpc.pid); ip addr add 10.9.8.7/24 dev wlan0'
want "connected with an address" within 40 k 'grep -q "has an address again" /data/log/wifi.log'
k "echo 1 >$C/mute; echo 1 >$C/drop; ip addr flush dev wlan0"
want "finding 1: the wifi service asks the chip and sees that it is dead" within 150 k '[ -e /run/kos/wifi-failed ]'
sleep 15
want "finding 1: its driver stays loaded" k "[ -d $C ] && ! dmesg | grep -q 'unloaded although'"
k 'kos-wifi down'
want "finding 1: also when wifi is switched off by hand" k "[ -d $C ] && ! dmesg | grep -q 'unloaded although'"
want "finding 1: and the log says what helps" k 'grep -q "wifi needs a restart" /data/log/wifi.log'
[ $fail -eq 0 ] || k 'tail -40 /data/log/wifi.log; dmesg | tail -5'

# What drive mode does with the storage: let everything go, check the drive, mount it all again.
want "the books partition is let go" k 'sv -w 7 force-stop /etc/service/reader; fuser -km /opt/koreader; sleep 1; kos-storage umount && ! grep -q -e " /mnt/us " -e " /run/kos/img " /proc/mounts'
want "nothing uses a journal on the image, then or later" k 'kos-storage mount && grep -q " /run/kos/img ext2 ro," /proc/mounts && kos-storage umount'
want "and checked and mounted again, with KOReader's folder" k 'kos-storage mount check && [ -x /run/kos/img/opt/koreader/luajit ] && [ "$(grep -c " /opt/koreader " /proc/mounts)" = 2 ]'

# The real KOReader, in a folder where /proc has the two files only a Kindle has.
cat >ko.sh <<'K'
R=/tmp/ko; mkdir -p $R; mount --bind / $R; mount -t tmpfs none $R/proc; mkdir $R/proc/real; mount -t proc proc $R/proc/real
for e in $(ls /proc); do ln -s real/$e $R/proc/$e; done; rm $R/proc/cpuinfo
printf 'Hardware\t: Freescale MX50 Yoshime Board\n' >$R/proc/cpuinfo; printf B024000000000000 >$R/proc/usid; printf 00A0400000000000 >$R/proc/board_id
mount --bind /dev $R/dev; mount --bind /data $R/data; mount --bind /mnt/us $R/mnt/us; mount --bind /run/kos/img/opt/koreader $R/opt/koreader
KO_HOME=/tmp/kohome; export KO_HOME; mkdir -p $R$KO_HOME
timeout -s KILL 80 chroot $R /bin/sh -c 'cd /opt/koreader && ./luajit -e "io.write(jit.version, [[\n]])" && ./reader.lua' 2>&1
K
k 'cat >/tmp/ko.sh; sh /tmp/ko.sh' <ko.sh >ko.log 2>&1
want "KOReader's own interpreter runs: $(grep -m1 LuaJIT ko.log)" has LuaJIT ko.log
want "KOReader starts and gets as far as opening the screen" has 'cannot open framebuffer' ko.log
[ $fail -eq 0 ] || tail -30 ko.log

k 'dmesg' | grep -v 'mounting ext3 filesystem as ext2' >dmesg; k 'cat /data/log/*.log /run/kos/log/*' >logs 2>&1
w="$(grep -iE 'ext[23]-fs (error|warning)|ext3: |no journal|unrecognized mount|buffer i/o error|oops|bug:|fat: |segfault|unhandled fault|undefined instruction|invalid argument' dmesg | sort | uniq -c | head -5)"
want "the kernel has nothing to complain about${w:+: $w}" [ -z "$w" ]
w="$(grep -aihE 'function not implemented|invalid argument|bad system call|not supported' logs ko.log serial.log | grep -v /mnt/wfm | sort | uniq -c | head -5)"
want "and no program met anything the kernel does not have${w:+: $w}" [ -z "$w" ]
if [ -n "${PROBE:-}" ]; then . "$PROBE"; fi

k 'for m in opt/koreader mnt/us data dev proc/real proc; do umount /tmp/ko/$m; done; umount /tmp/ko; rm -f /data/log/shutdown.log; kos-shutdown reboot'
want "a clean restart is carried out" within 120 has 'Restarting system' serial.log
kill $Q 2>/dev/null; wait $Q 2>/dev/null
clean() {
	dd if=card of=p4.after bs=$M skip=336 2>/dev/null; dd if=p4.after of=fat.after bs=8192 skip=1 2>/dev/null
	fsck.fat -n fat.after >fsck.log 2>&1 && ! grep -qi dirty fsck.log
}
want "it leaves the books drive clean" clean
[ $fail -eq 0 ] || { tail -50 serial.log; cat fsck.log; }

echo "info  --- the same kernel with the image as its system partition, as in stage C"
start stage=C
want "init runs" within 240 has 'init: login services started' serial.log
want "root login with the Mac's key" within 90 login
want "init got to its end" within 60 has 'init: starting the other services' serial.log
want "the system partition is mounted read only" k 'grep -q "^/dev/root / ext3 ro\|^/dev/mmcblk0p1 / ext3 ro" /proc/mounts && ! touch /usr/x 2>/dev/null'
r="$(k dmesg | sed -n 's/.*watchdog feeding: //p' | tr '\n' ' ')"
want "watchdog: init limits its feeding, the service probation lifts that (kernel/RESCUE.txt): $r" [ "$r" = "300 always " ]
want "settings are on partition 3, books on partition 4" k 'grep -q "^/dev/mmcblk0p3 /data ext3 rw" /proc/mounts && [ "$(sha256sum </mnt/us/documents/book.pdf)" = "'"$(sha256sum <book.pdf)"'" ]'
sleep 10
r="$(k 'sv status /etc/service.first/cable /etc/service.first/sshd /etc/service.first/wifi /etc/service.first/probation /etc/service/*')"
want "every service runs" [ "$(echo "$r" | grep -c '^run: .*) [0-9]*[0-9]s')" = 7 ]
want "the power service answers" [ "$(k 'lipc-get-prop com.lab126.powerd state')" = active ]
want "the page for sending books answers" within 20 sh -c 'curl -s http://127.0.0.1:8080/ | grep -q "<h1>swyr</h1>"'
made() { k 'modprobe kostest 2>&1; dmesg' | sed -n 's/.*kostest: driver made for //p' | tail -1; }
r="$(made)"; want "item 17: our kernel gets the drivers made for it, from the image: $r" [ "$r" = 2.6.31-rt11-kos ]
want "item 1: a good start: the counter has not run out its time yet" k 'echo 1 >/data/tries; [ -s /run/kos/healthy ]'
k 'rm -f /data/log/shutdown.log; kos-shutdown reboot'
want "a clean restart is carried out" within 120 has 'Restarting system' serial.log
kill $Q 2>/dev/null; wait $Q 2>/dev/null
want "it leaves the books drive clean" clean
[ $fail -eq 0 ] || { echo "$r"; tail -50 serial.log; cat fsck.log; }

p3() { dd if=card bs=$M skip=272 count=64 2>/dev/null; }
p3 >p3.after; want "item 1: the clean restart of a good start deleted the counter" [ -z "$(debugfs -R 'cat /kindle-os/tries' p3.after 2>/dev/null)" ]
before="$(p3 | sha256sum)"
echo "info  --- the same, after the rescue system could not open partition 3: settings in RAM"
start stage=C settings=ram
want "init runs" within 240 has 'init: login services started' serial.log
want "root login with the Mac's key" within 120 login
want "init got to its end" within 60 has 'init: starting the other services' serial.log
want "item 1: /data stays the one in RAM, partition 3 is not mounted" k 'grep -q "^tmpfs /data tmpfs" /proc/mounts && ! grep -q mmcblk0p3 /proc/mounts'
want "item 1: the screen is told that settings are not kept" k 'grep -q "not kept" /run/kos/notice'
want "item 1: no counter and no trust-boot there, and the start is good all the same" k '[ -s /run/kos/healthy ] && [ ! -e /data/tries ] && [ ! -e /data/trust-boot ]'
k 'kos-shutdown reboot'
want "a clean restart is carried out" within 120 has 'Restarting system' serial.log
kill $Q 2>/dev/null; wait $Q 2>/dev/null
want "item 1: partition 3 was not touched" [ "$(p3 | sha256sum)" = "$before" ]
[ $fail -eq 0 ] || tail -50 serial.log

echo "info  --- a kernel with the name of Amazon's, in RAM as in stage A"
K=/k/zImage-lab126 start
want "init runs" within 240 has 'init: login services started' serial.log
want "root login with the Mac's key" within 90 login
r="$(k 'uname -r')"; want "it is that kernel: $r" [ "$r" = 2.6.31-rt11-lab126 ]
r="$(made)"; want "item 17: it gets the drivers made for it, from Amazon's system: $r" [ "$r" = 2.6.31-rt11-lab126 ]
k 'rmmod kostest'; want "item 17: and refuses those of our kernel" no k 'insmod /run/kos/img/lib/modules/2.6.31-rt11-kos/kostest.ko 2>/dev/null'
kill $Q 2>/dev/null; wait $Q 2>/dev/null
[ $fail -eq 0 ] || tail -50 serial.log
[ $fail -eq 0 ]
