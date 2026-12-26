#!/bin/bash
# The whole device part, once: put-on-kindle.sh [SETDIR]
# Copies the dictionaries, sets the reader to them, proves them with the timed test list, and proves that the books,
# history and reading places are as before. It can be run again at any time: what is already there is not copied again.
#
# It NEVER sleeps, suspends or restarts the Kindle, and does not begin, or go on to the next step, when the Kindle
# could fall asleep meanwhile (see awake). The Kindle has to be on the cable. It may show the sleep picture:
# then the picture is up again at the end.
# It writes only below koreader/data/dict and the three dictionary keys of settings.reader.lua.
# Ends with 0 and "ALL GOOD" only if everything held. If anything did not, the old state is put back (see undo).
# Its records: the folder named in the first line it prints.
# For a trial: KINDLE_SSH = a program that runs its argument on the pretend Kindle, KINDLE_LOCK = another lock folder.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SET=${1:-/Users/owner/kindle-build/dict/set}
LOCK=${KINDLE_LOCK:-/Users/owner/kindle-tmp/kindle-control/device.lock.d}
REC=/Users/owner/kindle-tmp/kindle-dict/run-$(date +%m%d-%H%M%S)
KO=/mnt/us/koreader; D=$KO/data/dict; S=$KO/settings.reader.lua
ROOM=512000			# kB that have to stay free on the books drive
K() {
	if [ -n "${KINDLE_SSH:-}" ]; then "$KINDLE_SSH" "$1"; return; fi
	ssh -i /Users/owner/.ssh/kindle-login-owner -o UserKnownHostsFile=/Users/owner/.ssh/kindle-login-known_hosts \
		-o 'HostKeyAlias=[192.0.2.10]:2223' -o ConnectTimeout=8 -o ServerAliveInterval=10 -o BatchMode=yes -p 2223 root@10.55.0.2 "$1"
}
die() { echo "STOPPED: $*"; exit 1; }

mkdir "$LOCK" 2>/dev/null || die "someone else has the Kindle: $(cat "$LOCK/owner.txt" 2>/dev/null)"
echo "dictionaries $(date)" >"$LOCK/owner.txt"
held= hold= wifi= changed= placed= shown= bad=
finish() {
	rc=$?; trap - EXIT; trap '' INT TERM HUP; set +e
	[ $rc = 0 ] || [ -z "$changed$placed" ] || { ( undo ); [ "${was:-}" != screenSaver ] || [ -z "$changed" ] || shown=1; }
	[ -z "$held" ] || K 'rm -f /run/kos/usb-host' </dev/null || echo "the reader comes back by itself within two minutes"
	[ -z "$shown" ] || ( picture )
	[ -z "$hold" ] || K 'kos-hold off' </dev/null || echo "the hold against sleep runs out by itself, an hour after it began"
	if [ -n "$wifi" ]; then
		exec 8>&-; wait $wifi
		K 'flock -n /run/kos/wifi.lock true && echo "the wifi lock is free again, sleep is as it was"' </dev/null || echo "THE WIFI LOCK IS STILL HELD"
	fi
	rm -f "$LOCK/owner.txt"; rmdir "$LOCK"
	[ $rc != 0 ] || echo "ALL GOOD"
	exit $rc
}
trap finish EXIT; trap 'exit 130' INT TERM HUP
mkdir -p "$REC"; echo "records: $REC"

