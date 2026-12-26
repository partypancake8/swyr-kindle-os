# lib.sh: the Mac's side of the login. Sourced by the other scripts, does nothing by itself.
# Tries the USB cable first, then wifi. Every value can be overridden on the command line:
#   --host ADDRESS  --port N  --user NAME  --key FILE  --known-hosts FILE  --save FOLDER
#   --password WORD (or KOS_PASSWORD in the environment, which other programs cannot see as easily)
KOS_USER=root
KOS_KEY=/Users/owner/.ssh/kindle-login-owner
KOS_KEY2=/Users/owner/.ssh/kindle-login-spare		# rescue and later images take this one as well
KOS_KNOWN=/Users/owner/.ssh/kindle-login-known_hosts
# The one kernel these scripts are written for, kernel/gate/GATE.txt, built to kernel/out-next. Another build is another kernel: read what it changes in
# kernel/RESCUE.txt and GATE.txt, then change this line. It is the ONLY place in install/ that names it: name, size and blocks come out of that file, and a record of any other kernel opens nothing.
KERNEL_RIGHT=5e8d1a1a90b610dacde865f004ef7602b7f180676d8fbc103c4f51db72e7d73e
KOS_ALIAS='[192.0.2.10]:2223'	# the pinned host key counts for this Kindle at any address
KOS_STRICT=yes
KOS_CABLE='10.55.0.2 192.168.15.244'	# this Mac's setting, stock address
KOS_WIFI=192.0.2.10
KOS_HOSTS="$KOS_CABLE $KOS_WIFI"
LOGIN_WAIT=1500		# seconds to wait after a restart: longer than a start that fails and goes back needs
KOS_PORTS='2223 22'			# the stock system's login, swyr's login
KOS_BUILD=/Users/owner/kindle-build
SAVE_ROOT=$KOS_BUILD/device-backup
KOS_PASSWORD=${KOS_PASSWORD:-}
FIRST_WORDS=true	# the first command of every login. prove-kernel.sh has another one for rescue
KOS_HOST=
KOS_PORT=
SYS_ALIAS=$KOS_ALIAS; SYS_KNOWN=$KOS_KNOWN

say() { printf '%s\n' "$*"; }
clock() { date +%s; }
die() { printf 'STOP: %s\n' "$*" >&2; exit 1; }

# login_arg "$@": takes one login option. Leaves the number of words used in LOGIN_USED (0: not one of ours).
login_arg() {
	LOGIN_USED=2
	case "$1" in
	--host) KOS_HOSTS=$2 ;;
	--port) KOS_PORTS=$2 ;;
	--user) KOS_USER=$2 ;;
	--key) KOS_KEY=$2 ;;
	--known-hosts) KOS_KNOWN=$2; KOS_ALIAS= ;;
	--password) KOS_PASSWORD=$2 ;;
	--save) SAVE_ROOT=$2 ;;
	*) LOGIN_USED=0 ;;
	esac
}

kssh() {
	if [ -n "$KOS_PASSWORD" ]; then
		SSH_ASKPASS=$HERE/askpass.sh; SSH_ASKPASS_REQUIRE=force; export SSH_ASKPASS SSH_ASKPASS_REQUIRE KOS_PASSWORD
		set -- -o BatchMode=no -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 "$KOS_USER@$KOS_HOST" "$@"
	else
		set -- -o BatchMode=yes -o IdentitiesOnly=yes -i "$KOS_KEY" "$KOS_USER@$KOS_HOST" "$@"
	fi
	[ -z "$KOS_ALIAS" ] || set -- -o HostKeyAlias="$KOS_ALIAS" "$@"
	ssh -F /dev/null -o UserKnownHostsFile="$KOS_KNOWN" -o StrictHostKeyChecking="$KOS_STRICT" -o ConnectTimeout=8 \
		-o ServerAliveInterval=10 -o ServerAliveCountMax=6 -p "$KOS_PORT" "$@"
}

