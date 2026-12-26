#!/bin/sh
# install-a.sh --reviewed SHA256 [--image FILE] [--restart] [login options, see lib.sh]
# install-a.sh --confirm [--cable-only] [login options]
# Stage A: swyr on the stock kernel. Needs a root login on the running stock system.
# Puts the image on the USB drive partition and a boot switch into /var/local. No stock file
# is changed, no kernel is written. uninstall-a.sh takes it all off again.
# --reviewed is the checksum the reviewer wrote down. The image, the MANIFEST.txt beside it and this
# word must all agree, otherwise nothing is sent. No image is named in this script or in the texts.
# Without --restart nothing starts until the Kindle is restarted some other way.
# --confirm is the second step, with swyr running: it logs in over the cable, then over wifi,
# writes both down, restarts the Kindle and does it again until GOOD starts in a row were fine.
# Only then it writes trust-boot, after which a start needs no login from the Mac any more, and
# records the stage that runs (A, B or C) in SAVE_ROOT/stages.txt. The next stage asks for that.
# Until trust-boot is written, one start that nobody logs in to goes back to Amazon's system.
# --confirm --cable-only is for a Kindle with no saved network in reach: the same good starts, each with a login over the cable, but none over wifi while swyr itself says
# that its wifi is well, hears other networks and none that is saved (device/wifi-state.sh). Asked in every start. As soon as one of that does not hold, or there is an
# address, that start needs both logins as always. A broken wifi hears the saved network, so it does not pass. The record and trust-boot say
# "confirmed by cable only, no wifi address", with the date.
set -eu
SELF=$0
GOOD=3		# confirmed starts in a row before swyr is trusted
# This image drops the failed start counter too early on trusted starts (REVIEW-A2, new finding 1): never trust it.
NO_TRUST=5ad5338bf3a42ef18f172e1e4ff09df1a3f9ee4609f17a2e8c97a67f9fa2f471

# This one unloads the wifi driver after a failed wifi start, which restarts the Kindle: never install it.
NO_INSTALL=bec871e3

# ---------------------------------------------------------------- on the Kindle
B=/var/local/kindle-os
BK=$B/backup/stage-a
HOOK=/var/local/system/fixup
DRIVE=/mnt/us/kindle-os