# Awake now, and it stays so. swyr's kos-hold forbids sleep for as long as this job takes. An image from before kos-hold
# either has the power service that never sleeps with the cable in, or (pass 7) this job holds the wifi lock: that power
# service does not sleep while anybody holds it, whatever it reads from the cable. Nothing is hidden or changed for it, the
# lock ends with this job, with the login, or after 40 minutes by itself. And there has to be power on the cable (three
# looks, a second apart), its network has to be up, and nothing may have begun a sleep or hold the reader back.
awake() {
	K 'case "$(kos-hold status 2>/dev/null)" in on:*) ;; *) grep -q "no sleep: the cable is in" /usr/sbin/kosd ||
		{ grep -q "the wifi driver is being changed" /usr/sbin/kosd && ! flock -n /run/kos/wifi.lock true; } ;; esac || { echo "this power service may sleep on the cable"; exit 1; }
	for i in 1 2 3; do
		[ "$(cat /sys/devices/platform/aplite_charger.0/connected 2>/dev/null)" = 1 ] || { echo "no power on the cable, it could fall asleep"; exit 1; }
		[ "$(cat /sys/class/net/usb0/carrier 2>/dev/null)" = 1 ] || { echo "the cable network is not up, it could fall asleep"; exit 1; }
		st=$(lipc-get-prop com.lab126.powerd state); case "$st" in active|screenSaver) ;; *) echo "it is on its way to sleep ($st), run this again in a minute"; exit 1 ;; esac
		sleep 1
	done
	[ "$(kos-usb mode)" = network ] || { echo "a computer has the books drive"; exit 1; }
	[ ! -e /run/kos/usb-host ] || { echo "the reader is held back by something else"; exit 1; }
	t=$(cat /run/kos/reading 2>/dev/null); [ -n "$t" ] || { echo "no reader is running"; exit 1; }
	[ $(($(cut -d. -f1 /proc/uptime) - t)) -ge 60 ] || { echo "the reader has only just started, wait a minute"; exit 1; }' </dev/null || die "not begun, or not gone on"
}
# Books byte for byte; the history as a list of books; for each book the place, the marks and whether it is finished.
state() {	# state NAME [places]: records into $REC/NAME.*, all of it or only the places
	[ -n "${2:-}" ] || K "cd /mnt/us/documents && find . -type f ! -path '*.sdr/*' ! -path './dictionaries/*' -exec md5sum {} + | sort -k 2" </dev/null >"$REC/$1.books"
	K "cat >/tmp/dict-state.lua; cd /opt/koreader && find /mnt/us/documents $KO/docsettings $KO/hashdocsettings -name 'metadata.*.lua' 2>/dev/null | sort | ./luajit /tmp/dict-state.lua; rm -f /tmp/dict-state.lua" >"$REC/$1.places" <<-'X'
	for _, h in ipairs(dofile("/mnt/us/koreader/history.lua")) do print("history", h.file) end
	for f in io.lines() do
	    local t = dofile(f)
	    print("place", f, tostring(t.percent_finished), tostring(t.last_xpointer or t.last_page), "marks " .. #(t.annotations or t.bookmarks or {}), t.summary and tostring(t.summary.status))
	end
	X
	grep -q '^history' "$REC/$1.places" || die "the history could not be read"
	[ -z "${2:-}" ] || return 0
	K "md5sum <$KO/settings/lookup_history.lua" </dev/null >"$REC/$1.lookups"
	K "if [ -e $KO/crash.log ]; then md5sum <$KO/crash.log; else echo none; fi" </dev/null >"$REC/$1.crash"
	[ -s "$REC/$1.books" ] || die "the books could not be read"
}
same() {	# same A B KIND WHAT
	if cmp -s "$REC/$1.$3" "$REC/$2.$3"; then echo "same: $4"; else echo "CHANGED: $4"; diff "$REC/$1.$3" "$REC/$2.$3" | head -20; bad=1; fi
}
last_book() { K "cd /opt/koreader && ./luajit -e 'local h = dofile(\"$KO/history.lua\")[1]; print(h.time .. \" \" .. h.file)'" </dev/null; }	# when and what was opened last
room() { K "df -k /mnt/us | tail -1 | awk '{print \$(NF-2)}'" </dev/null; }

stop_reader() {	# the way swyr stops it before a computer gets the drive: it closes the book, saves everything and ends
	held=1
	K ': >/run/kos/usb-host; lipc-set-prop -q kos request usb
	i=0; while [ -e /run/kos/reading ] && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
	[ ! -e /run/kos/reading ] || { echo "the reader did not end"; exit 1; }
	echo "reader stopped after $i s"' </dev/null
}
start_reader() {	# back within two minutes, and it stays. It opens the same place again
	K 'rm -f /run/kos/usb-host; i=0; until [ -e /run/kos/reading ]; do i=$((i + 1)); [ $i -lt 95 ] || exit 1; sleep 1; done
	a=$(cat /run/kos/reading); sleep 20; [ "$(cat /run/kos/reading 2>/dev/null)" = "$a" ]' </dev/null || return 1
	held=; echo "reader is back and stays"
}
settings_in() {	# settings_in FILE: whole, checked, and only while the reader is down
	K "cat >$S.part" <"$1" || return 1
	[ "$(K "md5sum <$S.part | cut -d' ' -f1" </dev/null)" = "$(md5 -q "$1")" ] || return 1
	K "cd /opt/koreader && ./luajit -e 'local t = dofile(\"$S.part\"); assert(t.screensaver_dir)' && [ -e /run/kos/usb-host ] && [ ! -e /run/kos/reading ] && mv -f $S.part $S && sync" </dev/null
}
put_file() {	# put_file LOCAL NAME: to $D/NAME, by a temporary name, compared, then renamed
	K "mkdir -p $D/${2%/*} && cat >$D/$2.part && sync" <"$1" || return 1
	[ "$(K "md5sum <$D/$2.part | cut -d' ' -f1" </dev/null)" = "$(md5 -q "$1")" ] || { K "rm -f $D/$2.part" </dev/null; return 1; }
	K "mv -f $D/$2.part $D/$2 && sync" </dev/null
}
undo() {	# everything as it was before this run
	echo "PUTTING THE OLD STATE BACK"
	if [ -n "$changed" ]; then stop_reader; settings_in "$REC/settings.before" && echo "the old settings are back"; fi
	for f in $placed; do
		if [ -e "$REC/old/$f" ]; then put_file "$REC/old/$f" $f && echo "the old one is back: $f"
		else
			K "rm -f $D/$f $D/$f.part" </dev/null && echo "taken away: $f"
			case $f in *.idx) K "rm -f $D/$f.oft" </dev/null ;; esac
		fi
	done
	for s in 1-money 2-dictionary 3-books 4-encyclopedia; do K "rmdir $D/$s 2>/dev/null" </dev/null; done
	[ -z "$changed$held" ] || start_reader || echo "THE READER IS NOT BACK"
	state undone
	same start undone books "every book, after putting back"; same start undone places "history and places, after putting back"
	K "ls -la $D" </dev/null; echo "free on the books drive: $(room) kB"
}
picture() {	# it lay there with the sleep picture up: the button once for the page, once more for the picture, light off again
	shown=
	K 'st() { lipc-get-prop com.lab126.powerd state; }
	[ "$(st)" = screenSaver ] || exit 0
	lipc-set-prop com.lab126.powerd powerButton 1; sleep 3; [ "$(st)" != active ] || lipc-set-prop com.lab126.powerd powerButton 1; sleep 6
	echo "the picture is up again: $(st), light $(cat /sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity)"' </dev/null
}

