#!/bin/sh
# make-persistent.sh [--add-cable] [--add-spare | --remove-spare] [--add-awake | --remove-awake] [login options, see lib.sh]
# Checks, by reading only, that the login on the stock system comes back after a restart.
# The login itself (jobs kindle-owner-ssh and kindle-owner-usb, port 2223) was set up by
# hand before.
# --add-cable changes two files of that login, with backups, so that it also answers on the
# USB cable at 10.55.0.2, the address this Mac's cable network can reach. Without it the
# cable network works but the login's own firewall rule drops the Mac.
# --add-spare adds a second login on port 2224 that cron starts, with its own copy of the program
# and the key list, so that one broken start-up job cannot lock us out. It adds one line to
# /etc/crontab/root on the system partition. --remove-spare takes that line and the folder's use away.
# --add-awake keeps Amazon's system from going to sleep, on every start of it, from five minutes
# after the start: the spare login's start script calls device/stay-awake. Needs the spare login.
# Works from Amazon's system and from swyr, restarts nothing. The start script from before stays
# beside it as start.before-awake and on the Mac. --remove-awake puts that back; --remove-spare
# and uninstall-a.sh take the job away as well.
set -eu
SELF=$0
no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
O=/var/local/kindle-owner-ssh
d_check() {
	bad=0
	# Amazon's start gives root's group what root has (framework.conf, chmod -R g=u over /var/local), so 600 is 660 after it
	want() { if eval "$2"; then echo "ok       $1"; else echo "MISSING  $1"; bad=1; fi; }
	want "job kindle-owner-ssh is on the system partition" '[ -s /etc/upstart/kindle-owner-ssh.conf ]'
	want "it starts with the stock services" 'grep -q "^start on started lab126" /etc/upstart/kindle-owner-ssh.conf'
	want "it is started again if it dies" 'grep -q "^respawn" /etc/upstart/kindle-owner-ssh.conf'
	want "upstart knows it" 'initctl status kindle-owner-ssh >/dev/null 2>&1'
	want "server, key list and host key are on /var/local, not in RAM" '[ -x $O/dropbear ] && [ -s $O/settings/SSH/authorized_keys ] && [ -s $O/settings/SSH/dropbear_ed25519_host_key ]'
	want "/var/local is a partition" 'grep -q "^/dev/mmcblk0p3 /var/local ext3" /proc/mounts'
	want "only root can change the key list" 'case "$(stat -c %u:%a $O/settings/SSH/authorized_keys)" in 0:600|0:660) ;; *) false ;; esac'
	want "it opens the firewall by itself" 'grep -q wlan0 $O/ssh-start && grep -q usb0 $O/ssh-start'
	want "job kindle-owner-usb is on the system partition" '[ -s /etc/upstart/kindle-owner-usb.conf ]'
	want "it starts before the stock USB service" 'grep -q "^start on starting volumd" /etc/upstart/kindle-owner-usb.conf'
	want "cable address 10.55.0.2 is set up at start" 'grep -q "10\.55\.0\.2" $O/usb-setup'
	want "the login's firewall lets 10.55.0.0/24 in on the cable" 'grep -q "10\.55\.0\.0/24" $O/ssh-start'
	if [ -d $S ]; then
		want "spare login: program, key list, host key and start script are there" '[ -x $S/dropbear ] && [ -s $S/settings/SSH/authorized_keys ] && [ -s $S/settings/SSH/dropbear_ed25519_host_key ] && sh -n $S/start'
		want "spare login: only root can change its key list" 'case "$(stat -c %u:%a $S/settings/SSH/authorized_keys)" in 0:600|0:660) ;; *) false ;; esac'
		want "spare login: cron line in $CRON" 'grep -qF "$S/start" $CRON'
		want "spare login: cron starts with the system, not with Amazon's services" 'grep -q "^start on started system" /etc/upstart/cron.conf'
	fi
	want "Amazon's system is kept awake: job is there and the spare login's start script calls it" '[ -x $S/stay-awake ] && sh -n $S/stay-awake && grep -q "^\[ ! -x \$S/stay-awake \]" $S/start && grep -qF "$S/start" $CRON'
	boot=$(awk '/^btime/ {print $2}' /proc/stat)
	made=$(stat -c %Y /etc/upstart/kindle-owner-ssh.conf)
	if [ "$made" -gt "$boot" ]; then
		echo "note     the job is newer than the last start, so it has never been through a restart yet"
	else
		echo "ok       it has already come up by itself after a restart"
	fi
	if [ $bad = 0 ]; then echo "RESULT: complete"; else echo "RESULT: see the MISSING lines"; fi
}
d_cable() {
	[ -s $O/ssh-start ] && [ -s $O/usb-setup ] || no "the owner login is not on this Kindle"
	[ -f $O/ssh-start.before-cable ] || cp -p $O/ssh-start $O/ssh-start.before-cable
	[ -f $O/usb-setup.before-cable ] || cp -p $O/usb-setup $O/usb-setup.before-cable
	if ! grep -q '10\.55\.0\.0/24' $O/ssh-start; then
		awk '{print} /-i usb0 -s 192\.168\.15\.0\/24 -j ACCEPT/ {sub(/192\.168\.15\.0/, "10.55.0.0"); print}' $O/ssh-start >$O/ssh-start.new
		grep -q '10\.55\.0\.0/24' $O/ssh-start.new && sh -n $O/ssh-start.new || no "ssh-start looks different than expected, left as it was"
		chmod 700 $O/ssh-start.new
		mv $O/ssh-start.new $O/ssh-start
	fi
	if ! grep -q '10\.55\.0\.2' $O/usb-setup; then
		cp -p $O/usb-setup $O/usb-setup.new
		echo '/sbin/ifconfig usb0:1 10.55.0.2 netmask 255.255.255.0 up || :' >>$O/usb-setup.new
		sh -n $O/usb-setup.new || no "usb-setup looks different than expected, left as it was"
		mv $O/usb-setup.new $O/usb-setup
	fi
	sync
	iptables -n -L KINDLE_OWNER_SSH | grep -q '10\.55\.0\.0/24' || iptables -I KINDLE_OWNER_SSH 1 -i usb0 -s 10.55.0.0/24 -j ACCEPT
	ifconfig usb0:1 10.55.0.2 netmask 255.255.255.0 up
	echo "cable login added, now and for every start"
}

