# On the Kindle, sent by the jobs: changes nothing. May this job run, and does the Kindle stay awake for it? "any" or "amazon": which system it needs
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
no() { echo "REFUSED: $*"; exit 3; }
grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "this is not a Paperwhite 1"
[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || no "only under Amazon's kernel, this is $(uname -r)"
[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || no "no power from the cable. With it swyr does not fall asleep"
if [ -e /run/kos/boot.env ]; then
	[ "$1" = any ] || no "swyr is running, this job needs Amazon's system: a file BOOT_STOCK on the books drive and a restart"
	echo "guard: swyr on Amazon's kernel, on the cable"; exit 0
fi
s=/var/local/kindle-owner-spare
[ -x $s/stay-awake ] && grep -qF "$s/start" /etc/crontab/root || no "nothing keeps Amazon's system awake. make-persistent.sh --add-awake first"
u=$(cut -d. -f1 /proc/uptime)
[ "$u" -ge 300 ] && grep -q 'code 0$' /var/run/kindle-owner-awake 2>/dev/null || no "not yet: up for $u s, the keep-awake job has not said its word"
[ "$(timeout -t 20 lipc-get-prop com.lab126.powerd preventScreenSaver 2>/dev/null)" = 1 ] || no "Amazon's power service does not keep awake"
c=$(cat /sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity); c=${c%%[!0-9]*}
[ "$1" = any ] || [ "${c:-0}" -ge 50 ] || no "battery at ${c:-?} %, 50 needed"
echo "guard: Amazon's system, up for $u s, kept awake, battery ${c:-?} %"
