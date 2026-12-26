# restart-reader.sh: runs on the Kindle, sent by install.sh and remove.sh. Restarts the reading program, not the Kindle.
# "request usb" makes KOReader save and end, as before drive mode. Without the flag for drive mode its service starts it
# again at once. A book that was open comes back on its page.
old=$(cat /run/kos/reading 2>/dev/null)
lines=$(wc -l </data/log/reader.log)
i=0
while [ "$(cat /run/kos/reading 2>/dev/null)" = "$old" ] && [ $i -lt 40 ]; do
	[ $((i % 10)) -ne 0 ] || lipc-set-prop -q kos request usb
	i=$((i + 1)); sleep 1
done
i=0
while { [ ! -e /run/kos/fitted ] || [ "$(cat /run/kos/reading 2>/dev/null)" = "$old" ]; } && [ $i -lt 60 ]; do
	i=$((i + 1)); sleep 1
done
sleep 12
now=$(cat /run/kos/reading 2>/dev/null)
[ -e /run/kos/fitted ] && [ -n "$now" ] && [ "$now" != "$old" ] && echo "READER RUNS"
echo "--- the reader's log since then"
tail -n +$((lines + 1)) /data/log/reader.log
