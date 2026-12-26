#!/bin/bash
# Runs in the kindle-os-cross container only (build.sh rescue starts it).
# Static programs for the rescue ramdisk, against musl, so nothing on the storage
# chip is needed to run them. /dl pinned sources (ro), /font the kernel's 8x16
# console font (ro), /proj this folder (ro), /out/bin results. A program already in
# /out/bin is kept: move it away to build it again.
set -eu
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
T=/opt/x-tools/arm-kindle5-linux-gnueabi
X=$T/bin/arm-kindle5-linux-gnueabi
CF="-Os -mcpu=cortex-a8 -mfpu=neon -mfloat-abi=softfp -fno-stack-protector"
mkdir -p /out/bin /out/log /b; cd /b
{ echo "a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4  /dl/musl-1.2.5.tar.gz"
echo "b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314  /dl/busybox-1.36.1.tar.bz2"
echo "931b8ed5e8f5493951af656bf0e52164e7cc49a073f8942fabb580472680ad36  /dl/dropbear-2026.95.tar.bz2"
echo "5a33dc047fd47284bca4bb10c13cfe7896377ae3d01cb81a05d406025d99e0d1  /dl/e2fsprogs-1.47.1.tar.xz"
echo "64926eebf90092dca21b14259a5301b7b98e7b1943e8a201c7d726084809b527  /dl/dosfstools-4.2.tar.gz"; } | sha256sum -c --quiet -
for f in /dl/musl-1.2.5.tar.gz /dl/busybox-1.36.1.tar.bz2 /dl/dropbear-2026.95.tar.bz2 /dl/e2fsprogs-1.47.1.tar.xz /dl/dosfstools-4.2.tar.gz; do tar xf $f; done
run() { l=/out/log/$1.log; shift; "$@" >"$l" 2>&1 || { tail -40 "$l"; exit 1; }; }

echo "== musl"; cd /b/musl-1.2.5
run musl-configure ./configure --target=arm --prefix=/musl --disable-shared CC=$X-gcc AR=$X-ar RANLIB=$X-ranlib CFLAGS="$CF"
run musl make -j8 install
SYS=$($X-gcc -print-sysroot)/usr/include
for d in linux asm asm-generic mtd; do cp -rL $SYS/$d /musl/include/; done
sed -i "s|^exec .*|exec $X-gcc \"\$@\" -specs /musl/lib/musl-gcc.specs|" /musl/bin/musl-gcc
CC=/musl/bin/musl-gcc

if [ ! -s /out/bin/busybox ]; then echo "== busybox"; cd /b/busybox-1.36.1
make defconfig >/dev/null
off() { for o in "$@"; do sed -i "s/^CONFIG_$o=.*/# CONFIG_$o is not set/" .config; done; }
on()  { for o in "$@"; do sed -i "s/^# CONFIG_$o is not set/CONFIG_$o=y/" .config; done; }
off TC SELINUX PAM FEATURE_UTMP FEATURE_WTMP LINUXRC INIT BOOTCHARTD FEATURE_SUID MODPROBE_SMALL \
	UBIATTACH UBIDETACH UBIMKVOL UBIRMVOL UBIRSVOL UBIUPDATEVOL UBIRENAME NANDWRITE NANDDUMP FLASHCP FLASH_ERASEALL FLASH_LOCK FLASH_UNLOCK \
	RPM RPM2CPIO DPKG DPKG_DEB LPD LPR LPQ POPMAILDIR SENDMAIL MAKEMIME REFORMIME TELNETD FTPD HTTPD NTPD CROND CRONTAB \
	I2CGET I2CSET I2CDUMP I2CDETECT I2CTRANSFER FEATURE_MOUNT_NFS FEATURE_INETD_RPC INETD TFTPD SEEDRNG FEATURE_SYNC_FANCY NSENTER UNSHARE \
	MKE2FS MKFS_EXT2 FSCK_MINIX MKFS_MINIX MKFS_REISER LOGIN SU SULOGIN PASSWD CHPASSWD ADDUSER DELUSER ADDGROUP DELGROUP VLOCK CRYPTPW MKPASSWD \
	BEEP CHAT FBSPLASH RUNSV RUNSVDIR SV SVC SVOK SVLOGD CHPST SETUIDGID ENVDIR ENVUIDGID SOFTLIMIT DC BC SSL_CLIENT FEATURE_WGET_HTTPS FEATURE_WGET_OPENSSL \
	HUSH SYSLOGD KLOGD LOGREAD LOGGER MAN MT ADJTIMEX SMEMCAP
