#!/bin/bash
# Runs in the build containers only (build.sh starts it).
set -euo pipefail
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
case $1 in
gate)
	A=arm-linux-gnueabi-; w() { od -An -tx1 -j$1 -N4 /amazon | tr -d ' '; }
	[ "$(w 0)$(w 16)$(w 20)" = 270519567000800070008000 ] || { echo "not Amazon's kernel"; exit 1; }
	${A}as -mimplicit-it=always --defsym AMAZON_SIZE=0x$(w 12) --defsym AMAZON_CRC=0x$(w 24) -o /tmp/gate.o /g/gate.S
	${A}ld -Ttext=0x72000000 -o /tmp/gate /tmp/gate.o; ${A}objcopy -O binary /tmp/gate /out/gate.bin
	${A}objdump -d /tmp/gate >/out/gate.list
	n=$(stat -c %s /out/gate.bin); echo "gate.bin: $n bytes of 448"; [ $n -le 448 ] ;;
gate-c)
	# the second gate, for stage C. Then the same with one line marked RULE taken out at a time, for test/gate-c.sh: /out/without/N.bin and list
	A=arm-linux-gnueabi-
	one() { ${A}as -mimplicit-it=always -o /tmp/c.o "$1" && ${A}ld -Ttext=0x72000000 -o /tmp/c /tmp/c.o && ${A}objcopy -O binary /tmp/c "$2"; }
	one /g/gate-c.S /out/gate-c.bin; ${A}objdump -d /tmp/c >/out/gate-c.list
	n=$(stat -c %s /out/gate-c.bin); echo "gate-c.bin: $n bytes of 448"; [ $n -le 448 ]
	mkdir -p /out/without; : >/out/without/list
	for l in $(grep -n '@ RULE' /g/gate-c.S | cut -d: -f1); do
		sed "${l}d" /g/gate-c.S >/tmp/without.S; one /tmp/without.S /out/without/$l.bin; echo "$l $(sed -n "${l}s/.*@ RULE //p" /g/gate-c.S)" >>/out/without/list
	done ;;
amazon|ours)
	# the same trees as kexec/build-inside.sh and ../build-inside.sh make
	export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCONFIG_NOTIMESTAMP=1 KBUILD_BUILD_USER=kindle-os KBUILD_BUILD_HOST=kindle-os-build
	mkdir -p /w/tree /w/m; cd /w/tree
	tar xzf /rel/linux-2.6.31.tar.gz
	for p in /proj/patches/0*.patch; do case $1:${p##*/} in amazon:000[12]*|ours:*) patch -s -p1 <"$p" ;; esac; done
	cp arch/arm/configs/imx50_yoshime3_defconfig .config
	change() { grep -E '^[A-Z0-9_]+=' /proj/config-changes.txt | grep -v '^INITRAMFS_'; }
	[ $1 = amazon ] || while IFS='=' read -r k v; do
		sed -i -E "/^(# )?CONFIG_$k(=| is not set)/d" .config
		if [ "$v" = n ]; then echo "# CONFIG_$k is not set"; else echo "CONFIG_$k=$v"; fi >>.config
	done < <(change)
	(yes "" || true) | make oldconfig >/out/oldconfig-$1.log 2>&1
	make -j4 modules_prepare >/out/prepare-$1.log 2>&1 || { tail -20 /out/prepare-$1.log; exit 1; }
	cp /proj/gate/{kos_gate.c,kos_crash.c} /w/m/; echo 'obj-m := kos_gate.o kos_crash.o' >/w/m/Kbuild
	make M=/w/m modules >/out/module-$1.log 2>&1 || { tail -40 /out/module-$1.log; exit 1; }
	grep -i warning /out/module-$1.log | grep -v 'Symbol version dump\|undefined!' || true
	arm-linux-gnueabi-strip --strip-debug /w/m/kos_gate.ko -o /out/kos_gate-$1.ko
	[ $1 = ours ] || arm-linux-gnueabi-strip --strip-debug /w/m/kos_crash.ko -o /out/kos_crash.ko ;;
program)
	X=/opt/x-tools/arm-kindle5-linux-gnueabi/bin/arm-kindle5-linux-gnueabi
	CF="-Os -mcpu=cortex-a8 -mfloat-abi=softfp -fno-stack-protector"
	mkdir -p /b; cd /b
	echo "a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4  /dl/musl-1.2.5.tar.gz" | sha256sum -c --quiet -
	tar xf /dl/musl-1.2.5.tar.gz; cd musl-1.2.5
	./configure --target=arm --prefix=/musl --disable-shared CC=$X-gcc AR=$X-ar RANLIB=$X-ranlib CFLAGS="$CF" >/out/musl.log 2>&1
	make -j4 install >>/out/musl.log 2>&1
	sed -i "s|^exec .*|exec $X-gcc \"\$@\" -specs /musl/lib/musl-gcc.specs|" /musl/bin/musl-gcc
	for p in kos-iram kos-sector; do /musl/bin/musl-gcc $CF -std=gnu11 -Wall -Wextra -static -s -o /out/$p /g/$p.c; done ;;
esac
