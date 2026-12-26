#!/bin/bash
# Runs inside the tools container (see check.sh). Proves the start order, the login, the
# health mark and the way back to stock, by starting the built system several times under
# emulation, each time with something else broken. Written before the build it checks.
#   the "Mac" is a network namespace at the other end of the cable interface
#   the USB, wifi and screen drivers are stand-ins that note what they were asked to do;
#   everything else is what is in the image
set -u
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
want() { local t="$1"; shift; if "$@"; then ok "$t"; else bad "$t"; fi; }	# want TEXT COMMAND...
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126 MTOOLS_SKIP_CHECK=1
W=/w; mkdir -p $W/pristine /run/netns
tar -C $W/pristine -xzf /out/kindle-os-core.tar.gz
P=$W/pristine

# --- what the files say ------------------------------------------------------
echo "info  --- start order, read from the files"
first="$(ls $P/etc/service.first | tr '\n' ' ')"
want "login services have a supervisor of their own: $first" [ "$first" = "cable probation sshd wifi " ]
want "KOReader is not among them and is supervised separately" [ -e $P/etc/service/reader/run ]
for s in sshd cable wifi probation; do [ ! -e $P/etc/service/$s ] || bad "$s is also in /etc/service"; done
line() { grep -n "$1" $P/sbin/init | head -1 | cut -d: -f1; }
a=$(line 'runsvdir /etc/service.first'); b=$(line 'run_rc /etc/rc.d/S0'); c=$(line 'kos-storage mount'); d=$(line 'exec runsvdir /etc/service$')
want "init starts them (line $a) before the screen ($b), the books ($c) and the rest with KOReader ($d)" [ "$a" -lt "$b" -a "$b" -lt "$c" -a "$c" -lt "$d" ]
want "the wait for a login is 600 seconds in the image" grep -qx 'LOGIN_WINDOW=600' $P/etc/kos/probation.conf
w="$(grep -rlE '>[^&|]*/healthy|rm [^|]*(/data/tries|\$TRIES)|>[^&|]*/data/tries' $P/sbin/init $P/usr/sbin $P/etc $P/usr/share/kos $P/usr/bin 2>/dev/null | sed "s#$P##" | tr '\n' ' ')"
want "only one program writes the health mark or clears the counter: $w" [ "$w" = "/usr/sbin/kos-health " ]
w="$(grep -rl 'kos-health login' $P/sbin/init $P/usr/sbin $P/etc 2>/dev/null | sed "s#$P##" | tr '\n' ' ')"
want "and only a completed ssh session asks it to: $w" [ "$w" = "/usr/sbin/kos-session " ]
want "sshd sends every session through it" grep -q -- '-c /usr/sbin/kos-session' $P/etc/sv/sshd/run

# The boot switch and the installer, against the names and times in this image.
ST=/proj/install/device/stage.sh; IA=/proj/install/install-a.sh
want "the boot switch mounts /var/local/kindle-os as /data, and counts in tries there" [ "$(grep -cx 'D=/var/local/kindle-os' $ST)" = 1 -a "$(grep -c -e 'mount --bind $D $R/data' -e 'mv -f $D/tries.new $D/tries' $ST)" = 2 ]
want "it ends its own limit at the same health mark" grep -q '\[ -e /run/kos/healthy \] && exit 0' $ST
w="$(sed -n 's/^WAIT=\([0-9]*\).*/\1/p' $ST)"
want "that limit ($w s) is longer than the wait for a login" [ "$w" -gt 600 ]
u=; for v in $(grep -rhoE 'KOS_(STAGE|USERDEV|USEROFF|USERLOOP|IMGLOOP|IMAGE)' $P/sbin/init $P/usr/sbin/kos-* | sort -u); do grep -q "^$v=" $ST || u="$u $v"; done
want "it passes on every value our scripts read$u" [ -z "$u" ]
want "the installer writes trust-boot in the same folder" grep -q '>$B/trust-boot' $IA

