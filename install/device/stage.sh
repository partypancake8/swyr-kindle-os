#!/bin/sh
# swyr boot switch. Run by /var/local/system/fixup on every start of the stock system
# partition, before the screen, the books drive and every Amazon service.
# Either it never returns (swyr runs from RAM and owns the device) or it undoes what it
# did and exits 0, and the stock system starts as if nothing had happened.
#
# The first thing it does is count this start in tries, before anything that could hang. swyr
# deletes tries again when the start proved good (kos-health in the image: a root login from
# another machine, or /data/trust-boot). At three the switch does nothing and stock starts.
#
# Goes to stock when: the switch is off, tries is 3 or cannot be written, a file BOOT_STOCK is
# at the top of the USB drive, the image is missing or does not mount, or any step fails.
# While boot/trial exists (from install-a.sh until its --confirm step removes it) a start counts
# as three, so one start that does not prove good is enough to go back to stock. kos-health in the
# image writes 3 itself when nobody logged in, so without trust-boot that holds after it as well.
# Time limits: 5 minutes for the switch itself, then kos-health's own (10 minutes), and behind
# that 15 minutes here in case kos-health does not run. Each ends in a restart.
# With our own kernel (stage B) "go to stock" means a restart: Amazon's kernel lies whole in the slot, behind the gate (kernel/gate/GATE.txt), which takes it
# after a start of ours that nobody called good. All 1184 blocks are compared for that. If they are not right, the stock kernel is written back first.
# The gate's mark is not touched here, whatever became of the start.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
D=/var/local/kindle-os
R=/mnt/rwfs			# empty folder on the stock system, our root is built here
USERDEV=/dev/mmcblk0p4
UL=/dev/loop/0			# free this early: the stock drive job uses it later
IL=/dev/loop/1
IMAGE=kindle-os/kindle-os.img	# below /mnt/us
TAKEOVER=300			# seconds the switch may take
WAIT=900			# seconds until swyr must have proved good, longer than kos-health's limit
RUNNING=/var/run/kos-switch	# exists while the switch works, in RAM
LAST=/var/run/kos-switch-last	# made once, by the limit before it orders its restart or by stock before it writes a kernel: the other one keeps still
LOG=$D/log/boot.log
REL=$(uname -r)
frozen=; ul=; il=; counted=; away=

# The diagnostics system (partition 2) also mounts this partition. Leave it alone.
grep -q 'root=/dev/mmcblk0p1' /proc/cmdline || exit 0
case "$REL" in 2.6.31-rt11-lab126) STAGE=A ;; *) STAGE=B ;; esac
[ -f $D/boot/enabled ] || [ $STAGE = B ] || exit 0

# Count this start. The number is on the chip, and read back, before anything else happens.
n=0
[ ! -f $D/tries ] || n=$(cat $D/tries)
case "$n" in 0|1|2) ;; *) n=3 ;; esac		# an empty or damaged counter counts as full
if [ -f $D/boot/enabled ] && [ "$n" -lt 3 ]; then
	new=$((n + 1)); [ ! -f $D/boot/trial ] || new=3
	echo $new >$D/tries.new && sync && mv -f $D/tries.new $D/tries && sync
	[ "$(cat $D/tries 2>/dev/null)" = "$new" ] && counted=1
fi

# Under our kernel the chip's watchdog restarts a start that does not write "always" here within 300 s (kernel/RESCUE.txt), and rescue counts the
# starts that never got this far in unheard. This one did. The word itself is said in stock, where Amazon's start-up may go on or a
# kernel is written. swyr says it for itself, and a plain restart is better off with the chip behind it. Amazon's kernel has no such file.
WORD=/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed
[ ! -e $WORD ] || { rm -f $D/unheard; sync; }