# Finds the first address and port where the login really works. Sets KOS_HOST and KOS_PORT.
try_login() {
	for KOS_HOST in $KOS_HOSTS; do
		for KOS_PORT in $KOS_PORTS; do
			nc -z -G 2 "$KOS_HOST" "$KOS_PORT" >/dev/null 2>&1 || continue
			kssh "$FIRST_WORDS" </dev/null >/dev/null 2>&1 && return 0
		done
	done
	return 1
}
find_login() {
	[ -n "$KOS_PASSWORD" ] || [ -r "$KOS_KEY" ] || die "no key at $KOS_KEY"
	try_login || { other_key; die "no login on $KOS_HOSTS, ports $KOS_PORTS. The Kindle must be awake, and on the cable or on wifi."; }
	say "logged in at $KOS_HOST port $KOS_PORT"
}
# other_key: only for the words when there is no login. Partition 3 that does not open means settings in memory, a new host key at every start and no wifi
# password. Then the login on the cable works, and looks like none, as only the known key is taken
other_key() {
	[ "$KOS_ALIAS" != kindle-rescue ] || return 0
	for h in $KOS_CABLE; do
		for p in 2223 22; do
			nc -z -G 2 "$h" "$p" >/dev/null 2>&1 || continue
			# FIRST_WORDS as in try_login: rescue may be what answers, and a login there without them keeps it for an hour
			o=$(ssh -F /dev/null -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o LogLevel=ERROR -o BatchMode=yes -o IdentitiesOnly=yes -i "$KOS_KEY" -o ConnectTimeout=8 -p "$p" "root@$h" \
				"$FIRST_WORDS"' ; hostname; [ ! -e /run/rescue/settings-in-ram ] || echo SETTINGS IN RAM' </dev/null 2>/dev/null) || continue
			case "$o" in
			*'SETTINGS IN RAM'*) say "THERE IS A LOGIN at $h port $p, with another host key than the known one: partition 3 of the Kindle does not open, so swyr runs with its settings in memory, makes a new key at every start and has no wifi. RECOVERY.txt, PARTITION 3 DOES NOT OPEN, has the line to log in with" ;;
			kindle-rescue*) say "the rescue system answers at $h port $p, not swyr and not Amazon's system. Why: read /run/why there, see kernel/RESCUE.txt" ;;
			*) say "something at $h port $p takes the Kindle's login key but shows another host key than the known one" ;;
			esac
			return 0
		done
	done
}
boot_id() { kssh 'cat /proc/sys/kernel/random/boot_id' </dev/null 2>/dev/null; }
# Restarts through the calling script's d_restart, then waits for a login from a new start (LOGIN_WAIT seconds at most).
restart_and_wait() {
	was=$(boot_id)
	dev d_restart
	say "restarting, waiting for a login"
	until_time=$(($(clock) + LOGIN_WAIT))
	while [ "$(clock)" -lt $until_time ]; do
		sleep 5
		try_login || continue
		now=$(boot_id) || continue
		[ -z "$now" ] || [ "$now" = "$was" ] || { say "back at $KOS_HOST port $KOS_PORT"; [ -z "$HOLDING" ] || no_sleep again || :; return 0; }
	done
	return 1
}

# dev FUNCTION [words]: runs one of this script's d_ functions on the Kindle. The script travels
# over the connection, no file is left behind. Words must not contain spaces.
dev() { kssh /bin/sh -s -- --on-device "$@" <"$SELF"; }

# What has been reached so far, one line per event in SAVE_ROOT/stages.txt. Each stage asks for the one before it.
#   DATE | A, B or C | confirmed | details     written by install-a.sh --confirm
#   DATE | A, B or C | another word | details   it holds no longer: written before a kernel or partition 1 is written by install-b.sh, uninstall-b.sh or install-c.sh --restore
#   DATE | D | done or restored | details      written by install-d.sh
#   DATE | rescue | used | details             written when something was really done over the rescue login
# The last line about a stage counts.
stage_note() { mkdir -p "$SAVE_ROOT"; say "$(date '+%F %T') | $1 | $2 | $3" >>"$SAVE_ROOT/stages.txt"; }
stage_word() { awk -F ' [|] ' -v k="$1" '$2 == k { w = $3 } END { print w }' "$SAVE_ROOT/stages.txt" 2>/dev/null; }
stage_done() { [ "$(stage_word "$1")" = confirmed ]; }
rescue_used() { grep -q ' | rescue | used | ' "$SAVE_ROOT/stages.txt" 2>/dev/null; }