# --- a pretend Kindle --------------------------------------------------------
ssh-keygen -q -t ed25519 -N '' -f $W/key
truncate -s 260M $W/p4.base; printf '16,,c\n' | sfdisk -q $W/p4.base
OFF=$(( $(od -An -tu4 -j454 -N4 $W/p4.base) * 512 ))
mkfs.vfat -F 32 --offset $((OFF / 512)) $W/p4.base $(( (260 * 1024 * 1024 - OFF) / 1024 )) >/dev/null
mmd -i $W/p4.base@@$OFF ::/kindle-os ::/documents
mcopy -i $W/p4.base@@$OFF /out/kindle-os.img ::/kindle-os/kindle-os.img
ip netns add mac
ip link add usbx type veth peer name mac0
ip link set mac0 netns mac
ip netns exec mac ip addr add 10.55.0.1/24 dev mac0
ip netns exec mac ip addr add 192.168.15.201/24 dev mac0
ip netns exec mac ip link set mac0 up
ip link add wlan0 type dummy || bad "no pretend wifi interface"
macssh() {	# macssh ADDRESS PORT COMMAND...
	local h=$1 p=$2; shift 2
	timeout 40 ip netns exec mac ssh -q -i $W/key -p "$p" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=5 root@"$h" "$@"
}

prepare() {	# prepare NAME: a fresh system in $R, not started yet
	N=$1; R=$W/$N; mkdir -p $R
	cp -a $P/. $R/
	mkdir -p $R/data/ssh $R/data/log $R/data/wifi $R/run/kos/img $R/opt/koreader $R/proc $R/sys $R/dev
	cp $W/key.pub $R/data/ssh/authorized_keys; chmod 600 $R/data/ssh/authorized_keys
	echo 1 >$R/data/tries		# as the boot switch leaves it on a first try
	cp --sparse=always $W/p4.base $W/$N.p4
	P4=$(losetup -f --show $W/$N.p4)
	UL=120 IL=121		# made below, far from the ones other containers take
	for l in $UL $IL; do
		python3 -c "import fcntl; fcntl.ioctl(open('/dev/loop-control', 'r+'), 0x4C80, $l)" 2>/dev/null
		[ -b /dev/loop$l ] || mknod /dev/loop$l b 7 $l
		losetup -d /dev/loop$l 2>/dev/null
	done
	printf 'KOS_STAGE=A\nKOS_USERDEV=%s\nKOS_USEROFF=%s\nKOS_USERLOOP=/dev/loop/%s\nKOS_IMGLOOP=/dev/loop/%s\nKOS_IMAGE=kindle-os/kindle-os.img\n' \
		"$P4" "$OFF" "$UL" "$IL" >$R/run/kos/boot.env
	# Stand-ins for the drivers. The network driver makes the cable interface appear and vanish.
	rm -f $R/sbin/modprobe $R/usr/sbin/modprobe $R/bin/modprobe
	cat >$R/sbin/modprobe <<-'X'
	#!/bin/sh
	echo "$*" >>/run/kos/modprobe.log
	case "$*" in
	"-r g_ether") : >/run/kos/net-off ;;
	g_ether*) : >/run/kos/net-on ;;
	esac
	while [ -e /run/kos/net-off ] || [ -e /run/kos/net-on ]; do usleep 100000; done
	X
	rm -f $R/usr/sbin/wpa_supplicant $R/usr/sbin/wpa_cli
	cat >$R/usr/sbin/wpa_supplicant <<-'X'
	#!/bin/sh
	while [ $# -gt 0 ]; do case "$1" in -c) cp "$2" /run/kos/wpa-started ;; esac; shift; done
	X
	cat >$R/usr/sbin/wpa_cli <<-'X'
	#!/bin/sh
	[ -e /run/kos/wpa-started ] || exit 1
	case "$*" in *ping) echo PONG ;; *status) echo wpa_state=SCANNING ;; *terminate) rm -f /run/kos/wpa-started ;; *) echo OK ;; esac
	X
	chmod 755 $R/sbin/modprobe $R/usr/sbin/wpa_supplicant $R/usr/sbin/wpa_cli
}
# The emulator cannot rename an interface, so this does it for the pretend network driver.
driver() {
	while :; do
		if [ -e $R/run/kos/net-on ]; then ip link set usbx name usb0 2>/dev/null; rm -f $R/run/kos/net-on; fi
		if [ -e $R/run/kos/net-off ]; then ip addr flush dev usb0; ip link set usb0 down; ip link set usb0 name usbx; rm -f $R/run/kos/net-off; fi
		sleep 0.1
	done
}
start() {
	driver & DRV=$!
	unshare -m -p -f --kill-child sh -c "mount --rbind /dev $R/dev; mount -t proc proc $R/proc; mount -t sysfs sysfs $R/sys
		exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot $R /sbin/init" >$R/run/kos/init.log 2>&1 &
	U=$!
	until I=$(pgrep -P $U); do sleep 0.2; done
	T0=$SECONDS
}
stop() {
	kill -9 "$I" $DRV 2>/dev/null; wait $U $DRV 2>/dev/null
	ip link show usb0 >/dev/null 2>&1 && { ip addr flush dev usb0; ip link set usb0 down; ip link set usb0 name usbx; }
	ip addr flush dev wlan0; ip link set wlan0 down
	for l in $IL $UL; do losetup -d /dev/loop$l 2>/dev/null; done
	losetup -d "$P4"
}
in_it() { nsenter -t "$I" -m -p env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot $R "$@"; }
within() {	# within SECONDS COMMAND...: true as soon as the command is
	local n=$1 t=$SECONDS; shift
	until "$@" 2>/dev/null; do [ $((SECONDS - t)) -lt "$n" ] || return 1; sleep 1; done
}
has() { grep -q -- "$1" "$2"; }
no() { ! "$@"; }
tries() { [ "$(cat $R/data/tries 2>/dev/null)" = "$1" ]; }
mounted() { grep -q " /$1 " /proc/$I/mounts; }	# as the system itself sees it
login() { [ "$(macssh "$1" "$2" 'id -u' 2>/dev/null)" = 0 ]; }
both() { ip addr show dev usb0 | grep -q 'inet 192.168.15.244/24' && ip addr show dev usb0 | grep -q 'inet 10.55.0.2/24'; }
why() { echo "      $N: init: $(tail -3 $R/run/kos/init.log | tr '\n' '|') boot.log: $(tail -3 $R/data/log/boot.log 2>/dev/null | tr '\n' '|')"; }
stand_in_reader() {	# $1 = what KOReader does, as an installed update, which the image mounts over its own
	mkdir -p $W/app; printf '#!/bin/sh\n%s\n' "$1" >$W/app/reader.lua
	printf '#!/bin/sh\nexit 0\n' >$W/app/luajit; echo stand-in >$W/app/git-rev; cp $P/opt/koreader/sftp-server $W/app/ 2>/dev/null || echo x >$W/app/sftp-server
	cp $R/etc/kos-release $W/app/.for
	mmd -i $W/$N.p4@@$OFF ::/koreader-app
	mcopy -i $W/$N.p4@@$OFF $W/app/reader.lua $W/app/luajit $W/app/git-rev $W/app/sftp-server $W/app/.for ::/koreader-app/
}
reader_runs() { has 'starting KOReader stand-in' $R/data/log/reader.log; }
HANG='exec tail -f /dev/null'

