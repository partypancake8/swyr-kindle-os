#!/bin/bash
# Runs in the build containers only (build.sh starts it).
set -euo pipefail
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
if [ "$1" = module ]; then
	# the tree build.sh makes for "stock": Amazon's source, config and compiler flags, unchanged
	export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCONFIG_NOTIMESTAMP=1 KBUILD_BUILD_USER=kindle-os KBUILD_BUILD_HOST=kindle-os-build
	mkdir -p /w/stock /w/kexec; cd /w/stock
	tar xzf /rel/linux-2.6.31.tar.gz
	for p in /proj/patches/000[12]*.patch; do patch -s -p1 <"$p"; done
	cp arch/arm/configs/imx50_yoshime3_defconfig .config
	(yes "" || true) | make oldconfig >/out/oldconfig.log 2>&1
	make -j8 modules_prepare >/out/prepare.log 2>&1 || { tail -20 /out/prepare.log; exit 1; }
	cp .config /out/config
	cp /proj/kexec/{Kbuild,kos_kexec_abi.h,kos_kexec_main.c,kos_kexec_stub.S} /w/kexec/
	make M=/w/kexec modules >/out/module.log 2>&1 || { tail -40 /out/module.log; exit 1; }
	grep -i warning /out/module.log | grep -v 'Symbol version dump\|undefined!' || true
	arm-linux-gnueabi-strip --strip-debug /w/kexec/kos_kexec.ko -o /out/kos_kexec.ko
	exit 0
fi
X=/opt/x-tools/arm-kindle5-linux-gnueabi/bin/arm-kindle5-linux-gnueabi
CF="-Os -mcpu=cortex-a8 -mfpu=neon -mfloat-abi=softfp -fno-stack-protector"
mkdir -p /b; cd /b
echo "a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4  /dl/musl-1.2.5.tar.gz" | sha256sum -c --quiet -
tar xf /dl/musl-1.2.5.tar.gz; cd musl-1.2.5
./configure --target=arm --prefix=/musl --disable-shared CC=$X-gcc AR=$X-ar RANLIB=$X-ranlib CFLAGS="$CF" >/out/musl.log 2>&1
make -j8 install >>/out/musl.log 2>&1
SYS=$($X-gcc -print-sysroot)/usr/include
for d in linux asm asm-generic; do cp -rL $SYS/$d /musl/include/; done
sed -i "s|^exec .*|exec $X-gcc \"\$@\" -specs /musl/lib/musl-gcc.specs|" /musl/bin/musl-gcc
/musl/bin/musl-gcc $CF -std=gnu11 -Wall -Wextra -static -s -o /out/kos-kexec /proj/kexec/kos-kexec.c