# proof_count SHA256: how often this exact kernel was started by kexec and logged in to, counting
# different starts only. Both logins are needed, so it is the smaller of the two numbers.
# The record is written by prove-kernel.sh:  DATE | SHA256 | rescue or full | PASS or FAIL | ... boot=ID | version text
proof_count() {
	awk -F ' [|] ' -v s="$1" '
		$2 == s && $4 == "PASS" && match($5, /boot=[^ ]+/) { id = $3 " " substr($5, RSTART, RLENGTH); if (!(id in seen)) { seen[id]; n[$3]++ } }
		END { r = n["rescue"] + 0; f = n["full"] + 0; print (r < f ? r : f) }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null || echo 0
}

# proof_has KIND SHA256: did this kernel pass the one time test KIND (guard, hang, crash or alone) of prove-kernel.sh?
proof_has() { grep -q " | $2 | $1 | PASS | " "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null; }
# proof_good, proof_row and proof_last are for the flash (install-b.sh) and for the start of --system, and ask more than the two above: a proof is good for
# 7 days, only if it is younger than the file $KERNEL, and a FAIL is answered by new passes only.
proof_since() { { date -v-7d '+%F %T'; date -r "$(stat -L -f %m "$KERNEL" 2>/dev/null || echo 9999999999)" '+%F %T'; } | sort | tail -1; }
# proof_good SHA256 IMAGE: like proof_count, but only what came after the last FAIL of this kernel, of any kind, and only starts of swyr from this image (its checksum)
proof_good() {
	awk -F ' [|] ' -v s="$1" -v img="image=$2" -v since="$(proof_since)" '
		$2 == s && $4 != "PASS" && $3 != "restart" { n["rescue"] = n["full"] = 0 }	# "restart" is asked for by itself, with proof_last
		$2 == s && $4 == "PASS" && $1 >= since && ($3 != "full" || index($5 " ", " " img " ")) && match($5, /boot=[^ ]+/) { id = $3 " " substr($5, RSTART, RLENGTH); if (!(id in seen)) { seen[id]; n[$3]++ } }
		END { r = n["rescue"] + 0; f = n["full"] + 0; print (r < f ? r : f) }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null || echo 0
}
# proof_row SHA256: how many different starts into rescue passed since the last FAIL of the --rescue half
proof_row() {
	awk -F ' [|] ' -v s="$1" -v since="$(proof_since)" '
		$2 == s && $4 != "PASS" && $3 != "full" && $3 != "restart" { n = 0 }
		$2 == s && $3 == "rescue" && $4 == "PASS" && $1 >= since && match($5, /boot=[^ ]+/) { id = substr($5, RSTART, RLENGTH); if (!(id in seen)) { seen[id]; n++ } }
		END { print n + 0 }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null || echo 0
}
# proof_last KIND SHA256: was the last one time test of this KIND a PASS?
proof_last() {
	awk -F ' [|] ' -v k="$1" -v s="$2" -v since="$(proof_since)" '
		$2 == s && $3 == k { good = ($4 == "PASS" && $1 >= since) }
		END { exit !good }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null
}
# proof_wifi SHA256 IMAGE: did a start of swyr from this image under this kernel, since the last FAIL, have a real login over wifi? One is enough, but proofs made
# with --cable-only have none: what they do not show is joining a network, its address and traffic under our kernel
proof_wifi() {
	awk -F ' [|] ' -v s="$1" -v img="image=$2" -v since="$(proof_since)" '
		$2 == s && $4 != "PASS" && $3 != "restart" { good = 0 }
		$2 == s && $3 == "full" && $4 == "PASS" && $1 >= since && index($5 " ", " " img " ") && index($5, " wifi=login ") { good = 1 }
		END { exit !good }' "$SAVE_ROOT/kernel-proof.txt" 2>/dev/null
}
# wifi_state: what swyr itself says about its wifi, in one line without any name, see device/wifi-state.sh. Takes up to a minute
wifi_state() { kssh /bin/sh -s -- <"$HERE/device/wifi-state.sh"; }
# wifi_away LINE: is the wifi well and only no saved network in reach? Sets HEARD, or says in WHY_NOT what is against it. "No address" alone would also be true of
# a broken wifi, so all of it has to hold: switched on, driver, chip and wpa_supplicant well, a network saved, others heard, and none of those saved
wifi_away() {
	HEARD=${1##* heard=}; HEARD=${HEARD%% *}
	case "$1" in
	'wifi: address=none switched=on driver=yes chip=well supplicant=yes '*) ;;
	'wifi: address=yes '*) WHY_NOT="it has an address, so the login over wifi has to work"; return 1 ;;
	*) WHY_NOT="swyr's wifi is not well or switched off (${1:-no answer})"; return 1 ;;
	esac
	case "$1" in
	*' saved=0 '*) WHY_NOT="no network is saved, so nobody can say that it is only out of reach"; return 1 ;;
	*' heard=0 '*) WHY_NOT="a scan hears no network at all, so nobody can say whether the radio works"; return 1 ;;
	*' saved='[1-9]*' heard='[1-9]*' reach=0') return 0 ;;
	esac
	WHY_NOT="a saved network is in reach, so the login over wifi has to work"; return 1
}
# right_kernel: is $KERNEL the kernel these scripts are written for, and what its own list says? Sets KERNEL_SUM.
right_kernel() {
	[ -s "$KERNEL" ] || die "no kernel at $KERNEL"
	KERNEL_SUM=$(sum "$KERNEL")
	[ "$KERNEL_SUM" = "$KERNEL_RIGHT" ] || die "$KERNEL is $KERNEL_SUM, these scripts are written for $KERNEL_RIGHT (lib.sh, KERNEL_RIGHT)"
	[ "$(awk '$2 == "uImage" {print $1; exit}' "$(dirname "$KERNEL")/SHA256SUMS" 2>/dev/null)" = "$KERNEL_SUM" ] || die "$(dirname "$KERNEL")/SHA256SUMS does not name this kernel"
}
# knows_rescue IMAGE: does this image do what our kernel and its rescue system ask of it (kernel/RESCUE.txt, WHAT THE SYSTEM MUST DO)? Says what it lacks.
knows_rescue() {
	LC_ALL=C grep -a -q 'rescue/settings-in-ram' "$1" || { say "it does not take over the settings that rescue holds in memory when partition 3 is broken"; return 1; }
	LC_ALL=C grep -a -q 'mxc_wdt_kernel_feed; .*echo always >' "$1" || { say "it never writes \"always\" for the chip's watchdog, so under this kernel it would be restarted after 5 to 7 minutes"; return 1; }
}
# no_sleep on|again|off: see device/no-sleep.sh. An hour at most for each start, no job needs more in one. Every run of a script is a job of its own
JOB_NAME=install-$(date +%Y%m%d-%H%M%S)-$$
no_sleep() { if [ "$1" = off ]; then set -- off "$JOB_NAME"; else set -- "$1" 3600 "$JOB_NAME"; fi; kssh /bin/sh -s -- "$@" <"$HERE/device/no-sleep.sh"; }
# keep_awake: before the first change of a job. Refuses when the Kindle could fall asleep during it, and gives sleep back at the end, whatever that is.
# keep_awake anyway: for every way back (uninstall-*.sh, --restore, --clean). It does not ask for power from the cable, and when sleep cannot be held off it only says so:
# a repair must not refuse for that
HOLDING=
keep_awake() {
	if [ "${1:-}" = anyway ]; then no_sleep again || say "WARNING: sleep could not be held off, going on without. That matters only if the Kindle is used meanwhile"; else no_sleep on || exit 3; fi
	HOLDING=1
	trap 'awake_rc=$?; trap - EXIT; no_sleep off || say "no login to give sleep back over: the hold ends with a restart, or by itself within the hour"; exit $awake_rc' EXIT
	trap 'exit 143' TERM INT HUP
}
# slot_look: what lies in the kernel slot, "first=... word=... rest=...", see device/write-slot.sh. Reads only, in every system
slot_look() { kssh /bin/sh -s -- look <"$HERE/device/write-slot.sh"; }
# slot_job FOLDER gate BOX SUM STEP | FOLDER mark | FOLDER amazon: device/write-slot.sh does one step with the kernel slot, apart from this login. Waits for its end, over
# a new login if this one goes, and returns its code (see there). FOLDER: boot/ on the Kindle. A trial ends in a restart: 0 when the Kindle is back from it
# with a login, 9 when none came within LOGIN_WAIT.
slot_job() {
	slot_dir=$1; shift
	slot_id=$(date +%Y%m%d-%H%M%S)-$$; slot_log=${slot_dir%/boot}/log/slot-$slot_id.log
	slot_wait=900; case "$*" in 'gate '*' trial') slot_wait=$((900 + LOGIN_WAIT)) ;; esac
	put "$HERE/device/write-slot.sh" "$slot_dir/write-slot.sh"
	slot_was=$(boot_id) || slot_was=
	say "from here the Kindle does this step by itself, also when this login goes. Its words there: $slot_log"
	kssh "setsid /bin/sh $slot_dir/write-slot.sh $slot_id $* </dev/null >/dev/null 2>&1 &" </dev/null || say "the login went, looking again"
	slot_from=$(clock)
	while :; do
		slot_past=$(($(clock) - slot_from))
		if [ $slot_past -ge $slot_wait ]; then
			[ $slot_wait = 900 ] || return 9
			die "the Kindle has not said within 15 minutes how the step ended. DO NOT RESTART IT. Run uninstall-b.sh as soon as a login works"
		fi
		sleep 2
		slot_words=$(kssh "cat $slot_log 2>/dev/null || cat /data/log/slot-$slot_id.log 2>/dev/null; echo LOOKED; cat /proc/sys/kernel/random/boot_id" </dev/null 2>/dev/null) || slot_words=
		case "$slot_words" in *LOOKED?*) ;; *) try_login || :; continue ;; esac
		slot_now=$(say "$slot_words" | tail -n 1); slot_words=${slot_words%LOOKED*}
		slot_code=$(say "$slot_words" | awk -v j="$slot_id" '$1 == "END" && $2 == j {print $3; exit}')
		[ -z "$slot_code" ] || break
		if [ $slot_wait != 900 ] && [ -n "$slot_was" ] && [ "$slot_now" != "$slot_was" ]; then
			case "$slot_words" in *'done: trial'*) slot_code=0 ;; *) slot_code=4; slot_words="$slot_words the Kindle restarted before the trial was ordered" ;; esac
			break
		fi
		case "$slot_words" in "JOB $slot_id"*) ;; *) [ $slot_past -lt 60 ] || die "the step did not start on the Kindle, the slot was not touched" ;; esac
	done
	say "$slot_words" | sed -e '/^JOB /d' -e '/^END /d' -e '/^$/d'
	return "$slot_code"
}