# --- 1. screen, books and KOReader all hang ----------------------------------
echo "info  --- start 1: the screen script never returns, a saved wifi network exists"
prepare hang
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
# The network file as the installer writes it, by its own code, from an answer like Amazon's wifi service gives.
(
	lipc-hash-prop() { printf '{\n  essid = "Test \\"Net\\" 1"\n  secured = "yes"\n  smethod = "wpa2"\n  psk = "pass word"\n}\n{\n  essid = "open"\n  secured = "no"\n}\n'; }
	eval "$(sed -n '/^d_wifi() {/,/^}/p' $IA)"; B=$R/data; d_wifi
)
start
want "root login over the cable at 10.55.0.2 port 2223" within 60 login 10.55.0.2 2223
echo "info  reached $((SECONDS - T0)) s after init's start, emulated"
want "and at 192.168.15.244 port 22" login 192.168.15.244 22
want "the cable interface carries both addresses" both
want "the network driver was loaded, with the known card addresses" has '^g_ether dev_addr=02:4b:45:59:21:f4 host_addr=02:4b:45:59:21:f5' $R/run/kos/modprobe.log
want "no USB drive driver was loaded" no has '^g_file_storage' $R/run/kos/modprobe.log
want "wifi was started from the saved network file" within 40 has "ssid=$(printf 'Test "Net" 1' | od -An -v -tx1 | tr -d ' \n')\$" $R/run/kos/wpa-started
want "with its password, and the open network too" [ "$(grep -c -e 'psk="pass word"' -e 'ssid=6f70656e' -e 'key_mgmt=NONE' $R/run/kos/wpa-started)" = 3 ]
want "all this while init still waits for the screen and KOReader was never started" no grep -q -e 'screen done' -e 'other services' $R/run/kos/boot-order
[ $fail -eq 0 ] || why
stop

