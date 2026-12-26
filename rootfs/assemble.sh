#!/bin/bash
# Puts the root filesystem together and writes the image. Runs in the
# kindle-os-tools container: /proj project (read only), /userland our compiled
# programs, /ko pristine KOReader, /svc services/build.sh output, /out result.
set -eu
R=/r; mkdir -p $R
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1766620800}"
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126

mkdir -p $R/{bin,sbin,lib,lib/modules,usr/bin,usr/sbin,usr/lib,usr/share,etc/service,etc/rc.d,dev,proc,sys,tmp,run,root,data,mnt/us,mnt/wfm,opt/koreader,opt/ar6k,var}
ln -s ../run $R/var/run; ln -s ../run/lock $R/var/lock; ln -s ../tmp $R/var/tmp; mkdir -p $R/var/log $R/var/local

# C library: Debian 7's soft-float ARM build of glibc 2.13. It runs on kernels from
# 2.6.26 on (this one is 2.6.31) and has the 2.12 symbols KOReader needs; anything
# newer than Debian 7 refuses this kernel.
mkdir -p /x
echo "4be16e176efd933eb6b3799c4c985fed010b10dc3935df24aad4699142f7140a  /cache/libc6_2.13-38+deb7u12_armel.deb
036696263e1546ad7abd816540622b3e44ddc86d27d1722b5c45a0a765fa4c18  /cache/libgcc1_4.7.2-5_armel.deb
22c48d5dcf5faae545f371aab4fdab138a97a0574be65a831e47595c979a1e46  /cache/libc-bin_2.13-38+deb7u12_armel.deb" | sha256sum -c - >/dev/null
dpkg-deb -x /cache/libc6_2.13-38+deb7u12_armel.deb /x
dpkg-deb -x /cache/libgcc1_4.7.2-5_armel.deb /x
dpkg-deb -x /cache/libc-bin_2.13-38+deb7u12_armel.deb /x
L=/x/lib/arm-linux-gnueabi
for f in libc.so.6 libm.so.6 libdl.so.2 libpthread.so.0 librt.so.1 libcrypt.so.1 libutil.so.1 libresolv.so.2 \
	libnsl.so.1 libnss_files.so.2 libnss_dns.so.2 libgcc_s.so.1; do cp -L $L/$f $R/lib/$f; done
cp -L $L/ld-linux.so.3 $R/lib/ld-linux.so.3
chmod 755 $R/lib/*.so*
# Enough device nodes to start with when this is the real root partition.
mknod -m 600 $R/dev/console c 5 1; mknod -m 666 $R/dev/null c 1 3; mknod -m 600 $R/dev/kmsg c 1 11

# Our programs.
install -m 755 /userland/bin/busybox $R/bin/
for a in $(chroot $R /bin/busybox --list-full); do
	case "$a" in bin/busybox|sbin/reboot|sbin/poweroff|sbin/halt) continue ;; esac
	mkdir -p "$R/$(dirname "$a")"
	case "$a" in bin/*) ln -sf busybox "$R/$a" ;; usr/*/*) ln -sf ../../bin/busybox "$R/$a" ;; *) ln -sf ../bin/busybox "$R/$a" ;; esac
done
[ -e $R/bin/sh ] || { echo "busybox gave no applet list"; exit 1; }
install -m 755 /userland/bin/dropbearmulti $R/usr/sbin/dropbearmulti
for l in usr/sbin/dropbear usr/bin/dropbearkey usr/bin/dbclient usr/bin/ssh usr/bin/scp; do ln -sf ../sbin/dropbearmulti $R/$l; done
install -m 755 /userland/bin/{wpa_supplicant,wpa_cli,wpa_passphrase,fsck.fat} $R/usr/sbin/
ln -s ../usr/sbin/fsck.fat $R/sbin/fsck.vfat

# Our scripts, then the services.
cp -a /proj/rootfs/overlay/. $R/
if [ -d /proj/services/overlay ]; then
	for f in sbin/init etc/sv/reader etc/sv/sshd etc/sv/cable etc/sv/wifi etc/sv/probation etc/passwd; do
		[ -e "/proj/services/overlay/$f" ] && { echo "services/overlay must not ship $f"; exit 1; }
	done
	cp -a /proj/services/overlay/. $R/
fi
[ -d /svc ] && cp -a /svc/. $R/
[ -d /proj/services/koreader ] && cp -a /proj/services/koreader/. $R/usr/share/kos/koreader/
if [ -d /proj/brand/system ]; then
	for f in sbin etc/sv etc/passwd etc/rc.d; do
		[ -e "/proj/brand/system/$f" ] && { echo "brand/system must not ship $f"; exit 1; }
	done
	cp -a /proj/brand/system/. $R/
