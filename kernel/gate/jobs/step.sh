# On the Kindle, sent by mark.sh: one step of the mark test. Everything lies in memory, the slot is never touched.
#   arm             the net, the module, and the mark as it is now, "MARK word name"
#   write HEX       writes it and reads it back
#   ordered | chip | crash | timeout    restarts. The login ends here. timeout: the chip's time runs out, as in a hang
#   disarm          the net and the module away. Code 0 only if no net is left
#   end HEX         the mark as it was before the job, then disarm
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
J=/dev/shm/kos-gate-job; M=/proc/kos-gate
no() { echo "REFUSED: $*"; exit 3; }
[ "$(uname -r)" = 2.6.31-rt11-lab126 ] && [ ! -e /run/kos/boot.env ] && grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "Amazon's system on the Paperwhite 1 only"
disarm() {
	[ ! -d $J ] || : >$J/off
	[ ! -e $M ] || rmmod kos_gate
	[ "$(nets)" = 0 ] || sleep 7
	[ "$(nets)" = 0 ] || no "the net is still there, the Kindle restarts within 4 minutes"
	[ ! -d $J ] || { ( cd $J && rm -f net off net.sh kos_gate-amazon.ko kos_crash.ko ); rmdir $J; }
	echo "net and module are away"
}
nets() { ps ax | grep -c '[k]os-gate-job/net.sh'; }
case $1 in
arm)
	[ -e /mnt/us/BOOT_STOCK ] || no "no BOOT_STOCK, the net would start swyr"
	rm -f $J/net $J/off
	setsid /bin/sh $J/net.sh >/dev/null 2>&1 </dev/null &
	usleep 1500000
	[ -s $J/net ] && [ "$(nets)" -ge 3 ] || { : >$J/off; no "the net is not whole"; }
	cat $J/net
	[ -e $M ] || insmod $J/kos_gate-amazon.ko || { : >$J/off; no "the module does not load"; }
	echo "MARK $(cat $M)"
	echo "RESET $(grep -o 'reset=[a-z_]*' /var/log/messages | tail -n 1)" ;;
write)
	echo "word $2" >$M || no "the register did not take it"
	sleep 2; echo "MARK $(cat $M)" ;;
ordered) sync; ( usleep 500000; reboot -n -f ) >/dev/null 2>&1 </dev/null & ;;
chip) sync; ( usleep 500000; echo 1 >/sys/devices/platform/mxc_wdt.0/wdog_rst ) >/dev/null 2>&1 </dev/null & ;;
timeout)	# the driver feeds every 10 seconds only, so with 5 the chip runs out in between, as kexec-boot --chip does it
	echo 5 >/sys/devices/platform/mxc_wdt.0/mxc_wdt_timeout; sync ;;
crash)
	echo 10 >/proc/sys/kernel/panic; [ "$(cat /proc/sys/kernel/panic)" = 10 ] || no "a crash would not restart"
	sync; ( usleep 500000; insmod $J/kos_crash.ko ) >/dev/null 2>&1 </dev/null & ;;
end)
	echo "word $2" >$M || no "the mark could not be put back, the net restarts the Kindle"
	sleep 2; echo "MARK $(cat $M)"; disarm ;;
disarm) disarm ;;
esac
exit 0
