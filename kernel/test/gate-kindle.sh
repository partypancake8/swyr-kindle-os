#!/bin/bash
# The pretend Kindle of gate-jobs.sh, inside its container only.
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
R=/w; X=$R/sys/devices; H=$R/t
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
id_() { cat /proc/sys/kernel/random/uuid; }
fakeps() { for p in /proc/[0-9]*; do tr '\0' ' ' <$p/cmdline 2>/dev/null; echo; done >$H/ps.new; mv $H/ps.new $H/ps; }
start_() { # start_ KIND: what a restart does
	touch $H/down; echo -n "$1 " >>$H/starts; [ -e $R/mnt/us/BOOT_STOCK ] || echo "$1" >>$H/unsafe; echo 127 >$X/platform/mxc_wdt.0/mxc_wdt_timeout; case "$(cat $H/hold)" in all|"$1") ;; *) echo 00000000 >$H/lpgr ;; esac
	for p in /proc/[0-9]*; do ! tr '\0' ' ' <$p/cmdline 2>/dev/null | grep -q 'kos-gate-job' || kill -9 ${p#/proc/}; done
	rm -f $R/proc/kos-gate $R/var/run/kindle-owner-awake $H/changed; ( cd $R/dev/shm/kos-gate-job 2>/dev/null && rm -f net off net.sh net.sh.new kos-iram kos-iram.new kos_gate-amazon.ko kos_crash.ko && rmdir $R/dev/shm/kos-gate-job ); : >$X/platform/mxc_wdt.0/wdog_rst
	echo "261225:072927 boot: def:rst:reset=$(case $1 in chip|timeout) cat $H/reason ;; *) echo user_reboot ;; esac):version=1" >>$R/var/log/messages
	id_ >$R/proc/sys/kernel/random/boot_id; echo '20.00 1.0' >$R/proc/uptime; echo 0 >$R/proc/sys/kernel/panic; sleep 1; rm -f $H/down
}
case $1 in
kindle)
	mkdir -p $R; tar xf /fw/stock-rootfs.tar -C $R 2>/dev/null; cd $R || exit 1
	mkdir -p t proc/sys/kernel/random proc/sys/vm $X/platform/mxc_wdt.0 $X/platform/aplite_charger.0 $X/system/yoshi_battery/yoshi_battery0 dev/shm var/run var/log mnt/us etc/crontab var/local/kindle-owner-spare run
	[ -c dev/null ] || mknod -m 666 dev/null c 1 3
	printf 'Hardware\t: Freescale MX50 YOSHIME Board\n' >proc/cpuinfo; echo 00A1 >proc/board_id; : >proc/sys/vm/drop_caches; echo 1 >$X/platform/aplite_charger.0/connected; echo 90 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity
	printf '#!/bin/sh\n' >var/local/kindle-owner-spare/stay-awake; chmod 755 var/local/kindle-owner-spare/stay-awake; echo '*/2 * * * * /var/local/kindle-owner-spare/start' >etc/crontab/root
	: >t/starts; echo all >t/hold; echo 00000000 >t/lpgr; echo 1 >t/awake; echo hard >t/reason; : >t/unsafe; : >t/words; echo 127 >$X/platform/mxc_wdt.0/mxc_wdt_timeout
	f() { rm -f bin/$1 sbin/$1 usr/bin/$1 usr/sbin/$1; printf '#!/bin/sh\n%s\n' "$2" >sbin/$1; chmod 755 sbin/$1; cp sbin/$1 bin/$1; }
	f reboot '[ "$*" = "-n -f" ] && echo ordered >/t/order'; f lipc-get-prop 'cat /t/awake'; f ps 'cat /t/ps; [ ! -e /t/netstays ] || echo "/bin/sh /dev/shm/kos-gate-job/net.sh"'; f sync 'exit 0'
	f rmmod 'echo x >>/t/rmmods; rm -f /proc/$(echo $1 | tr _ -)'
	f insmod 'case $1 in */kos_crash.ko) [ "$(cat /proc/sys/kernel/panic)" = 10 ] && echo crash >/t/order ;; */kos_gate-amazon.ko) echo "$(cat /t/lpgr) other" >/proc/kos-gate ;; *) exit 1 ;; esac'
	# the storage chip: Amazon's kernel in the slot, FF behind it. The chip's memory: at its real address in a file with nothing else in it
	head -c 16000000 /dev/zero | tr '\0' '\377' >dev/mmcblk0; dd if=/fw/uImage of=dev/mmcblk0 bs=4096 seek=65 conv=notrunc 2>/dev/null; sha256sum <dev/mmcblk0 >/disk
	truncate -s 4G dev/mem
	start_ ordered; : >t/starts; : >t/unsafe; echo '400.00 1.0' >proc/uptime; touch t/ready
	while :; do	# the clock, the keep-awake job, the module, the chip, the order to restart
		sleep 0.2; fakeps
		u=$(cut -d. -f1 proc/uptime); u=$((u + 6)); echo "$u.00 1.0" >proc/uptime; [ $u -lt 320 ] || echo "320 s after power on: preventScreenSaver set, code 0" >var/run/kindle-owner-awake
		if [ -e proc/kos-gate ] && read -r a b <proc/kos-gate && [ "$a" = word ]; then echo $b >>t/words; [ "$(cat t/hold)" = no ] || echo $b >t/lpgr; echo "$(cat t/lpgr) other" >proc/kos-gate; fi
		if [ -s $X/platform/mxc_wdt.0/wdog_rst ]; then rm -f t/order; start_ chip; fi
		if [ "$(cat $X/platform/mxc_wdt.0/mxc_wdt_timeout)" -lt 10 ]; then rm -f t/order; sleep 1; start_ timeout; fi
		if [ -e t/order ]; then o=$(cat t/order); rm -f t/order; [ "$o" = ordered ] && [ -e t/dead ] || start_ $o; fi
	done ;;