# --- 2. KOReader runs, nobody logs in for a while ----------------------------
echo "info  --- start 2: everything works, KOReader runs, no wifi saved"
prepare normal; stand_in_reader "$HANG"
start
want "KOReader starts (a stand-in that just keeps running)" within 90 reader_runs
o="$(cut -d' ' -f2- $R/run/kos/boot-order | tr '\n' '|')"
want "order of the start: $o" [ "$o" = 'login services started|screen done|books partition done|starting the other services|' ]
want "wifi is left alone without a saved network" [ ! -e $R/run/kos/wpa-started ]
sleep 75
want "KOReader has run for 75 seconds: no health mark" [ ! -e $R/run/kos/healthy ]
want "and the failed-start counter still stands at 1" tries 1
ssh -q -i $W/key -p 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes root@127.0.0.1 true
sleep 3
want "a login from the Kindle itself does not count either" [ ! -e $R/run/kos/healthy ]
want "now a login from the Mac" login 10.55.0.2 2223
want "sets the health mark: $(sleep 3; cat $R/run/kos/healthy 2>/dev/null)" has '10.55.0.1' $R/run/kos/healthy
want "notes the address" has '^10.55.0.1$' $R/run/kos/login-ok
want "and clears the counter" [ ! -e $R/data/tries ]
echo "some text" >$W/file
timeout 40 ip netns exec mac scp -q -O -i $W/key -P 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $W/file root@10.55.0.2:/tmp/file
want "copying a file with scp works through the same login" cmp -s $W/file $R/tmp/file
r="$(macssh 10.55.0.2 2223 'echo "a  b" | tr a c; exit 7')"; rc=$?
want "commands keep their quoting and exit code ($r, $rc)" [ "$r $rc" = "c  b 7" ]
sh="$(echo 'echo $0; pwd' | macssh 10.55.0.2 2223 | tr '\n' ' ')"
want "a login without a command gives a shell ($sh)" [ "$sh" = "/bin/sh /root " ] || [ "$sh" = "-sh /root " ]
[ $fail -eq 0 ] || why
stop

# --- 3. nobody logs in -------------------------------------------------------
echo "info  --- start 3: everything works but no login comes, window shortened to 45 s"
prepare nologin; stand_in_reader "$HANG"
echo 'LOGIN_WINDOW=45' >$R/etc/kos/probation.conf
start
want "KOReader runs" within 40 reader_runs
want "and the books drive is mounted" mounted mnt/us
want "nothing happens before the window is over" [ ! -e $R/data/log/shutdown.log ]
want "then the system shuts down cleanly for a restart" within 120 has 'clean, reboot now' $R/data/log/shutdown.log
want "the start is counted as failed: counter at 3" tries 3
want "the reason is written down" has 'failed: no root login within 45 s' $R/data/log/boot.log
want "the books drive is let go, so stock finds it unmounted" no mounted mnt/us
sync
mtype -i $W/$N.p4@@$OFF ::/BOOT_STOCK >$W/flag 2>/dev/null
want "with the switch to stock on it: $(cat $W/flag)" [ -s $W/flag ]
want "and no health mark" [ ! -e $R/run/kos/healthy ]
[ $fail -eq 0 ] || why
stop

echo "info  --- start 4: nobody logs in and the start itself is stuck"
prepare stuck
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
echo 'LOGIN_WINDOW=20' >$R/etc/kos/probation.conf
start
want "the watchdog gives up on it all the same" within 120 has 'clean, reboot now' $R/data/log/shutdown.log
want "counter at 3" tries 3
[ $fail -eq 0 ] || why
stop

# --- 5. KOReader keeps crashing after a good login ---------------------------
echo "info  --- start 5: a good login, then KOReader dies again and again"
prepare crash; stand_in_reader 'exit 1'
start
want "login" within 60 login 10.55.0.2 2223
want "health mark set, counter cleared" within 10 [ -e $R/run/kos/healthy -a ! -e $R/data/tries ]
want "the installed KOReader update is given up first" within 90 has 'going back to the built in one' $R/data/log/reader.log
want "then the built in KOReader, which has no screen here, and the way back starts" within 400 has 'failed: KOReader failed four times' $R/data/log/boot.log
want "clean restart" within 60 has 'clean, reboot now' $R/data/log/shutdown.log
want "counter at 3 although the start had been good" tries 3
want "books drive let go" no mounted mnt/us
[ $fail -eq 0 ] || why
stop

# --- 6. trusted starts, and the cable as a drive -----------------------------
echo "info  --- start 6: /data/trust-boot is there, nobody logs in; then drive mode"
prepare trust
# Closes when asked the way swyr's KOReader patch does, or, once told to be rude, does not answer.
stand_in_reader '[ ! -e /run/kos/rude ] || exec tail -f /dev/null
while :; do
	lipc-wait-event com.lab126.powerd exitingScreenSaver >/dev/null || { usleep 300000; continue; }
	[ "$(lipc-get-prop -q kos request)" != usb ] || { echo asked >/run/kos/asked; exit 0; }
