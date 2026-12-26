#!/bin/bash
# The three device jobs of ../gate/jobs, unchanged, against a pretend Kindle: a container with Amazon's own root, shell and programs. Made up in it:
# /proc and /sys as files, the module, the restarts (memory gone, new start, uptime running 30 times as fast), and on the Mac's side the words
# ssh and nc, which reach nothing but that container. No address of the real Kindle is ever tried. About 4 minutes. usage: gate-jobs.sh
set -u
T=$(cd "$(dirname "$0")" && pwd); GATE=$T/../gate; . "$T/../../engine.sh"
S="${KOS_STORE:-/Users/owner/kindle-build}"; O="$S/kernel/check/gate-jobs"; V="$S/kernel/uc-venv/bin/python"
C=kos-gate-kindle-$$; RUN=$O/$(date +%Y%m%d-%H%M%S); mkdir -p "$RUN/bin"; export KOS_KINDLE=$C PATH="$RUN/bin:/usr/local/bin:$PATH" KOS_JOB_PAUSE=1
fail=0; ok() { echo "ok    jobs: $*"; }; bad() { echo "FAIL  jobs: $*"; fail=1; }
U=$S/kernel/gate/uboot-other; mkdir -p "$U"
[ -s "$U/u-boot.bin" ] || docker run --rm --network none -v "$S/kernel/amazon/gplrelease:/rel:ro" -v "$T/uboot-other.sh:/b.sh:ro" -v "$U:/out" kindle-os-kernel-cross bash /b.sh || exit 1
trap 'docker stop -t 1 $C >/dev/null 2>&1' EXIT
cat >"$RUN/bin/ssh" <<'IN'
#!/bin/bash
while [ $# -gt 0 ]; do case "$1" in -F|-o|-i|-p) shift 2 ;; -*) shift ;; *) break ;; esac; done
[ "$1" = root@10.55.0.2 ] || exit 255; shift
exec docker exec -i $KOS_KINDLE bash /t.sh login "$*"
IN
printf '#!/bin/bash\n[ "$*" = "-z -G 2 10.55.0.2 2223" ] && docker exec $KOS_KINDLE test ! -e /w/t/down\n' >"$RUN/bin/nc"; chmod 755 "$RUN/bin/ssh" "$RUN/bin/nc"
[ "$(command -v ssh)" = "$RUN/bin/ssh" ] && [ "$(command -v nc)" = "$RUN/bin/nc" ] || { echo "FAIL  the made-up ssh is not used"; exit 1; }
"$V" -B - "$GATE" "$RUN" "$S" <<'PY' || exit 1
import sys, random
sys.path.insert(0, sys.argv[1]); R = sys.argv[2]
import emulate as E, slot
code, sym, _ = E.published(); a = slot.rd(slot.STORE + '/fw/uImage'); noise = random.Random(1)
def dump(name, c, s): open(R + '/' + name, 'wb').write(noise.randbytes(0x6000) + E.Start(c, s, a).memory[0x6000:])     # Amazon's kernel took the first 24 KB
dump('iram-published', code, sym)
d = bytearray(open(R + '/iram-published', 'rb').read()); i = d.find(b'Boot Reason'); d[i] ^= 0x20; open(R + '/iram-onebit', 'wb').write(d)
b = sys.argv[3] + '/kernel/gate/uboot-other/'; q = {p[2]: int(p[0], 16) for p in (l.split() for l in open(b + 'System.map')) if len(p) == 3}
dump('iram-other', E.rd(b + 'u-boot.bin'), {n: q[n] for n in E.HOOKED})
open(R + '/iram-gone', 'wb').write(noise.randbytes(0x20000))
PY
docker run --rm -d --name $C --network none -v "$T/gate-kindle.sh:/t.sh:ro" -v "$RUN:/r:ro" -v "$GATE/jobs:/j:ro" -v "$S/fw:/fw:ro" kindle-os-tools bash /t.sh kindle >/dev/null || exit 1
k() { # twice under load a list of restarts was wrong or empty here, most likely an answer that "docker exec" lost. So it is asked for until it is there, and cleared after that
	[ "$1" = starts ] || { docker exec -i $C bash /t.sh "$@"; return; }
	local o i; for i in 1 2 3 4 5; do o=$(docker exec -i $C bash /t.sh starts); case "$o" in "restarts:"*) break ;; esac; echo "note: no answer, asked again" >>"$RUN/all"; done
	docker exec -i $C bash /t.sh nostarts; case "$o" in "restarts:"*) echo "${o#restarts:}" ;; *) echo "no answer" ;; esac
}
for i in 1 2 3 4 5 6 7 8 9 10; do docker exec $C test -e /w/t/ready && break; sleep 2; done
job() { # job NAME [words]: from an own folder of results
	export KOS_JOB_OUT=$RUN/$OUTDIR; bash "$GATE/jobs/$1.sh" --known-hosts /dev/null --save "$RUN/save" "${@:2}" >"$RUN/said" 2>&1 </dev/null; c=$?; cat "$RUN/said" >>"$RUN/all"; }