S=/var/local/kindle-owner-spare
CRON=/etc/crontab/root
LINE="*/2 * * * * [ ! -x $S/start ] || $S/start"
d_spare_files() {
	[ ! -e /run/kos/boot.env ] || no "swyr is running"
	grep -q '^Kindle 5\.6\.1\.1 ' /etc/prettyversion.txt || no "firmware is not 5.6.1.1"
	[ -x $O/dropbear ] && [ -s $O/settings/SSH/authorized_keys ] || no "the first login is not on this Kindle"
	mkdir -p $S/settings/SSH
	chown -R root:root $S
	chmod 700 $S $S/settings $S/settings/SSH
	for f in dropbear usb-setup settings/SSH/authorized_keys settings/SSH/dropbear_ed25519_host_key; do
		cp -p $O/$f $S/$f
		cmp -s $O/$f $S/$f || no "$f did not copy"
	done
	chown -R root:root $S
}
d_cron() {	# $1: on or off
	if [ "$1" = on ]; then
		sh -n $S/start || no "the start script is damaged"
		chown root:root $S/start; chmod 700 $S/start
		if grep -qF "$S/start" $CRON; then echo "cron line is there already"; return 0; fi
		[ -f $S/crontab.before ] || cp -p $CRON $S/crontab.before
		cp $CRON $S/crontab.new; echo "$LINE" >>$S/crontab.new
	else
		grep -vF "$S/start" $CRON >$S/crontab.new || :
	fi
	[ -s $S/crontab.new ] || no "the new cron table is empty, nothing changed"
	mount -o remount,rw / || no "the system partition did not open for writing"
	if cp $S/crontab.new $CRON.new && cmp -s $S/crontab.new $CRON.new; then
		chmod 644 $CRON.new; mv $CRON.new $CRON; echo "cron table written"
	else
		rm -f $CRON.new; echo "FAILED: cron table left as it was"
	fi
	sync
	mount -o remount,ro / || echo "WARNING: the system partition is still open for writing"
	grep ' / ext3' /proc/mounts
}

