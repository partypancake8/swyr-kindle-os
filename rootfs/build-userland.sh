#!/bin/bash
# Builds every program of the core system from source. Runs in the kindle-os-cross
# container: /cache holds the pinned tarballs, /userland receives the result.
set -eu
T=/opt/x-tools/arm-kindle5-linux-gnueabi
X=$T/bin/arm-kindle5-linux-gnueabi
export PATH="$T/bin:$PATH"
CF="-O2 -mcpu=cortex-a8 -mfpu=neon -mfloat-abi=softfp -fno-stack-protector"
OUT=/userland
mkdir -p $OUT/bin $OUT/log /b

sum() { echo "$2  /cache/$1" | sha256sum -c - >/dev/null; }
sum busybox-1.36.1.tar.bz2 b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314
sum dropbear-2026.95.tar.bz2 931b8ed5e8f5493951af656bf0e52164e7cc49a073f8942fabb580472680ad36
sum wpa_supplicant-2.10.tar.gz 20df7ae5154b3830355f8ab4269123a87affdea59fe74fe9292a91d0d7e17b2f
sum dosfstools-4.2.tar.gz 64926eebf90092dca21b14259a5301b7b98e7b1943e8a201c7d726084809b527

echo "== busybox"
tar -C /b -xf /cache/busybox-1.36.1.tar.bz2; cd /b/busybox-1.36.1
make defconfig >/dev/null
off() { for o in "$@"; do sed -i "s/^CONFIG_$o=.*/# CONFIG_$o is not set/" .config; done; }
on()  { for o in "$@"; do sed -i "s/^# CONFIG_$o is not set/CONFIG_$o=y/" .config; done; }
off TC SELINUX PAM FEATURE_UTMP FEATURE_WTMP LINUXRC INIT BOOTCHARTD FEATURE_SUID_CONFIG FEATURE_SUID \
	MODPROBE_SMALL UBIATTACH UBIDETACH UBIMKVOL UBIRMVOL UBIRSVOL UBIUPDATEVOL NANDWRITE NANDDUMP \
	RPM RPM2CPIO DPKG DPKG_DEB LPD LPR LPQ POPMAILDIR SENDMAIL MAKEMIME REFORMIME TELNETD FTPD HTTPD \
	I2CGET I2CSET I2CDUMP I2CDETECT I2CTRANSFER FEATURE_MOUNT_NFS FEATURE_INETD_RPC TFTPD SEEDRNG FEATURE_SYNC_FANCY NSENTER UNSHARE
on INSMOD RMMOD LSMOD MODPROBE DEPMOD MODINFO FEATURE_MODPROBE_SMALL_ZIP
sed -i "s|^CONFIG_CROSS_COMPILER_PREFIX=.*|CONFIG_CROSS_COMPILER_PREFIX=\"$X-\"|; s|^CONFIG_EXTRA_CFLAGS=.*|CONFIG_EXTRA_CFLAGS=\"$CF\"|" .config
yes "" 2>/dev/null | make oldconfig >/dev/null || true
make -k -j8 busybox >$OUT/log/busybox.log 2>&1 || { tail -30 $OUT/log/busybox.log; exit 1; }
cp busybox $OUT/bin/busybox; cp .config $OUT/log/busybox.config

echo "== dropbear"
tar -C /b -xf /cache/dropbear-2026.95.tar.bz2; cd /b/dropbear-2026.95
cat >localoptions.h <<'O'
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_SVR_PAM_AUTH 0
#define DROPBEAR_X11FWD 0
#define SFTPSERVER_PATH "/opt/koreader/sftp-server"
#define DEFAULT_PATH "/usr/sbin:/usr/bin:/sbin:/bin"
#define DEFAULT_ROOT_PATH "/usr/sbin:/usr/bin:/sbin:/bin"
O
{ ./configure --host=arm-kindle5-linux-gnueabi CC=$X-gcc CFLAGS="$CF" --disable-zlib --disable-pam --disable-harden \
	--disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx --disable-pututline --disable-pututxline
make -j8 PROGRAMS="dropbear dropbearkey dbclient scp" MULTI=1; } >$OUT/log/dropbear.log 2>&1 || { tail -30 $OUT/log/dropbear.log; exit 1; }
cp dropbearmulti $OUT/bin/

echo "== wpa_supplicant"
tar -C /b -xf /cache/wpa_supplicant-2.10.tar.gz; cd /b/wpa_supplicant-2.10
patch -s -p1 </rootfs/wpa_supplicant-ar6003.patch		# joins on this chip, explained there
cd wpa_supplicant
cat >.config <<'O'
CONFIG_DRIVER_WEXT=y
CONFIG_CTRL_IFACE=y
CONFIG_BACKEND=file
CONFIG_TLS=internal
CONFIG_INTERNAL_LIBTOMMATH=y
CONFIG_INTERNAL_LIBTOMMATH_FAST=y
CONFIG_IEEE8021X_EAPOL=y
CONFIG_EAP_PEAP=y
CONFIG_EAP_TTLS=y
CONFIG_EAP_MSCHAPV2=y
CONFIG_EAP_GTC=y
CONFIG_WEP=y
CONFIG_NO_RANDOM_POOL=y
CONFIG_IPV6=
O
echo "CFLAGS += $CF" >>.config
make -j8 CC=$X-gcc wpa_supplicant wpa_cli wpa_passphrase >$OUT/log/wpa.log 2>&1 || { tail -30 $OUT/log/wpa.log; exit 1; }
cp wpa_supplicant wpa_cli wpa_passphrase $OUT/bin/

echo "== dosfstools"
tar -C /b -xf /cache/dosfstools-4.2.tar.gz; cd /b/dosfstools-4.2
{ ./configure --host=arm-kindle5-linux-gnueabi CC=$X-gcc CFLAGS="$CF" --without-iconv && make -j8; } >$OUT/log/dosfstools.log 2>&1 || { tail -30 $OUT/log/dosfstools.log; exit 1; }
cp src/fsck.fat $OUT/bin/

# The C library is not taken from this toolchain: its own copy only exists to link
# against, and its loader crashes when it is really run. See assemble.sh.
chmod 755 $OUT/bin/*
$X-strip $OUT/bin/*
$X-gcc --version | head -1 >$OUT/log/compiler
ls -l $OUT/bin