no() { echo "REFUSED: $*" >&2; exit 3; }
d_ask() { ( set +eu; . /etc/upstart/functions; "$1" ) 2>/dev/null; }
d_guard() {
	[ ! -e /run/kos/boot.env ] || no "swyr is running. Put a file BOOT_STOCK on the drive, restart, then run this again"
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "wrong processor board"
	[ "$(d_ask f_platform)" = yoshime3 ] || no "wrong platform"
	[ "$(d_ask f_board)" = celeste ] || no "wrong board"
	case "$(cat /etc/prettyversion.txt)" in "Kindle 5.6.1.1 "*) ;; *) no "firmware is not 5.6.1.1" ;; esac
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || no "the stock kernel is not running"
	# After install-b.sh without a restart Amazon's kernel still runs, but ours starts next. Then no .sha256 may appear beside the image.
	[ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] || no "the kernel slot does not hold Amazon's kernel, stage B is installed. Restart into it, or run uninstall-b.sh first"
	grep -q 'root=/dev/mmcblk0p1' /proc/cmdline || no "the main system is not running"
	[ -d /mnt/rwfs ] && [ "$(id -u)" = 0 ] || no "not root on the stock system"
	echo "device is right: Paperwhite 1 Wi-Fi, firmware 5.6.1.1, stock kernel"
}
d_settled() {
	u=$(cut -d. -f1 /proc/uptime)
	if [ "$u" -ge 425 ] || { [ "$u" -ge 300 ] && grep -q 'code 0' /var/run/kindle-owner-awake 2>/dev/null; }; then echo yes; else echo no; fi
}
d_room() {	# $1: MB the image needs
	f=$(df -k /var/local | awk 'END {print int($(NF - 2) / 1024)}')
	[ "$f" -ge 5 ] || no "only $f MB free on /var/local"
	f=$(df -k /mnt/us | awk 'END {print int($(NF - 2) / 1024)}')
	[ "$f" -ge "$1" ] || no "only $f MB free on the drive, $1 needed"
	echo "room: $f MB free on the drive"
}
d_awake() {	# if this goes back to Amazon's system, that has to stay reachable
	s=/var/local/kindle-owner-spare
	[ -x $s/stay-awake ] && grep -q "stay-awake" $s/start && grep -qF "$s/start" /etc/crontab/root || no "nothing keeps Amazon's system awake after a hand-back. Run make-persistent.sh --add-awake first"
	echo "Amazon's system stays awake after a hand-back"
}
d_backup() {
	mkdir -p "$BK"
	chown root:root "$BK"
	if [ ! -f $HOOK ]; then
		echo "there was no fixup script" >"$BK/none"
	elif grep -q 'swyr boot hook' $HOOK; then
		echo "our hook is already in place, the first backup stays"
	else
		cp -p $HOOK "$BK/fixup.orig"
		cmp -s $HOOK "$BK/fixup.orig" || no "the backup of $HOOK is not identical"
		echo "saved $HOOK"
	fi
	[ -f "$BK/fixup.orig" ] || [ -f "$BK/none" ] || no "our hook is in place but the backup is gone"
}
d_prepare() {
	mkdir -p $B/boot $B/ssh $B/log $B/wifi $DRIVE
	chown root:root $B $B/boot $B/ssh $B/log $B/wifi
	chmod 755 $B $B/boot $B/log
	chmod 700 $B/ssh $B/wifi
	rm -f $B/boot/enabled $B/boot/good-starts $B/trust-boot
}
# The login that works now, for swyr: same host key, same list of allowed keys. Without both swyr
# could run with nobody able to log in, so nothing goes on unless they arrived.
d_keys() {	# $1: the Mac's public key, the long word only
	o=/var/local/kindle-owner-ssh/settings/SSH
	[ -s $o/dropbear_ed25519_host_key ] || no "the present login's host key is not at $o"
	[ -s $o/authorized_keys ] || no "the present login's key list is not at $o"
	cp $o/dropbear_ed25519_host_key $B/ssh/host_ed25519.new && cp $o/authorized_keys $B/ssh/authorized_keys.new || no "the login's files could not be copied"
	chmod 600 $B/ssh/host_ed25519.new $B/ssh/authorized_keys.new
	mv $B/ssh/host_ed25519.new $B/ssh/host_ed25519
	mv $B/ssh/authorized_keys.new $B/ssh/authorized_keys
	rm -f $B/ssh/host_ed25519.pub	# from an earlier run, swyr's login would stop at it
	d_keys_ok "$1"
	echo "login: host key and key list copied and read back"
}
d_keys_ok() {	# reads both back from the chip
	o=/var/local/kindle-owner-ssh/settings/SSH
	sync
	echo 3 >/proc/sys/vm/drop_caches
	[ -s $B/ssh/host_ed25519 ] && cmp -s $o/dropbear_ed25519_host_key $B/ssh/host_ed25519 || no "the host key did not arrive in $B/ssh"
	[ -s $B/ssh/authorized_keys ] && cmp -s $o/authorized_keys $B/ssh/authorized_keys || no "the key list did not arrive in $B/ssh"
	[ -n "$1" ] && grep -qF "$1" $B/ssh/authorized_keys || no "this Mac's key is not in the key list"
}
# The network the Kindle uses now goes from Amazon's wifi service straight into swyr's file.
# Its name and password are not printed, logged or sent anywhere.
d_wifi() {
	umask 077
	lipc-hash-prop -n com.lab126.wifid profileData 2>/dev/null | awk '
		function val(l) { sub(/^[^=]*=[ \t]*"/, "", l); sub(/"[ \t\r]*$/, "", l); gsub(/\\"/, "\"", l); return l }
		function emit(  k) {
			if (s == "") return
			if (lock == "no") k = "\tkey_mgmt=NONE\n"
			else if (p ~ /^[0-9a-fA-F]+$/ && length(p) == 64) k = "\tpsk=" p "\n"
			else if (length(p) >= 8 && tolower(m) ~ /wpa/) k = "\tpsk=\"" p "\"\n"
			else return
			printf "network={\n\tssid=\"%s\"\n%s}\n", s, k
		}
		/^[ \t]*essid[ \t]*=/ { emit(); s = val($0); lock = p = m = "" }
		/^[ \t]*secured[ \t]*=/ { lock = val($0) }
		/^[ \t]*smethod[ \t]*=/ { m = val($0) }
		/^[ \t]*psk[ \t]*=/ { p = val($0) }
		END { emit() }' >$B/wifi/wpa_supplicant.conf.new
	got=$(grep -c '^network=' $B/wifi/wpa_supplicant.conf.new) || got=0
	if [ "$got" = 0 ]; then
		rm -f $B/wifi/wpa_supplicant.conf.new
		echo "WARNING: no usable saved wifi network found, swyr will only have the cable until one is chosen on the Kindle"
	else
		chown root:root $B/wifi/wpa_supplicant.conf.new
		chmod 600 $B/wifi/wpa_supplicant.conf.new
		mv $B/wifi/wpa_supplicant.conf.new $B/wifi/wpa_supplicant.conf
		echo "wifi: $got saved network(s) carried over"
	fi
	umask 022
}
# The checksum beside the image is what lets rescue repair partition 1 from the drive once swyr lives there (stage C). Order from
# kernel/RESCUE.txt: the old one away first, then the image, then the new one. In stage A nothing reads it, Amazon's kernel has no
# such rescue. Before our kernel starts on this partition 1, prove-kernel.sh and install-b.sh put it away.
d_sum_away() {
	rm -f $DRIVE/kindle-os.img.sha256 $DRIVE/kindle-os.img.sha256.away
	sync
	[ ! -e $DRIVE/kindle-os.img.sha256 ] || no "the old kindle-os.img.sha256 could not be taken away"
}
d_sum_new() {	# $1: checksum, just compared with the image on the drive
	echo "$1  kindle-os.img" >$DRIVE/kindle-os.img.sha256.new
	sync
	mv -f $DRIVE/kindle-os.img.sha256.new $DRIVE/kindle-os.img.sha256
	sync
	[ "$(cat $DRIVE/kindle-os.img.sha256)" = "$1  kindle-os.img" ] || no "kindle-os.img.sha256 did not arrive"
	echo "checksum written beside the image: kindle-os.img.sha256"
}
d_activate() {	# $1: checksum the image must have, $2: the Mac's public key
	[ "$(sha256sum $DRIVE/kindle-os.img | cut -d' ' -f1)" = "$1" ] || no "the image on the drive is not the one that was sent"
	d_sum_new "$1"
	sh -n $B/boot/stage.sh || no "boot switch is damaged"
	sh -n $B/boot/fixup || no "hook is damaged"
	chown root:root $B/ssh/authorized_keys $B/boot/stage.sh $B/boot/fixup
	chmod 600 $B/ssh/authorized_keys
	d_keys_ok "$2"
	cp $B/boot/fixup $HOOK.new
	chmod 755 $HOOK.new
	sync
	mv $HOOK.new $HOOK
	rm -f $B/tries $B/kernel-starts /mnt/us/BOOT_STOCK	# kernel-starts: rescue takes a missing "tries" for a good start
	: >$B/boot/trial
	cmp -s $B/boot/fixup $HOOK || no "the hook did not arrive"
	echo "on since $(date)" >$B/boot/enabled
	sync
	echo "switched on: the next start is swyr"
}
d_restart() { sync; ( sleep 2; reboot ) </dev/null >/dev/null 2>&1 & }

