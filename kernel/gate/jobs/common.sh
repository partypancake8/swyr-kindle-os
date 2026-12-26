# Sourced by the three jobs. Logs in as install/ does (install/lib.sh, read only for us) and keeps its results on the Mac.
set -u
HERE=$(cd "$(dirname "$0")/../../../install" && pwd); GATE=$(cd "$(dirname "$0")/.." && pwd); . "$HERE/lib.sh"
while [ $# -gt 0 ]; do
	login_arg "$@"; [ "$LOGIN_USED" = 0 ] || { shift "$LOGIN_USED"; continue; }
	case "$1" in --with-crash) CRASH=1 ;; --with-timeout) TIMEOUT=1 ;; *) die "unknown word: $1" ;; esac; shift
done
OUT=${KOS_JOB_OUT:-$SAVE_ROOT/gate}; mkdir -p "$OUT"; NOW=$(date +%Y%m%d-%H%M%S)
J=/dev/shm/kos-gate-job		# on the Kindle, in memory
VENV=$KOS_BUILD/kernel/uc-venv/bin/python
guard() { kssh "/bin/sh -s -- $1" <"$GATE/jobs/guard.sh"; }	# guard any | amazon
# whose result it is and of which day, for gate-slot.sh and install/: the board number as prove-kernel.sh names it, and the sum of the 128 KB where the bootloader lies on the storage chip
kindle() { k=$(kssh 'sha256sum </proc/board_id | cut -c1-12; dd if=/dev/mmcblk0 bs=512 skip=2 count=256 2>/dev/null | sha256sum | cut -c1-64' </dev/null | tr '\n' ' '); set -- $k; [ ${#1} = 12 ] && [ ${#2} = 64 ] || die "the Kindle does not say who it is"; say "KINDLE: id=$1 bootloader=$2 day=$(date +%F)"; }
chip_passed() { awk -F ' [|] ' '$3 == "chip" { ok = $4 == "PASS" } END { exit !ok }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null; }	# was the last kexec-boot --chip a PASS?
