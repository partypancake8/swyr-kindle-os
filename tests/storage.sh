#!/bin/bash
# Runs in kindle-os-tools: a pretend books partition (own partition table inside, FAT32
# in it, the image on the FAT) taken and let go by the image's kos-storage under emulation.
set -eu
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
mkdir -p /t /r /w; mount -t tmpfs -o size=600m tmpfs /w; mount -o ro,loop /out/kindle-os.img /t
mount -t tmpfs tmpfs /r; tar -C /r -xzf /out/kindle-os-core.tar.gz; mkdir -p /r/opt/koreader /r/run/kos/img /r/data/log
truncate -s 220M /w/p4; printf '16,,c\n' | sfdisk -q /w/p4
off=$(( $(od -An -tu4 -j454 -N4 /w/p4) * 512 )); echo "FAT starts at byte $off"
mkfs.vfat -F 32 --offset $((off / 512)) /w/p4 $(( (220 * 1024 * 1024 - off) / 1024 )) >/dev/null
MTOOLS_SKIP_CHECK=1; export MTOOLS_SKIP_CHECK
mmd -i /w/p4@@$off ::/kindle-os ::/documents; mcopy -i /w/p4@@$off /out/kindle-os.img ::/kindle-os/kindle-os.img
p4=$(losetup -f --show /w/p4)
mount --bind /dev /r/dev; mount -t proc proc /r/proc
a=$(losetup -f); n=${a##*loop}
cat >/r/run/kos/boot.env <<X
KOS_STAGE=A
KOS_USERDEV=$p4
KOS_USEROFF=$off
KOS_USERLOOP=/dev/loop$n
KOS_IMGLOOP=/dev/loop/$((n + 1))
KOS_IMAGE=kindle-os/kindle-os.img
X
K() { chroot /r /usr/sbin/kos-storage "$@"; }
[ -b /dev/loop$((n + 1)) ] || mknod /dev/loop$((n + 1)) b 7 $((n + 1))
K mount check && echo "ok mounted: $(cat /r/opt/koreader/git-rev)"
echo "ko=$(ls /r/mnt/us | tr '\n' ' ')"
K has-update && echo "FAIL has-update" || echo "ok no update"
K umount && ! grep -q ' /r/mnt/us ' /proc/mounts && echo "ok let go"
fsck.vfat -n -v /dev/null >/dev/null 2>&1 || true
K mount check && K umount && echo "ok again"
cat /r/data/log/fsck.log
losetup -d "$p4"