# The same clock as swyr. Amazon's system has a fixed distance of its own (which need not be the right one), so its
# date is told the rule of swyr's time zone. The rule is the last line of the zone's file in the image, kept from the last start.
RULE=UTC0	# UTC, swyr's own default
[ ! -s $D/boot/tz-rule ] || RULE=$(cat $D/boot/tz-rule)
log() { echo "$(TZ=$RULE date '+%Y-%m-%d %H:%M:%S') stage $STAGE, $(cut -d. -f1 /proc/uptime) s after power on: $*" >>$LOG; }

setting() { [ ! -e "/proc/sys/kernel/$1" ] || echo "$2" >"/proc/sys/kernel/$1"; }
undo() {
	cd /
	[ -z "$frozen" ] || { kill -CONT $frozen; initctl start --no-wait syslog; initctl start --no-wait cron; }
	for m in data dev sys proc opt/koreader lib/modules/$REL run/kos/img; do
		grep -q " $R/$m " /proc/mounts && umount $R/$m
	done
	[ -z "$il" ] || losetup -d $IL		# before the drive: the image is a file on it
	grep -q " $R/mnt/us " /proc/mounts && umount $R/mnt/us
	[ -z "$ul" ] || losetup -d $UL
	grep -q " $R " /proc/mounts && umount $R
}
clean() {	# is everything we attached gone again?
	grep -q " $R" /proc/mounts && return 1
	[ -z "$ul" ] || ! losetup $UL >/dev/null 2>&1
}
restart() {	# does not wait for ever for stuck storage
	( sync & )
	sleep 10
	reboot -n -f
	sleep 60
}
# This script only runs while partition 1 is Amazon's. Under our kernel the rescue system must not find a copy it could write there. Where
# the books drive is mounted anyway that is one line below. This is for every exit before that: it looks at the drive for a moment,
# read only unless the file is there, and is not waited for longer than 40 s, because the kernel that is written back next matters more.
away_first() {
	[ -z "$away" ] && ! grep -q " $R " /proc/mounts || return 0
	away=1
	rm -f /var/run/kos-away
	(
		(
			settled modules
			o=$(hexdump -v -s 454 -n 4 -e '1/4 "%u"' $USERDEV)
			case "$o" in ''|0|*[!0-9]*) exit ;; esac
			losetup -o $((o * 512)) $UL $USERDEV || exit
			if mount -t vfat -o ro,utf8,shortname=mixed $UL $R; then
				if [ -e $R/$IMAGE.sha256 ]; then
					mount -o remount,rw $R
					mv -f $R/$IMAGE.sha256 $R/$IMAGE.sha256.away
					sync
				fi
				umount $R
			fi
			losetup -d $UL
		)
		: >/var/run/kos-away
	) </dev/null >/dev/null 2>&1 &
	w=0
	while [ ! -e /var/run/kos-away ] && [ $w -lt 40 ]; do sleep 1; w=$((w + 1)); done
	[ -e /var/run/kos-away ] || log "the books drive did not answer in 40 s"
}
# Is Amazon's kernel whole in the slot? Behind a gate, which has a name of its own, its first sector lies at slot byte 4849664. The version in the first block says
# nothing: the gate has it as well, and with a damaged kernel behind it every restart would end here again.
amazons() {
	at=520; [ "$(dd if=/dev/mmcblk0 bs=1 skip=266272 count=9 2>/dev/null)" != "swyr gate" ] || at=9992
	[ "$({ dd if=/dev/mmcblk0 bs=512 skip=$at count=1; dd if=/dev/mmcblk0 bs=512 skip=521 count=9471; } 2>/dev/null | md5sum | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ]
}
stock() {
	log "stock system, because $*"
	undo >/dev/null 2>&1
	if [ $STAGE = B ]; then
		if amazons; then
			log "our kernel was only started for a test, Amazon's is whole in the slot, restarting"	# prove-kernel.sh knows this switch by these words
			restart
		fi
		if ! mkdir $LAST 2>/dev/null && [ -d $LAST ]; then
			log "the limit of $TAKEOVER s has ordered a restart already, so no kernel is written now, the next start does it"
			restart
		else	# from here on nothing restarts the Kindle but this: not the limit, not a crash, not the chip
			setting panic 0; setting softlockup_panic 0
			[ ! -e $WORD ] || echo always >$WORD
			away_first
			if /bin/sh $D/boot/restore-kernel.sh >>$LOG 2>&1; then
				log "stock kernel is back, restarting"
				restart
			fi
			log "could not write the stock kernel back, going on with the present one"
		fi
	elif ! clean; then
		log "the drive could not be let go, restarting so that the stock system gets it clean"
		echo 3 >$D/tries; sync
		restart
	fi
	setting panic 0; setting softlockup_panic 0
	rm -f $RUNNING
	sync
	exit 0
}
settled() {	# wait until a stock start-up job has finished, 20 s at most
	i=0
	while [ $i -lt 40 ]; do
		initctl status "$1" 2>/dev/null | grep -q 'stop/waiting' && return 0
		usleep 500000; i=$((i + 1))
	done
	return 1
}

mkdir -p $D/log
[ ! -d $LAST ] || rmdir $LAST		# of an earlier start, if this folder is not in RAM
[ ! -f $LOG ] || [ "$(wc -c <$LOG)" -lt 200000 ] || mv -f $LOG $LOG.old
[ -f $D/boot/enabled ] || stock "swyr is switched off"
[ "$n" -ge 3 ] && stock "the starts before this one did not prove good (to try again run install-a.sh, or delete $D/tries and the file BOOT_STOCK on the drive)"
[ -n "$counted" ] || stock "this start could not be counted, $D/tries was not written"

# A crashed kernel restarts by itself from here on, and a hang of this script ends in a restart.
setting panic 10
setting softlockup_panic 1
: >$RUNNING
(
	s=0; in=
	while :; do
		hash -r				# the programs change with the root
		sleep 5
		s=$((s + 5))
		if [ -e /run/kos/boot.env ]; then	# swyr has taken over, its root is ours now
			[ -n "$in" ] || { in=1; s=0; }	# the longer limit counts from here
			[ -e /run/kos/healthy ] && exit 0
			[ $s -lt $WAIT ] && continue
			echo "not proved good after $WAIT s, restarting" >>/data/log/boot.log
			cp /run/kos/init.log /data/log/init-failed.log
			( sync & )
			sleep 10
			busybox reboot -n -f
		else
			[ -e $RUNNING ] || exit 0	# back to stock
			[ $s -lt $TAKEOVER ] && continue
			mkdir $LAST 2>/dev/null || [ ! -d $LAST ] || exit 0	# a kernel is being written, no restart in the middle of it
			echo "the boot switch hangs after $TAKEOVER s, restarting" >>$LOG
			restart
		fi
		sleep 60
	done
) </dev/null >/dev/null 2>&1 &

# The books drive: a FAT32 volume inside partition 4, behind a small partition table of its own.
OFF=$(hexdump -v -s 454 -n 4 -e '1/4 "%u"' $USERDEV)
case "$OFF" in ''|0|*[!0-9]*) stock "no volume found inside $USERDEV" ;; esac
OFF=$((OFF * 512))
settled modules || stock "the stock driver job did not finish"
settled network || log "the stock network job did not finish"
mount -t tmpfs -o size=100m,mode=755 tmpfs $R || stock "no RAM disk"
mkdir -p $R/mnt/us $R/run/kos/img $R/run/kos/stock
losetup $UL >/dev/null 2>&1 && stock "$UL is in use"
losetup $IL >/dev/null 2>&1 && stock "$IL is in use"
losetup -o $OFF $UL $USERDEV || stock "the drive did not attach"
ul=1
if [ -e $D/boot/entered ] || [ ! -e /var/local/system/vfat_shutdown ]; then
	fsck.vfat -a $UL >$D/log/fsck-boot.log 2>&1
	[ $? -le 1 ] || stock "the drive needs a repair the stock system should do"
