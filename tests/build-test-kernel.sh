#!/bin/bash
# Makes the kernel tests/real-kernel.sh starts: the Kindle's 2.6.31 source and our patches,
# configured for the Cortex-A8 board QEMU has. For testing only, never goes on a Kindle.
# Built twice, under the name of our kernel and under the name Amazon's has (zImage-lab126), each with
# a small driver of its own, kostest.ko: to see that the image takes the drivers of the kernel it runs on.
# On the Mac: tests/build-test-kernel.sh   Result: $KOS_BUILD/test-kernel/{zImage,config,zImage-lab126,kostest-*.ko,koswifi.ko,pretend-ar6003.ko}
set -eu
if [ ! -f /.dockerenv ]; then
	export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"
	P="$(cd "$(dirname "$0")/.." && pwd)"; S="${KOS_BUILD:-/Users/owner/kindle-build}"
	. "$P/engine.sh"
	mkdir -p "$S/test-kernel"
	exec docker run --rm -v "$S/kernel/amazon/gplrelease:/rel:ro" -v "$P:/proj:ro" -v "$S/test-kernel:/out" kindle-os-kernel-cross bash /proj/tests/build-test-kernel.sh
fi
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KBUILD_BUILD_USER=test KBUILD_BUILD_HOST=test
mkdir -p /w; cd /w; tar xzf /rel/linux-2.6.31.tar.gz
for p in /proj/kernel/patches/0*.patch; do patch -s -p1 <"$p"; done
cp arch/arm/configs/realview_defconfig .config
python3 - <<'H'
def edit(p, *pairs):
    t = open(p, encoding='latin1').read()
    for a, b in pairs:
        assert a in t, (p, a); t = t.replace(a, b)
    open(p, 'w', encoding='latin1').write(t)
