#!/bin/sh
# Builds kosd, kos-upload and kos-wifi-ask for the target. In the kindle-os-cross container:
#   CC=<gcc> STRIP=<strip> DESTDIR=<root filesystem> sh /proj/services/build.sh
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
: "${DESTDIR:?}"
X=/opt/x-tools/arm-kindle5-linux-gnueabi/bin/arm-kindle5-linux-gnueabi
CC="${CC:-$X-gcc}"; STRIP="${STRIP:-$X-strip}"
mkdir -p "$DESTDIR/usr/sbin" "$DESTDIR/usr/bin"
for p in kosd kos-upload kos-wifi-ask; do
	# CC may carry flags of its own
	# shellcheck disable=SC2086
	$CC -std=gnu99 -Os -Wall -Wextra -Wno-format-truncation -mcpu=cortex-a8 -mfpu=neon -mfloat-abi=softfp \
		-o "$DESTDIR/usr/sbin/$p" "$HERE/src/$p.c" -lrt
	$STRIP "$DESTDIR/usr/sbin/$p"
done
for n in lipc-get-prop lipc-set-prop lipc-wait-event; do ln -sf ../sbin/kosd "$DESTDIR/usr/bin/$n"; done
