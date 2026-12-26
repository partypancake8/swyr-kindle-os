#!/bin/sh
# Pretend programs for the test: the radio, its driver, DHCP and the clock. Linked under each name.
W=/tmp/wpa; mkdir -p $W
me="${0##*/}"
echo "$me $*" >>/tmp/stubs.log
stay() { tail -f /dev/null </dev/null >/dev/null 2>&1 & echo $! >"$1"; }
case "$me" in
modprobe)
	case "$*" in
	*-r*ar6003*) rm -f /sys/class/net/wlan0/carrier /sys/class/net/wlan0/operstate; rmdir /sys/class/net/wlan0 ;;
	*ar6003*) mkdir -p /sys/class/net/wlan0; echo 1 >/sys/class/net/wlan0/carrier; echo up >/sys/class/net/wlan0/operstate ;;
	esac ;;
wpa_supplicant)
	while [ $# -gt 0 ]; do case "$1" in -c) conf="$2" ;; -P) pid="$2" ;; esac; shift; done
	cp "$conf" $W/conf
	stay "$pid"
	: >$W/on
	sed -n 's/^\tssid=//p' $W/conf | head -1 >$W/ssid ;;
wpa_cli)
	[ "$1" = -p ] && shift 4
	if [ "$1" = -B ]; then
		stay "$3"
		echo "$5" >$W/action
		[ -s $W/ssid ] && "$5" wlan0 CONNECTED </dev/null >/dev/null 2>&1 &
		exit 0
	fi
	[ -e $W/on ] || exit 1
	case "$1" in
	ping) echo PONG ;;
	scan|enable_network) echo OK ;;
	reconfigure) cp /run/kos/wpa_supplicant.conf $W/conf; echo OK ;;
	terminate) rm -f $W/on $W/ssid; echo OK ;;
	disconnect) rm -f $W/ssid; echo OK ;;
	select_network)
		sed -n 's/^\tssid=//p' $W/conf | sed -n "$(($2 + 1))p" >$W/ssid
		if grep -q wrongwrong $W/conf; then rm -f $W/ssid; echo OK; exit 0; fi	# the access point refuses this key
		"$(cat $W/action)" wlan0 CONNECTED </dev/null >/dev/null 2>&1; echo OK ;;
	scan_results)
		echo "bssid / frequency / signal level / flags / ssid"
		printf '02:00:00:00:00:01\t2412\t-50\t[WPA2-PSK-CCMP][ESS]\tHome \\"5\\" net\n'
		printf '02:00:00:00:00:02\t2437\t-80\t[ESS]\tcaf\\xc3\\xa9\n' ;;
	status)
		if [ -s $W/ssid ]; then
			printf 'bssid=02:00:00:00:00:01\nssid=%s\nid=0\nkey_mgmt=WPA2-PSK\nwpa_state=COMPLETED\n' \
				"$(printf "$(sed 's/../\\x&/g' $W/ssid)" | sed 's/"/\\"/g')"
		else echo wpa_state=INACTIVE; fi ;;
	esac ;;
kos-wifi-ask) echo 2 ;;	# the chip answers
udhcpc)
	export interface=wlan0 ip=10.9.8.7 subnet=255.255.255.0 router="" dns=10.9.8.1
	/usr/share/udhcpc/default.script bound ;;
esac
exit 0