fi
: >$D/boot/entered
: >/var/local/system/vfat_fsck	# the stock system checks the drive the next time it runs
mount -t vfat -o rw,noatime,nodiratime,utf8,shortname=mixed,umask=0 $UL $R/mnt/us || stock "the drive did not mount"
[ $STAGE = A ] || [ ! -e $R/mnt/us/$IMAGE.sha256 ] || mv -f $R/mnt/us/$IMAGE.sha256 $R/mnt/us/$IMAGE.sha256.away
away=1
if [ -e $R/mnt/us/BOOT_STOCK ]; then	# asked for, so not a failed start
	if [ "$n" = 0 ]; then rm -f $D/tries; else echo "$n" >$D/tries; fi
	stock "BOOT_STOCK is on the drive"
fi
[ -f $R/mnt/us/$IMAGE ] || stock "$IMAGE is not on the drive"
losetup $IL $R/mnt/us/$IMAGE || stock "the image did not attach"
il=1
I=$R/run/kos/img
# As ext2, also when it was made as ext3: ext2 never reads, replays or writes a journal, and refuses an unclean one.
mount -t ext2 -o ro,noatime $IL $I || stock "the image did not mount"
zone=$(cat $D/tz 2>/dev/null)
[ -f "$I/usr/share/zoneinfo/${zone:-none}" ] || zone=UTC
rule=$(tail -n 1 "$I/usr/share/zoneinfo/$zone" 2>/dev/null)
case "$rule" in ''|*[!A-Za-z0-9+,./:\<\>-]*) ;; *) RULE=$rule; echo "$rule" >$D/boot/tz-rule ;; esac
[ -f $I/sbin/init ] && [ -x $I/bin/busybox ] && [ -d $I/opt/koreader ] || stock "the image is not ours"

