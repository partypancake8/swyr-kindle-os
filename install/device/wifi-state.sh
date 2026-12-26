#!/bin/sh
# wifi-state.sh		lib.sh (wifi_state) sends it over the login. Only in swyr. What the image itself knows about its wifi, in one line of words and numbers:
#   wifi: address=yes|none switched=on|off driver=yes|no chip=well|failed supplicant=yes|no saved=N heard=N reach=N
#   saved: networks in swyr's own list. heard: networks that three scans found. reach: how many of the saved ones are among them
# lib.sh (wifi_away) takes it for "no saved network in reach" only when all of it fits. No name and no key leaves the Kindle: the names are compared here.
# It asks kos-wifi, which every change of the wifi goes through. A wifi that was switched off or parted on purpose stays so: then nothing is scanned.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
[ -e /run/kos/boot.env ] && [ -x /usr/sbin/kos-wifi ] || { echo "wifi: swyr does not run"; exit 3; }
W=/usr/sbin/kos-wifi
on=on; for f in wifi-off wifi-parted wifi-resume; do [ ! -e /run/kos/$f ] || on=off; done
saved=$($W saved | cut -d' ' -f1 | tr 'A-F\n' 'a-f ')
all=
if [ $on = on ]; then for i in 1 2 3; do
	$W scan >/dev/null 2>&1
	all="$all$($W results)
"
done; fi
# With no saved network in reach kos-wifi-keep starts wpa_supplicant again from time to time, and once the driver too. For some seconds one of them is not there then,
# although nothing is wrong. So "no" is what 30 s of looking have found, both in the same look. Counted by the clock too: a wpa_supplicant that hangs takes 10 s to say nothing
look() {
	d=no; ! grep -q '^ar6003 ' /proc/modules || [ ! -d /sys/class/net/wlan0 ] || d=yes
	s=no; ! $W status | grep -q '^wpa_state=' || s=yes
	[ $d$s = yesyes ]
}
up() { cut -d. -f1 /proc/uptime 2>/dev/null; }
i=0; from=$(up); until look || [ $on = off ] || [ $i -ge 30 ] || [ $(($(up) - from)) -ge 30 ]; do i=$((i + 1)); sleep 1; done
c=failed; $W failed >/dev/null 2>&1; [ $? != 1 ] || [ -e /run/kos/wifi-failed ] || c=well		# 1: it has not
a=none; ! ip addr show dev wlan0 2>/dev/null | grep -q '^ *inet ' || a=yes
# A line of the results: address, frequency, strength, flags, name, with a tab between them. The name is written the way wpa_supplicant 2.10 does (printf_encode),
# the list has it in hex
printf '%s' "$all" | awk -F '\t' -v saved="$saved" -v l="wifi: address=$a switched=$on driver=$d chip=$c supplicant=$s" '
	BEGIN {
		for (i = 32; i < 127; i++) hex[sprintf("%c", i)] = sprintf("%02x", i)
		esc["n"] = "0a"; esc["r"] = "0d"; esc["t"] = "09"; esc["e"] = "1b"; esc["\\"] = "5c"; esc["\""] = "22"
		n = split(saved, x, " "); for (i = 1; i <= n; i++) mine[x[i]] = 1
	}
	$1 ~ /^[0-9a-f][0-9a-f]:/ {
		if (!($1 in seen)) { seen[$1] = 1; heard++ }
		h = ""
		for (i = 1; i <= length($5); i++) {
			k = substr($5, i, 1)
			if (k != "\\") { h = h hex[k]; continue }
			k = substr($5, ++i, 1)
			if (k == "x") { h = h tolower(substr($5, i + 1, 2)); i += 2 } else h = h esc[k]
		}
		if (h in mine && !(h in near)) { near[h] = 1; reach++ }
	}
	END { print l " saved=" n + 0 " heard=" heard + 0 " reach=" reach + 0 }'