# The gate, kernel/gate/GATE.txt: Amazon's kernel and ours both lie in the slot, Amazon's by default. Everything install/ does with it goes through these functions,
# and through one order of device/write-slot.sh on the Kindle.
GATE_FROM=${HERE:-.}/../kernel/gate
GATE_BOX='gate.4k amazon.4k copy.4k choice-amazon.4k choice-ours.4k ours.img kos-sector kos_gate-amazon.ko kos_gate-ours.ko SUMS'
GATE_ON=/var/local/kindle-os	# partition 3 on the Kindle. In swyr it is /data
BOX_SUM=
# gate_box FOLDER KERNEL: makes the box on the Mac. Sets BOX_SUM, the word that a step has to bring with it
gate_box() {
	BOX_SUM=$(KOS_STORE=$KOS_BUILD python3 -I "$GATE_FROM/slot.py" "$1" "$2") && [ ${#BOX_SUM} = 64 ] && [ "$(sum "$1/SUMS")" = "$BOX_SUM" ] || die "the box for the gate could not be made ($GATE_FROM/slot.py)"
}
gate_want() { awk -v n="$2" '$2 == n {print $1; exit}' "$1/SUMS"; }	# gate_want FOLDER NAME: the checksum of one part
# gate_results FOLDER: the newest result of each device job and the words of the chip's test, copied as they are, for the Kindle. Code 1 and the reason when one is not there or not good
gate_results() {
	mkdir -p "$1"
	for g in a:iram b:rest c:mark; do
		f=$(ls -t "$SAVE_ROOT/gate/${g#*:}"-*.txt 2>/dev/null | head -1)
		case "$f" in *-checked.txt) say "job ${g%:*}: the newest result, $f, was put together on the Mac afterwards. The job has to say yes itself: run kernel/gate/jobs/${g#*:}.sh once more"; return 1 ;; esac
		[ -n "$f" ] || { say "job ${g%:*} has not run: no $SAVE_ROOT/gate/${g#*:}-*.txt, from kernel/gate/jobs/${g#*:}.sh"; return 1; }
		cp "$f" "$1/job-${g%:*}.txt"
		case "$g $(tail -n 1 "$f")" in
		'a:iram BOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS'*) grep -q '^REGISTER: 00000000 ' "$f" || { say "job a found the register of the mark in use, or did not read it: $f"; return 1; } ;;
		'b:rest REST: UNUSED'*|'c:mark '*'MARK: HOLDS over: '*) ;;
		*) say "job ${g%:*} does not say yes: $f"; return 1 ;;
		esac
		say "job ${g%:*}: $f"
	done
	# prove-kernel.sh wrote the chip's own words into its record. The last line about "chip" counts
	awk -F ' [|] ' '$3 == "chip" { ok = ($4 == "PASS"); w = $5 } END { sub(/, asked .*/, "", w); if (!ok || w !~ /^chip: PASSED/) exit 1; print w }' "$SAVE_ROOT/kernel-proof.txt" >"$1/chip.txt" 2>/dev/null ||
		{ say "kexec-boot --chip has not PASSED on this Kindle, or not the last time ($SAVE_ROOT/kernel-proof.txt): nothing would end a hang of our kernel"; return 1; }
}
gate_tools() {	# what the steps without a box need, beside each other
	kssh "mkdir -p $GATE_ON/gate/box" </dev/null || die "no folder for the gate on partition 3"
	for f in gate-slot.sh kos-sector kos_gate-amazon.ko kos_gate-ours.ko; do put "$GATE_FROM/$f" "$GATE_ON/gate/$f"; done
	kssh "chmod 755 $GATE_ON/gate/kos-sector" </dev/null || die "the gate's writer cannot be made a program"
}
gate_send() {	# gate_send BOX RESULTS: both to the Kindle. What is there already stays
	gate_tools
	has=$(kssh "cd $GATE_ON/gate/box && sha256sum * 2>/dev/null" </dev/null) || :
	for f in $GATE_BOX; do case "$has" in *"$(sum "$1/$f")  $f"*) ;; *) put "$1/$f" "$GATE_ON/gate/box/$f" ;; esac; done
	for f in job-a.txt job-b.txt job-c.txt chip.txt; do put "$2/$f" "$GATE_ON/gate/$f"; done
}
# gate_step STEP | gate_step - STEP: one step of gate-slot.sh, with the box or without. Its codes: 0 done, 3 refused, 4 not done and Amazon's kernel starts, 5 do not restart, 9 see slot_job
gate_step() {
	if [ "$1" = - ]; then slot_job "$GATE_ON/boot" gate - - "$2"
	else slot_job "$GATE_ON/boot" gate "$GATE_ON/gate/box" "$BOX_SUM" "$1"; fi
}
# gate_passes IMAGE: does this image say by itself that a start under our kernel was good ("passed")? Without that every second start would be Amazon's kernel, so no "default-ours"
gate_passes() { LC_ALL=C grep -a -q '^GATE=/data/gate[[:space:]]' "$1" && LC_ALL=C grep -a -q '^[^#]*\$GATE/gate-slot\.sh - - passed' "$1"; }

