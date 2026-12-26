#!/bin/sh
# remove-amazon-books.sh [--plan] [login options, see lib.sh]
# Takes Amazon's copy protected store books, the samples, Amazon's leftovers and its dumps off the books drive. Adds nothing.
# Runs only from swyr, on a start that proved healthy, and not during a kernel proof. A confirmed stage A is not needed: every file is
# on this Mac first, and Amazon's system starts without its store books. --plan also runs from Amazon's system.
# The plan is made new on every run, from the Kindle as it is at that moment: the book files themselves say whether they are
# encrypted. What goes, and why everything else stays, is decided by books-plan.py. Amazon's system keeps all it needs to start: only
# documents/ and dumps at the top of the drive are looked at, system/ and the rest are not.
# --plan   prints the plan and ends. Nothing is written or removed, on the Kindle or here.
# Before anything is removed each file is safe on the Mac: either the Mac backup holds the same file, compared by checksum, or it is
# copied to SAVE_ROOT/books-DATE/copied/ and compared there. Then the files go one by one, by the exact names in the plan, each
# only if it still has that checksum. A folder goes only when it is empty. Every removal is in SAVE_ROOT/books-DATE/log.txt.
set -eu
SELF=$0

no() { echo "REFUSED: $*" >&2; exit 3; }

# ---------------------------------------------------------------- on the Kindle
US=/mnt/us
LIST=/tmp/kos-books.txt		# in memory
d_guard() {
	case "$(cat /proc/board_id)" in 00A*|016*) ;; *) no "board number is not the Wi-Fi Paperwhite 1" ;; esac
	grep -q ' /mnt/us ' /proc/mounts && [ -d $US/documents ] || no "the books drive is not there, is it open on a computer?"
	[ -e /run/kos/boot.env ] || [ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || no "Amazon's system started less than 5 minutes ago, leave it alone until then"
}
d_ready() {	# rescue has no /run/kos/boot.env, Amazon's system neither
	[ "$(hostname)" != kindle-rescue ] && [ -e /run/kos/boot.env ] || no "swyr is not what runs"
	[ -e /run/kos/healthy ] || no "this start of swyr has not proved healthy yet"
	[ ! -e /run/kos/stock/etc/upstart/kos-proof.conf ] || no "a kernel proof is under way, or its rest is there (prove-kernel.sh --clean)"
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || [ "$(dd if=/dev/mmcblk0 bs=4096 skip=65 count=1184 2>/dev/null | md5sum | cut -d' ' -f1)" != 898a5d0d2c0903643b1149c1f134be89 ] ||
		no "our kernel was only started for a proof"
	[ "$(uname -r)" = 2.6.31-rt11-lab126 ] || [ "$(dd if=/dev/mmcblk0 bs=1 skip=266272 count=9 2>/dev/null)" != "swyr gate" ] || [ "$(dd if=/dev/mmcblk0 bs=4 skip=1360896 count=1 2>/dev/null)" = ours ] ||
		no "our kernel runs on trial behind the gate, the next start is Amazon's kernel again"
}
d_locked() {	# $1: a book file. True if it is encrypted: Mobi header, record 0, encryption type 2 (0 none, 1 an old kind that is no store book)
	[ "$(dd if="$1" bs=1 skip=60 count=8 2>/dev/null)" = BOOKMOBI ] || return 1
	o=$(dd if="$1" bs=1 skip=78 count=4 2>/dev/null | hexdump -v -e '1/1 "%02x"')
	[ "$(dd if="$1" bs=1 skip=$((0x$o + 12)) count=2 2>/dev/null | hexdump -v -e '1/1 "%02x"')" = 0002 ]
}
d_list() {
	cd $US
	for f in *; do [ ! -f "$f" ] || echo "t $(stat -c %s "$f") $f"; done
	cd documents
	find . -type d | sed -n 's#^\./#d #p'
	find . -type f | while IFS= read -r p; do echo "f $(stat -c %s "$p") ${p#./}"; done
	find . -type f | grep -i -e '\.azw$' -e '\.azw3$' -e '\.mobi$' -e '\.prc$' | grep -v '\.sdr/' | while IFS= read -r p; do ! d_locked "$p" || echo "p ${p#./}"; done
	echo "end"		# a listing that was cut off has no last line
}
d_sums() {	# checksums of the files named in LIST, one name per line, seen from the top of the drive
	cd $US
	while IFS= read -r p; do [ ! -f "./$p" ] || sha256sum "./$p"; done <$LIST
}
d_send() { cd $US; p=$(sed -n "$1p" $LIST); [ -f "./$p" ] && cat "./$p"; }	# the file in line $1 of LIST
d_remove() {	# LIST: "f CHECKSUM NAME" or "d - NAME", one per line, removed one at a time
	d_ready
	cd $US
	while IFS=' ' read -r kind want p; do
		case "$(printf '%s' "$p" | tr A-Z a-z)" in	# the drive does not tell capitals from small letters
		''|/*|../*|*/../*|documents/dictionaries|documents/dictionaries/*|"documents/my clippings"*|*.epub|*.pdf|*.lua|*.lua.old) echo "kept, not allowed: $p"; continue ;;
		documents/?*) ;;
		*/*) echo "kept, not allowed: $p"; continue ;;
		*-juno_*|indexer_dump_*.txt) ;;		# at the top only Amazon's dumps
		*) echo "kept, not allowed: $p"; continue ;;
		esac
		if [ "$kind" = f ]; then
			[ "$(sha256sum "./$p" 2>/dev/null | cut -d' ' -f1)" = "$want" ] || { echo "kept, changed: $p"; continue; }
			rm "$US/$p" && echo "removed $want $p" || echo "kept, could not be removed: $p"
		elif [ "$kind" = d ]; then
			rmdir "$US/$p" 2>/dev/null && echo "removed folder $p" || echo "kept, not empty: $p"
		fi
	done <$LIST
	rm $LIST
	sync
}

