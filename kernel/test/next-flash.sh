#!/bin/bash
# In a throwaway container (check.sh 17 starts it, test/next.py makes /n): flash-kernel and start-note out of the ramdisk of rescue 7 on an emulated Cortex-A8, with a
# gate in the slot. usage: next-flash.sh [old|five|six]     the same with the ramdisk of rescue 4, 5 or 6, which must fail
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
fail=0; which=${1:-new}
ok() { echo "ok    flash-kernel: $*"; }
bad() { echo "FAIL  flash-kernel: $*"; fail=1; }
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-kos
mkdir /r && cd /r && cpio -idm --quiet --no-absolute-filenames </n/$which.cpio || bad "the ramdisk does not unpack"
[ -e /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc none /proc/sys/fs/binfmt_misc
[ -e /proc/sys/fs/binfmt_misc/arm ] || [ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || echo ':qemu-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-arm-static:F' >/proc/sys/fs/binfmt_misc/register
mount -t proc proc /r/proc; mkdir -p /r/tmp /r/run; for f in new other six five old amazon; do cp /n/$f.img /r/tmp/; done
chip() { { head -c 266240 /dev/zero; cat /n/$1; head -c 1000000 /dev/zero | tr '\0' '\252'; } >/r/tmp/chip; }	# chip SLOT: a new storage chip
# flash MARK WANT KERNEL ARGUMENTS...: WANT is refused, or the byte of the slot where KERNEL must be; everything else untouched. $STARTS: this Kindle's count
flash() {
	m=$1 want=$2 k=$3; shift 3; cp /r/tmp/chip /before; rm -f /r/run/hold; echo "$m" >/r/tmp/mark; echo "$STARTS" >/r/tmp/starts
	chroot /r /bin/busybox env PATH=/sbin:/bin:/usr/sbin:/usr/bin KOS_DISK=/tmp/chip KOS_MARK="$m" KOS_GATE=/tmp/mark KOS_STARTS=/tmp/starts flash-kernel "$@" >/log 2>&1; c=$?
	if [ "$want" = refused ]; then cmp -s /r/tmp/chip /before && [ $c != 0 ] && grep -q '^nothing written' /log; return; fi
	dd if=/n/$k of=/before bs=4096 seek=$((65 + want / 4096)) conv=notrunc 2>/dev/null
	cmp -s /r/tmp/chip /before && [ $c = 0 ] && [ ! -e /r/run/hold ]
}
said() { if [ $? = 0 ]; then ok "$1: $(grep -v '^try' /log | head -1 | cut -c1-150)"; else bad "$1: code $c, $(tail -1 /log)"; fi; }
t() { chip $2; flash "$3" $5 $4 /tmp/$4; said "$1"; }	# t LABEL SLOT MARK KERNEL WANT
A=4096; B=7340032; V=$(cat /n/starts); STARTS=
t "the first gate, a kernel of ours" gate1 "" other.img refused
t "the first gate, Amazon's kernel, which removes it" gate1 "" amazon.img 0
for m in "00000000 none" "06240168 trying" "06280168 failed" "06e40168 other" "06200168 once" "02345678 other"; do
	t "gate C, mark ${m#* } ${m% *}: place A, whatever runs" gateC-a "$m" other.img $A
	[ "$(cat /r/tmp/mark)" = clear ] || bad "the mark ${m#* } was not cleared, the new kernel would not be tried"
done
t "gate C, the word b" gateC-b "06240168 trying" new.img $A
# the two ways of the review to two unproven kernels (REVIEW-GATE3, M1)
chip gateC-a; flash "00000000 none" $A other.img /tmp/other.img && flash "06280168 failed" $A new.img /tmp/new.img; said "a: one update after the other, both land in place A"
chip gateC-a; flash "00000000 none" $A other.img /tmp/other.img; cmp -s <(tail -c +$((266241 + B)) /r/tmp/chip | head -c 5000000) <(head -c 5000000 /n/other.img); said "b: place B runs, somebody cleared the mark: place B is as it was"
for k in old five six amazon; do t "gate C, a kernel that may not stand behind it, $k" gateC-a "" $k.img refused; done
t "gate C, place B is damaged: nothing would stand behind the new one" gateC-torn "" other.img refused
t "gate C, Amazon's kernel in place B" gateC-amazon "" other.img refused
chip gateC-torn; flash "" $A other.img /tmp/other.img alone; said "the same with the word alone"
S=$(sha256sum </n/new.img | cut -c1-64); O=$(sha256sum </n/other.img | cut -c1-64)
last() { chip ${3:-gateC-a}; STARTS=$2; flash "00000000 none" $4 new.img --last-resort $5; said "--last-resort, $1"; STARTS=; }
last "ten good starts and the right sum" "10 started $V" gateC-a $B $S
last "place B was damaged" "12 left $V" gateC-torn $B $S
last "Amazon's kernel was there, as in the way from stage B" "10 started $V" gateC-amazon $B $S
last "nine good starts" "9 started $V" gateC-a refused $S
last "no count at all" "" gateC-a refused $S
last "the count of another kernel" "50 started #1 PREEMPT Fri Dec 25 12:00:00 UTC 2026" gateC-a refused $S
last "a count without a kernel" "50 started" gateC-a refused $S
last "another sum" "50 started $V" gateC-a refused $O
last "no sum" "50 started $V" gateC-a refused ""
last "the first gate" "50 started $V" gate1 refused $S
# ---- start-note and what partition 4 can look like. Only one layout is written to, and there only bytes 4096 to 5631
P=/r/tmp/p4; b() { printf "$2" | dd of=$P bs=1 seek=$1 conv=notrunc 2>/dev/null; }	# b BYTE TEXT
sn() { chroot /r /bin/busybox env PATH=/sbin:/bin:/usr/sbin:/usr/bin KOS_BOOKSDEV=/tmp/p4 start-note "$@" >/log 2>&1; c=$?; }
truncate -s 20M /f16; mkfs.fat -F 16 -R 1 /f16 >/dev/null; truncate -s 40M /f32; mkfs.fat -F 32 /f32 >/dev/null 2>&1
table() { head -c 48M /dev/zero >$P; b 450 "${2:-\\013}\\003\\320\\377$1\\360\\257\\052\\000"; b 510 '\125\252'; }	# table START [TYPE]: as the five reads found it on the Kindle, START as four bytes
own() { table '\020\0\0\0'; dd if=/f32 of=$P bs=512 seek=16 conv=notrunc 2>/dev/null; }
same() { cmp -s $P /p4.before; }
no_note() { cp $P /p4.before; n=0; for x in "get looks" "put looks books_2" "put dark dark_30" "put screen screen_1" clear; do set -- $x; sn $1 $2 ${3:+"$(echo $3 | tr _ ' ')"}; [ $c = 1 ] && n=$((n + 1)); done
	if same && [ $n = 5 ]; then echo "ok    start-note: $L: nothing written, $(cat /log)"; else echo "FAIL  start-note: $L: $n of 5 refused, $(cmp -l $P /p4.before | wc -l) bytes changed, $(cat /log)"; fail=1; fi; }
yes() { if [ $? = 0 ]; then echo "ok    start-note: $1"; else echo "FAIL  start-note: $1: code $c, $(cat /log)"; fail=1; fi; }
own; cp $P /own; sn put looks "books 2" && sn put dark "dark 600"; sn put screen "screen 1"; [ $c = 0 ] && [ "$(cmp -l $P /own | awk '$1 <= 4096 || $1 > 5632' | wc -l)" = 0 ] && [ "$(dd if=$P bs=512 skip=8 count=1 2>/dev/null | tr -d '\0')" = "swyr note books 2" ]; yes "partition 4 as it is on the Kindle: written, bytes 4096 to 5631 only"
sn get looks; [ "$(cat /log)" = "books 2" ]; yes "and read back"; sn clear; cmp -s $P /own; yes "clear gives back every byte"
own; b 450 '\014'; sn put looks "books 2"; [ $c = 0 ]; yes "the other FAT type, 0c, as well"
L="one FAT16 volume without a table, 454 says 63"; cp /f16 $P; b 454 '\077\0\0\0'; no_note
L="the same, and 446 to 509 look like a table"; cp /f16 $P; b 446 '\0\0\0\0\013\003\320\377\020\0\0\0\360\257\052\0'; no_note
L="the same without its jump"; b 0 '\0\0\0'; no_note
L="and without its word FAT"; b 54 '\0\0\0\0\0'; no_note
L="one FAT32 volume without a table"; cp /f32 $P; b 446 '\0\0\0\0\013\003\320\377\020\0\0\0\360\257\052\0'; b 462 "$(printf '\\0%.0s' $(seq 48))"; no_note
L="exFAT without a table"; own; b 0 '\353\166\220EXFAT   '; no_note
L="a GPT disk"; table '\001\0\0\0' '\356'; no_note
L="nothing at all"; head -c 40000000 /dev/zero >$P; no_note
L="no 55 aa"; own; b 510 '\0\0'; no_note
L="two entries"; own; b 466 '\013'; no_note
L="another type"; own; b 450 '\203'; no_note
for n in '\0' '\001' '\010' '\017'; do L="a start at $n"; own; b 454 "$n"; no_note; done
L="no volume where the table points"; table '\020\0\0\0'; no_note
L="a table that points into a volume"; own; b 454 '\100'; no_note
L="a volume of length 0"; own; b 458 '\0\0\0\0'; no_note
L="an HFS volume over the old table"; own; b 1024 'H+\0\004'; no_note
L="something else in the three sectors"; own; b 4700 'x'; no_note
L="our word and something else behind it"; own; b 4096 'swyr note books 2\n'; b 4500 'x'; no_note
L="another program's word that begins like ours"; own; b 4096 'swyrl, a file of somebody else, longer than any note of ours could ever be'; no_note
L="half of our word's first letters"; own; b 4096 'sw'; no_note
L="two sectors cut off"; own; b 4096 'swyr n'; b 4608 'swyr no'; no_note
L="one cut off beside something else"; own; b 4096 'swyr n'; b 5120 'x'; no_note
for x in 'swyr' 'swyr n' 'swyr note' 'swyr note b' 'swyr note dark 5\n0\n'; do
	own; b 4608 "$x"; b 4096 'swyr note books 2\n'; cp $P /p4.before; sn get looks; [ $c = 3 ] && same && sn put looks "books 3" && [ $c = 3 ] && same && grep -q 'cut off' /log; yes "a note cut off after \"$x\": said, nothing written"
	sn clear; [ $c = 0 ] && cmp -s $P /own; yes "clear takes it away, and nothing else"
done
[ $fail = 0 ] && echo "FLASH CASES PASSED" || echo "FLASH CASES FAILED"
exit $fail