done'
printf 'network={\n ssid="Test Net 1"\n psk="pass word"\n}\n' >$R/data/wifi/wpa_supplicant.conf
cp /proj/tests/menu.lua $R/tmp/
: >$R/data/trust-boot
echo 'TRUST_RUN=10' >$R/etc/kos/probation.conf
printf 'WAIT_FIRST=15 WAIT_IDLE=20\n' >$R/etc/kos/usb.conf
start
want "the start counts as good without a login: ready" within 90 [ -e $R/run/kos/healthy -a ! -e $R/data/tries ]
want "because it is trusted, not because of a login" [ ! -e $R/run/kos/login-ok ]
want "KOReader runs" within 60 reader_runs
want "cable mode says network" [ "$(in_it kos-usb mode)" = network ]
# The USB hardware, as far as the scripts see it. Only now, or init takes this for the Kindle.
nsenter -t $I -m -p sh -c "mount -t tmpfs tmpfs $R/sys/devices/platform; cd $R/sys/devices/platform; mkdir -p aplite_charger.0 fsl-usb2-udc/gadget/gadget-lun0
	echo 1 >aplite_charger.0/connected; echo >fsl-usb2-udc/gadget/gadget-lun0/file"
LUN=/proc/$I/root$R/sys/devices/platform/fsl-usb2-udc/gadget/gadget-lun0/file
[ -e "$LUN" ] || LUN=/proc/$I/root/sys/devices/platform/fsl-usb2-udc/gadget/gadget-lun0/file
offered() { [ "$(cat "$LUN")" = "$P4" ]; }
back() { [ "$(in_it kos-usb mode)" = network ] && both && mounted mnt/us && login 10.55.0.2 2223; }
lua() { in_it sh -c "cd /run/kos/img/opt/koreader && ./luajit /tmp/menu.lua $*" | sed -n 's/^> //p'; }
l="$(lua look /usr/share/kos/koreader-brand/user-patches/2-swyr.lua)"
want "brand's KOReader patch works here ($l)" [ "$l" = "swyr 4" ]
mv $R/etc/kos-release $R/etc/kos-release.away
l="$(lua look /usr/share/kos/koreader-brand/user-patches/2-swyr.lua)"
want "and does nothing where swyr is not running ($l)" [ "$l" = "KOReader 0" ]
mv $R/etc/kos-release.away $R/etc/kos-release
m="$(lua drive | tr '\n' ' ')"
want "KOReader's menu entry 'Use as a USB drive' is accepted ($m)" [ "${m%chosen *}" != "$m" -a "${m#*not available}" = "$m" ]
want "the books partition is offered" within 90 offered
want "KOReader was asked to close, and closed by itself" [ -e $R/run/kos/asked ]
want "wifi stays on meanwhile" [ -e $R/run/kos/wpa-started ]
: >$R/run/kos/rude
want "it is not mounted here at the same time" no mounted mnt/us
want "mode says drive, and there is no cable network" [ "$(in_it kos-usb mode)" = drive -a ! -e /sys/class/net/usb0 ]
echo >"$LUN"
want "eject: the network, the login and the books come back" within 60 back
twice() { [ "$(grep -c 'starting KOReader stand-in' $R/data/log/reader.log)" -ge 2 ]; }
want "KOReader starts again" within 30 twice
macssh 10.55.0.2 2223 'kos-usb mode drive'
want "drive mode again, over ssh, with a KOReader that does not answer" within 90 offered
echo "info  and no computer uses it"
want "it ends by itself and the login is back" within 90 back
want "for that reason" has 'not used for 15 s' $R/run/kos/log/usb.log
macssh 10.55.0.2 2223 'kos-usb mode drive'
want "drive mode a third time" within 90 offered
nsenter -t $I -m -p sh -c "echo 0 >$R/sys/devices/platform/aplite_charger.0/connected"
want "unplugged: the login is ready for the next plug" within 90 back
[ $fail -eq 0 ] || { why; tail -20 $R/run/kos/log/usb.log; }
stop

