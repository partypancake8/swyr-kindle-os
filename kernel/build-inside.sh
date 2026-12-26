#!/bin/bash
# Runs in the kindle-os-kernel-cross container. Mounts: /rel Amazon's unpacked
# release (ro), /proj this folder (ro), /rescue the ramdisk's programs and keys (ro),
# /out results. $1: ours | stock | uboot
# NEXT=N: ours is the next rescue system, number N: with next/patches and next/root on top
set -euo pipefail
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCONFIG_NOTIMESTAMP=1 KBUILD_BUILD_USER=kindle-os KBUILD_BUILD_HOST=kindle-os-build
V=$1; W=/w/$V; O=/out; mkdir -p "$W" "$O"; cd "$W"
if [ "$V" = uboot ]; then
	tar xzf /rel/uboot_2009.08.tar.gz
	for p in /proj/patches/uboot-*.patch; do [ -e "$p" ] && patch -p1 < "$p"; done
	# the board header it shares with the kernel is only in the kernel tarball
	tar xzf /rel/linux-2.6.31.tar.gz include/boardid.h
	make TYPE=prod imx50_yoshime3_config
	make -j${JOBS:-4} TYPE=prod HOSTCC="gcc -std=gnu89 -fcommon -w" all
	cp u-boot u-boot.bin u-boot.map System.map "$O"/
	exit 0
fi
tar xzf /rel/linux-2.6.31.tar.gz
for p in /proj/patches/0*.patch; do
	# 0001 and 0002 only make it build and name the builder; the rest changes our kernel
	case $V:${p##*/} in stock:000[12]*|ours:*) patch -p1 < "$p" ;; esac
done
ROOT=/proj/rescue/root
if [ -n "${NEXT:-}" ]; then
	for p in /proj/next/patches/0*.patch; do patch -p1 < "$p"; done
	[ "$(cat /proj/next/root/etc/rescue-version)" = "rescue $NEXT" ] || { echo "next/root/etc/rescue-version is not rescue $NEXT"; exit 1; }
	# the number is also in the image's name, and in the kernel's own version text: "#$NEXT"
	sed -i "s/-n 'Linux-\$(KERNELRELEASE)'/-n 'swyr rescue $NEXT \$(KERNELRELEASE)'/" arch/arm/boot/Makefile
	grep -q "swyr rescue $NEXT" arch/arm/boot/Makefile
	ROOT=/w/root; mkdir -p $ROOT; cp -a /proj/rescue/root/. $ROOT/; cp -a /proj/next/root/. $ROOT/
fi
cp arch/arm/configs/imx50_yoshime3_defconfig .config
if [ "$V" = ours ]; then
	grep -E '^[A-Z0-9_]+=' /proj/config-changes.txt | while IFS='=' read -r k v; do
		sed -i -E "/^(# )?CONFIG_$k(=| is not set)/d" .config
		if [ "$v" = n ]; then echo "# CONFIG_$k is not set"; else echo "CONFIG_$k=$v"; fi >> .config
	done
fi
(yes "" || true) | make oldconfig > "$O/oldconfig.log" 2>&1
if [ "$V" = ours ]; then
	grep -E '^[A-Z0-9_]+=' /proj/config-changes.txt | while IFS='=' read -r k v; do
		if [ "$v" = n ]; then ! grep -q "^CONFIG_$k=" .config || { echo "not applied: $k=$v"; exit 1; }
		else grep -qxF "CONFIG_$k=$v" .config || { echo "not applied: $k=$v"; exit 1; }; fi
	done
fi
if [ "$V" = ours ]; then
	# The ramdisk holds two of the modules built here, so they start as empty files
	# and the image is linked a second time once they exist.
	RD=/w/ramdisk; mkdir -p $RD; : >$RD/eink_fb_waveform.ko; : >$RD/mxc_epdc_fb.ko
	bash /proj/rescue/make-list.sh $ROOT /rescue/bin $RD >$RD/list
	[ -z "${NEXT:-}" ] || echo "file /lib/kos_gate.ko /proj/gate/kos_gate-ours.ko 0644 0 0" >>$RD/list	# flash-kernel reads the gate's mark
fi
make -j${JOBS:-4} uImage modules > "$O/build.log" 2>&1 || { grep -nE 'error|Error|undefined' "$O/build.log" | head -40; exit 1; }
R=$(make -s kernelrelease)
make INSTALL_MOD_PATH="$W/mods" INSTALL_MOD_STRIP=--strip-debug modules_install > "$O/modules_install.log" 2>&1
find "$W/mods" -type l -delete
if [ "$V" = ours ]; then
	for m in eink_fb_waveform mxc_epdc_fb; do cp "$(find "$W/mods" -name $m.ko)" $RD/; done
	echo $((${NEXT:-1} - 1)) >.version
	make uImage >> "$O/build.log" 2>&1 || { tail -30 "$O/build.log"; exit 1; }
	cp $RD/list "$O/ramdisk.list"
fi
/sbin/depmod -e -F System.map -b "$W/mods" "$R" 2> "$O/depmod.log"; cat "$O/depmod.log"
cp arch/arm/boot/uImage arch/arm/boot/Image vmlinux System.map .config "$O"/
mkdir -p "$O/modules"; tar -C "$W/mods" -cf - lib | tar -C "$O/modules" -xf -
echo "built $R"