in_amazon() { [ "$(kssh 'if [ -e /run/kos/boot.env ]; then echo swyr; else uname -r; fi' </dev/null 2>/dev/null)" = 2.6.31-rt11-lab126 ]; }
# to_amazon [restart]: into Amazon's system on Amazon's kernel, by a file BOOT_STOCK and an ordinary restart if something else runs, with "restart" in any case. Then
# until device/write-slot.sh says that a write is allowed there
to_amazon() {
	if [ "${1:-}" = restart ] || ! in_amazon; then
		kssh 'grep -q " /mnt/us " /proc/mounts && : >/mnt/us/BOOT_STOCK && sync && [ -e /mnt/us/BOOT_STOCK ]' </dev/null || { say "BOOT_STOCK could not be put on the books drive"; return 1; }
		restart_and_wait || return 1
		i=0; until in_amazon; do		# one login that breaks off is no answer
			i=$((i + 1)); [ $i -lt 4 ] || { say "Amazon's system did not come, although BOOT_STOCK is on the drive"; return 1; }
			sleep 5; try_login || :
		done
	fi
	say "waiting until Amazon's system is up for 5 minutes and kept awake"
	until_ready=$(($(clock) + 900))
	until ready_says=$(kssh /bin/sh -s -- ready <"$HERE/device/write-slot.sh"); do
		[ "$(clock)" -lt $until_ready ] || { say "$ready_says"; return 1; }
		sleep 15; try_login || :
	done
}
# image_sum away | back [SHA256] | state: the checksum beside the image on the books drive, see device/image-sum.sh
image_sum() { kssh /bin/sh -s -- "$@" <"$HERE/device/image-sum.sh"; }