# --- 7. a trusted system that crashes soon after every start ------------------
echo "info  --- start 7: trusted, everything works, but the kernel crashes shortly after each start"
want "in the image a trusted start has to run 300 seconds with KOReader up" grep -qx 'TRUST_RUN=300' $P/etc/kos/probation.conf
# The boot switch's own lines that read and raise the counter.
switch_counts() { ( REL=x; D=$R/data; mkdir -p $D/boot; : >$D/boot/enabled; eval "$(sed -n '/^n=0$/,/^fi$/p' $ST)"; echo "$n" ); }
readerup() { [ -e $R/run/kos/healthy ] && reader_runs; }
old=
for round in 1 2 3; do
	prepare loop$round; stand_in_reader "$HANG"
	rm -f $R/data/tries
	if [ -n "$old" ]; then cp -a $old/data/. $R/data/; rm -f $R/data/log/reader.log; fi
	: >$R/data/trust-boot
	echo 'TRUST_RUN=40' >$R/etc/kos/probation.conf		# 300 in the image
	switch_counts >/dev/null
	want "round $round: the boot switch counted this start" tries $round
	start
	want "  it is up, the start counts as good and KOReader runs" within 90 readerup
	want "  root login over the cable" login 10.55.0.2 2223
	sleep 15
	want "  15 seconds later, also after that login, the counter still stands at $round" tries $round
	[ $fail -eq 0 ] || why
	stop		# everything gone at once, as in a kernel crash
	old=$R
done
want "the start after that finds three and goes to stock" [ "$(switch_counts)" = 3 ]

echo "info  --- start 8: trusted, and this time it keeps running"
prepare steady; stand_in_reader "$HANG"
echo 2 >$R/data/tries; : >$R/data/trust-boot
echo 'TRUST_RUN=40' >$R/etc/kos/probation.conf
start
want "KOReader runs" within 90 reader_runs
up1=$SECONDS
want "the counter is cleared" within 120 [ ! -e $R/data/tries ]
want "but not before KOReader had run 40 seconds ($((SECONDS - up1)) s)" [ $((SECONDS - up1)) -ge 38 ]
want "without any login" [ ! -e $R/run/kos/login-ok ]
[ $fail -eq 0 ] || why
stop

# --- 9. the settings folder cannot be written --------------------------------
echo "info  --- start 9: /data is read only, there is no host key, and the wifi network was never taken over"
prepare readonly
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
printf 'network={\n ssid="Test Net 1"\n psk="pass word"\n}\n' >$R/data/wifi/wpa_supplicant.conf
mount --bind $R/data $R/data; mount -o remount,bind,ro $R/data
start
want "it really is read only for the system" no in_it touch /data/ssh/x /data/x
want "root login over the cable at 10.55.0.2 port 2223" within 60 login 10.55.0.2 2223
want "and at 192.168.15.244 port 22" login 192.168.15.244 22
want "with a host key made in RAM" [ -s $R/run/kos/host_ed25519 -a ! -e $R/data/ssh/host_ed25519 ]
want "the cable interface carries both addresses" both
want "wifi was started from the saved network file" within 40 has "ssid=$(printf 'Test Net 1' | od -An -v -tx1 | tr -d ' \n')\$" $R/run/kos/wpa-started
want "all three write their logs in RAM" [ -s $R/run/kos/log/sshd.log -a -e $R/run/kos/log/cable.log -a -s $R/run/kos/log/wifi.log ]
want "and none of them keeps being started again" [ "$(grep -c 'Not backgrounding' $R/run/kos/log/sshd.log)" = 1 ]
[ $fail -eq 0 ] || why
stop
umount $R/data

# --- 10. after a visit to Amazon's system ------------------------------------
# Every start of Amazon's system makes all of /var/local writable for a group ("chmod -R g=u"),
# our settings with it, and the login refuses a key list that others could have changed.
loosen() { chmod 2775 $R/data; chmod 2770 $R/data/ssh; chmod 660 $R/data/ssh/authorized_keys $R/data/ssh/host_ed25519; }
modes() { stat -c %a $R/data $R/data/ssh $R/data/ssh/authorized_keys | tr '\n' ' '; }
builtin="$(cut -d' ' -f2 $P/etc/kos/authorized_keys 2>/dev/null)"
want "the key used in these tests is not one the image brings along" [ "$builtin" != "$(cut -d' ' -f2 $W/key.pub)" ]
echo "info  --- start 10: Amazon's system has made the key files writable for a group"
prepare loose
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
makekey() { mknod -m 666 $R/dev/null c 1 3; mknod -m 666 $R/dev/urandom c 1 9; in_root dropbearkey -t ed25519 -f /data/ssh/host_ed25519 >/dev/null 2>&1; }
in_root() { env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot $R "$@"; }
makekey
loosen; echo "info  modes of /data, /data/ssh and the key list before: $(modes)"
start
want "root login with the Mac's key over the cable at 10.55.0.2 port 2223" within 60 login 10.55.0.2 2223
want "and at 192.168.15.244 port 22" login 192.168.15.244 22
echo "info  modes after: $(modes)"
want "nobody but root can write to any of the three any more" [ -z "$(find $R/data $R/data/ssh $R/data/ssh/authorized_keys -prune -perm /022)" ]
want "the host key is for root only" [ "$(stat -c %a $R/data/ssh/host_ed25519)" = 600 ]
want "and the host key is still the same one" [ ! -e $R/run/kos/host_ed25519 ]
[ $fail -eq 0 ] || { why; tail -5 $R/data/log/sshd.log; }
stop