# take the command line from QEMU
edit('arch/arm/kernel/setup.c', ('parse_tag_cmdline(const struct tag *tag)\n{\n#ifdef DEVELOPMENT_MODE', 'parse_tag_cmdline(const struct tag *tag)\n{\n#if 1'))
# the card reader: one word per look at the status, or QEMU's loses data
p = 'drivers/mmc/host/mmci.c'; t = open(p, encoding='latin1').read()
i = t.index('static int mmci_pio_read('); j = t.index('\n}\n', i) + 3
t = t[:i] + '''static int mmci_pio_read(struct mmci_host *host, char *buffer, unsigned int remain)
{
	char *ptr = buffer;
	while (remain >= 4 && (readl(host->base + MMCISTATUS) & MCI_RXDATAAVLBL)) {
		*(u32 *)ptr = readl(host->base + MMCIFIFO);
		ptr += 4; remain -= 4;
	}
	return ptr - buffer;
}
''' + t[j:]
open(p, 'w', encoding='latin1').write(t)
H
# things Amazon's changes expect every board to have
cat >>arch/arm/mach-realview/core.c <<'H'
unsigned long long last_suspend_time, total_suspend_time;
int usb_host_wakeup_irq(void *a, int b) { return 0; }
void usb_host_set_wakeup(void *a, int b) { }
void gpio_wifi_power_enable(int a) { }
unsigned char system_serial20[20], system_serial16[16], system_rev16[16];
H
# a driver that asks for a firmware file, the way the wifi driver does: write the file's name to
# /sys/module/fwtest/parameters/get, the answer is in the kernel log
cat >arch/arm/mach-realview/fwtest.c <<'H'
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/firmware.h>
#include <linux/platform_device.h>
#include <linux/string.h>
#include <linux/err.h>
static struct platform_device *dev;
static int get(const char *val, struct kernel_param *kp)
{
	char name[256]; const struct firmware *fw; unsigned sum = 0; size_t i; int r;
	strlcpy(name, val, sizeof name);
	if (!dev) dev = platform_device_register_simple("fwtest", 0, NULL, 0);
	r = request_firmware(&fw, strstrip(name), &dev->dev);
	if (r) { printk(KERN_INFO "fwtest: refused %d\n", r); return 0; }
	for (i = 0; i < fw->size; i++) sum = sum * 31 + fw->data[i];
	printk(KERN_INFO "fwtest: got %u bytes sum %u\n", (unsigned)fw->size, sum);
	release_firmware(fw);
	return 0;
}
module_param_call(get, get, NULL, NULL, 0200);
/* and the file with which our kernel is told how long to feed the chip's watchdog: only says what was written */
static ssize_t feed(struct device *d, struct device_attribute *a, const char *buf, size_t n)
{
	printk(KERN_INFO "fwtest: watchdog feeding: %s\n", buf);
	return n;
}
static DEVICE_ATTR(mxc_wdt_kernel_feed, 0200, NULL, feed);
static int __init wdt(void)
{
	struct platform_device *w = platform_device_register_simple("mxc_wdt", 0, NULL, 0);
	return IS_ERR(w) ? PTR_ERR(w) : device_create_file(&w->dev, &dev_attr_mxc_wdt_kernel_feed);
}
device_initcall(wdt);
H
cat >arch/arm/mach-realview/kostest.c <<'H'
#include <linux/module.h>
#include <linux/utsrelease.h>
static int __init kostest(void) { printk(KERN_INFO "kostest: driver made for %s\n", UTS_RELEASE); return 0; }
static void __exit kostest_out(void) { }
module_init(kostest); module_exit(kostest_out); MODULE_LICENSE("GPL");
H
cp /proj/tests/koswifi.c arch/arm/mach-realview/		# the pretend wifi chip
cp /proj/tests/koswifi.c arch/arm/mach-realview/ar6003.c
printf 'obj-y += fwtest.o\nobj-m += kostest.o koswifi.o ar6003.o\n' >>arch/arm/mach-realview/Makefile
mkdir -p arch/arm/mach-realview/include/mach; cat >arch/arm/mach-realview/include/mach/boardid.h <<'H'
#define SERIAL20_SIZE 20
#define SERIAL16_SIZE 16
#define REVISION16_SIZE 16
#define BOOTMODE_SIZE 16
#define MAC_ADDR_SIZE 12
#define MAC_SEC_SIZE 20
extern unsigned char system_serial20[], system_serial16[], system_rev16[];
H
while IFS='=' read -r k v; do sed -i -E "/^(# )?CONFIG_$k(=| is not set)/d" .config; [ "$v" = n ] && echo "# CONFIG_$k is not set" >>.config || echo "CONFIG_$k=$v" >>.config; done <<'C'
MACH_REALVIEW_EB=n
MACH_REALVIEW_PBA8=y
REALVIEW_EB_ARM11MP=n
REALVIEW_HIGH_PHYS_OFFSET=y
CPU_V7=y
CPU_V6=n
MACH_REALVIEW_PB11MP=n
MACH_REALVIEW_PB1176=n
MACH_REALVIEW_PBX=n
MTD=n
PM=y
USB_SUSPEND=y
PREEMPT_RT=n
PREEMPT_DESKTOP=n
PREEMPT_NONE=y
SOUND=n
FB=n
CACHE_L2X0=n
AEABI=y
OABI_COMPAT=n
VFP=y
NEON=y
SMP=n
HOTPLUG=y
BLK_DEV_INITRD=y
INITRAMFS_SOURCE=""
NET=y
INET=y
PACKET=y
WIRELESS=y
WIRELESS_EXT=y
CRYPTO=y
CRYPTO_HMAC=y
CRYPTO_SHA1=y
CRYPTO_AES=y
UNIX=y
MMC=y
MMC_BLOCK=y
MMC_BLOCK_BOUNCE=n
MMC_ARMMMCI=y
BLK_DEV=y
BLK_DEV_LOOP=y
MSDOS_PARTITION=y
EXT2_FS=y
EXT3_FS=y
VFAT_FS=y
NLS_CODEPAGE_437=y
NLS_ISO8859_1=y
NLS_UTF8=y
TMPFS=y
UNIX98_PTYS=y
MODULES=y
NETDEVICES=y
NET_ETHERNET=y
SMSC911X=y
USB_SUPPORT=y
USB=y
USB_GADGET=y
USB_GADGET_DUMMY_HCD=y
USB_ETH=y
SERIAL_AMBA_PL011=y
SERIAL_AMBA_PL011_CONSOLE=y
LBDAF=y
LOCALVERSION="-kos"
C
(yes "" || true) | make oldconfig >/out/oldconfig.log 2>&1
for v in kos lab126; do
	sed -i "s/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION=\"-$v\"/" .config
	make -j8 zImage modules >/out/build.log 2>&1 || { grep -nE 'error:|undefined reference|\*\*\*' /out/build.log | head -20; exit 1; }
	z=zImage; [ $v = kos ] && cp .config /out/config || z=zImage-$v
	cp arch/arm/boot/zImage /out/$z; cp arch/arm/mach-realview/kostest.ko /out/kostest-$v.ko
	[ $v != kos ] || { cp arch/arm/mach-realview/koswifi.ko /out/; cp arch/arm/mach-realview/ar6003.ko /out/pretend-ar6003.ko; }
done
ls -l /out/zImage
