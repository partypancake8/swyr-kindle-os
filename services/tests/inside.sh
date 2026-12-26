#!/bin/bash
# Runs in the kindle-os-tools container, see run.sh.
set -u
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
R=/r fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: got '$2', expected '$3'"; fi; }
in_() { env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root KOS_ROOT=/. QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME LC_ALL=en_US.UTF-8 "$@"; }
bg()  { exec env -i PATH=/stubs:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root KOS_ROOT=/. QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME LC_ALL=en_US.UTF-8 "$@"; }	# only with &: $! is then the program itself
c()   { in_ chroot $R "$@"; }
within() { local n=$1 i=0; shift; until "$@" >/dev/null 2>&1; do i=$((i + 1)); [ $i -lt $((n * 5)) ] || return 1; sleep 0.2; done; }

mkdir -p $R; mount -t tmpfs tmpfs $R
tar -xzf /core.tar.gz -C $R
cp -a /proj/services/overlay/. $R/; cp -a /svc/. $R/
K=$R/usr/share/kos/koreader; mkdir -p $K; cp -a /proj/services/koreader/. $K/
mkdir -p $R/opt/koreader; cp -a /ko/. $R/opt/koreader/
if c kos-adapt /opt/koreader >/log/adapt.log 2>&1; then ok "kos-adapt fits a stock KOReader (the same step runs for its updates)"; else bad "kos-adapt: $(tail -2 /log/adapt.log)"; fi
if [ -e $R/opt/koreader/common/libopenlipclua.so ] || [ ! -f $R/opt/koreader/common/liblipclua.lua ]; then bad "Amazon bindings not replaced"; fi

# Pretend kernel files
mkdir -p $R/{stubs,data/log,data/wifi,run/kos,tmp,proc.real,proc,mnt/us/documents/Fiction,mnt/us/documents/Papers,mnt/us/koreader/patches,sys/class/net,sys/power}
mount -t proc proc $R/proc.real
for e in $(ls $R/proc.real); do ln -s "/proc.real/$e" "$R/proc/$e" 2>/dev/null; done
rm -f $R/proc/cpuinfo; printf 'Hardware\t: Amazon.com MX50 YOSHIME Board\n' >$R/proc/cpuinfo
printf 'B024000000000000' >$R/proc/usid; printf '00A0400000000000' >$R/proc/board_id
for d in "null 1 3" "zero 1 5" "random 1 8" "urandom 1 9"; do set -- $d; [ -e $R/dev/$1 ] || mknod -m 666 $R/dev/$1 c $2 $3; done; mkdir -p $R/dev/input; mkfifo $R/dev/input/event0 $R/dev/input/event1
exec 7<>$R/dev/input/event0 8<>$R/dev/input/event1	# held open, so reading them just waits
f() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >"$1"; }
FL=$R/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity
CH=$R/sys/devices/platform/aplite_charger.0
f $FL 0; f $R/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity 87%
f $CH/connected 0; f $CH/charging 0; f $R/sys/power/state ""; f $R/sys/devices/system/yoshime_hall/yoshime_hall0/hall_detect 1
f $R/sys/devices/platform/mxc_rtc.0/wakeup_enable 0; f $R/etc/TZ UTC
cp /proj/services/tests/stubs.sh $R/stubs/modprobe; chmod 755 $R/stubs/modprobe
for n in wpa_supplicant wpa_cli kos-wifi-ask udhcpc ntpd hwclock; do ln -s modprobe $R/stubs/$n; done
for n in kos-usb kos-shutdown; do
	printf '#!/bin/sh\necho "%s $*" >>/tmp/stubs.log\n[ "$*" != mode ] || echo network\n' $n >$R/usr/sbin/$n; chmod 755 $R/usr/sbin/$n
done
ip link add wlan0 type dummy || bad "no pretend wlan0"

miss=; for p in awk cat chmod cp cut date df grep hwclock iptables killall mkdir mount mv nice ntpd pidof ping pkill renice rm sed sleep stat stty sync tail tee touch uname usleep xargs env ifconfig; do
	c sh -c "command -v $p" >/dev/null || miss="$miss $p"; done
is "every system command KOReader runs is in the core" "$miss" ""

