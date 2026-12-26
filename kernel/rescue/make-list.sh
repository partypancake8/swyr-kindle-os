#!/bin/bash
# make-list.sh ROOTDIR BINDIR MODDIR: prints the ramdisk's contents in the format of the
# kernel's own gen_init_cpio. Owners and device nodes are only lines of text here:
# nothing is ever created in a real /dev.
set -eu
R=$1 B=$2 M=$3
dir()  { echo "dir $1 ${2:-0755} 0 0"; }
file() { [ -e "$2" ] || { echo "missing: $2" >&2; exit 1; }; echo "file $1 $2 ${3:-0755} 0 0"; }
link() { echo "slink $1 $2 0777 0 0"; }
nod()  { echo "nod /dev/$1 $2 0 0 $3 $4 $5"; }
for d in /bin /sbin /usr /usr/bin /usr/sbin /etc /etc/dropbear /lib /proc /sys /dev /dev/pts /run /mnt /mnt/us /mnt/wfm /p3 /newroot; do dir $d; done
dir /root 0700; dir /root/.ssh 0700; dir /tmp 1777
nod console 0600 c 5 1; nod null 0666 c 1 3; nod zero 0666 c 1 5; nod kmsg 0600 c 1 11
nod random 0666 c 1 8; nod urandom 0666 c 1 9; nod tty 0666 c 5 0; nod ptmx 0666 c 5 2
nod ttymxc0 0600 c 207 16; nod fb0 0600 c 29 0
nod mmcblk0 0600 b 179 0; for p in 1 2 3 4; do nod mmcblk0p$p 0600 b 179 $p; done
for l in 0 1 2 3 4 5 6 7; do nod loop$l 0600 b 7 $l; done
file /init "$R/init"
for f in "$R"/sbin/*; do file /sbin/${f##*/} "$f"; done
for f in "$R"/etc/*; do file /etc/${f##*/} "$f" 0644; done
file /root/.ssh/authorized_keys "$B/../authorized_keys" 0600
file /etc/dropbear/host_ed25519 "$B/../host_ed25519" 0600
file /bin/busybox "$B/busybox"
file /usr/bin/dropbearmulti "$B/dropbearmulti"
link /usr/sbin/dropbear ../bin/dropbearmulti; link /usr/bin/dropbearkey dropbearmulti; link /usr/bin/scp dropbearmulti
file /sbin/e2fsck "$B/e2fsck"; link /sbin/fsck.ext3 e2fsck
file /sbin/mke2fs "$B/mke2fs"; link /sbin/mkfs.ext3 mke2fs
file /sbin/fsck.fat "$B/fsck.fat"; link /sbin/fsck.vfat fsck.fat
file /sbin/screen-text "$B/screen-text"
file /lib/eink_fb_waveform.ko "$M/eink_fb_waveform.ko" 0644
file /lib/mxc_epdc_fb.ko "$M/mxc_epdc_fb.ko" 0644
while read -r l; do [ "$l" = bin/busybox ] || link "/$l" /bin/busybox; done < "$B/../busybox.links"