# For --confirm. In swyr the same folder is called /data.
d_where() { [ ! -e /run/kos/boot.env ] || B=/data; }
d_state() {
	d_where
	if [ -e /run/kos/boot.env ]; then sys=swyr; else sys=amazon; fi
	stage=$(sed -n 's/^KOS_STAGE=//p' /run/kos/boot.env 2>/dev/null) || :
	good=no; [ ! -e /run/kos/healthy ] || good=yes
	wlan=$(ifconfig wlan0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
	echo "system=$sys stage=${stage:-none} kernel=$(uname -r) good=$good up=$(cut -d. -f1 /proc/uptime) boot=$(cat /proc/sys/kernel/random/boot_id) failed=$(cat $B/tries 2>/dev/null || echo 0) wlan=${wlan:-none}"
}
d_image() { sha256sum $DRIVE/kindle-os.img | cut -d' ' -f1; }
d_why() { d_where; tail -8 $B/log/boot.log; }
d_fresh() { d_where; rm -f $B/boot/good-starts; }
d_count() {	# writes this start down, once, and prints how many there are
	d_where
	[ -e /run/kos/healthy ] || no "this start has not proved good"
	mkdir -p $B/boot
	id=$(cat /proc/sys/kernel/random/boot_id)
	grep -q "$id" $B/boot/good-starts 2>/dev/null || echo "$id" >>$B/boot/good-starts
	rm -f $B/boot/trial
	sync
	grep -c . $B/boot/good-starts
}
d_trust() {	# $1: good starts needed, $2: how many of them had no wifi address
	d_where
	[ "$(grep -c . $B/boot/good-starts)" -ge "$1" ] || no "not enough confirmed starts"
	[ -e /run/kos/healthy ] || no "this start has not proved good"
	how=; [ "${2:-0}" = 0 ] || how=" by cable only, no wifi address"
	echo "confirmed$how from the Mac after $1 good starts, $(date)" >$B/trust-boot
	sync
}

# ---------------------------------------------------------------- on the Mac
note() { say "$*"; say "$(date '+%F %T') $*" >>"$RECORD"; }
again() { die "$*. Nothing was trusted. Run --confirm again when this is solved."; }
reach() {	# $1: cable or wifi, $2: addresses. Up to 2 minutes, then the state seen over that login.
	KOS_HOSTS=$2
	end=$(($(date +%s) + 120))
	until try_login; do
		if [ "$(date +%s)" -ge $end ]; then note "$1: no login at $2"; return 1; fi
		sleep 5
	done
	sleep 3			# the login itself is what makes the start good, give it a moment
	SEEN=$(dev d_state) || { note "$1: the login broke off"; return 1; }
	STATE=$SEEN
	note "$1: root login at $KOS_HOST port $KOS_PORT, $STATE"
}
right_image() {	# only an image this Mac installed, and not the one that must never be trusted
	case "$now" in C*) return 0 ;; esac
	have=$(dev d_image)
	[ "$have" != "$NO_TRUST" ] || again "the installed image $have is the one from before the counter fix. Install the new one with install-a.sh"
	grep -q " | $have | " "$SAVE_ROOT/installed-image.txt" 2>/dev/null || again "the image on the Kindle, $have, is not one install-a.sh recorded on this Mac"
	note "image $have"
}
confirm() {
	mkdir -p "$SAVE_ROOT"
	RECORD=$SAVE_ROOT/confirm-$(date +%Y%m%d-%H%M%S).txt
	CABLE=$KOS_CABLE; WIFI=$KOS_WIFI; fresh=1; alone=0
	while :; do
		ok=1; STATE=
		reach cable "$CABLE" || ok=
		w=${STATE##*wlan=}	# the router may have given a new address
		case "$w" in ''|none) ;; *) WIFI=$w ;; esac
		away=
		case "$CABLE_ONLY $w $STATE" in '1 none system=swyr '*)	# only while swyr itself says that no saved network is in reach, asked anew in every start
			KOS_HOSTS=$CABLE; l=
			! try_login || l=$(wifi_state) || l=
			note "${l:-wifi: no answer}"
			if wifi_away "$l"; then away=1; else note "--cable-only does not count for this start: $WHY_NOT"; fi ;;
		esac
		if [ -n "$away" ]; then alone=$((alone + 1)); note "no saved wifi network in reach, $HEARD others heard: this start is confirmed by the cable only"
		else reach wifi "$WIFI" || ok=; fi
		[ -n "$STATE" ] || again "no login at all"
		KOS_HOSTS="$CABLE $WIFI"
		try_login || again "the login broke off"
		case "$STATE" in system=swyr*) ;; *) dev d_why; again "Amazon's system is running, not swyr. Its reason is above" ;; esac
		[ -n "$HOLDING" ] || keep_awake
		[ -n "$ok" ] || again "this start had only one of the two logins. (No saved network in reach, on the cable only: --confirm --cable-only)"
		case "$STATE" in *' stage=B '*)	# behind the gate our kernel has one start at a time as long as Amazon's is the default (kernel/gate/GATE.txt)
			l=$(slot_look) || l=; case "$l" in *word=ours*) ;; *) again "our kernel runs on trial, the next restart is Amazon's kernel again. Stage B can be confirmed after install-b.sh --default-ours" ;; esac ;;
		esac
		now=${STATE#*stage=}; now=${now%% good=*}	# "A kernel=2.6.31-..."
		[ -z "$fresh" ] || { right_image; dev d_fresh; first=$now; }
		fresh=
		[ "$now" = "$first" ] || again "the starts were not alike: first $first, now $now"
		n=$(dev d_count) || again "this start does not count as good"
		note "good start $n of $GOOD"
		[ "$n" -lt "$GOOD" ] || break
		restart_and_wait || again "no login came back within 25 minutes"
	done
	how="$GOOD good starts, stage $first"; [ $alone = 0 ] || how="confirmed by cable only, no wifi address, in $alone of $how"
	dev d_trust "$GOOD" "$alone"
	stage_note "${first%% *}" confirmed "$how"
	[ $alone = 0 ] || note "confirmed by cable only, no wifi address. A login over wifi was not shown in $alone of $GOOD starts"
	note "trusted after $GOOD good starts: from now on a start is good when the login is ready, nobody has to log in"
	say "written down in $RECORD"
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/install-a.sh
	. "$HERE/lib.sh"
	IMAGE=$KOS_BUILD/out/kindle-os.img; RESTART=; CONFIRM=; REVIEWED=; CABLE_ONLY=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --image ]; then IMAGE=$2; shift 2
		elif [ "$1" = --reviewed ]; then REVIEWED=${2:-}; shift 2
		elif [ "$1" = --restart ]; then RESTART=1; shift
		elif [ "$1" = --confirm ]; then CONFIRM=1; shift
		elif [ "$1" = --cable-only ]; then CABLE_ONLY=1; shift
		else die "unknown option $1"; fi
	done
	[ -z "$CABLE_ONLY" ] || [ -n "$CONFIRM" ] || die "--cable-only goes with --confirm"
	mac_awake
	if [ -z "$CONFIRM" ]; then install_it; else confirm; fi	# confirm has its own refusals: only in swyr, only when the start is good
}
# The three checksums: what the file is, what its MANIFEST.txt says, what the reviewer read. Sets IMAGE_SUM.
right_file() {
	IMAGE_SUM=$(sum "$IMAGE")
	MANIFEST=$(dirname "$IMAGE")/MANIFEST.txt
	EXPECTED=$(awk '$1 == "sha256" {print $2; exit}' "$MANIFEST" 2>/dev/null) || :
	[ -n "$EXPECTED" ] || die "no checksum in $MANIFEST"
	[ "$IMAGE_SUM" = "$EXPECTED" ] || die "$IMAGE is $IMAGE_SUM, but $MANIFEST says $EXPECTED"
	[ -n "$REVIEWED" ] || die "say which image was reviewed: --reviewed SHA256, from the newest review. The file here is $IMAGE_SUM"
	[ "$IMAGE_SUM" = "$REVIEWED" ] || die "the reviewed image is $REVIEWED, but $IMAGE is $IMAGE_SUM. Nothing was sent"
	case "$IMAGE_SUM" in $NO_INSTALL*|$NO_TRUST) die "this image must not be installed, see the notes at the top of install-a.sh" ;; esac
	say "image sha256 $IMAGE_SUM, the same in MANIFEST.txt and in the review"
}
# Amazon's start-up needs the first minutes for itself (DRYRUN.txt), and only then its keep-awake job has run. On a Kindle without that job 425 s are enough
settled() {
	[ "$(dev d_settled)" != yes ] || return 0
	say "leaving the Kindle alone until Amazon's system has run for 5 minutes and is kept awake"
	i=0
	until [ "$(dev d_settled)" = yes ]; do
		i=$((i + 1)); [ $i -lt 60 ] || return 1
		sleep 10; try_login || :
	done
}
install_it() {
	[ -s "$IMAGE" ] || die "no image at $IMAGE"
	[ "$(dd if="$IMAGE" bs=1 skip=1080 count=2 2>/dev/null | xxd -p)" = 53ef ] || die "$IMAGE is not an ext3 image"
	right_file
	MAC_KEY=$(cut -d' ' -f2 "$KOS_KEY.pub")
	[ -n "$MAC_KEY" ] || die "no public key at $KOS_KEY.pub"
	IMAGE_MB=$(($(stat -f %z "$IMAGE") / 1048576 + 20))

	find_login
	dev d_guard
	keep_awake
	settled || die "Amazon's system did not come to rest within 10 minutes, or its login went. Nothing was changed"
	dev d_room "$IMAGE_MB"
	dev d_awake
	dev d_backup
	SAVE=$SAVE_ROOT/stage-a-$(date +%Y%m%d-%H%M%S)
	mkdir -p "$SAVE"
	kssh "cat $BK/fixup.orig 2>/dev/null || cat $BK/none" </dev/null >"$SAVE/fixup.orig"
	theirs=$(kssh "sha256sum $BK/fixup.orig 2>/dev/null || sha256sum $BK/none" </dev/null | cut -d' ' -f1)
	[ "$(sum "$SAVE/fixup.orig")" = "$theirs" ] || die "the copy of the old hook on the Mac is not identical (sha256sum)"
	say "copy of the old hook, compared: $SAVE/fixup.orig"
	dev d_prepare
	dev d_keys "$MAC_KEY"
	dev d_wifi
	put "$HERE/device/stage.sh" $B/boot/stage.sh
	put "$HERE/device/fixup" $B/boot/fixup
	dev d_sum_away
	say "sending the image, about $IMAGE_MB MB"
	put "$IMAGE" $DRIVE/kindle-os.img
	dev d_activate "$IMAGE_SUM" "$MAC_KEY"
	say "$(date '+%F %T') | $IMAGE_SUM | $IMAGE" >>"$SAVE_ROOT/installed-image.txt"
	say "recorded in $SAVE_ROOT/installed-image.txt"
	if [ -z "$RESTART" ]; then
		say "The install itself is complete. swyr starts at the next restart. Log in from this Mac within 10 minutes of that start: one start nobody logs in to goes back to Amazon's system."
		say "Next step, with swyr running: install-a.sh --confirm"
		return 0
	fi
	if ! restart_and_wait; then
		say "The install itself is complete, but no login came back within 25 minutes, so this start did not prove good."
		say "swyr goes back to Amazon's system by itself when nobody has logged in 10 minutes after its start. Until --confirm has finished, one start like that is enough."
		say "Nobody has to do anything at the Kindle. Look again in an hour. What is needed is power on the cable and this Mac."
		die "not confirmed. Once a login works, the reason is in $B/log/boot.log"
	fi
	STATE=$(dev d_state)
	case "$STATE" in
	system=swyr*) say "swyr is running: $STATE"; say "Next step: install-a.sh --confirm. It needs $GOOD good starts in a row before a start counts without a login." ;;
	*) dev d_why; die "The install itself is complete, but Amazon's system is running, not swyr. Its reason is above" ;;
	esac
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