case "$(K 'if command -v kos-hold >/dev/null; then kos-hold status; elif grep -q "no sleep: the cable is in" /usr/sbin/kosd; then echo cable; else echo lock; fi' </dev/null)" in
off*) hold=1; K 'kos-hold on 3600 the dictionaries are copied' </dev/null || die "it cannot be held awake" ;;
on*) echo "another job already holds it awake, that stays as it is" ;;
cable) echo "this power service does not sleep with the cable in" ;;
lock)
	mkfifo "$REC/hold"
	K 'exec 9>/run/kos/wifi.lock; flock -n 9 || exit 1; echo held; read -t 2400 x' <"$REC/hold" >"$REC/hold.out" & wifi=$!
	exec 8>"$REC/hold"
	i=0; until grep -q held "$REC/hold.out" || [ $i -ge 20 ]; do sleep 1; i=$((i + 1)); done
	grep -q held "$REC/hold.out" || die "the wifi lock is not to be had, it could fall asleep"
	echo "held awake by the wifi lock, for this job only" ;;
*) die "no answer from the Kindle" ;;
esac
awake
was=$(K 'lipc-get-prop com.lab126.powerd state' </dev/null)
state start; echo "found: $was"
echo "$(wc -l <"$REC/start.books" | tr -d ' ') files of books, $(grep -c ^history "$REC/start.places") books in the history"
echo "--- the same words in the old dictionary, for its time and the memory it leaves"
export REC
if [ -z "${KINDLE_SSH:-}" ]; then
	printf '#!/bin/bash\nexec ssh -i /Users/owner/.ssh/kindle-login-owner -o UserKnownHostsFile=/Users/owner/.ssh/kindle-login-known_hosts -o "HostKeyAlias=[192.0.2.10]:2223" -o ConnectTimeout=8 -o ServerAliveInterval=10 -o BatchMode=yes -p 2223 root@10.55.0.2 "$@"\n' >"$REC/ssh"
	chmod 755 "$REC/ssh"