d_awake_where() {	# from swyr, Amazon's root is below /run/kos/stock
	P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock
	A=$P$S
}
d_awake_guard() {
	d_awake_where
	grep -q '^Kindle 5\.6\.1\.1 ' $P/etc/prettyversion.txt || no "firmware is not 5.6.1.1"
	[ -s $A/start ] && grep -qF "$S/start" $P$CRON || no "the spare login is not on this Kindle, run --add-spare first"
}
d_awake_on() {	# stay-awake.new and start.awake were sent before
	d_awake_guard
	for f in stay-awake.new start.awake; do sh -n $A/$f || no "$f is damaged"; done
	chown root:root $A/stay-awake.new $A/start.awake
	chmod 700 $A/stay-awake.new $A/start.awake
	if [ ! -f $A/start.before-awake ]; then
		cp -p $A/start $A/start.before-awake.new
		cmp -s $A/start $A/start.before-awake.new || no "the start script could not be saved"
		mv $A/start.before-awake.new $A/start.before-awake
	fi
	sync
	mv $A/stay-awake.new $A/stay-awake
	mv $A/start.awake $A/start
	sync
	echo "keep-awake job in place, for every start of Amazon's system"
}
d_awake_off() {
	d_awake_where
	rm -f $A/stay-awake
	if [ -s $A/start.before-awake ]; then mv $A/start.before-awake $A/start; fi
	sync
	[ -n "$P" ] || timeout -t 20 lipc-set-prop com.lab126.powerd preventScreenSaver 0 || :
	echo "keep-awake job removed, Amazon's system sleeps again as it used to"
}
d_awake_show() {	# reads everything back from the chip
	d_awake_where
	sync; echo 3 >/proc/sys/vm/drop_caches
	ls -l $A/start $A/stay-awake $A/start.before-awake
	sh -n $A/start && sh -n $A/stay-awake && echo "sh -n: both fine"
	[ -z "$P" ] || { chroot $P /bin/sh -n $S/start && chroot $P /bin/sh -n $S/stay-awake && echo "sh -n with Amazon's own shell: both fine"; }
	sha256sum $A/start $A/stay-awake
	grep -nF "$S/start" $P$CRON
	grep -n "stay-awake" $A/start
}

# ---------------------------------------------------------------- on the Mac
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/make-persistent.sh
	. "$HERE/lib.sh"
	CABLE=; SPARE=; AWAKE=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --add-cable ]; then CABLE=1; shift
		elif [ "$1" = --add-spare ]; then SPARE=on; shift
		elif [ "$1" = --remove-spare ]; then SPARE=off; shift
		elif [ "$1" = --add-awake ]; then AWAKE=on; shift
		elif [ "$1" = --remove-awake ]; then AWAKE=off; shift
		else die "unknown option $1"; fi
	done
	find_login
	[ -z "$CABLE$SPARE$AWAKE" ] || keep_awake
	[ -z "$CABLE" ] || dev d_cable
	if [ "$SPARE" = on ]; then
		dev d_spare_files
		put "$HERE/device/spare-login" /var/local/kindle-owner-spare/start
	fi
	[ -z "$SPARE" ] || dev d_cron "$SPARE"
	if [ "$AWAKE" = on ]; then
		dev d_awake_guard
		at=$(kssh '[ ! -e /run/kos/boot.env ] || echo /run/kos/stock' </dev/null)/var/local/kindle-owner-spare
		SAVE=$SAVE_ROOT/keep-awake-$(date +%Y%m%d-%H%M%S)
		mkdir -p "$SAVE"
		save_area start "cat $at/start"
		same "$SAVE/start" "cat $at/start" || die "the copy of the start script on the Mac is not identical, nothing changed"
		kssh "ls -l $at" </dev/null >"$SAVE/folder.txt"
		say "start script from before, compared: $SAVE/start"
		put "$HERE/device/stay-awake" "$at/stay-awake.new"
		put "$HERE/device/spare-login" "$at/start.awake"
		dev d_awake_on
		dev d_awake_show
		same "$HERE/device/stay-awake" "cat $at/stay-awake" && same "$HERE/device/spare-login" "cat $at/start" || die "what is on the Kindle is not what was sent"
		say "read back from the Kindle: both files are the ones in $HERE/device"
		return 0
	fi
	if [ "$AWAKE" = off ] || [ "$SPARE" = off ]; then dev d_awake_off; return 0; fi
	dev d_check
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
