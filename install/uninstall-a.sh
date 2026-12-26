#!/bin/sh
# uninstall-a.sh [--keep-image] [--restart] [login options, see lib.sh]
# Takes stage A off. Works from the stock system and from swyr itself. Puts the old
# fixup.orig back where it was, removes the image, the boot switch and our files in /var/local.
# The job that keeps Amazon's system awake (make-persistent.sh --add-awake) goes too.
# From swyr only the switch goes off (the image is in use): restart, then run it once more.
# KOReader on the drive gets its settings from before swyr back, the present ones stay beside
# them as settings.reader.lua.from-swyr, and swyr's KOReader patches are switched off. koreader/sftp-server stays: it was there before swyr.
# It needs a login. If there is none, put an empty file BOOT_STOCK at the top of the drive, or
# leave it alone: until --confirm has finished, one start nobody logs in to goes back after 10
# minutes.
set -eu
SELF=$0

# ---------------------------------------------------------------- on the Kindle
no() { echo "REFUSED: $*" >&2; exit 3; }
d_paths() {
	P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock
	B=$P/var/local/kindle-os
	BK=$B/backup/stage-a
	HOOK=$P/var/local/system/fixup
}
d_guard() {
	d_paths
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || no "our kernel is running. Run uninstall-b.sh first"
	# our kernel in the slot would start Amazon's system without the boot switch
	[ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] || no "the kernel slot does not hold Amazon's kernel. Run uninstall-b.sh first"
	[ -d $B ] || no "stage A is not installed"
}
d_off() {
	d_paths
	rm -f $B/boot/enabled
	if [ -f $HOOK ] && ! grep -q 'swyr boot hook' $HOOK; then
		echo "the hook is not ours any more, left alone"
	elif [ -f $BK/fixup.orig ]; then
		cp -p $BK/fixup.orig $HOOK.new
		cmp -s $BK/fixup.orig $HOOK.new || no "could not copy the old hook back (swyr is switched off all the same)"
		mv $HOOK.new $HOOK
		echo "old hook is back"
	elif [ -f $BK/none ]; then
		rm -f $HOOK
		echo "hook removed, there was none before"
	else
		echo "no backup of the old hook found: ours stays, it does nothing now"
	fi
	sync
	[ -z "$P" ] || echo "swyr is still running. Restart, then run this again to delete the files."
}
d_files() {	# $1: keep or delete the image
	d_paths
	[ -z "$P" ] || return 0
	if [ "$1" = delete ]; then
		rm -f /mnt/us/kindle-os/kindle-os.img.sha256 /mnt/us/kindle-os/kindle-os.img.sha256.away /mnt/us/kindle-os/kindle-os.img.sha256.new
		rm -f /mnt/us/kindle-os/kindle-os.img /mnt/us/kindle-os/kindle-os.img.new
		rmdir /mnt/us/kindle-os 2>/dev/null || echo "other files stay in kindle-os on the drive"
	fi
	rm -f $B/boot/stage.sh $B/boot/fixup $B/boot/entered $B/boot/trial $B/boot/good-starts $B/tries $B/tries.new $B/kernel-starts $B/trust-boot
	rm -f $B/wifi/wpa_supplicant.conf $B/wifi/wpa_supplicant.conf.new $B/wifi/networks $B/wifi/.imported	# they hold the wifi password
	rm -f /mnt/us/BOOT_STOCK
	if [ -f /var/local/kindle-owner-spare/stay-awake ]; then
		rm -f /var/local/kindle-owner-spare/stay-awake	# the start script does nothing about sleep without it
		timeout -t 20 lipc-set-prop com.lab126.powerd preventScreenSaver 0 || :
		echo "Amazon's system goes to sleep again as it used to"
	fi
	K=/mnt/us/koreader
	if [ -s $K/settings.reader.lua.before-kos ]; then
		[ ! -f $K/settings.reader.lua ] || mv -f $K/settings.reader.lua $K/settings.reader.lua.from-swyr
		mv $K/settings.reader.lua.before-kos $K/settings.reader.lua
		echo "KOReader has its settings from before swyr back"
	fi
	for f in 1-swyr-fonts.lua 2-swyr.lua 2-kos.lua; do
		[ ! -f $K/patches/$f ] || mv -f $K/patches/$f $K/patches/$f.disabled
	done
	sync
	echo "left on purpose: $B (settings, logs, the backup), and /var/local/system/vfat_fsck, so the stock system checks the drive once more"
}
d_restart() { sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }

# ---------------------------------------------------------------- on the Mac
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/uninstall-a.sh
	. "$HERE/lib.sh"
	WHAT=delete; RESTART=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --keep-image ]; then WHAT=keep; shift
		elif [ "$1" = --restart ]; then RESTART=1; shift
		else die "unknown option $1"; fi
	done
	find_login
	dev d_guard
	keep_awake anyway
	dev d_off
	dev d_files "$WHAT"
	[ -z "$RESTART" ] || { dev d_restart; say "restarting into the stock system"; }
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