fi
KINDLE_SSH=${KINDLE_SSH:-$REC/ssh} python3 "$HERE/lookup_test.py" before "$REC/before.tsv"

# 1. The files. Room for all of it first, then again before each. The .ifo, which makes a dictionary visible, is last.
cd "$SET"
sets=$(ls -d [1-9]-*); [ "$(echo $sets)" = "1-money 2-dictionary 3-books 4-encyclopedia" ] || die "$SET is not the set"
for s in $sets; do for ext in dict.dz idx css ifo; do ls $s/*.$ext >/dev/null; done; done
K "cd $D 2>/dev/null && md5sum [1-9]-*/*.dz [1-9]-*/*.idx [1-9]-*/*.css [1-9]-*/*.ifo 2>/dev/null; true" </dev/null >"$REC/there"
need=0; todo=
for ext in dict.dz idx css ifo; do for s in $sets; do f=$(ls $s/*.$ext); m=$(md5 -q "$f")
	if grep -qx "$m  $f" "$REC/there"; then echo "already there: $f"; else todo="$todo $f"; need=$((need + $(stat -f %z "$f") / 1024 + 32)); fi
done; done
free=$(room); echo "free on the books drive: $free kB, to copy: $need kB"
[ $((free - need)) -ge $ROOM ] || die "less than $ROOM kB would stay free, nothing copied"
for f in $todo; do
	awake
	b=$(stat -f %z "$f"); [ $(($(room) - b / 1024)) -ge $ROOM ] || die "no room for $f"
	if grep -q "  $f\$" "$REC/there"; then	# an older one: kept on the Mac for the way back
		mkdir -p "$REC/old/${f%/*}"; K "cat $D/$f" </dev/null >"$REC/old/$f"
		grep -qx "$(md5 -q "$REC/old/$f")  $f" "$REC/there" || die "the old $f could not be kept"
	fi
	t=$(date +%s); placed="$placed $f"
	put_file "$f" $f || die "the copy of $f was cut short or bad"
	echo "copied: $f, $b bytes, $(($(date +%s) - t)) s"
done

# 2. The settings, with the reader stopped, or only the reader afresh when a dictionary changed under the same settings.
awake
K "cat $S" </dev/null >"$REC/settings.now"
python3 "$HERE/reader_settings.py" "$REC/settings.now" "$REC/settings.wanted"
if cmp -s "$REC/settings.now" "$REC/settings.wanted" && [ -z "$todo" ]; then echo "settings: already so"; cp "$REC/start.places" "$REC/closed.places"
else
	stop_reader || die "settings not touched"
	[ "$was" != screenSaver ] || shown=1
	# the mark is there when a book was open, and then the reader opens it again, else the library
	if K '[ -e /run/kos/reopen ]' </dev/null; then book=$(last_book); [ -n "$book" ] || die "the history could not be read"; echo "a book was open: ${book#* }"; else book=; echo "the library was showing"; fi
	state closed places
	K "cat $S" </dev/null >"$REC/settings.before"
	python3 "$HERE/reader_settings.py" "$REC/settings.before" "$REC/settings.new"
	diff "$REC/settings.before" "$REC/settings.new" || true
	settings_in "$REC/settings.new" || die "the new settings did not load, or the reader came back too early"
	changed=1
	start_reader || die "the reader did not stay up with the new settings"
	if [ -n "$book" ]; then
		i=0; until now=$(last_book); [ "${now%% *}" -gt "${book%% *}" ] || [ $i -ge 60 ]; do sleep 1; i=$((i + 1)); done
		if [ "${now%% *}" -gt "${book%% *}" ] && [ "${now#* }" = "${book#* }" ]; then echo "same: the book is open again"; else echo "CHANGED: the book is not open again: $now"; bad=1; fi
	fi
fi

# 3. The reader's own sdcv: it sees the four, one lookup in all four (makes their small index files, once, some 15 s, so that
# nobody waits for that later), then the test list, timed.
K "cd /opt/koreader && ./sdcv -l -n --data-dir $D" </dev/null | tee "$REC/listed"
for n in 'Money and business' 'Dictionary' 'Words from your books' 'Encyclopedia'; do grep -q "^$n " "$REC/listed" || { echo "MISSING: $n"; bad=1; }; done
K "cd /opt/koreader; a=\$(cut -d' ' -f1 /proc/uptime); ./sdcv -n --utf8-input --utf8-output --data-dir $D -u 'Money and business' -u Dictionary -u 'Words from your books' -u Encyclopedia --exact-search -- 'opportunity cost' >/dev/null 2>&1; echo first lookup: \$a to \$(cut -d' ' -f1 /proc/uptime); sync; ls -la $D/*/*.oft; for s in 1-money 2-dictionary 3-books 4-encyclopedia; do ls $D/\$s/*.oft >/dev/null || exit 1; done" </dev/null
KINDLE_SSH=${KINDLE_SSH:-$REC/ssh} python3 "$HERE/lookup_test.py" kindle "$REC/lookups.tsv" || bad=1
read -r f0 c0 <"$REC/before.tsv.mem"; read -r f1 c1 <"$REC/lookups.tsv.mem"
echo "lowest free memory: $f1 kB, with cache $c1 kB. With the old dictionary, just before: $f0 kB, with cache $c0 kB"
[ $c1 -ge $((c0 - c0 / 20)) ] || { echo "LESS MEMORY than the old dictionary left, by more than one part in twenty"; bad=1; }

# 4. The owner's files are as they were. First the picture: the reader saves the place when it comes up.
[ -z "$shown" ] || { picture; shown=; }
state end
same start end books "every book, byte for byte"
same start end places "history and reading places"
same start end lookups "the list of words looked up"
same start end crash "the reader's crash log"
K "awk '/starting KOReader/ { s = \"\" } { s = s \"\\n\" \$0 } END { print s }' /data/log/reader.log" </dev/null | grep -i 'traceback\|ended with code\|crash' >"$REC/errors" || true
[ ! -s "$REC/errors" ] || { echo "THE READER'S LOG SAYS:"; head -5 "$REC/errors"; bad=1; }
free=$(room); echo "free on the books drive: $free kB"; [ "$free" -ge $ROOM ] || bad=1
K 'cd '$D' && md5sum [1-9]-*/*.dz [1-9]-*/*.idx [1-9]-*/*.css [1-9]-*/*.ifo' </dev/null >"$REC/placed"
for ext in dict.dz idx css ifo; do for s in $sets; do f=$(ls $s/*.$ext); grep -qx "$(md5 -q "$f")  $f" "$REC/placed" || { echo "NOT THE SAME AS ON THE MAC: $f"; bad=1; }; done; done
K '[ -e /run/kos/reading ] && echo "the reader is running, state $(lipc-get-prop com.lab126.powerd state)"' </dev/null || bad=1
[ -z "$bad" ] || die "see above"
