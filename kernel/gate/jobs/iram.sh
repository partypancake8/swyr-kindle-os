#!/bin/bash
# Job A: reads the bootloader that started this Kindle out of the chip's own memory (F8000000, 128 KB) and runs that very code in the
# emulated processor, with both kernels, damaged ones and the gate.   usage: iram.sh [login options]
# On the Kindle: one program is sent to memory, reads twice, and is removed. Then the module that knows the mark's register is loaded, the register is read
# once, never written, and the module is removed. When the module, the lock /var/run/kos-slot or the
# folder of another job is there, the job refuses and leaves them alone. Nothing is written to any disk, nothing is restarted. Under a minute.
# Runs under Amazon's system and under swyr of stage A: both are Amazon's kernel, and neither changes the upper part of that memory.
. "$(dirname "$0")/common.sh"
find_login; guard any || exit 3
[ -x "$VENV" ] || die "no Unicorn, run kernel/test/gate.sh once"
busy() { say "REFUSED: another gate job, a trial or a write is going on ($1). It was left alone, no result"; exit 3; }
kssh "[ ! -e /proc/kos-gate ] && [ ! -e /var/run/kos-slot ] && mkdir $J" </dev/null || busy "$J, /proc/kos-gate or /var/run/kos-slot is there"
put "$GATE/kos-iram" $J/kos-iram
F=$OUT/iram-$NOW
for n in 1 2; do kssh "chmod 755 $J/kos-iram; $J/kos-iram" </dev/null >"$F.$n" || say "read $n: code $?"; done
put "$GATE/kos_gate-amazon.ko" $J/kos_gate-amazon.ko
# the module only under the lock of the gate's writer, and only if it is not there: whoever has loaded it, a trial or job C, keeps it
reg=$(kssh "L=/var/run/kos-slot; mkdir \$L 2>/dev/null || { echo BUSY; exit 0; }; echo \$\$ >\$L/pid
if [ -e /proc/kos-gate ]; then echo BUSY; elif /sbin/insmod $J/kos_gate-amazon.ko; then cat /proc/kos-gate; /sbin/rmmod kos_gate; [ ! -e /proc/kos-gate ] || echo 'and the module is still there'; fi
rm -f \$L/pid; rmdir \$L" </dev/null) || reg="not read"
kssh "rm -f $J/kos-iram $J/kos-iram.new $J/kos_gate-amazon.ko $J/kos_gate-amazon.ko.new; rmdir $J" </dev/null || say "note: $J is still there, in memory, gone at the next start"
[ "$reg" != BUSY ] || busy "it began meanwhile"
[ "$(stat -f %z "$F.1")" = 131072 ] && [ "$(stat -f %z "$F.2")" = 131072 ] || die "it could not be read. What came: $F.1"
cmp -s <(tail -c +24577 "$F.1") <(tail -c +24577 "$F.2") || die "two reads differ above the 24 KB that Amazon's kernel uses: $F.1 $F.2"
say "read twice, the same above the kernel's 24 KB: $F.1"
case $reg in "00000000 "*) w="free, as the gate needs it" ;; *) w="NOT EMPTY OR NOT READ. Somebody else may use it: no mark before that is understood" ;; esac
say "REGISTER: $reg, $w" | tee "$F.txt"
who=$(kindle) || die "$who"; say "$who" | tee -a "$F.txt"
"$VENV" -B "$GATE/jobs/iram-check.py" "$F.1" | tee -a "$F.txt"; exit "${PIPESTATUS[0]}"