# The rescue system inside our kernel answers at the cable address with a host key of its own. That key is built into the kernel, so it is known
# and never learned: Amazon's system and swyr answer at the same address and port, and the one asked first would be taken for rescue for ever.
use_rescue() {
	KOS_HOSTS=$KOS_CABLE; KOS_PORTS=2223; KOS_ALIAS=kindle-rescue; KOS_KNOWN=$SAVE_ROOT/rescue-known-hosts; KOS_STRICT=yes
	mkdir -p "$SAVE_ROOT"
	rescue_key=$(awk '$1 == "ssh-ed25519" && $2 != "" {print $1, $2; exit}' "$KOS_BUILD/kernel/rescue/host_ed25519.pub" 2>/dev/null) || rescue_key=
	[ -n "$rescue_key" ] || die "rescue's public key is not in $KOS_BUILD/kernel/rescue/host_ed25519.pub"
	say "$KOS_ALIAS $rescue_key" >"$KOS_KNOWN.new" && mv -f "$KOS_KNOWN.new" "$KOS_KNOWN" || die "$KOS_KNOWN cannot be written"
}
use_system() { KOS_HOSTS="$KOS_CABLE $KOS_WIFI"; KOS_PORTS='2223 22'; KOS_ALIAS=$SYS_ALIAS; KOS_KNOWN=$SYS_KNOWN; KOS_STRICT=yes; }
port_open() { for h in $KOS_CABLE; do ! nc -z -G 2 "$h" 2223 >/dev/null 2>&1 || return 0; done; return 1; }	# is there a login on the cable? Does not log in
# wait_login SECONDS: until a login works at the addresses in use
wait_login() {
	until_time=$(($(clock) + $1))
	while [ "$(clock)" -lt $until_time ]; do
		try_login && return 0
		sleep 3
	done
	return 1
}
# Our kernel must be running. Asks swyr to restart into rescue, unless rescue answers already.
enter_rescue() {
	use_rescue
	if try_login && [ "$(kssh hostname </dev/null)" = kindle-rescue ]; then say "rescue login works"; return 0; fi
	use_system
	find_login
	dev d_ask_rescue
	say "restarting into rescue"
	use_rescue
	sleep 10
	wait_login 300 && [ "$(kssh hostname </dev/null)" = kindle-rescue ] || die "rescue did not answer. See /Users/owner/kindle-os/kernel/RESCUE.txt"
	say "rescue login works: $(kssh 'cat /run/why; uname -r' </dev/null | tr '\n' ' ')"
}

