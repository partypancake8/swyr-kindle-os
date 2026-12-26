#!/bin/bash
# Job B: reads the part of the kernel slot behind Amazon's kernel, slot bytes 4849664 to 14680063 (blocks 1249 to 3648 of the storage
# chip), twice, and says whether anything uses it.   usage: rest.sh [login options]
# Reading only: nothing is sent to the Kindle but the commands, nothing written, nothing restarted. About a minute. Under Amazon's system or swyr of stage A.
# Code 0: unused. 2: old data, run it again after some restarts. 1: something writes there. The reads are kept and compared with every later one.
. "$(dirname "$0")/common.sh"
find_login; guard any || exit 3
F=$OUT/rest-$NOW; R='dd if=/dev/mmcblk0 bs=4096 skip=1249 count=2400 2>/dev/null'
[ "$(kssh 'dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum' </dev/null | cut -d' ' -f1)" = 898a5d0d2c0903643b1149c1f134be89 ] || die "the slot does not start with Amazon's kernel, whole"
kssh "$R" </dev/null >"$F.bin"; [ "$(stat -f %z "$F.bin")" = 9830400 ] || die "the read was cut off"
two=$(kssh "echo 3 >/proc/sys/vm/drop_caches; $R | sha256sum" </dev/null | cut -d' ' -f1)
[ "$two" = "$(sum "$F.bin")" ] || die "a second read from the chip, moments later, is different: $F.bin"
boot_id >"$F.boot"; say "read twice, the same: $F.bin"
who=$(kindle) || die "$who"; say "$who" | tee "$F.txt"
python3 -B "$GATE/jobs/rest-check.py" "$F.bin" | tee -a "$F.txt"; exit "${PIPESTATUS[0]}"