echo "info  --- start 11: the same, and /data is read only, so the modes cannot be put right"
prepare loosero
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
makekey
loosen
mount --bind $R/data $R/data; mount -o remount,bind,ro $R/data
start
want "root login with the Mac's key over the cable at 10.55.0.2 port 2223" within 60 login 10.55.0.2 2223
want "and at 192.168.15.244 port 22" login 192.168.15.244 22
want "the modes on /data are as they were: $(modes)" [ "$(modes)" = '2775 2770 660 ' ]
[ $fail -eq 0 ] || { why; tail -5 $R/run/kos/log/sshd.log; }
stop
umount $R/data

# --- 12. local time, and a wifi chip that did not start -----------------------
echo "info  --- start 12: the time in a login session, before the time script ever ran"
want "the image has the folder /lib/firmware" [ -d $P/lib/firmware ]
prepare zone
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
echo 1798000000 >$W/when		# a winter day
zone() { macssh 10.55.0.2 2223 "date -d @1798000000 '+%H:%M %Z'"; }
start
want "root login" within 60 login 10.55.0.2 2223
want "a session without a saved zone shows the default zone's time: $(zone)" [ "$(zone)" = "$(TZ=UTC0 date -d @1798000000 '+%H:%M %Z')" ]
z="$(echo 'date -d @1798000000 "+%H:%M %Z"; exit' | macssh 10.55.0.2 2223 | tr -d '\r' | tail -1)"
want "and so does a shell: $z" [ "$z" = "$(TZ=UTC0 date -d @1798000000 '+%H:%M %Z')" ]
macssh 10.55.0.2 2223 'kos-time zone Asia/Tokyo'
want "after a change in the menu the next session has it: $(zone)" [ "$(zone)" = "$(TZ=JST-9 date -d @1798000000 '+%H:%M %Z')" ]
[ $fail -eq 0 ] || why
stop
prepare zone2
printf '#!/bin/sh\n%s\n' "$HANG" >$R/etc/rc.d/S10screen
echo Asia/Tokyo >$R/data/tz
start
want "root login" within 60 login 10.55.0.2 2223
want "a saved zone is used from the first session on: $(zone)" [ "$(zone)" = "$(TZ=JST-9 date -d @1798000000 '+%H:%M %Z')" ]
macssh 10.55.0.2 2223 'echo Nowhere/None >/data/tz'
want "a damaged setting leads to the default zone: $(zone)" [ "$(zone)" = "$(date -u -d @1798000000 '+%H:%M UTC')" ]
[ $fail -eq 0 ] || why

