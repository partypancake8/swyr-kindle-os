#!/bin/sh
# On the Kindle, sent by mark.sh: restarts it after 240 s, and by the chip 20 s later, whatever became of the job, the login or the Mac. Both ways are
# proven on this Kindle. Needs no disk. A file "off" beside it ends it. What starts then is Amazon's system: BOOT_STOCK is on the drive.
trap '' 1 15
J=/dev/shm/kos-gate-job
t() { i=0; while [ $i -lt $1 ]; do sleep 5; [ ! -e $J/off ] || exit 0; i=$((i + 5)); done; }
( t 260; while :; do echo 1 >/sys/devices/platform/mxc_wdt.0/wdog_rst; sleep 5; done ) &
( t 240; reboot -n -f ) &
echo "net started at $(cut -d. -f1 /proc/uptime) s" >$J/net
wait
