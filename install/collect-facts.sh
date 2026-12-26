#!/bin/sh
# collect-facts.sh [--out FILE] [login options, see lib.sh]
# Reads, and only reads, everything the install scripts assume about this Kindle.
#
# Output: plain text. Each part starts with a line "=== NAME", then the raw output:
#   id, uptime, board (board number, platform, board name), version, uname, cmdline, bootmode,
#   partitions (/proc/partitions), starts (one line per partition: name, first sector, sectors),
#   mounts, space (df -k), modules (loaded drivers), config (/proc/config.gz or "absent"),
#   mbr, main-kernel, diags-kernel, waveform (first bytes, hexdump -C), main-kernel-md5 (stock length),
#   books (partition table inside partition 4), fixup (listing, checksum, first lines),
#   upstart (listing), upstart-md5, module-folders, swyr (our files), addresses, listening, dmesg.
# After it the Mac prints one line per assumption: "ok" or "DIFFERENT".
set -eu
SELF=$0

d_facts() {
	s() { echo "=== $1"; }
	s id; id; s uptime; cat /proc/uptime
	s board; cat /proc/board_id; echo
	( set +eu; . /etc/upstart/functions; f_platform; echo; f_board; echo ) 2>/dev/null || :
	s version; cat /etc/prettyversion.txt /etc/version.txt || :
	s uname; uname -a; s cmdline; cat /proc/cmdline
	s bootmode; idme --bootmode -s 2>/dev/null || :; echo
	s partitions; cat /proc/partitions
	s starts; for p in 1 2 3 4; do echo "p$p $(cat /sys/block/mmcblk0/mmcblk0p$p/start) $(cat /sys/block/mmcblk0/mmcblk0p$p/size)"; done
	s mounts; cat /proc/mounts; s space; df -k || :
	s modules; cat /proc/modules
	s config; if [ -e /proc/config.gz ]; then zcat /proc/config.gz; else echo absent; fi
	s mbr; dd if=/dev/mmcblk0 bs=512 count=1 2>/dev/null | hexdump -C
	s main-kernel; dd if=/dev/mmcblk0 bs=4096 skip=65 count=1 2>/dev/null | hexdump -C | sed -n 1,5p
	s diags-kernel; dd if=/dev/mmcblk0 bs=4096 skip=3649 count=1 2>/dev/null | hexdump -C | sed -n 1,5p
	s waveform; dd if=/dev/mmcblk0 bs=4096 skip=7233 count=1 2>/dev/null | hexdump -C | sed -n 1,6p
	s main-kernel-md5; dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum
	s gate; dd if=/dev/mmcblk0 bs=1 skip=266272 count=9 2>/dev/null | hexdump -C; dd if=/dev/mmcblk0 bs=4 skip=1360896 count=1 2>/dev/null | hexdump -C	# "swyr gate" in front of Amazon's kernel, and whose is the default
	s books; dd if=/dev/mmcblk0p4 bs=512 count=1 2>/dev/null | hexdump -C
	s fixup; ls -la /var/local/system/fixup || :; md5sum /var/local/system/fixup || :; sed -n 1,12p /var/local/system/fixup || :
	s upstart; ls -la /etc/upstart || :; s upstart-md5; md5sum /etc/upstart/* || :
	s module-folders; ls -la /lib/modules /lib/modules/* || :
	s swyr; ls -laR /var/local/kindle-os 2>/dev/null || echo "not installed"; tail -20 /var/local/kindle-os/log/boot.log 2>/dev/null || :
	s addresses; ifconfig -a; s listening; netstat -ltn || :
	s dmesg; dmesg
}

mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/collect-facts.sh
	. "$HERE/lib.sh"
	OUT=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --out ]; then OUT=$2; shift 2
		else die "unknown option $1"; fi
	done
	if [ -z "$OUT" ]; then mkdir -p "$SAVE_ROOT"; OUT=$SAVE_ROOT/facts-$(date +%Y%m%d-%H%M%S).txt; fi
	find_login
	dev d_facts >"$OUT" 2>&1
	say "written: $OUT"
	is() { if grep -Eq -- "$2" "$OUT"; then say "ok         $1"; else say "DIFFERENT  $1"; fi; }
	is "Wi-Fi Paperwhite 1 board number" '^(00A|016)'
	is "platform yoshime3" '^yoshime3'
	is "board celeste" '^celeste'
	is "firmware 5.6.1.1" '^Kindle 5\.6\.1\.1 '
	is "stock kernel running" '^Linux .* 2\.6\.31-rt11-lab126 '
	is "partition 1 where expected" '^p1 65536 716800$'
	is "partition 2 where expected" '^p2 782336 131072$'
	is "partition 3 where expected" '^p3 913408 131072$'
	is "partition 4 where expected" '^p4 1044480 '
	is "Amazon's 5.6.1.1 kernel in the slot, with no gate in front" '^898a5d0d2c0903643b1149c1f134be89 '
	is "boot mode main" '^main$'
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
