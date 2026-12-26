#!/bin/sh
# proof-net.sh on | mark | nodrivers | off       runs on the Kindle, in Amazon's system or in swyr on Amazon's kernel
# The net under prove-kernel.sh, on Amazon's partition 1, only for the time of the proof.
#   on     a start-up job that acts only under our kernel: if Amazon's start-up has not come as far as swyr's boot
#          switch 4 minutes after the start, it restarts. The slot holds Amazon's kernel, so that comes next.
#          When swyr has taken over and said its word to the chip's watchdog ("always", kernel/RESCUE.txt), the job writes that down in
#          /run/kos/proof-word and gives the start 30 minutes instead: whatever happens to swyr, its login or the Mac, the chip restarts then.
#          It waits for that word as long as the boot switch works or swyr has the device, and gives what is left of the 30 minutes when the word is said again.
#          Sleep would stop that clock, and swyr only sleeps without power from the cable. So when the power goes, the job restarts at once.
#          With the word it also puts BOOT_STOCK on the books drive. Every end of the start from then on is Amazon's system, kept awake. Without that
#          file swyr would come on Amazon's kernel, and without power from the cable it falls asleep: no login until somebody presses the button.
#   mark   an empty stand-in for /usr/sbin/kos-health. Rescue then counts starts (init, decide), and with tries at 3 it
#          stays in rescue without a file RESCUE. So its own 10 minute way out works, which RESCUE would block for ever.
#   nodrivers  hides the index of our kernel's drivers, if they are there. Rescue then has to refuse to start Amazon's system
#          (init, test B). add-drivers.sh makes a new index afterwards
#   off    all of it away again
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
no() { echo "REFUSED: $*" >&2; exit 3; }
P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock
J=$P/etc/upstart/kos-proof.conf
M=$P/usr/sbin/kos-health
L=$P/lib/modules/2.6.31-rt11-kos/modules.dep
grep -q '^Kindle ' "$P/etc/prettyversion.txt" 2>/dev/null || no "Amazon's system is not on partition 1"
mount -o remount,rw "${P:-/}" || no "the system partition did not open for writing"
rc=0
case "$1" in
on)
	cat >"$J" <<'JOB'
# Put here by swyr's prove-kernel.sh, taken away by it again. Does nothing under Amazon's kernel.
start on startup
script
  case "$(uname -r)" in 2.6.31-rt11-kos*) ;; *) exit 0 ;; esac
  F=/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed
  c=/sys/devices/platform/aplite_charger.0/connected
  up() { cut -d. -f1 /proc/uptime; }
  i=0
  while :; do
    sleep 5
    hash -r
    i=$((i + 1))
    if [ -e /run/kos/boot.env ]; then	# swyr has the device. However late its word comes
      [ "$(cat $F 2>/dev/null)" != always ] || break
      continue
    fi
    [ ! -e /var/run/kos-switch ] || continue	# the boot switch works, it has its own limit
    [ $i -ge 48 ] || continue
    sleep 5				# the change of roots may lie between the two looks
    [ ! -e /run/kos/boot.env ] || continue
    sync &
    sleep 10
    reboot -n -f
    exit 0
  done
  echo always >/run/kos/proof-word
  end=$(($(up) + 1800))
  echo 1800 >$F || :
  while :; do
    # From here on the next start is Amazon's system, whatever ends this one. In a shell of its own: a drive that is read only must not end the job
    if [ ! -e /mnt/us/BOOT_STOCK ]; then
      ( : >/mnt/us/BOOT_STOCK ) 2>/dev/null || :
      [ ! -e /mnt/us/BOOT_STOCK ] || sync &
    fi
    sleep 3
    if [ "$(cat $F 2>/dev/null)" = always ]; then	# said again, by a service that was started anew: what is left of the 30 minutes
      n=$((end - $(up)))
      [ $n -gt 0 ] || n=1
      echo $n >$F || :
    fi
    [ "$(cat $c 2>/dev/null)" = 0 ] || continue
    sleep 2
    [ "$(cat $c 2>/dev/null)" != 0 ] || break
  done
  rm -f /run/kos/healthy
  sync &
  sleep 5
  busybox reboot -n -f
end script
JOB
	grep -q '^end script$' "$J" || rc=1 ;;
mark) { : >"$M" && [ -f "$M" ] && [ ! -s "$M" ]; } || rc=1 ;;
nodrivers)
	[ ! -e "$L" ] || mv -f "$L" "$L.away" || rc=1
	[ ! -e "$L" ] || rc=1 ;;
off)
	if [ -e "$L" ]; then rm -f "$L.away"; elif [ -e "$L.away" ]; then mv -f "$L.away" "$L" || rc=1; fi
	rm -f "$J"
	[ -s "$M" ] || rm -f "$M"		# only the empty stand-in, never a real program
	{ [ ! -e "$J" ] && [ ! -e "$M" ]; } || rc=1 ;;
*) rc=1 ;;
esac
sync
mount -o remount,ro "${P:-/}" || echo "note: the system partition stays writable until the next restart"
[ $rc = 0 ] || no "$1 did not work"
echo "proof net: $1"
exit 0