# kosd
start_kosd() { bg KOS_SLEEP_DELAY=2 KOS_READY_DELAY=1 chroot $R /usr/sbin/kosd >>/log/kosd.log 2>&1 & KOSD=$!; }
: >/log/kosd.log; start_kosd
within 10 test -S $R/run/kosd.sock || bad "kosd did not start"
get() { c lipc-get-prop "$@"; }
is "power state" "$(get com.lab126.powerd state)" active
is "battery" "$(get -i com.lab126.powerd battLevel)" 87
is "no advertising module" "$(get com.lab126.blanket load)" screensaver
c lipc-set-prop -i com.lab126.powerd flIntensity 24; is "front light curve, top" "$(cat $FL)" 255
c lipc-set-prop -i com.lab126.powerd flIntensity 10; is "front light curve, middle" "$(head -1 $FL)" 13
if get nothing here >/dev/null 2>&1; then bad "unknown property accepted"; else ok "unknown property is refused"; fi
c lipc-wait-event -m -s 0 com.lab126.powerd goingToScreenSaver,outOfScreenSaver,readyToSuspend,wakeupFromSuspend,charging,notCharging >/log/events 2>&1 &
sleep 1
ue() { c kosd uevent "$1" "$2"; }
button() { ue online /devices/virtual/misc/yoshibutton; }
light() { sed -n 1p $FL; }

# On probation the sleep screen shows but the Kindle stays reachable
button; sleep 6
is "does not sleep while the start is on probation" "$(get com.lab126.powerd state) $(tr -d '\n' <$R/sys/power/state)" "screenSaver "
button; is "button wakes it" "$(get com.lab126.powerd state)" active
is "front light comes back" "$(light)" 13
echo test >$R/run/kos/healthy
ue change "/devices/platform/yoshime_hall HALLSENSOR=closed"
if within 20 grep -q mem $R/sys/power/state; then ok "cover closed: sleeps (suspend to RAM requested)"; else bad "never suspended"; fi
ue change "/devices/platform/yoshime_hall HALLSENSOR=opened"
is "cover opened: awake" "$(get com.lab126.powerd state)" active
echo 1 >$CH/connected; ue add /devices/platform/aplite_charger.0; sleep 2
echo 0 >$CH/connected; ue remove /devices/platform/aplite_charger.0; sleep 2
is "events in order" "$(sed 's/ *$//' /log/events | tr '\n' ',')" \
	"goingToScreenSaver 2,outOfScreenSaver 1,goingToScreenSaver 4,readyToSuspend 1,wakeupFromSuspend 0,outOfScreenSaver 6,charging,notCharging,"

# Wi-Fi without KOReader, from the saved list
hexn=686f6d65; echo "$hexn 7365637265743132" >$R/data/wifi/networks
address() { ip -4 addr show dev wlan0 | grep -q 10.9.8.7; }
c kos-wifi up >/log/wifi.log 2>&1
if within 15 address; then ok "wifi comes up from the saved list with no KOReader"; else bad "wifi: $(tail -3 /log/wifi.log)"; fi
if grep -q 'psk="secret12"' $R/run/kos/wpa_supplicant.conf; then ok "saved password reaches wpa_supplicant"; else bad "wpa_supplicant.conf"; fi
is "wifi settings file is private" "$(stat -c %a $R/run/kos/wpa_supplicant.conf)" 600
c kos-wifi down & a=$!; c kos-wifi up & b=$!; c kos-wifi down & d=$!; wait $a $b $d
c kos-wifi up >>/log/wifi.log 2>&1; is "changes at the same moment do not trip over each other" "$(c kos-wifi status | grep -c COMPLETED)" 1
sleep 1
c kos-wifi forget $hexn; is "forget" "$(c kos-wifi saved)" ""
c kos-wifi down; if [ -d $R/sys/class/net/wlan0 ]; then bad "driver still loaded"; else ok "off unloads the driver"; fi

# Time zone
c kos-time zone Europe/Berlin
is "time zone" "$(cat $R/etc/TZ) $(cat $R/data/tz) $(in_ TZ=Europe/Berlin chroot $R date -d @1798000000 +%H:%M)" "Europe/Berlin Europe/Berlin 05:26"
if c kos-time zone ../../etc/passwd 2>/dev/null; then bad "accepts a wrong zone"; else ok "wrong zone is refused"; fi

