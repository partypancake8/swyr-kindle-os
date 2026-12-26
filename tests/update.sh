#!/bin/bash
# Runs in kindle-os-tools: KOReader's own update, as its menu leaves it, taken in by the
# image's kos-reader and mounted over the built in copy. /ko is a pristine KOReader.
set -u
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126
mkdir -p /r /t; mount -t tmpfs -o size=900m tmpfs /r; tar -C /r -xzf /out/kindle-os-core.tar.gz
mount -o ro,loop /out/kindle-os.img /t
mkdir -p /r/opt/koreader /r/run/kos/img /r/data/log /r/mnt/us/koreader/ota /r/src
mount --bind /dev /r/dev; mount -t proc proc /r/proc
mount --bind /r/mnt/us /r/mnt/us
mount --bind /t/opt/koreader /r/opt/koreader
printf 'KOS_STAGE=C\nKOS_USERDEV=x\nKOS_USEROFF=0\nKOS_USERLOOP=\nKOS_IMGLOOP=\nKOS_IMAGE=x\n' >/r/run/kos/boot.env
mount -t tmpfs tmpfs /r/run/kos/img		# so kos-storage takes both for mounted
tar -C "$(dirname /ko)" -cf /r/mnt/us/koreader/ota/koreader.updated.tar --transform 's,^ko,koreader,' ko
K() { env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot /r "$@"; }
timeout 200 env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_CPU=$QEMU_CPU QEMU_UNAME=$QEMU_UNAME chroot /r /usr/sbin/kos-reader
grep -a -E 'kos-reader|kos-adapt' /r/data/log/reader.log
[ ! -e /r/mnt/us/koreader/ota/koreader.updated.tar ] && [ -f /r/mnt/us/koreader-app/luajit ] && echo "ok update taken in"
K kos-storage has-update && echo "ok mounted over the built in copy"
cmp -s /r/opt/koreader/common/liblipclua.lua /t/opt/koreader/common/liblipclua.lua && echo "ok with this system's additions"
K kos-storage umount-app; K kos-storage has-update || echo "ok can be given up"