login) [ ! -e $H/down ] || exit 255; exec chroot $R /bin/sh -c "$2" ;;
start) start_ ordered; echo '400.00 1.0' >$R/proc/uptime; sleep 1; : >$H/starts; : >$H/unsafe ;;
set)
	case $2 in
	iram) dd if=/r/iram-$3 of=$R/dev/mem bs=4096 seek=$((0xF8000)) conv=notrunc 2>/dev/null ;;
	swyr) if [ $3 = on ]; then mkdir -p $R/run/kos; : >$R/run/kos/boot.env; else rm -f $R/run/kos/boot.env; fi ;;
	cable) echo $3 >$X/platform/aplite_charger.0/connected ;;
	battery) echo $3 >$X/system/yoshi_battery/yoshi_battery0/battery_capacity ;;
	awake) echo $3 >$H/awake ;;
	lpgr) echo $3 >$H/lpgr ;;
	reason) echo $3 >$H/reason ;;
	busy) rm -f $R/proc/kos-gate $H/rmmods $R/var/run/kos-slot/pid $R/dev/shm/kos-gate-job/kos_gate-amazon.ko; rmdir $R/var/run/kos-slot $R/dev/shm/kos-gate-job 2>/dev/null; case $3 in module) echo "$(cat $H/lpgr) other" >$R/proc/kos-gate ;; lock) mkdir $R/var/run/kos-slot; echo 1 >$R/var/run/kos-slot/pid ;; job) mkdir $R/dev/shm/kos-gate-job; : >$R/dev/shm/kos-gate-job/kos_gate-amazon.ko ;; esac ;;
	netstays) rm -f $H/netstays; [ $3 = 0 ] || touch $H/netstays ;;
	hold) echo $3 >$H/hold ;;
	stock) if [ $3 = 1 ]; then : >$R/mnt/us/BOOT_STOCK; else rm -f $R/mnt/us/BOOT_STOCK; fi ;;
	reboot) touch $H/dead ;;
	rest) case $3 in old)
			tail -c 3000000 /fw/uImage | dd of=$R/dev/mmcblk0 bs=65536 seek=$(((266240 + 4849664) / 65536 + 1)) conv=notrunc 2>/dev/null
			dd if=/fw/uImage of=$R/dev/mmcblk0 bs=64 seek=$(((266240 + 6000000) / 64)) count=9000 conv=notrunc 2>/dev/null ;;
		ff) head -c 9830400 /dev/zero | tr '\0' '\377' | dd of=$R/dev/mmcblk0 bs=4096 seek=1249 conv=notrunc 2>/dev/null ;;
		changed) printf X | dd of=$R/dev/mmcblk0 bs=1 seek=9000000 conv=notrunc 2>/dev/null ;; esac; sha256sum <$R/dev/mmcblk0 >/disk ;;
	esac ;;
busy) ls -d $R/proc/kos-gate $R/var/run/kos-slot/pid $R/dev/shm/kos-gate-job/kos_gate-amazon.ko 2>/dev/null; [ ! -e $H/rmmods ] || echo rmmod ;;
left) ls $R/dev/shm; [ ! -e $R/var/run/kos-slot ] || echo lock; [ ! -e $R/proc/kos-gate ] || echo module; for p in /proc/[0-9]*; do tr '\0' ' ' <$p/cmdline 2>/dev/null | grep 'kos-gate-job'; done ;;
stock) [ -e $R/mnt/us/BOOT_STOCK ] && echo 1 || echo 0 ;;
starts) echo "restarts:$(sed 's/ $//' $H/starts)" ;;
nostarts) : >$H/starts ;;
lpgr) cat $H/lpgr ;;
words) sort -u $H/words | tr '\n' ' ' ;;
unsafe) cat $H/unsafe; : >$H/unsafe ;;
netdown) for p in /proc/[0-9]*; do ! tr '\0' ' ' <$p/cmdline 2>/dev/null | grep -q 'kos-gate-job' || kill -9 ${p#/proc/}; done; ( cd $R/dev/shm/kos-gate-job && rm -f net off net.sh kos_gate-amazon.ko kos_crash.ko && rmdir $R/dev/shm/kos-gate-job ); rm -f $R/proc/kos-gate ;;
disk) [ "$(sha256sum <$R/dev/mmcblk0)" = "$(cat /disk)" ] && echo 1 || echo 0 ;;
net)
	mkdir -p $R/dev/shm/kos-gate-job; sed 's/t 260/t 25/; s/t 240/t 5/' /j/net.sh >$R/dev/shm/kos-gate-job/net.sh; : >$H/starts
	chroot $R /bin/sh -c 'setsid /bin/sh /dev/shm/kos-gate-job/net.sh >/dev/null 2>&1 </dev/null &'
	for i in $(seq 80); do [ ! -s $H/starts ] || break; sleep 0.5; done; sleep 2; rm -f $H/dead ;;
esac
