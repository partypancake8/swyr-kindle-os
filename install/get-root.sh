#!/bin/sh
# get-root.sh [--volume /Volumes/Kindle] [login options, see lib.sh]
# Gets a root login on the stock system from the Mac, no touch on the Kindle.
# 1. If a login already works, says so and stops.
# 2. Otherwise puts one small script on the USB drive and ejects it. The jailbreak's book
#    scanner runs that script as root (its "UseHooks" feature). It turns wifi on, starts the
#    owner login if it is there, and a temporary one on port 2222 with the Mac's key.
# Needs the Kindle to show up as a drive on the Mac and to know the wifi network. See GETROOT.txt.
set -eu

payload() {	# $1: the public key
	cat <<END
#!/bin/sh
# Name: Mac login
# Author: swyr
# UseHooks
# DontUseFBInk

login_main() {
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	mkdir /tmp/mac-login.lock 2>/dev/null || exit 0
	W=/var/tmp/mac-login; mkdir -p \$W/settings/SSH; chmod 700 \$W \$W/settings \$W/settings/SSH
	exec >\$W/log.txt 2>&1
	id; date
	lipc-set-prop com.lab126.cmd wirelessEnable 1
	if [ -f /etc/upstart/kindle-owner-ssh.conf ]; then initctl start kindle-owner-ssh; fi
	echo '$1' >\$W/settings/SSH/authorized_keys
	chmod 600 \$W/settings/SSH/authorized_keys
	cp /mnt/us/koreader/dropbear \$W/dropbear; chmod 700 \$W/dropbear
	iptables -I INPUT 1 -p tcp --dport 2222 -j ACCEPT
	cd \$W && ./dropbear -E -R -s -p 2222 -P /tmp/mac-login.pid
	lipc-get-prop com.lab126.wifid cmState
	rmdir /tmp/mac-login.lock
}
on_install() { login_main </dev/null >/dev/null 2>&1 & }
on_run() { on_install; }
on_remove() { :; }
END
}

main() {
	HERE=$(cd "$(dirname "$0")" && pwd)
	. "$HERE/lib.sh"
	VOL=/Volumes/Kindle
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --volume ]; then VOL=$2; shift 2
		else die "unknown option $1"; fi
	done
	if try_login; then say "a root login already works at $KOS_HOST port $KOS_PORT, nothing to do"; exit 0; fi
	[ -s "$KOS_KEY.pub" ] || die "no public key at $KOS_KEY.pub"
	[ -f "$VOL/system/version.txt" ] || die "no Kindle drive at $VOL. With the owner login installed the cable is a network, not a drive: use wifi"
	grep -q '^Kindle 5\.6\.1\.1 ' "$VOL/system/version.txt" || die "that Kindle does not run firmware 5.6.1.1"
	[ -s "$VOL/koreader/dropbear" ] || die "KOReader is not on that Kindle"
	# A new name each time: the scanner runs a script when it first sees it.
	NAME=mac-login-$(date +%H%M%S).sh
	payload "$(cat "$KOS_KEY.pub")" >"$VOL/documents/$NAME"
	[ ! -f "$VOL/documents/._$NAME" ] || rm "$VOL/documents/._$NAME"
	sync
	diskutil eject "$VOL" >/dev/null || die "could not eject $VOL. The script starts once the drive is ejected"
	say "ejected, waiting for the login"
	for try in $(seq 1 40); do
		if try_login; then say "root login at $KOS_HOST port $KOS_PORT. Delete documents/$NAME from the Kindle when done"; exit 0; fi
		for KOS_HOST in $KOS_HOSTS; do
			nc -z -G 2 "$KOS_HOST" 2222 >/dev/null 2>&1 || continue
			# The temporary server makes a new host key, so it cannot match the pinned one.
			say "a temporary login answers at $KOS_HOST port 2222. To use it: --host $KOS_HOST --port 2222 --known-hosts FILE"
			exit 0
		done
		sleep 5
	done
	die "no answer. Most likely the Kindle is not on the wifi network, see GETROOT.txt"
}
main "$@"