# ---------------------------------------------------------------- on the Mac
# split PLAN CHECKSUMS-OF-THE-BACKUP BACKUP-FOLDER CHECKSUMS-OF-THE-KINDLE REMOVE COPY
# REMOVE is the list for d_remove. COPY names the files of it that the backup does not hold: SIZE, tab, name.
split() {
	python3 -I - "$@" <<'PY'
import hashlib, os, sys, unicodedata
def lines(path): return [l.rstrip('\n') for l in open(path, encoding='utf-8', errors='surrogateescape')]
def sums(path):
    r = {}
    for l in lines(path):
        h, p = l.split('  ', 1)
        r[p[2:] if p.startswith('./') else p] = h
    return r
nfc = lambda s: unicodedata.normalize('NFC', s)
plan = [l.split('\t') for l in lines(sys.argv[1])]
backup = {nfc(k): v for k, v in sums(sys.argv[2]).items()}
kindle = sums(sys.argv[4])
rem = open(sys.argv[5], 'w', encoding='utf-8', errors='surrogateescape'); cp = open(sys.argv[6], 'w', encoding='utf-8', errors='surrogateescape')
for kind, why, p, size in plan:
    if kind == 'kept': continue
    p = p if kind == 'top' else 'documents/' + p
    if kind == 'dir': print('d - ' + p, file=rem); continue
    have = kindle.get(p)
    if not have: sys.exit('no checksum came back for ' + p)
    f = os.path.join(sys.argv[3], p)
    if backup.get(nfc(p)) != have or not os.path.isfile(f) or hashlib.sha256(open(f, 'rb').read()).hexdigest() != have:
        print(size + '\t' + p, file=cp)
    print('f', have, p, file=rem)
PY
}
show() {	# $1: plan
	awk -F '\t' '
		$1 == "kept" { k = k "stays  " $2 ": " $3 "\n"; next }
		{ n[$1 == "dir" ? "folders" : $2]++; b += $4; printf "goes   %-9s %10s  %s\n", $2, $4, $3 }
		END { printf "%s", k; for (x in n) printf "%d %s, ", n[x], x; printf "%.1f MB in all\n", b / 1048576 }' "$1"
}
fetch() {	# copies every file named in COPY off the Kindle and compares it
	need=$(awk -F '\t' '{ s += $1 } END { print int(s / 1048576) }' "$SAVE/copy.txt")
	free=$(df -m "$SAVE" | awk 'END { print $(NF - 5) }')
	[ $((free - need)) -ge 2048 ] || die "only $free MB free on this Mac, $need MB have to be copied first. Nothing was removed"
	cut -f2 "$SAVE/copy.txt" >"$SAVE/copy-names.txt"
	[ -s "$SAVE/copy-names.txt" ] || return 0
	say "$(grep -c . "$SAVE/copy-names.txt") files are not in the Mac backup, copying them first ($need MB)"
	put "$SAVE/copy-names.txt" $LIST
	i=0
	while IFS= read -r p; do
		i=$((i + 1))
		mkdir -p "$SAVE/copied/$(dirname "$p")"
		dev d_send $i >"$SAVE/copied/$p" || die "copying $p failed, nothing was removed"
		want=$(awk -v p="$p" 'substr($0, 67) == p { print $1; exit }' "$SAVE/kindle.sha256")
		[ -n "$want" ] && [ "$(sum "$SAVE/copied/$p")" = "$want" ] || die "$p arrived damaged, nothing was removed"
	done <"$SAVE/copy-names.txt"
	say "copied and compared: $SAVE/copied"
}
mac_main() {
	HERE=$(cd "$(dirname "$0")" && pwd); SELF=$HERE/remove-amazon-books.sh
	. "$HERE/lib.sh"
	KC=/Users/owner/kindle-tmp/kindle-control; PLAN=
	while [ $# -gt 0 ]; do
		login_arg "$@"
		if [ "$LOGIN_USED" -gt 0 ]; then shift 2
		elif [ "$1" = --plan ]; then PLAN=1; shift
		else die "unknown option $1"; fi
	done
	SUMS=$KC/backup/device.sha256; BACKUP=$KC/backup/device-full
	[ -s "$SUMS" ] && [ -d "$BACKUP/documents" ] || die "the Mac backup is not where it was"
	find_login
	dev d_guard
	if [ -n "$PLAN" ]; then SAVE=$(mktemp -d); else keep_awake; dev d_ready; SAVE=$SAVE_ROOT/books-$(date +%Y%m%d-%H%M%S); mkdir -p "$SAVE"; fi
	dev d_list >"$SAVE/listing-all.txt"
	[ "$(tail -1 "$SAVE/listing-all.txt")" = end ] || die "the listing was cut off, nothing was removed"
	sed '$d' "$SAVE/listing-all.txt" >"$SAVE/listing.txt"
	python3 -I "$HERE/books-plan.py" <"$SAVE/listing.txt" >"$SAVE/plan.txt" || die "no plan could be made, nothing was removed"
	show "$SAVE/plan.txt"
	[ -z "$PLAN" ] || { say "only the plan, nothing was removed"; return 0; }

	awk -F '\t' '$1 == "file" { print "documents/" $3 } $1 == "top" { print $3 }' "$SAVE/plan.txt" >"$SAVE/names.txt"
	put "$SAVE/names.txt" $LIST
	dev d_sums | sed 's#^\([0-9a-f]*\)  \./#\1  #' >"$SAVE/kindle.sha256"
	split "$SAVE/plan.txt" "$SUMS" "$BACKUP" "$SAVE/kindle.sha256" "$SAVE/remove.txt" "$SAVE/copy.txt" || die "the comparison with the backup failed, nothing was removed"
	fetch
	put "$SAVE/remove.txt" $LIST
	dev d_remove >"$SAVE/log.txt" || die "stopped part way, what is gone is in $SAVE/log.txt"
	say "$(grep -c '^removed' "$SAVE/log.txt" || :) items removed, log: $SAVE/log.txt"
	grep '^kept' "$SAVE/log.txt" || :
}

if [ "${1:-}" = --on-device ]; then
	PATH=/usr/local/bin:/bin:/usr/bin:/usr/sbin:/sbin; export PATH
	shift; "$@"; exit
fi
mac_main "$@"
