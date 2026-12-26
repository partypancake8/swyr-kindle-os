#!/bin/sh
# Stage D on the Kindle. Replaces Amazon's diagnostics system, and can put it back.
#   replace-diags.sh kernel FILE    FILE into the diagnostics kernel area, the rest of that area empty
#   replace-diags.sh part - SHA256  what comes in (64 MB) over partition 2. It is not kept anywhere: /tmp has 32 MB
#   replace-diags.sh part-empty     partition 2 empty
# FILE.sha256 must lie beside FILE. Each area is read back as a whole afterwards. The only places this can write are blocks 3649 to 7232 of
# 4096 bytes (byte 0xE41000 up to the waveform area at 0x1C41000) and partition 2.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
DISK=/dev/mmcblk0
PART=/dev/mmcblk0p2
KSEEK=3649
KMAX=3584
PMAX=16384
no() { echo "nothing written: $*"; exit 3; }
read_sum() { sha256sum | cut -d' ' -f1; }
fresh() { sync; echo 3 >/proc/sys/vm/drop_caches; }

grep -q 'MX50 YOSHIME' /proc/cpuinfo || no "this is not a Paperwhite 1"
[ "$(cat /sys/block/mmcblk0/mmcblk0p2/start)" = 782336 ] && [ "$(cat /sys/block/mmcblk0/mmcblk0p2/size)" = 131072 ] || no "partition 2 is not where it should be"
grep -q '^/dev/mmcblk0p2 ' /proc/mounts && no "partition 2 is in use"
WHAT=$1; FILE=$2
wrong() { echo "WRITING FAILED: $* $(cat $SAID 2>/dev/null)"; echo "The main system is not affected. Run this again."; exit 1; }
SAID=${0%/*}/dd.txt
if [ "$WHAT" = kernel ]; then
	[ -s "$FILE" ] && [ -s "$FILE.sha256" ] || no "$FILE or its checksum is missing"
	WANT=$(cut -d' ' -f1 "$FILE.sha256")
	[ "$(read_sum <"$FILE")" = "$WANT" ] || no "$FILE is damaged"
	SIZE=$(stat -c %s "$FILE")
	[ $((SIZE % 4096)) -eq 0 ] || no "$FILE is not padded to whole blocks"
	N=$((SIZE / 4096))
fi

case "$WHAT" in
kernel)
	[ "$N" -gt "$KMAX" ] && no "$FILE is larger than the area"
	[ "$(hexdump -v -n 4 -e '4/1 "%02x"' "$FILE")" = 27051956 ] || no "$FILE is not a kernel image"
	WANT=$({ cat "$FILE"; dd if=/dev/zero bs=4096 count=$((KMAX - N)) 2>/dev/null; } | read_sum)
	dd if="$FILE" of="$DISK" bs=4096 seek="$KSEEK" conv=notrunc 2>$SAID || wrong "the kernel."
	[ "$N" -eq "$KMAX" ] || dd if=/dev/zero of="$DISK" bs=4096 seek=$((KSEEK + N)) count=$((KMAX - N)) conv=notrunc 2>$SAID || wrong "the empty rest behind the kernel."
	fresh
	GOT=$(dd if="$DISK" bs=4096 skip="$KSEEK" count="$KMAX" 2>/dev/null | read_sum) ;;
part)
	WANT=${3:-}
	[ "$FILE" = - ] && [ ${#WANT} -eq 64 ] || no "usage: replace-diags.sh part - SHA256"
	dd of="$PART" bs=4096 seek=0 count="$PMAX" iflag=fullblock conv=notrunc 2>$SAID || wrong "partition 2."
	fresh
	GOT=$(dd if="$PART" bs=4096 count="$PMAX" 2>/dev/null | read_sum) ;;
part-empty)
	dd if=/dev/zero of="$PART" bs=4096 seek=0 count="$PMAX" conv=notrunc 2>$SAID || wrong "partition 2."
	fresh
	WANT=$(dd if=/dev/zero bs=4096 count="$PMAX" 2>/dev/null | read_sum)
	GOT=$(dd if="$PART" bs=4096 count="$PMAX" 2>/dev/null | read_sum) ;;
*) no "usage: replace-diags.sh kernel FILE | part - SHA256 | part-empty" ;;
esac
rm -f $SAID
[ "$GOT" = "$WANT" ] || { echo "WRITTEN, BUT WHAT WAS READ BACK DIFFERS. The main system is not affected. Run this again."; exit 1; }
echo "$WHAT: written and read back, sha256 $GOT"