# Everything except KOReader runs from RAM, so the drive can be handed to a computer.
for e in $I/*; do
	case "${e##*/}" in opt|mnt|run|proc|sys|dev|data|tmp|lost+found) continue ;; esac
	cp -a "$e" $R/ || stock "copying ${e##*/} to RAM failed"
done
mkdir -p $R/opt/koreader $R/proc $R/sys $R/dev $R/data $R/tmp $R/mnt/wfm $R/lib/modules/$REL
for e in $I/opt/*; do
	[ "${e##*/}" = koreader ] || cp -a "$e" $R/opt/ || stock "copying ${e##*/} to RAM failed"
done
if [ ! -s $R/lib/modules/$REL/modules.dep ]; then
	mount --bind /lib/modules/$REL $R/lib/modules/$REL || stock "no drivers for kernel $REL"
fi
mount --bind $I/opt/koreader $R/opt/koreader || stock "KOReader did not mount"
mount --bind $D $R/data || stock "the settings folder did not mount"
mount -t proc proc $R/proc || stock "proc did not mount"
mount -t sysfs sysfs $R/sys || stock "sys did not mount"
mount --bind /dev $R/dev || stock "dev did not mount"
cat >$R/run/kos/boot.env <<END
KOS_STAGE=$STAGE
KOS_USERDEV=$USERDEV
KOS_USEROFF=$OFF
KOS_USERLOOP=$UL
KOS_IMGLOOP=$IL
KOS_IMAGE=$IMAGE
END

log "starting swyr, counter is at $new of 3 until this start proves good"
sync

# Quiet the few stock programs that already run, open the stock firewall, change roots.
# udevd is only paused: ending its job would make the stock system take down its drives.
udevadm settle --timeout=5
frozen=$(pidof udevd)
timeout -t 5 initctl stop cron >/dev/null 2>&1
timeout -t 5 initctl stop syslog >/dev/null 2>&1
kill -STOP $frozen
iptables -P INPUT ACCEPT
iptables -F
cd $R && pivot_root . run/kos/stock || { iptables-restore </etc/sysconfig/iptables; stock "changing roots failed"; }
cd /
hash -r
# From here on / is swyr. There is no way back except a restart.
/bin/sh /sbin/init </dev/null >/run/kos/init.log 2>&1
echo "init ended with code $?, restarting" >>/data/log/boot.log
cp /run/kos/init.log /data/log/init-failed.log
( sync & )
sleep 10
busybox reboot -n -f
sleep 60
exit 0