is() { # is WHAT CODE TEXT: and nothing may be left on the Kindle, nor anything written to its disk
	l=$(k left); [ "$(k stock)" = "${STOCK:-0}" ] || l="$l BOOT_STOCK"; if [ $c = $2 ] && grep -qF -- "$3" "$RUN/said" && [ -z "$l" ]; then ok "$1: code $c, $(grep -F -- "$3" "$RUN/said" | tail -1)"; else bad "$1: code $c, left: $l, $(tail -3 "$RUN/said" | tr '\n' ' ')"; fi; }

OUTDIR=a
k set iram published; job iram; is "iram, Amazon's system, the published bootloader" 0 "BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 0 of "
grep -q '^REGISTER: 00000000 other, free' "$RUN/said" && [ -z "$(k words)" ] && ok "the register is read, and nothing is written into it" || bad "register: $(grep REGISTER "$RUN/said"), written: $(k words)"
python3 -B "$GATE/slot.py" "$RUN/box" >/dev/null; g=$(shasum -a 256 "$RUN/box/gate.4k" | cut -d' ' -f1); f=$(ls "$RUN"/a/iram-*.txt | tail -1); grep -q "gate.4k $g" "$f" && tail -n 1 "$f" | grep -q "^BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS" && ok "the result is what gate-slot.sh asks for: this gate's sum, the verdict as the last line" || bad "the result file: $(cat "$f")"
k set lpgr 00000005; job iram; is "iram, the register is not empty" 0 "REGISTER: 00000005 other, NOT EMPTY"; k set lpgr 00000000
for w in "module /w/proc/kos-gate" "lock /w/var/run/kos-slot/pid" "job /w/dev/shm/kos-gate-job/kos_gate-amazon.ko"; do	# somebody else is at work
	k set busy ${w% *}; job iram; [ $c = 3 ] && grep -q "^REFUSED: another gate job" "$RUN/said" && [ "$(k busy)" = ${w#* } ] && ok "iram, there is another's ${w% *}: refused, and it is left alone" || bad "iram, another's ${w% *}: code $c, there now: $(k busy)"
done; k set busy no
k set iram onebit; job iram; is "iram, one changed bit" 0 "BOTH KERNELS, 1 of 62828 bytes differ"
k set iram other; job iram; is "iram, another build of it" 0 "BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS"
grep -q "another build: function mmc_read found" "$RUN/said" && ok "its functions were found by what they do" || bad "not taken for another build"
k set iram gone; job iram; is "iram, something else lies there" 1 "NOT USABLE FOR THE GATE"
# the real bootloader of this Kindle, read 2026-12-25: an older source. It is found by its messages and callers, and when these say nothing sure the answer must be no
REAL=$S/device-backup/gate/iram-first.1; c="$S/kernel/uc-venv/bin/python -B $GATE/jobs/iram-check.py"
if [ -s "$REAL" ]; then
	$c "$REAL" >"$RUN/said" 2>&1; r=$?; [ $r = 0 ] && grep -q "^BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 56723 of" "$RUN/said" && ok "the real bootloader" || bad "the real bootloader: code $r"
	while read -r at flip what name; do
		python3 - "$REAL" "$RUN/real" $at $flip <<'PY' || bad "the real one was not changed: $what"
import sys
d = bytearray(open(sys.argv[1], 'rb').read()); d[int(sys.argv[3], 16)] ^= int(sys.argv[4], 16)
open(sys.argv[2], 'wb').write(d)
PY
		$c "$RUN/real" >"$RUN/said" 2>&1; r=$?
		[ $r = 1 ] && grep "^FAIL" "$RUN/said" | grep -q "$name" && tail -n 1 "$RUN/said" | grep -q "NOT USABLE" && ok "the real one, $what: refused" || bad "the real one, $what: code $r, $(tail -n 1 "$RUN/said")"
	done <<'EOF'
9a58 1e find_mmc_device_without_its_message find_mmc_device
8e6c 20 the_caller_of_mmc_initialize_is_another mmc_initialize
8e68 03 the_caller_calls_a_known_function_elsewhere mmc_initialize
EOF
else ok "note: no read of the real bootloader here, not tried"; fi
k set swyr on; k set iram published; job iram; is "iram, under swyr, on the cable" 0 "IT TAKES THE GATE"
k set cable 0; job iram; is "iram, under swyr, no cable" 3 "no power from the cable"; job rest; is "rest, no cable" 3 "no power from the cable"; k set cable 1
OUTDIR=b; job rest; is "rest, under swyr, all FF" 0 "REST: UNUSED, every byte is FF, in this read and 0 earlier ones"
job mark; is "mark, under swyr" 3 "needs Amazon's system"; k set swyr off
k set rest old; OUTDIR=c; job rest; is "rest, old data, the first look" 2 "OLD DATA, not known yet"
k start; job rest; is "rest, after a start" 2 "2 different starts"; k start; job rest; is "rest, after two starts" 0 "REST: UNUSED, old data that nothing changed over 3 starts"
grep -q 'a kernel image header at slot byte 6000000: "Linux-2.6.31' "$RUN/said" && ok "it names what it found" || bad "no word about the old kernel: $(cat "$RUN/said")"
k set rest changed; job rest; is "rest, something wrote there" 1 "REST: IN USE: 1 blocks changed"
k set rest ff; job rest; is "rest, data before and all FF now" 1 "REST: IN USE: "
k set awake 0; OUTDIR=d; job mark; is "mark, Amazon's system is not kept awake" 3 "does not keep awake"; k set awake 1
k set battery 40; job mark; is "mark, battery" 3 "battery at 40 %"; k set battery 90
k set hold no; job mark; is "mark, a register that takes nothing" 1 "MARK: DOES NOT HOLD"
k set hold all; job mark; is "mark, it holds" 0 "MARK: HOLDS over: ordered chip"
w=$(k starts); [ "$w" = "ordered chip" ] && ok "one ordered restart, one by the chip, no other" || bad "restarts: $w"
[ "$(k lpgr)" = 00000000 ] && ok "the mark is what it was before" || bad "mark $(k lpgr)"
k set lpgr 00000005; k words >/dev/null; job mark; is "mark, the register is not empty" 1 "nothing was written"; [ "$(k lpgr) $(k starts)" = "00000005 " ] && ok "it is left as it was, no restart" || bad "$(k lpgr) $(k starts)"; k set lpgr 00000000
P=$RUN/save/kernel-proof.txt; mkdir -p "$RUN/save"
for w in --with-timeout --with-crash; do
	rm -f "$P"; job mark $w; is "mark, $w, --chip never tried" 1 "only after kexec-boot --chip has PASSED"
	printf 'x | s | chip | PASS | chip: PASSED\nx | s | chip | FAIL | chip: NOT PROVEN\n' >"$P"; job mark $w; is "mark, $w, --chip not passed the last time" 1 "only after kexec-boot --chip has PASSED"
done
[ -z "$(k starts)" ] && ok "no restart" || bad "a restart without --chip"; printf 'x | s | chip | FAIL | no\nx | s | chip | PASS | chip: PASSED\nx | s | rescue | FAIL | x\n' >"$P"
k set stock 1; STOCK=1; job mark --with-timeout --with-crash; is "mark, all four, BOOT_STOCK was there before" 0 "MARK: HOLDS over: ordered chip timeout crash"
w=$(k starts); [ "$w" = "ordered chip timeout crash" ] && [ "$(k stock)" = 1 ] && ok "four restarts, BOOT_STOCK is still there" || bad "restarts $w, BOOT_STOCK $(k stock)"
k set stock 0; STOCK=0; k set hold ordered; job mark; is "mark, the chip's restart loses it" 1 "LOST over: chip, reads 00000000"; k set hold all; k starts >/dev/null
k set reason user_reboot; job mark --with-timeout; [ $c = 1 ] && grep -q "that was not the chip's time" "$RUN/said" && [ "$(k stock)" = 1 ] && ok "mark, an ordered restart is not taken for the chip's time, BOOT_STOCK stays" || bad "taken for the chip's time: $(tail -3 "$RUN/said")"
k netdown; k set stock 0; k set reason hard; k set lpgr 00000000; k starts >/dev/null
k set netstays 1; job mark; [ $c = 1 ] && grep -q "BOOT_STOCK stays on the drive" "$RUN/said" && [ "$(k stock)" = 1 ] && ok "mark, the net cannot be ended: BOOT_STOCK stays on the drive" || bad "BOOT_STOCK away with a net: $(tail -3 "$RUN/said")"
k netdown; k set netstays 0; k set stock 0; k starts >/dev/null
n=0; w=$(printf '00A1\n' | shasum -a 256 | cut -c1-12); for f in $(ls "$RUN"/a/iram-*.txt "$RUN"/b/rest-*.txt "$RUN"/d/mark-*.txt); do grep -qE "^KINDLE: id=$w bootloader=[0-9a-f]{64} day=20[0-9-]{8}$" "$f" && n=$((n + 1)) || bad "$f does not say whose it is"; done; [ $n -ge 5 ] && ok "$n results, each says which Kindle, which bootloader and which day" || bad "only $n results"
[ -z "$(k unsafe)" ] && ok "never a restart without BOOT_STOCK on the drive" || bad "a restart without BOOT_STOCK"
w=$(k words); [ "$w" = "00000000 06600168 06640168 06a00168 06e00168 " ] && ok "every word that was written: $w, none with one of the bits 31 to 28" || bad "words written: $w"
# the net, faster: the Mac is gone right after "arm"
k starts >/dev/null; k set stock 1; k net; w=$(k starts); [ "$w" = "ordered" ] && ok "the net alone: an ordered restart at its time" || bad "the net: restarts $w"
k set reboot dead; k net; w=$(k starts); [ "$w" = "chip" ] && ok "the net alone, reboot does nothing: the chip, 20 s later" || bad "the net's second half: restarts $w"
[ "$(k disk)" = 1 ] && ok "the storage chip is byte for byte what it was" || bad "something was written to the storage chip"
w=$(grep -aE 'invalid option|not found$|Usage:|bad number|syntax error|unknown op' "$RUN/all" | sort -u); [ -z "$w" ] && ok "no word that Amazon's programs do not know" || bad "words: $w"
[ $fail = 0 ] && echo "JOB CASES PASSED" || echo "JOB CASES FAILED, see $RUN/all"; exit $fail