on STATIC INSMOD RMMOD LSMOD MODPROBE FEATURE_SWITCH_ROOT SWITCH_ROOT CRC32
sed -i "s|^CONFIG_CROSS_COMPILER_PREFIX=.*|CONFIG_CROSS_COMPILER_PREFIX=\"$X-\"|; s|^CONFIG_EXTRA_CFLAGS=.*|CONFIG_EXTRA_CFLAGS=\"$CF\"|" .config
(yes "" 2>/dev/null || true) | make oldconfig >/dev/null
run busybox make -j8 CC=$CC busybox
cp busybox /out/bin/; cp .config /out/log/busybox.config; fi
$X-gcc --version | head -1 >/out/log/compiler

if [ ! -s /out/bin/dropbearmulti ]; then echo "== dropbear"; cd /b/dropbear-2026.95
cat >localoptions.h <<'O'
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_SVR_PAM_AUTH 0
#define DROPBEAR_X11FWD 0
#define DROPBEAR_SFTPSERVER 0
#define DEFAULT_PATH "/usr/sbin:/usr/bin:/sbin:/bin"
#define DEFAULT_ROOT_PATH "/usr/sbin:/usr/bin:/sbin:/bin"
O
run dropbear-configure ./configure --host=arm-linux-musleabi CC=$CC CFLAGS="$CF" LDFLAGS=-static --enable-static --disable-zlib --disable-pam \
	--disable-harden --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx --disable-pututline --disable-pututxline
run dropbear make -j8 PROGRAMS="dropbear dropbearkey scp" MULTI=1
cp dropbearmulti /out/bin/; fi

if [ ! -s /out/bin/mke2fs ]; then echo "== e2fsprogs"; cd /b/e2fsprogs-1.47.1
run e2fsprogs-configure ./configure ac_cv_func_lseek64=yes ac_cv_func_llseek=no ac_cv_have_decl_lseek64=yes --host=arm-linux-musleabi CC=$CC BUILD_CC=gcc CFLAGS="$CF -D_LARGEFILE64_SOURCE" LDFLAGS=-static --disable-nls --disable-debugfs \
	--disable-imager --disable-resizer --disable-defrag --disable-uuidd --disable-fuse2fs --disable-mmp --disable-tdb --disable-bmap-stats --without-libarchive
run e2fsprogs-libs make -j8 libs
run e2fsck make -j8 -C e2fsck e2fsck
run mke2fs make -j8 -C misc mke2fs
cp e2fsck/e2fsck misc/mke2fs /out/bin/; fi

if [ ! -s /out/bin/fsck.fat ]; then echo "== dosfstools"; cd /b/dosfstools-4.2
run dosfstools-configure ./configure --host=arm-linux-musleabi CC=$CC CFLAGS="$CF" LDFLAGS=-static --without-iconv
run dosfstools make -j8
cp src/fsck.fat /out/bin/; fi

echo "== screen-text"; cp /font/font_8x16.c /b/font.c
sed -i -e '/^#include/d' -e '/^const struct font_desc/,$d' -e 's/^static const unsigned char fontdata_8x16\[FONTDATAMAX\]/static const unsigned char fontdata_8x16[]/' /b/font.c
run screen-text $CC $CF -Wall -static -I/b -o /out/bin/screen-text /proj/rescue/screen-text.c

chmod 755 /out/bin/*; $X-strip /out/bin/*
( cd /out/bin; ls -l; sha256sum * >/out/SHA256SUMS )