# This Mac stays awake until the script ends, however it ends: a Mac that falls asleep takes the login away, and the cable's power
mac_awake() { caffeinate -ims -w $$ </dev/null >/dev/null 2>&1 & }

# After a restart that brought no login: is it rescue that runs, and why?
rescue_says() {
	use_rescue
	if try_login; then say "the rescue system runs: $(kssh 'cat /run/why' </dev/null). It tries a normal start by itself, after this login in an hour, or at once with leave-rescue over the login"; fi
	use_system
}

# same FILE 'COMMAND': does FILE equal what COMMAND prints on the Kindle?
same() { [ "$(sum "$1")" = "$(kssh "$2 2>/dev/null | sha256sum" </dev/null | cut -d' ' -f1)" ]; }
save_area() {	# $1 name, $2 the read command on the Kindle. Compare with same afterwards.
	say "saving $1"
	kssh "$2 2>/dev/null" </dev/null >"$SAVE/$1"
}
# whose_system FILE: is this copy of partition 1 Amazon's system, one of swyr's, or a mixture of both (a write that was cut off)? Its number as a file system
# lies in the first block and goes first, the name of Amazon's version far behind the end of our image, and NAME=swyr is in every image of ours
whose_system() {
	id=$(dd if="$1" bs=1 skip=1128 count=16 2>/dev/null | xxd -p)
	new=; ! LC_ALL=C grep -a -q 'NAME=swyr' "$1" || new=1
	old=; ! LC_ALL=C grep -a -q 'Kindle 5\.6\.1\.1 ' "$1" || old=1
	if [ "$id" = 380c7f4e6e0041a1a03f9af1686e2334 ] && [ -n "$old" ] && [ -z "$new" ]; then echo amazon
	elif [ "$id" = 6b6f732d707741318000000000000001 ] && [ -n "$new" ]; then echo swyr
	else echo mixed; fi
}
# check_kernel UIMAGE OUT: both checksums, addresses and size, writes a copy padded to whole blocks, prints the version
check_kernel() {
	python3 -I - "$1" "$2" <<'PY'
import re, struct, sys, zlib
d = open(sys.argv[1], 'rb').read()
if len(d) < 1000000: sys.exit('too small for a kernel')
magic, hcrc, _, size, load, entry, dcrc, kind = struct.unpack('>8I', d[:32])
if magic != 0x27051956: sys.exit('not a uImage')
if zlib.crc32(d[:4] + bytes(4) + d[8:64]) != hcrc: sys.exit('header checksum wrong')
if size + 64 > len(d) or zlib.crc32(d[64:64 + size]) != dcrc: sys.exit('data checksum wrong')
if (load, entry, kind) != (0x70008000, 0x70008000, 0x05020200): sys.exit('address or type differs from the stock kernel')
d += bytes(-len(d) % 4096)
if len(d) > 0x7F8000: sys.exit('more than the bootloader can load')
m = re.search(rb'Linux version (\S+)', d)
if not m: sys.exit('no version inside')
open(sys.argv[2], 'wb').write(d)
print(m.group(1).decode())
PY
}
banner() { LC_ALL=C grep -a -o -m1 'Linux version [^#]*#[0-9][ -~]*' "$1" | head -1; }	# the text the running kernel shows in /proc/version

sum() { shasum -a 256 "$1" | cut -d' ' -f1; }

# put LOCAL REMOTE: copies a file beside the target, compares checksums, then moves it into place.
put() {
	kssh "cat >'$2.new'" <"$1" || die "copying $1 failed"
	put_sum=$(kssh "sha256sum '$2.new'" </dev/null | cut -d' ' -f1)
	[ "$put_sum" = "$(sum "$1")" ] || die "$1 arrived damaged, nothing was replaced"
	kssh "mv '$2.new' '$2' && sync" </dev/null || die "could not place $2"
}