# Upload page
bg KOS_PORT=8099 chroot $R /usr/sbin/kos-upload >/log/upload.log 2>&1 & UP=$!
U=http://127.0.0.1:8099; within 10 curl -s -o /dev/null $U/
curl -s $U/ >/log/page.html
if grep -q '<option>Fiction</option><option>Papers</option>' /log/page.html && grep -q '<h1>swyr</h1>' /log/page.html; then ok "upload page lists the folders"; else bad "upload page"; fi
is "upload page is black on white only" "$(grep -oE '#[0-9a-f]{3,6}\b|gr[ae]y|opacity' /log/page.html | sort -u | tr '\n' ' ')" "#000 #fff "
head -c 9000000 /dev/urandom >/tmp/b.pdf
put() { curl -s --path-as-is -o /tmp/ans -w '%{http_code}' -T "$1" "$U/documents/$2"; }
is "stores a book" "$(put /tmp/b.pdf "Papers/My%20B%C3%BCok%3A1.pdf") $(cat /tmp/ans)" "201 My Büok_1.pdf"
if cmp -s /tmp/b.pdf "$R/mnt/us/documents/Papers/My Büok_1.pdf"; then ok "the stored book is byte for byte the same"; else bad "stored book differs"; fi
is "same name again gets a number" "$(put /tmp/b.pdf "Papers/My%20B%C3%BCok%3A1.pdf") $(cat /tmp/ans)" "201 My Büok_1 (2).pdf"
echo small >/tmp/s
is "other file types are refused" "$(put /tmp/s Papers/x.sh)" 415
is "paths outside the folders are refused" "$(put /tmp/s "..%2f..%2fx.pdf") $(put /tmp/s "%2e%2e/x.pdf") $(put /tmp/s Nowhere/x.pdf)" "400 400 404"
: >$R/run/kos/usb-host; is "refused while a computer has the drive" "$(put /tmp/s Papers/y.pdf)" 503; rm -f $R/run/kos/usb-host
is "nothing left over" "$(find $R/mnt/us/documents -name '.upload*' | wc -l | tr -d ' ')" 0
kill $UP

# The real KOReader, with a pretend screen
cp /proj/services/overlay/usr/share/kos/2-kos.lua /proj/services/tests/2-zz-test.lua $R/mnt/us/koreader/patches/
cp /proj/services/tests/fakefb.lua $R/tmp/
printf 'return { ["home_dir"]="/mnt/us/documents", ["lastdir"]="/mnt/us/documents", ["start_with"]="filemanager", ["quickstart_shown_version"]=999999999999, ["screensaver_type"]="message" }\n' >$R/mnt/us/koreader/settings.reader.lua
bg KO_HOME=/mnt/us/koreader TZ=Europe/Berlin chroot $R sh -c 'cd /opt/koreader && exec ./luajit -e "dofile([[/tmp/fakefb.lua]])" reader.lua' >/log/reader.log 2>&1 & KO=$!
gone() { ! kill -0 $KO; }
if within 240 test -e $R/tmp/ko-ready; then
	: >$R/sys/power/state; button
	within 20 grep -q mem $R/sys/power/state; button
	within 60 test -e $R/tmp/ko-cycle || bad "KOReader did not follow the button"
	kill $KOSD; sleep 1; start_kosd; sleep 2		# KOReader must still hear a restarted kosd
	c lipc-set-prop kos request usb
	if within 20 gone; then ok "after a restart of kosd, KOReader still closes by itself when the drive goes to a computer"; else bad "KOReader did not close"; kill $KO; fi
else bad "KOReader did not get to its file list: $(tail -5 /log/reader.log)"; kill $KO 2>/dev/null; fi
cat $R/tmp/ko.log 2>/dev/null; if grep -q ^FAIL $R/tmp/ko.log 2>/dev/null; then fail=1; fi
E='error loading|patch.*(fail|error)|error when|traceback'
# finding S4 of REVIEW-A10: the log goes to the books drive and to the Mac
is "P11 S4 the lines about networks are in the reader's log" "$(grep -c 'stale DHCP lease\|the test names .*then goes on' /log/reader.log)" 2
is "P11 S4 but no name and no key" "$(cat /log/reader.log /log/kosd.log | grep -c 'Home "5" net\|caf\|pass word\|wrongwrong')" 0
if grep -qiE "$E" /log/reader.log; then bad "KOReader log: $(grep -iE "$E" /log/reader.log | head -3)"; fi

c lipc-set-prop com.lab126.powerd flIntensity 5
kill $KOSD; sleep 1; is "light level is kept for the next start" "$(cat $R/data/fl_level 2>/dev/null)" "5 6"
cp $R/tmp/stubs.log /log/stubs.log
exit $fail
