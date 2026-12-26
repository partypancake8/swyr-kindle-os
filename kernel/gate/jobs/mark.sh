#!/bin/bash
# Job C: does the clock chip's register LPGR, the gate's mark, keep its word over a restart?   usage: mark.sh [--with-crash] [login options]
#                                                                                            [--with-timeout] [--with-crash]
# Writes a test word (never one the gate knows, never one of the bits 31 to 28, see GATE.txt, THE WORDS), restarts, reads it: by an ordered restart and by the
# chip's reset. The first and last state is Amazon's system. No slot and no boot setting is touched; the file BOOT_STOCK is on the books drive for the job, and
# taken away if it was not there and the net is no longer armed. If the register is not empty at the beginning, nothing is written into it.
# About 17 minutes: 2 restarts, each followed by Amazon's first five minutes. 8 minutes more for each of these, and only if the last kexec-boot --chip PASSED,
# because behind them there is only the chip's own time:
#   --with-timeout   nobody feeds the chip and its time runs out, the restart that a hang makes. gate-slot.sh wants it before default-ours
#   --with-crash     a crash of the kernel, its own restart (panic=10)
CRASH= TIMEOUT=
. "$(dirname "$0")/common.sh"
[ -z "$CRASH$TIMEOUT" ] || chip_passed || die "--with-timeout and --with-crash only after kexec-boot --chip has PASSED: the last line about it in $SAVE_ROOT/kernel-proof.txt does not say so"
[ -n "${KOS_JOB_OUT:-}" ] || caffeinate -ims -w $$ &
L=$OUT/mark-$NOW.txt; note() { say "$(date +%T) $*" | tee -a "$L"; }
step() { kssh "/bin/sh -s -- $*" <"$GATE/jobs/step.sh"; }
word() { awk '$1 == "MARK" {print $2; exit}'; }
awake() { # Amazon's reader program needs its first five minutes for itself, then the keep-awake job says its word
	t=$(($(clock) + 900)); until g=$(guard amazon); do [ "$(clock)" -lt $t ] || { note "$g"; return 1; }; sleep "${KOS_JOB_PAUSE:-15}"; try_login || :; done; note "$g"; }
load() { kssh "mkdir -p $J" </dev/null; for f in "$GATE/jobs/net.sh" "$GATE/kos_gate-amazon.ko" ${CRASH:+"$GATE/kos_crash.ko"}; do put "$f" "$J/${f##*/}"; done; }
finish() { # BOOT_STOCK stays as long as a net could still restart the Kindle
	step disarm >/dev/null || { note "it is not sure that the net is away, so BOOT_STOCK stays on the drive: a restart must end in Amazon's system"; return 1; }
	[ -z "$made" ] || { kssh 'rm -f /mnt/us/BOOT_STOCK; sync; [ ! -e /mnt/us/BOOT_STOCK ]' </dev/null && note "BOOT_STOCK is away again"; }; made=; }
find_login; made=
guard amazon || exit 3
who=$(kindle) || die "$who"; say "$who" | tee -a "$L"
kssh '[ -e /mnt/us/BOOT_STOCK ]' </dev/null || { made=1; kssh 'touch /mnt/us/BOOT_STOCK; sync; [ -e /mnt/us/BOOT_STOCK ]' </dev/null || die "BOOT_STOCK could not be written"; }
load; a=$(step arm) || { note "$a"; finish; die "stopped before the first change of the mark"; }
note "$a"; first=$(say "$a" | word); [ "$first" = 00000000 ] || [ ${#first} != 8 ] || { finish; die "the register is not empty, it reads $first. Somebody else may use it: nothing was written"; }
[ ${#first} = 8 ] || die "no mark could be read. The net restarts the Kindle into Amazon's system"
bad=0; done=
for how in ordered chip ${TIMEOUT:+timeout} ${CRASH:+crash}; do
	case $how in ordered) w=06600168 ;; chip) w=06a00168 ;; timeout) w=06e00168 ;; crash) w=06640168 ;; esac
	a=$(step write $w); note "$a"; [ "$(say "$a" | word)" = $w ] || { note "it does not even hold while the Kindle runs"; bad=1; break; }
	was=$(boot_id); note "restart: $how"; step $how
	t=$(($(clock) + LOGIN_WAIT)); while :; do
		sleep "${KOS_JOB_PAUSE:-10}"; try_login && now=$(boot_id) && [ -n "$now" ] && [ "$now" != "$was" ] && break
		[ "$(clock)" -lt $t ] || die "no login after the restart \"$how\". BOOT_STOCK is on the drive. The record: $L"
	done
	awake || die "Amazon's system runs, but is not kept awake. Nothing more was done, BOOT_STOCK is still on the drive"
	load; a=$(step arm) || die "$a"; note "$a"; got=$(say "$a" | word)
	[ $how != timeout ] || case "$a" in *reset=user_reboot*|*"RESET ") die "that was not the chip's time, Amazon's kernel calls it an ordered restart or a crash. BOOT_STOCK is on the drive" ;; esac
	done="$done $how"
	if [ "$got" = $w ]; then note "KEPT over: $how"; else note "LOST over: $how, reads $got"; bad=1; fi
done
a=$(step end "$first") || { note "$a"; die "the job's end did not work out. BOOT_STOCK stays on the drive, the net restarts the Kindle into Amazon's system"; }
note "$a"; finish
[ $bad = 0 ] && note "MARK: HOLDS over:$done" || note "MARK: DOES NOT HOLD. A trial would never start ours, and ours must not become the default"
exit $bad