echo "info  the wifi chip: a driver whose chip has failed is never unloaded, that restarted the Kindle once"
n="$(grep -rIlE '(modprobe +(-[a-z]+ +)*-r|rmmod).*(ar6003|\$)' $R/etc $R/bin $R/sbin $R/usr $R/opt/koreader/plugins $R/opt/koreader/common 2>/dev/null | sed "s|^$R||" | tr '\n' ' ')"
want "one program can unload it: $n" [ "$n" = "/usr/sbin/kos-wifi " ]
want "in one place, after asking whether the chip is well" [ "$(grep -c 'modprobe.*-r\|rmmod' $R/usr/sbin/kos-wifi) $(grep -c 'ready && ! failed.*unload' $R/usr/sbin/kos-wifi) $(grep -cE '(^|[;&|{ 	])unload($|[; (|&])' $R/usr/sbin/kos-wifi)" = "1 1 2" ]
cat >$R/data/wt <<'X'
# stand-ins for the chip: W/chip is dead, awake or asserted
W=/tmp/w; mkdir -p $W/bin $W/data $W/run/kos $W/sys/class/net $W/usr/sbin
N=$W/sys/class/net/wlan0
cat >$W/bin/modprobe <<'Y'
#!/bin/sh
echo "$*" | sed 's/^ar6003 .*/load/; s/^-r ar6003$/unload/' >>/tmp/w/did
N=/tmp/w/sys/class/net/wlan0
case "$1 $(cat /tmp/w/chip)" in "ar6003 awake"|"ar6003 silent") mkdir -p $N; echo 02:00:00:00:00:01 >$N/address ;; -r*) rm -f $N/address; rmdir $N ;; esac
Y
cat >$W/bin/dmesg <<'Y'
#!/bin/sh
echo "Loading Atheros ar6003 driver"
[ "$(cat /tmp/w/chip)" != asserted ] || echo "ar6000_target_failure: target asserted "
Y
cat >$W/bin/wpa_supplicant <<'Y'
#!/bin/sh
echo supplicant >>/tmp/w/did; [ ! -e /tmp/w/nosup ] || exit 1; : >/tmp/w/sup
Y
cat >$W/bin/wpa_cli <<'Y'
#!/bin/sh
case "$*" in *ping) [ ! -e /tmp/w/sup ] || echo PONG ;; *terminate) rm -f /tmp/w/sup; echo stopped >>/tmp/w/did ;; esac
Y
printf '#!/bin/sh\n' >$W/bin/ifconfig
printf '#!/bin/sh\n[ "$(cat /tmp/w/chip)" = awake ] && echo 2\n' >$W/bin/kos-wifi-ask		# networks a scan returns
chmod 755 $W/bin/*
export PATH=$W/bin:$PATH KOS_ROOT=$W
does() { for c in "$@"; do kos-wifi $c 2>>$W/log; echo "$c=$?" >>$W/did; done; tr '\n' ' ' <$W/did; echo; : >$W/did; }
echo dead >$W/chip; does up up scan down
if grep -q 'wifi needs a restart' $W/log; then echo said; else echo "not said"; fi
rm -f $W/run/kos/wifi-failed; echo awake >$W/chip; does up down up
does suspend resume
echo asserted >$W/chip; does down up
rm -f $W/run/kos/wifi-failed; echo awake >$W/chip; echo 00:00:00:00:00:00 >$N/address; does down
echo 02:00:00:00:00:01 >$N/address; : >$W/nosup; rm -f $W/sup; does up
rm -f $W/nosup $W/run/kos/wifi-failed; echo silent >$W/chip; does up down up
X
o="$(macssh 10.55.0.2 2223 'sh /data/wt')"; l() { echo "$o" | sed -n "$1p"; }
want "chip does not start: loaded once, never unloaded, not tried again: $(l 1)" [ "$(l 1)" = "load up=3 up=3 scan=1 stopped down=0 " ]
want "and it says that wifi needs a restart" [ "$(l 2)" = said ]
want "a well chip: off stops wpa_supplicant, then unloads, as Amazon's wifid does: $(l 3)" [ "$(l 3)" = "load supplicant up=0 stopped unload down=0 load supplicant up=0 " ]
want "sleep keeps the driver, as Amazon's wifid does: $(l 4)" [ "$(l 4)" = "stopped suspend=0 supplicant resume=0 " ]
want "chip failed later: no unload, no new try: $(l 5)" [ "$(l 5)" = "stopped down=0 up=3 " ]
want "chip without power (no address): no unload: $(l 6)" [ "$(l 6)" = "stopped down=0 " ]
want "wpa_supplicant does not start: no unload: $(l 7)" [ "$(l 7)" = "supplicant stopped up=1 " ]
want "finding 1: chip answers no scan, nothing in the kernel's log: no unload, no new try: $(l 8)" [ "$(l 8)" = "supplicant up=0 stopped down=0 up=3 " ]
stop
prepare nochip; stand_in_reader "$HANG"
echo "686f6d65 -" >$R/data/wifi/networks
ip link set wlan0 name wlanx
start
want "root login while the chip stays away" within 60 login 10.55.0.2 2223
sleep 75
o="$(sed -n -e 's/^ar6003 .*/load/p' -e 's/.*-r ar6003$/unload/p' $R/run/kos/modprobe.log | tr '\n' ' ')"
want "the wifi service gives up after the one try: $o" [ "$o" = "load " ]
want "and its log says why" grep -q 'wifi needs a restart' $R/data/log/wifi.log
macssh 10.55.0.2 2223 'kos-shutdown reboot'
want "a restart still ends cleanly" within 90 has 'clean, reboot now' $R/data/log/shutdown.log
o="$(sed -n -e 's/^ar6003 .*/load/p' -e 's/.*-r ar6003$/unload/p' $R/run/kos/modprobe.log | tr '\n' ' ')"
want "without unloading it: $o" [ "$o" = "load " ]
[ $fail -eq 0 ] || why
ip link set wlanx name wlan0
stop

[ $fail -eq 0 ]
