#!/bin/bash
# Runs inside the tools container (see check.sh). /out and /proj are read only.
set -u
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
finish() { [ "$fail" -eq 0 ]; exit $?; }

IMG=/out/kindle-os.img
export QEMU_CPU=cortex-a8                    # the i.MX508 core
export QEMU_UNAME=2.6.31-rt11-lab126         # what the stock kernel reports
KOS_ENV="PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME"

# --- 2. filesystem ----------------------------------------------------------
mkdir -p /img /root0 /work
if e2fsck -fn "$IMG" >/work/fsck 2>&1; then ok "filesystem is clean (e2fsck)"; else bad "e2fsck: $(tail -3 /work/fsck)"; fi
if mount -t ext3 -o ro,loop "$IMG" /img; then ok "mounts read only as a root filesystem"; else bad "does not mount"; finish; fi
for p in sbin/init bin/busybox bin/sh usr/sbin/dropbear lib/ld-linux.so.3 lib/libc.so.6 \
	opt/koreader/luajit opt/koreader/reader.lua etc/passwd etc/sv/reader/run etc/sv/sshd/run etc/kos-release; do
	[ -e "/img/$p" ] || bad "missing from image: /$p"
done

mount -t tmpfs tmpfs /root0
cp -a /img/. /root0/