fi
mkdir -p $R/usr/share/swyr
for f in /proj/brand/screens/*.png; do [ -f "$f" ] && install -m 644 "$f" $R/usr/share/swyr/; done
if [ -d /proj/brand/koreader ]; then
	mkdir -p $R/usr/share/kos/koreader-brand; cp -a /proj/brand/koreader/. $R/usr/share/kos/koreader-brand/
fi
install -m 755 /ko/fbink $R/usr/sbin/fbink		# KOReader's screen tool, needed before KOReader is mounted
find $R \( -name .DS_Store -o -name .gitkeep \) -exec rm -f {} +
# The login and the way back to stock have a supervisor of their own, started first (see init).
mkdir -p $R/etc/service.first
for s in $R/etc/sv/*/; do
	n="$(basename "$s")"; d=service
	case "$n" in sshd|cable|wifi|probation) d=service.first ;; esac
	chmod 755 "$s/run"; ln -sfn "../sv/$n" "$R/etc/$d/$n"
done
# runsv keeps its state here; the core runs from RAM, so inside /etc/sv is fine.

# The wifi driver asks for its calibration file by full path, and mdev only answers when the
# folder it looks in first exists. Nothing has to be in it: no other driver here asks for a file.
mkdir -p $R/lib/firmware
ln -sfn "/usr/share/zoneinfo/$(cat $R/etc/TZ)" $R/etc/localtime
[ -f "$R$(readlink $R/etc/localtime)" ] || { echo "no such time zone"; exit 1; }

# Radio firmware: data the wifi chip runs, no replacement exists.
F=opt/ar6k/target/AR6003/hw2.1.1/bin
mkdir -p $R/$F; cp -a /fw-stock/$F/. $R/$F/
if [ -d /kmodules ]; then cp -a /kmodules/. $R/lib/modules/; find $R/lib/modules -type l -exec rm -f {} +; fi

# KOReader, fitted to this system.
cp -a /ko/. $R/opt/koreader/
chroot $R /usr/sbin/kos-adapt /opt/koreader

# Let the loader find KOReader's own libraries for its Lua modules.
echo /opt/koreader/libs >$R/etc/ld.so.conf
mkdir -p $R/x; cp /x/sbin/ldconfig $R/x/ldconfig
chroot $R /x/ldconfig; rm $R/x/ldconfig; rmdir $R/x

{ echo "NAME=swyr"; echo "BUILD=$(cat /proj/rootfs/VERSION)"; echo "COMMIT=${KOS_COMMIT:-unknown}"; echo "MODEL=celeste"; echo "KOREADER=$(cat $R/opt/koreader/git-rev)"
	# The kernel whose drivers are in /lib/modules (sha256 of its uImage). Under any other kernel they are not used:
	# init takes the folder named like the running kernel, and the boot switch puts Amazon's there for Amazon's.
	echo "KERNEL=${KOS_KERNEL:-none}"; } >$R/etc/kos-release
chown -R 0:0 $R; chmod 700 $R/root; chmod 1777 $R/tmp; chmod 600 $R/etc/shadow

# Core only, as an archive (what gets copied into RAM), for size and for the installers.
( cd $R && tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --exclude=./opt/koreader/* -czf /out/kindle-os-core.tar.gz . )
core=$(du -sm --exclude=opt/koreader $R | cut -f1); all=$(du -sm $R | cut -f1)

# Conservative ext3 that a 2.6.31 kernel mounts read only without a journal replay. As a file on
# the drive it is mounted as ext2 and the journal is never touched. It has one all the same: as
# the system partition (stage C) the kernel's rescue system mounts it as ext3, which 2.6.31
# refuses without a journal.
rm -f /out/kindle-os.img.new
mke2fs -q -F -t ext3 -b 4096 -I 128 -m 0 -L kindle-os -J size=4 -O ^resize_inode,^dir_index,^large_file,^metadata_csum,^64bit \
	-U 6b6f732d-7077-4131-8000-000000000001 -d $R /out/kindle-os.img.new $((all + all / 8 + 12))M
e2fsck -fn /out/kindle-os.img.new >/dev/null
mv /out/kindle-os.img.new /out/kindle-os.img

{
	echo "sha256 $(sha256sum /out/kindle-os.img | cut -d' ' -f1) kindle-os.img"
	echo "sha256-core $(sha256sum /out/kindle-os-core.tar.gz | cut -d' ' -f1) kindle-os-core.tar.gz"
	echo "size $(stat -c %s /out/kindle-os.img) bytes, core in RAM $core MB, whole root $all MB"
	sed 's/^/release /' $R/etc/kos-release
	echo "compiler $(cat /userland/log/compiler)"
	echo; echo "Files: mode, size, sha256 (or link target), path"
	cd $R; find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do
		if [ -L "$f" ]; then echo "link - -> $(readlink "$f") ${f#.}"; else echo "$(stat -c '%a %s' "$f") $(sha256sum "$f" | cut -d' ' -f1) ${f#.}"; fi
	done
} >/out/MANIFEST.txt
head -10 /out/MANIFEST.txt
