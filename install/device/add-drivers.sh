#!/bin/sh
# add-drivers.sh VERSION: unpacks our kernel's drivers from boot/modules.tar beside the stock ones on
# partition 1 and indexes them. Works from Amazon's system and from swyr in stage A.
# Without this the stock start-up never gets as far as our boot switch: it waits for the fuse driver.
# The index must be made with the Kindle's own depmod. The one from the build has short paths this
# old modprobe cannot use.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
REL=$1
no() { echo "REFUSED: $*" >&2; exit 3; }
case "$REL" in 2.6.31-rt11-kos*) ;; *) no "not a version of ours: $REL" ;; esac
P=; [ ! -e /run/kos/boot.env ] || P=/run/kos/stock		# where Amazon's system is
T=$P/var/local/kindle-os/boot/modules.tar
[ -s "$T" ] || no "$T is missing"
[ -f "$P/etc/prettyversion.txt" ] || no "Amazon's system is not on partition 1"
f=$(df -k "${P:-/}" | awk 'END {print int($(NF - 2) / 1024)}')
[ "$f" -ge 5 ] || no "only $f MB free on the system partition, 5 needed"

mount -o remount,rw "${P:-/}" || no "the system partition did not open for writing"
rc=0
tar -xf "$T" -C "${P:-/}" && chroot "${P:-/}" /sbin/depmod -a "$REL" || rc=1
sync
mount -o remount,ro "${P:-/}" || echo "note: the system partition stays writable until the next restart"
[ $rc = 0 ] || no "the drivers did not unpack"
for m in fuse g_file_storage; do
	p=$(grep "/$m.ko:" "$P/lib/modules/$REL/modules.dep" | cut -d: -f1)
	[ -n "$p" ] && [ -s "$P$p" ] || no "driver $m is missing from the index for $REL"
done
rm -f "$T"
echo "drivers for $REL are in place"