# --- 3. nothing of Amazon's -------------------------------------------------
mkdir -p /stock
if mount -t ext3 -o ro,loop /fw/rootfs.img /stock; then
	find /stock -xdev -type f -size +0 -exec sha256sum {} + | awk '{print $1}' | sort -u >/work/stock.sha
	[ "$(wc -l </work/stock.sha)" -gt 1000 ] || bad "stock firmware list looks wrong"
	find /root0 -xdev -type f -size +0 -exec sha256sum {} + | sort | awk 'NR==FNR{s[$1]=1;next} ($1 in s){print substr($0,67)}' /work/stock.sha - >/work/same
	am=0
	while IFS= read -r f; do
		rel="${f#/root0}"
		case "$rel" in
		/opt/ar6k/*) echo "info  radio firmware data, same as stock: $rel"; continue ;;
		esac
		if [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' \n')" = 7f454c46 ] || head -c 2 "$f" | grep -q '^#!' || [ -x "$f" ]; then bad "Amazon's own file is in the image: $rel"; am=1
		else echo "info  data file also found in stock: $rel"; fi
	done </work/same
	for l in $(find /root0 -xdev \( -name 'liblipc*.so*' -o -name 'libenvload*' -o -name 'libfrontlight*' -o -name 'libpowerutil*' -o -name 'libkdb*' -o -name 'liblab126*' \)); do
		bad "library named like one of Amazon's: ${l#/root0}"; am=1
	done
	[ "$am" -eq 0 ] && ok "no Amazon program, script or library in it (compared with $(wc -l </work/stock.sha) stock files)"
	umount /stock
else bad "stock firmware image not readable, cannot compare"; fi

# --- 4. CPU and libraries ---------------------------------------------------
mkdir -p /root0/proc /root0/dev /root0/tmp
n=0; elfbad=0; unresolved=0
while IFS= read -r -d '' f; do
	[ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' \n')" = 7f454c46 ] || continue
	case "$f" in *.ko) continue ;; esac
	n=$((n + 1)); rel="${f#/root0}"
	hdr="$(arm-linux-gnueabi-readelf -hW "$f" 2>/dev/null)"
	echo "$hdr" | grep -q 'Class: *ELF32' && echo "$hdr" | grep -q 'Machine: *ARM' && echo "$hdr" | grep -q 'Version5 EABI' || { bad "not a 32-bit ARM EABI5 file: $rel"; elfbad=1; continue; }
	if arm-linux-gnueabi-readelf -AW "$f" 2>/dev/null | grep -q 'Tag_ABI_VFP_args: VFP registers'; then bad "wrong float ABI: $rel"; elfbad=1; fi
	interp="$(arm-linux-gnueabi-readelf -lW "$f" 2>/dev/null | sed -n 's/.*interpreter: \(.*\)]/\1/p')"
	[ -z "$interp" ] || [ -e "/root0$interp" ] || { bad "loader $interp missing for $rel"; elfbad=1; }
	arm-linux-gnueabi-readelf -dW "$f" 2>/dev/null | grep -q NEEDED || continue
	out="$(chroot /root0 /lib/ld-linux.so.3 --list "$rel" 2>&1)" || { bad "loader rejects $rel: $(echo "$out" | tail -1)"; unresolved=1; continue; }
	if echo "$out" | grep -qE 'not found|not defined|symbol lookup error'; then bad "$rel: $(echo "$out" | grep -E 'not found|not defined' | head -3 | tr '\n' ' ')"; unresolved=1; fi
done < <(find /root0 -xdev -type f -print0)
[ "$n" -gt 60 ] || bad "only $n programs and libraries found, expected more than 60"
[ "$elfbad" -eq 0 ] && ok "all $n programs and libraries are ARMv7 EABI5 soft-float-ABI files"
[ "$unresolved" -eq 0 ] && ok "all of them resolve every library with the image's own loader"

# --- 6. scripts in the image ----------- ------------------------------------
sbad=0; sn=0
while IFS= read -r -d '' f; do
	head -c 64 "$f" | tr -d '\0' | head -1 | grep -qE '^#! ?/(bin|usr/bin)/(env )?(ba)?sh' || continue
	sn=$((sn + 1))
	chroot /root0 /bin/busybox ash -n "${f#/root0}" 2>/work/syn || { bad "syntax: ${f#/root0}: $(head -1 /work/syn)"; sbad=1; }
done < <(find /root0/sbin /root0/usr /root0/etc /root0/bin -xdev -type f -print0)
[ "$sn" -ge 8 ] || bad "only $sn scripts found"
[ "$sbad" -eq 0 ] && ok "all $sn shell scripts pass a syntax check with the image's own shell"

# --- 5. start it ------------------------------------------------------------
# Rebuild the environment the boot hook sets up: /data (settings, keys, logs),
# /mnt/us (the USB drive), and the Kindle files KOReader identifies itself by.
mkdir -p /root0/data/ssh /root0/data/log /root0/mnt/us/documents/Fiction /root0/mnt/us/koreader
ssh-keygen -q -t ed25519 -N '' -f /work/key
cp /work/key.pub /root0/data/ssh/authorized_keys
chmod 700 /root0/data /root0/data/ssh; chmod 600 /root0/data/ssh/authorized_keys
mkdir -p /root0/proc.real; mount -t proc proc /root0/proc.real
for e in $(ls /root0/proc.real); do ln -s "/proc.real/$e" "/root0/proc/$e" 2>/dev/null; done
rm -f /root0/proc/cpuinfo /root0/proc/mounts; ln -s /proc.real/self/mounts /root0/proc/mounts
printf 'Processor\t: ARMv7 Processor rev 5 (v7l)\nHardware\t: Freescale MX50 Yoshime Board\n' >/root0/proc/cpuinfo
printf 'B024000000000000' >/root0/proc/usid
printf '00A0400000000000' >/root0/proc/board_id
mount -t tmpfs tmpfs /root0/dev
for d in "null 1 3" "zero 1 5" "full 1 7" "random 1 8" "urandom 1 9" "tty 5 0" "console 5 1"; do set -- $d; mknod -m 666 "/root0/dev/$1" c "$2" "$3"; done
mkdir -p /root0/dev/pts; mount -t devpts -o newinstance,ptmxmode=666 devpts /root0/dev/pts 2>/dev/null; ln -sf pts/ptmx /root0/dev/ptmx

env -i $KOS_ENV chroot /root0 /sbin/init >/work/init.log 2>&1 &
INIT=$!
READERLOG=/root0/data/log/reader.log
sshk() { ssh -q -i /work/key -p 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=5 root@127.0.0.1 "$@"; }
i=0; while [ $i -lt 60 ] && ! sshk true; do i=$((i + 1)); sleep 1; done

if kill -0 "$INIT" 2>/dev/null; then ok "init is running"; else bad "init exited: $(tail -3 /work/init.log)"; fi
who="$(sshk 'id -u; uname -m; uname -r' | tr '\n' ' ')"
if [ "$who" = "0 armv7l 2.6.31-rt11-lab126 " ]; then ok "SSH server accepts a root login with a key ($who)"; else bad "SSH login gave '$who'"; fi
if ssh -q -p 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o PubkeyAuthentication=no root@127.0.0.1 true; then bad "SSH let someone in without the key"; else ok "SSH refuses a login without the key"; fi
st="$(sshk 'lipc-get-prop com.lab126.powerd state')"
if [ "$st" = active ]; then ok "the power service answers (state: $st)"
elif grep -q '^STATE: SERVICES READY' /proj/services/STATUS.txt 2>/dev/null; then bad "power service gave '$st'"
else echo "info  power service not in the image yet (services/ is not done)"; fi
i=0; while [ $i -lt 120 ] && ! grep -q 'cannot open framebuffer' "$READERLOG" 2>/dev/null; do i=$((i + 1)); sleep 1; done
if grep -q "It's KOReader" "$READERLOG" 2>/dev/null; then ok "KOReader starts: $(grep -m1 'Version:' "$READERLOG")"; else bad "KOReader did not start: $(tail -5 "$READERLOG" 2>/dev/null)"; fi
if grep -q 'cannot open framebuffer' "$READERLOG" 2>/dev/null; then ok "KOReader recognised the Paperwhite and got as far as opening the screen"; else bad "KOReader never reached the screen: $(tail -5 "$READERLOG" 2>/dev/null)"; fi
v="$(sshk '/opt/koreader/luajit -e "io.write(jit.version, [[ ]], jit.arch)"')"
case "$v" in LuaJIT*arm) ok "KOReader's interpreter runs: $v" ;; *) bad "luajit gave '$v'" ;; esac
finish
