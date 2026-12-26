#!/bin/bash
# Runs in the kindle-os-kernel-cross container (build.sh board starts it). Mounts: /rel, /proj, /out.
# Builds a TEST kernel: the same source and patches, for the one Cortex-A8 board QEMU emulates
# (realview-pb-a8). It has no ramdisk of its own: check.sh hands it the one out of the uImage under
# test. Made up on this board, because only the Kindle has the real ones: the cable power file, the
# power button's event, the switching off, and a line with the time every minute. Never for a Kindle.
#   board_cable=1|0      cable power there or not      board_button=N   a press after N seconds
#   board_oops=N         a driver crashes after N seconds
# The watchdog driver is the Kindle's (drivers/watchdog/mxc_wdt.c, patched). Only the chip behind it is made up:
# two registers in memory, looked at twice a second, that restart the board when nobody fed them in time.
# SKIP=0004 leaves that patch out, for the board of an earlier rescue system and for kexec-boot, which runs under Amazon's kernel.
#   board_deaf=1         the chip does not restart anything when its time runs out
#   board_stuck=1        a driver whose shutdown never ends
#   /sys/module/core/parameters/crash_now: a write of 1 makes a driver crash
# Beside zImage: kos_kexec.ko, the kexec module for this board.
[ -f /.dockerenv ] || { echo "only inside the build container"; exit 1; }
set -e
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KBUILD_BUILD_USER=test KBUILD_BUILD_HOST=test
mkdir -p /w/rv; cd /w/rv; tar xzf /rel/linux-2.6.31.tar.gz
for p in /proj/patches/0*.patch; do [ -n "${SKIP:-}" ] && case ${p##*/} in $SKIP*) continue ;; esac; patch -s -p1 < $p; done
cp arch/arm/configs/realview_defconfig .config
# test only: take the Kindle's boot parameters and a command line here too, and print them
python3 - <<'H'
p='arch/arm/kernel/setup.c'; t=open(p,encoding='latin1').read()
g='#if defined(CONFIG_MACH_MX50_YOSHI) || defined(CONFIG_MACH_MX50_TEQUILA) || defined(CONFIG_MACH_MX50_YOSHIME)'
assert t.count(g)>=2; t=t.replace(g,'#if 1')
g='parse_tag_cmdline(const struct tag *tag)\n{\n#ifdef DEVELOPMENT_MODE'
assert t.count(g)==1; t=t.replace(g,g.replace('#ifdef DEVELOPMENT_MODE','#if 1'))
open(p,'w',encoding='latin1').write(t)
import re
p='arch/arm/include/asm/setup.h'; t=open(p,encoding='latin1').read()
t,n=re.subn(r'#if +defined\(CONFIG_MACH_MX50[^\n]*','#if 1',t); print('setup.h guards opened:',n); assert n
open(p,'w',encoding='latin1').write(t)
H
# one clock for everything, the timer tick: on this board under QEMU its counters run at another speed,
# and the one for the times in the log starts again every three minutes
python3 - <<'H'
p='arch/arm/mach-realview/core.c'; t=open(p,encoding='latin1').read()
i=t.index('unsigned long long sched_clock(void)'); j=t.index('\n}\n',i)+3
assert t.count('\n\trealview_clocksource_init();')==1
t=t[:i]+'unsigned long long sched_clock(void)\n{\n\treturn (unsigned long long)(jiffies - INITIAL_JIFFIES) * (1000000000 / HZ);\n}\n'+t[j:]
open(p,'w',encoding='latin1').write(t.replace('\n\trealview_clocksource_init();','\n\t(void)realview_clocksource_init;'))
H
cat >> arch/arm/mach-realview/core.c <<'H'
#include <linux/miscdevice.h>
#include <linux/timer.h>
#include <linux/workqueue.h>
int low_bus_freq_mode, dvfs_core_is_active;
int set_high_bus_freq(int h) { return 0; }
void stop_sdram_autogating(void) { }
static int board_cable = 1, board_button;
static int __init cable_opt(char *s) { board_cable = simple_strtol(s, NULL, 0); return 1; }
static int __init button_opt(char *s) { board_button = simple_strtol(s, NULL, 0); return 1; }
__setup("board_cable=", cable_opt);
__setup("board_button=", button_opt);
static ssize_t connected_show(struct device *d, struct device_attribute *a, char *b) { return sprintf(b, "1\n"); }
static DEVICE_ATTR(connected, 0444, connected_show, NULL);
static struct miscdevice fake_button = { MISC_DYNAMIC_MINOR, "yoshibutton", NULL };
static void press(struct work_struct *w)
{
	printk(KERN_ERR "board: power button pressed\n");
	kobject_uevent(&fake_button.this_device->kobj, KOBJ_ONLINE);
}
static DECLARE_DELAYED_WORK(press_work, press);
#include <linux/kthread.h>
#include <linux/delay.h>
static void minute(unsigned long unused);
static DEFINE_TIMER(minute_timer, minute, 0, 0);
static void minute(unsigned long unused)
{
	static int n;
	printk(KERN_ERR "board: minute %d\n", n++);
	mod_timer(&minute_timer, jiffies + 60 * HZ);
}
#include <linux/suspend.h>
/* asleep: the drivers' own suspend and resume run, the clock stands still, and it wakes by itself */
static int nap_valid(suspend_state_t s) { return s == PM_SUSPEND_MEM; }
static int nap_enter(suspend_state_t s) { printk(KERN_ERR "board: asleep\n"); mdelay(3000); printk(KERN_ERR "board: awake\n"); return 0; }
static struct platform_suspend_ops nap_ops = { .valid = nap_valid, .enter = nap_enter };
static int board_oops;
static int __init oops_opt(char *s) { board_oops = simple_strtol(s, NULL, 0); return 1; }
__setup("board_oops=", oops_opt);
static int crash_now, board_stuck;
module_param(crash_now, int, 0644);
static int crash_wait(void *unused) { while (!crash_now) msleep(500); printk(KERN_ERR "board: a driver crashes\n"); *(volatile int *)0 = 1; return 0; }
static void stuck_shutdown(struct platform_device *p) { printk(KERN_ERR "board: a driver's shutdown is stuck\n"); while (1) msleep(1000); }
static struct platform_driver stuck_driver = { .driver = { .name = "board_stuck" }, .shutdown = stuck_shutdown };
static int stuck_probe(struct platform_device *p) { return 0; }
static int __init stuck_opt(char *s) { board_stuck = 1; return 1; }
__setup("board_stuck=", stuck_opt);
static int crash(void *unused) { msleep(board_oops * 1000); printk(KERN_ERR "board: a driver crashes\n"); *(volatile int *)0 = 1; return 0; }
static void power_cut(void) { local_irq_disable(); printk(KERN_EMERG "board: power is off\n"); while (1); }
static int __init fake_devices(void)
{
	struct platform_device *p = platform_device_register_simple("aplite_charger", 0, NULL, 0);
	if (!IS_ERR(p) && board_cable && device_create_file(&p->dev, &dev_attr_connected)) return -EIO;
	if (misc_register(&fake_button)) return -EIO;
	pm_power_off = power_cut;
	suspend_set_ops(&nap_ops);
	if (board_button) schedule_delayed_work(&press_work, board_button * HZ);
	minute(0);
	if (board_oops) kthread_run(crash, NULL, "crash");
	kthread_run(crash_wait, NULL, "crash_wait");
	if (board_stuck) {
		stuck_driver.probe = stuck_probe;
		platform_driver_register(&stuck_driver);
		platform_device_register_simple("board_stuck", 0, NULL, 0);
	}
	return 0;
}
late_initcall(fake_devices);
H
cat >> arch/arm/mach-realview/core.c <<'H'
unsigned long long last_suspend_time, total_suspend_time;
int usb_host_wakeup_irq(void *a, int b) { return 0; }
void usb_host_set_wakeup(void *a, int b) { }
void gpio_wifi_power_enable(int a) { }
H
python3 - <<'H'
p='drivers/mmc/host/mmci.c'; t=open(p,encoding='latin1').read()
i=t.index('static int mmci_pio_read('); j=t.index('\n}\n',i)+3
t=t[:i]+'''static int mmci_pio_read(struct mmci_host *host, char *buffer, unsigned int remain)
{
	char *ptr = buffer;	/* test only: one word per look at the status, for QEMU */
	while (remain >= 4 && (readl(host->base + MMCISTATUS) & MCI_RXDATAAVLBL)) {
		*(u32 *)ptr = readl(host->base + MMCIFIFO);
		ptr += 4; remain -= 4;
	}
	return ptr - buffer;
}
'''+t[j:]
open(p,'w',encoding='latin1').write(t)
H
cat > arch/arm/mach-realview/board_wdt.c <<'H'
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/ioport.h>
#include <linux/clk.h>
#include <linux/timer.h>
#include <asm/io.h>
static u16 chip[8];
#undef ioremap
#define ioremap(a, n) ((void __iomem *)chip)
#define clk_get(d, n) NULL
#define clk_enable(c) do { } while (0)
#include "../../../drivers/watchdog/mxc_wdt.c"
static int deaf;
static int __init deaf_opt(char *s) { deaf = 1; return 1; }
__setup("board_deaf=", deaf_opt);
static void chip_look(unsigned long unused);
static DEFINE_TIMER(chip_timer, chip_look, 0, 0);
static void chip_look(unsigned long unused)
{
	static int left;	/* half seconds */
	if (chip[1] == WDT_MAGIC_2) { chip[1] = 0; left = (chip[0] >> 8) + 1; }
	if ((chip[0] & WCR_WDE_BIT) && !(chip[0] & WCR_SRS_BIT)) {
		local_irq_disable();
		printk(KERN_EMERG "board: the chip was told to restart the board\n");
		while (1);
	}
	if ((chip[0] & WCR_WDE_BIT) && --left <= 0 && !deaf) {
		local_irq_disable();
		printk(KERN_EMERG "board: the watchdog restarts the board\n");
		while (1);
	}
	mod_timer(&chip_timer, jiffies + HZ / 2);
}
static struct resource chip_mem = { .start = 0x1f000000, .end = 0x1f000fff, .flags = IORESOURCE_MEM };
static int __init chip_init(void)
{
	platform_device_register_simple("mxc_wdt", 0, &chip_mem, 1);
	chip_look(0);
	return 0;
}
arch_initcall(chip_init);
H
echo 'obj-y += board_wdt.o' >>arch/arm/mach-realview/Makefile
sed -i 's/^\tval = __raw_readl(hdr_ctrl);/\tprintk(KERN_EMERG "board: reset\\n");\n&/' arch/arm/mach-realview/include/mach/system.h
grep -q 'board: reset' arch/arm/mach-realview/include/mach/system.h
mkdir -p arch/arm/mach-realview/include/mach; cat > arch/arm/mach-realview/include/mach/boardid.h <<'H'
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
RTC_CLASS=n
AEABI=y
OABI_COMPAT=n
VFP=y
NEON=y
SMP=n
HOTPLUG=y
BLK_DEV_INITRD=y
INITRAMFS_SOURCE=""
PRINTK_TIME=y
PM=y
SUSPEND=y
WATCHDOG=y
WATCHDOG_NOWAYOUT=y
NET=y
INET=y
PACKET=y
UNIX=y
MMC=y
MMC_BLOCK=y
MMC_BLOCK_BOUNCE=n
MMC_ARMMMCI=y
BLK_DEV=y
BLK_DEV_LOOP=y
MSDOS_PARTITION=y
EXT3_FS=y
VFAT_FS=y
NLS_CODEPAGE_437=y
NLS_ISO8859_1=y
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
USB_FILE_STORAGE=m
SERIAL_AMBA_PL011=y
SERIAL_AMBA_PL011_CONSOLE=y
LBDAF=y
KALLSYMS_ALL=y
LOCALVERSION="-kos"
C
(yes "" || true) | make oldconfig >/out/oldconfig.log 2>&1
grep -E 'PBA8|CPU_V7=|SMP|MMC|USB_ETH=|DUMMY|INITRAMFS_SOURCE' .config
make -j${JOBS:-4} zImage >/out/build.log 2>&1 || { grep -nE 'error:|undefined reference|\*\*\*' /out/build.log | head -40; exit 1; }
cp arch/arm/boot/zImage .config /out/
mkdir -p /w/kexec; cp /proj/kexec/{Kbuild,kos_kexec_abi.h,kos_kexec_main.c,kos_kexec_stub.S} /w/kexec/
make M=/w/kexec modules >/out/module.log 2>&1 || { tail -20 /out/module.log; exit 1; }
cp /w/kexec/kos_kexec.ko /out/
