#!/bin/bash
# A pretend Kindle to try put-on-kindle.sh on: swyr's own image under emulation of the Kindle's CPU, with its real power
# service, reader service, reader (KOReader on a pretend screen) and sdcv, a books drive of the real format with as much
# free room as the real one, a copy of the books, history and settings, and pretend files for the charger and the cable.
#   pretend-kindle.sh start      then: KINDLE_SSH=<this folder>/pretend-ssh.sh KINDLE_LOCK=/some/folder put-on-kindle.sh
#   pretend-kindle.sh stop
# PASS=pass7 before it: an older image, a folder in the build's out/
set -eu
HERE=$(cd "$(dirname "$0")" && pwd); . "$HERE/../engine.sh"
[ "$1" != stop ] || { docker rm -f pretend-kindle; exit; }
BK=/Users/owner/kindle-tmp/kindle-control/backup/device-full/koreader
docker run -d --rm --privileged --name pretend-kindle -v /Users/owner/kindle-build/out${PASS:+/$PASS}:/out:ro -v "$HERE/..:/proj:ro" \
	kindle-os-tools tail -f /dev/null >/dev/null
export COPYFILE_DISABLE=1
# only what the test needs, over a pipe, as this engine sees few folders of the Mac
tar --no-xattrs -C "$BK" --exclude ./data --exclude ./ota --exclude ./cache --exclude ./fonts -cf - . | docker exec -i pretend-kindle sh -c 'mkdir -p /in/ko && tar -C /in/ko -xf -'
tar --no-xattrs -C /Users/owner/kindle-tmp/kindle-dict/books --exclude ./books.tar -cf - . | docker exec -i pretend-kindle sh -c 'mkdir -p /in/books && tar -C /in/books -xf -'
tar --no-xattrs -C /Users/owner/kindle-tmp/kindle-dict/old -cf - en-wiktionary | docker exec -i pretend-kindle sh -c 'mkdir -p /in/old && tar -C /in/old -xf -'
docker exec -i pretend-kindle bash -s <<'IN'
set -eu
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
R=/w/r; mkdir -p /img $R; mount -t ext2 -o ro,loop /out/kindle-os.img /img; cp -a /img/. $R/
mkdir -p $R/data/log $R/data/wifi $R/run/kos $R/tmp $R/proc.real $R/proc $R/mnt/us $R/sys/class/net $R/sys/power $R/dev/input $R/old
# the drive: 970 MB free once the files are on it
u=$(du -sk /in | cut -f1); truncate -s $(((u + 1000000) / 1024 + 1))M /w/us; mkfs.vfat -F 32 -s 8 /w/us >/dev/null
mount -t vfat -o loop,iocharset=utf8 /w/us $R/mnt/us 2>/dev/null || mount -t vfat -o loop,utf8 /w/us $R/mnt/us
mkdir -p $R/mnt/us/documents $R/mnt/us/koreader; cp -r /in/books/. $R/mnt/us/documents/; cp -r /in/ko/. $R/mnt/us/koreader/
mkdir -p $R/mnt/us/koreader/data/dict; cp -r /in/old/en-wiktionary $R/mnt/us/koreader/data/dict/
for d in "null 1 3" "zero 1 5" "full 1 7" "random 1 8" "urandom 1 9"; do set -- $d; [ -e $R/dev/$1 ] || mknod -m 666 $R/dev/$1 c $2 $3; done
mkfifo $R/dev/input/event0 $R/dev/input/event1
mount -t proc proc $R/proc.real
for e in $(ls $R/proc.real); do ln -s "/proc.real/$e" "$R/proc/$e" 2>/dev/null || true; done
rm -f $R/proc/cpuinfo; printf 'Hardware\t: Amazon.com MX50 YOSHIME Board\n' >$R/proc/cpuinfo
printf 'B024000000000000' >$R/proc/usid; printf '00A0400000000000' >$R/proc/board_id
f() { mkdir -p "$(dirname "$R$1")"; printf '%s\n' "$2" >"$R$1"; }
f /sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity 0; f /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 87%
f /sys/devices/platform/aplite_charger.0/connected 1; f /sys/devices/platform/aplite_charger.0/charging 1; f /sys/power/state ""
f /sys/devices/system/yoshime_hall/yoshime_hall0/hall_detect 1; f /sys/devices/platform/mxc_rtc.0/wakeup_enable 0; f /sys/class/net/usb0/carrier 1
echo good >$R/run/kos/healthy
# whoever calls for a restart, a power off or wifi is written down in /tmp/did
for n in kos-shutdown kos-wifi; do rm -f $R/usr/sbin/$n; printf '#!/bin/sh\necho "%s $*" >>/tmp/did\n' $n >$R/usr/sbin/$n; chmod 755 $R/usr/sbin/$n; done
cp /proj/services/tests/fakefb.lua $R/tmp/
mv $R/opt/koreader/reader.lua $R/opt/koreader/reader.real.lua
printf '#!/bin/sh\nexec ./luajit -e "dofile([[/tmp/fakefb.lua]])" reader.real.lua "$@"\n' >$R/opt/koreader/reader.lua; chmod 755 $R/opt/koreader/reader.lua
cat >/kin <<'K'
#!/bin/sh
exec nsenter -t "$(cat /w/pid)" -m -r env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root KOS_ROOT=/. QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126 LC_ALL=en_US.UTF-8 /bin/sh -c "cd /; $1"
K
chmod 755 /kin
setsid unshare -m sh -c "mount --make-rprivate /; mount --rbind $R $R; cd $R; pivot_root . old; echo \$\$ >/old/w/pid; exec chroot . /usr/bin/tail -f /dev/null" >/w/ns.log 2>&1 </dev/null &
sleep 2
setsid /kin 'exec /usr/sbin/kosd >>/data/log/kosd.log 2>&1' </dev/null >/dev/null 2>&1 &
setsid /kin 'exec 3<>/dev/input/event0 4<>/dev/input/event1; while :; do sh /etc/sv/reader/run; sleep 1; done >>/data/log/sv.log 2>&1' </dev/null >/dev/null 2>&1 &
sleep 8; cat /w/ns.log
/kin 'lipc-get-prop com.lab126.powerd state; df -k /mnt/us; ls /run/kos; cat /data/log/sv.log; tail -5 /data/log/reader.log'
IN
