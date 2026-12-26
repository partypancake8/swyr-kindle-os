#!/bin/bash
# In the kernel build container: the published u-boot with a few lines more, so that every address after them is another one.
# For trying gate/jobs/iram-check.py on a bootloader that is not the published one byte for byte. Never for a Kindle.
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
set -e; mkdir -p /w; cd /w; tar xzf /rel/uboot_2009.08.tar.gz; tar xzf /rel/linux-2.6.31.tar.gz include/boardid.h
cat >>common/env_common.c <<'C'
int other_a(int a) { int i; for (i = 0; i < a; i++) a ^= i * 77; return a; }
C
cat >>lib_arm/board.c <<'C'
int other_b(int a) { int i; for (i = 0; i < a; i++) a += i ^ 19; return a; }
C
cat >>cpu/arm_cortexa8/cpu.c <<'C'
int other_c(int a) { return a * 12345 + 7; }
C
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi-
make TYPE=prod imx50_yoshime3_config >/dev/null; make -j4 TYPE=prod HOSTCC="gcc -std=gnu89 -fcommon -w" all >/out/build.log 2>&1 || { tail /out/build.log; exit 1; }
cp u-boot.bin System.map /out/
