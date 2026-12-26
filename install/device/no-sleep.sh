#!/bin/sh
# no-sleep.sh on SECONDS [JOB] | again SECONDS [JOB] | off [JOB]		lib.sh (no_sleep) sends it over the login
# A job over the login must not find the Kindle asleep half way: only its button brings the login back. So every job calls "on" before its first
# change, "again" after a restart in its middle, and "off" at its end, pass or fail. Sleep as the owner has set it is not changed, and it is not switched
# off for longer than the jobs: this lives in memory, so every restart clears it, and it runs out by itself after SECONDS if the job dies.
#   swyr     its own hold for jobs (kos-hold). An older swyr has none: it does not sleep on cable power, and the cover below is for the loss of that
#   Amazon   the keep-awake job (device/stay-awake) begins 5 minutes after a start. The cover also holds before that, against button and cover
# The cover: every sleep, in Amazon's system (powerd) and in swyr (kosd), is the word "mem" written to $SWITCH. While /dev/null lies over it that word
# goes nowhere.
# JOB is a name without spaces. Each job has a mark of its own, with the end of its time: one that ends or dies takes nothing from another, sleep
# is given back with the last one. kos-hold does that itself since pass 11 ("on NAME SECONDS WHY", "off NAME"). That of pass 10 knows one mark only: it gets the longest
# of ours, and a longer hold that somebody else set stays.
# "on" refuses without power from the cable. "again" does not: in the middle of a job staying awake matters more.
PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
R=/var/run; [ ! -e /run/kos/boot.env ] || R=/run/kos
HOLD=/usr/sbin/kos-hold
no() { echo "REFUSED: $*" >&2; exit 3; }
covered() { grep -q " /sys/power/state " /proc/mounts; }
now() { cut -d. -f1 /proc/uptime; }

# What the end of a job does, also when its time runs out: then a shell of its own runs this text.
#   last MARK    is no other job's time running?
#   open_up MARK the cover goes, also while a program has the switch open: then it goes from its place at once, and entirely when that program lets go
END='
last() {
	t=$(cut -d. -f1 /proc/uptime)
	for m in $R/jobs-awake/*; do
		[ "$m" != "$1" ] && read -r e i <"$m" 2>/dev/null || continue
		[ "$e" -le "$t" ] || return 1
	done
}
open_up() {
	n=0
	while grep -q " /sys/power/state " /proc/mounts; do
		umount /sys/power/state 2>/dev/null || umount -l /sys/power/state || return 1
		n=$((n + 1)); [ $n -lt 5 ] || return 1
	done
	last $1 || mount -o bind /dev/null /sys/power/state	# another job began in this very moment and still saw the cover
}
'
eval "$END"
[ "$(hostname)" != kindle-rescue ] || exit 0	# rescue has no sleep
order=${1:-}
case "$order" in
on|again)
	case "${2:-}" in ''|*[!0-9]*) no "for how many seconds?" ;; esac
	s=$2; job=${3:-install} ;;
off) job=${2:-install} ;;
*) no "on, again or off" ;;
esac
case "$job" in *[!A-Za-z0-9._-]*|[-.]*) no "a job's name has only letters, numbers, dots and dashes" ;; *[!0-9]*) ;; *) no "a job's name is not a number" ;; esac
MARK=$R/jobs-awake/$job		# "END NUMBER". NUMBER: a later call of the same job has another one
[ ! -e /run/kos/boot.env ] || [ ! -x $HOLD ] || own=1

# mark JOB SECONDS NUMBER
mark() { mkdir -p $R/jobs-awake; echo "$(($(now) + $2)) $3" >$R/jobs-awake/$1.new && mv -f $R/jobs-awake/$1.new $R/jobs-awake/$1; }
# timer JOB SECONDS NUMBER: the end of its time. The mark goes only after the cover: as long as that is there, some job has it on its list
timer() {
	m=$R/jobs-awake/$1
	setsid /bin/sh -c "R=$R; $END
sleep $2
read -r e i <$m && [ \"\$i\" = $3 ] || exit 0
i=0; while last $m && ! open_up $m && [ \$i -lt 60 ]; do sleep 60; i=\$((i + 1)); done
rm -f $m" </dev/null >/dev/null 2>&1 &
}
# The version before this one had a single mark for all, with "PROCESS-SECOND" of its beginning, and no job of it was given more than an hour. Its own timer may have
# died with its job, then nothing would ever take that mark away. So it becomes a job like the others, for the rest of its hour. Its old timer does nothing without it
for o in $R/kos-job-awake $R/job-awake; do
	[ -e $o ] || continue
	was=$(cat $o); was=${was##*-}; case "$was" in ''|*[!0-9]*) was=0 ;; esac
	left=$((was + 3600 - $(now)))
	[ $left -le 0 ] || { mark job-before $left $o && timer job-before $left $o; }
	rm -f $o
done

case "$order" in
on|again)
	[ "$order" = again ] || [ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] ||
		no "no power from the cable. On battery this Kindle could fall asleep in the middle of the job"
	if [ -n "${own:-}" ]; then		# one that knows no names ends with code 2 and has changed nothing
		c=0; o=$($HOLD on "$job" $s "a job of install/" 2>/dev/null) || c=$?
		if [ $c != 2 ]; then [ $c = 0 ] && echo "$o" | grep '^on' || no "swyr's hold against sleep did not go on"; exit 0; fi
	fi
	me=$$-$(now)
	mark "$job" $s $me || no "no mark could be made for this job"
	if [ -n "${own:-}" ]; then
		h=0; why=; [ ! -s $R/hold ] || read -r h why <$R/hold
		case "$why" in 'a job of install/'*) ;; *)		# somebody else's
			[ -z "$why" ] || echo "$h $why" >$R/hold-before
			[ "$h" -lt $(($(now) + s)) ] || { echo "awake for this job, $s s at most, by a hold that is there already"; exit 0; } ;;
		esac
		e=$(cat $R/jobs-awake/* | sort -n | tail -n 1); e=${e%% *}
		$HOLD on $((e - $(now))) "a job of install/" | grep '^on' || { rm -f $MARK; no "swyr's hold against sleep did not go on"; }
		exit 0
	fi
	covered || mount -o bind /dev/null /sys/power/state
	covered || { rm -f $MARK; no "/sys/power/state could not be covered, so this Kindle could fall asleep in the middle of the job"; }
	timer "$job" $s $me
	echo "awake for this job, $s s at most" ;;
off)
	[ -z "${own:-}" ] || [ ! -d $R/hold ] || { $HOLD off "$job"; exit 0; }		# its marks have names, they lie in a folder
	[ -e $MARK ] || [ -n "${own:-}" ] || exit 0
	if ! last $MARK; then
		rm -f $MARK; echo "this job is over. Another one still holds the Kindle awake"; exit 0
	fi
	if [ -n "${own:-}" ]; then
		rm -f $MARK
		h=0; why=; [ ! -s $R/hold ] || read -r h why <$R/hold
		case "$why" in ''|'a job of install/'*) ;; *) rm -f $R/hold-before; echo "this job is over. A hold of somebody else stays: $why"; exit 0 ;; esac
		h=0; [ ! -s $R/hold-before ] || read -r h why <$R/hold-before
		rm -f $R/hold-before
		if [ "$h" -gt "$(now)" ]; then $HOLD on $((h - $(now))) "$why"; else $HOLD off; fi
		exit 0
	fi
	open_up $MARK || no "/sys/power/state is still covered. It is tried again when the time of this job is over, and the next restart opens it"
	rm -f $MARK
	echo "sleep is again as it was before this job" ;;
esac
