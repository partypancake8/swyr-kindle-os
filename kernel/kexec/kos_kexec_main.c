/*
 * kos_kexec: start another kernel from the running one, without writing it anywhere.
 *
 * Amazon's kernel is built without CONFIG_KEXEC, so this module brings its own. It does
 * what kernel/kexec.c and arch/arm/kernel/machine_kexec.c of the same source do, plus
 * what this board needs: the memory bus at full speed, and boot parameters rebuilt from
 * what the running kernel was given. See KEXEC.txt.
 *
 * GPL v2, like the kernel.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/mm.h>
#include <linux/proc_fs.h>
#include <linux/kallsyms.h>
#include <linux/crc32.h>
#include <linux/delay.h>
#include <linux/reboot.h>
#include <linux/uaccess.h>
#include <asm/setup.h>
#include <asm/memory.h>
#include <asm/cacheflush.h>
#include "kos_kexec_abi.h"

#define MX50_YOSHIME 2955	/* MACH_TYPE_MX50_ARM2, what u-boot passes for this board */
#define MAX_SIZE (8 << 20)
/* Amazon's printk keeps a copy of the last messages in the top 16 KB of the 256 MB, to be read
 * after a crash, and tells nobody that this memory is taken (plat-mxc memory.h). */
#define PRINTK_COPY (PHYS_OFFSET + 0x10000000 - 0x4000)

extern char kk_stub[], kk_stub_end[];
extern u32 kk_params[];

/* Names the kernel does not export; it knows them all the same (CONFIG_KALLSYMS_ALL). */
enum { RESTART_PREPARE, PROC_FIN, SETUP_MM, SYNC, REMOUNT, MEMINFO, MACH,
	BUS_HIGH, BUS_LOW_NOW, DVFS_CORE, AUTOGATING_STOP,
	SERIAL16, REV16, REV, BOOTMODE, POSTMODE, MAC, SEC, POST, NEED };
static struct { const char *name; int board; unsigned long at; int seen; } need[NEED] = {
	[RESTART_PREPARE] = { "kernel_restart_prepare", 0 },
	[PROC_FIN]        = { "cpu_v7_proc_fin", 0 },
	[SETUP_MM]        = { "setup_mm_for_reboot", 0 },
	[SYNC]            = { "sys_sync", 0 },
	[REMOUNT]         = { "emergency_remount", 0 },
	[MEMINFO]         = { "meminfo", 0 },
	[MACH]            = { "__machine_arch_type", 0 },
	[BUS_HIGH]        = { "set_high_bus_freq", 1 },
	[BUS_LOW_NOW]     = { "low_bus_freq_mode", 1 },
	[DVFS_CORE]       = { "dvfs_core_is_active", 1 },
	[AUTOGATING_STOP] = { "stop_sdram_autogating", 1 },
	[SERIAL16]        = { "system_serial16", 1 },
	[REV16]           = { "system_rev16", 1 },
	[REV]             = { "system_rev", 0 },
	[BOOTMODE]        = { "system_bootmode", 1 },
	[POSTMODE]        = { "system_postmode", 1 },
	[MAC]             = { "system_mac_addr", 1 },
	[SEC]             = { "system_mac_sec", 1 },
	[POST]            = { "system_post", 1 },
};
#define FN(i, proto) ((proto)need[i].at)
#define INT(i) (*(int *)need[i].at)

static struct kk_begin want;
static u32 got, dest_end, tags_phys;
static int ready, on_board;
static LIST_HEAD(kept);		/* pages in use */
static LIST_HEAD(rejects);	/* pages that will be overwritten: held so we get others */
static u32 list_first, *list_at;
static int list_n;
static char *cur;		/* the page being filled by write() */
static struct page *stub_page;
static DEFINE_MUTEX(lock);

static int one_symbol(void *data, const char *name, struct module *mod, unsigned long at)
{
	int i;
	if (mod)
		return 0;
	for (i = 0; i < NEED; i++)
		if (!strcmp(name, need[i].name)) {
			need[i].at = at;
			need[i].seen++;
		}
	return 0;
}

static void drop(struct list_head *l)
{
	struct page *p, *n;
	list_for_each_entry_safe(p, n, l, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
}

static void forget(void)
{
	drop(&kept);
	drop(&rejects);
	ready = got = list_first = list_n = 0;
	list_at = NULL;
	cur = NULL;
	stub_page = NULL;
	memset(&want, 0, sizeof want);
}

/* a page that neither the copying nor printk will overwrite */
static struct page *page_outside(void)
{
	struct page *p;
	while ((p = alloc_page(GFP_KERNEL | __GFP_NOWARN | __GFP_NORETRY))) {
		if (page_to_phys(p) >= dest_end && !(on_board && page_to_phys(p) >= PRINTK_COPY)) {
			list_add(&p->lru, &kept);
			clear_page(page_address(p));
			return p;
		}
		list_add(&p->lru, &rejects);
	}
	return NULL;
}

static int list_add_pair(u32 dst, u32 src)
{
	struct page *p;
	if (!list_at || list_n == PAGE_SIZE / 8 - 1) {
		p = page_outside();
		if (!p)
			return -ENOMEM;
		if (list_at) {
			list_at[list_n * 2] = -1;
			list_at[list_n * 2 + 1] = page_to_phys(p);
		} else
			list_first = page_to_phys(p);
		list_at = page_address(p);
		list_n = 0;
	}
	list_at[list_n * 2] = dst;
	list_at[list_n * 2 + 1] = src;
	list_n++;		/* the page was zeroed, so the list always ends in 0, 0 */
	return 0;
}

static int begin(void __user *arg)
{
	forget();
	if (copy_from_user(&want, arg, sizeof want))
		return -EFAULT;
	want.cmdline[sizeof want.cmdline - 1] = 0;
	if (want.magic != KK_MAGIC || want.load != PHYS_OFFSET + 0x8000 || want.entry != want.load ||
	    want.size < 4096 || want.size > MAX_SIZE) {
		printk(KERN_ERR "kos_kexec: not a kernel for this board\n");
		want.size = 0;
		return -EINVAL;
	}
	dest_end = PAGE_ALIGN(want.load + want.size);
	return 0;
}

static ssize_t kk_write(struct file *f, const char __user *buf, size_t len, loff_t *pos)
{
	size_t done = 0, n;
	int r = 0;

	mutex_lock(&lock);
	ready = 0;
	if (len > want.size - got)
		r = -EFBIG;
	while (!r && done < len) {
		u32 off = got & ~PAGE_MASK;
		if (!off) {
			struct page *p = page_outside();
			r = p ? list_add_pair(want.load + got, page_to_phys(p)) : -ENOMEM;
			if (r)
				break;
			cur = page_address(p);
		}
		n = min_t(size_t, len - done, PAGE_SIZE - off);
		if (copy_from_user(cur + off, buf + done, n)) {
			r = -EFAULT;
			break;
		}
		done += n;
		got += n;
	}
	if (r)
		forget();
	mutex_unlock(&lock);
	return r ? r : done;
}

/* the same parameters in the same order as setup_*_tag in u-boot's lib_arm/bootm.c */
static struct tag *put(struct tag *t, u32 id, int words)
{
	t->hdr.tag = id;
	t->hdr.size = words;
	return t;
}
static int boot_parameters(void)
{
	struct meminfo *mi = (struct meminfo *)need[MEMINFO].at;
	struct page *p = page_outside();
	struct tag *t;
	int i;

	if (!p)
		return -ENOMEM;
	t = put((struct tag *)((char *)page_address(p) + 0x100), ATAG_CORE, tag_size(tag_core));
	t = tag_next(t);
#ifdef ATAG_SERIAL16
	if (on_board) {
		t = put(t, ATAG_SERIAL16, tag_size(tag_id16));
		memcpy(t->u.id16.data, (void *)need[SERIAL16].at, sizeof t->u.id16.data);
		t = tag_next(t);
		t = put(t, ATAG_BOOTMODE, tag_size(tag_bootmode));
		memcpy(t->u.bootmode.boot, (void *)need[BOOTMODE].at, sizeof t->u.bootmode.boot);
		memcpy(t->u.bootmode.post, (void *)need[POSTMODE].at, sizeof t->u.bootmode.post);
		t = tag_next(t);
	}
#endif
	t = put(t, ATAG_REVISION, tag_size(tag_revision));
	t->u.revision.rev = INT(REV);
	t = tag_next(t);
#ifdef ATAG_SERIAL16
	if (on_board) {
		t = put(t, ATAG_REVISION16, tag_size(tag_id16));
		memcpy(t->u.id16.data, (void *)need[REV16].at, sizeof t->u.id16.data);
		t = tag_next(t);
		t = put(t, ATAG_MACADDR, tag_size(tag_macaddr));
		memcpy(t->u.macaddr.address, (void *)need[MAC].at, sizeof t->u.macaddr.address);
		memcpy(t->u.macaddr.secret, (void *)need[SEC].at, sizeof t->u.macaddr.secret);
		t = tag_next(t);
		t = put(t, ATAG_POST, tag_size(tag_post));
		t->u.post.failure = INT(POST);
		t = tag_next(t);
	}
#endif
	for (i = 0; i < mi->nr_banks; i++) {
		t = put(t, ATAG_MEM, tag_size(tag_mem32));
		t->u.mem.start = mi->bank[i].start;
		t->u.mem.size = mi->bank[i].size;
		t = tag_next(t);
	}
	if (want.cmdline[0]) {
		t = put(t, ATAG_CMDLINE, (sizeof(struct tag_header) + strlen(want.cmdline) + 4) >> 2);
		strcpy(t->u.cmdline.cmdline, want.cmdline);
		t = tag_next(t);
	}
	t->hdr.tag = ATAG_NONE;
	t->hdr.size = 0;
	tags_phys = PHYS_OFFSET + 0x100;
	return list_add_pair(PHYS_OFFSET, page_to_phys(p));
}

static u32 crc_of_copy(void)
{
	u32 crc = ~0, left = want.size, at = list_first, *l = phys_to_virt(at);
	while (left) {
		u32 n = min_t(u32, left, PAGE_SIZE);
		if (l[0] == (u32)-1) {
			l = phys_to_virt(l[1]);
			continue;
		}
		crc = crc32_le(crc, phys_to_virt(l[1]), n);
		left -= n;
		l += 2;
	}
	return ~crc;
}

static int check(void)
{
	int r;

	if (ready)
		return 0;
	if (!want.size || got != want.size) {
		printk(KERN_ERR "kos_kexec: %u of %u bytes are here\n", got, want.size);
		return -EINVAL;
	}
	if (crc_of_copy() != want.crc) {
		printk(KERN_ERR "kos_kexec: the copy in memory is damaged\n");
		return -EILSEQ;
	}
	if (on_board && INT(DVFS_CORE)) {
		printk(KERN_ERR "kos_kexec: the chip changes the CPU speed by itself now\n");
		return -EBUSY;
	}
	stub_page = page_outside();
	r = stub_page ? boot_parameters() : -ENOMEM;
	if (r)
		return r;
	kk_params[0] = list_first;
	kk_params[1] = INT(MACH);
	kk_params[2] = tags_phys;
	kk_params[3] = want.entry;
	memcpy(page_address(stub_page), kk_stub, kk_stub_end - kk_stub);
	ready = 1;
	printk(KERN_INFO "kos_kexec: %u bytes ready for %08x, checksum good, machine %d\n", want.size, want.load, INT(MACH));
	return 0;
}

static int quiet(void)
{
	FN(SYNC, asmlinkage long (*)(void))();
	FN(REMOUNT, void (*)(void))();	/* done by a kernel thread */
	ssleep(3);
	FN(SYNC, asmlinkage long (*)(void))();
	return 0;
}

static void go(void)
{
	void (*stub)(void) = (void (*)(void))(unsigned long)page_to_phys(stub_page);

	/* what an ordinary restart does: drivers stop, the screen is powered down */
	FN(RESTART_PREPARE, void (*)(char *))(NULL);
	if (on_board) {
		/* Idle, this board runs its memory from a 24 MHz clock. The new kernel takes
		 * for granted what u-boot leaves: full speed. */
		FN(BUS_HIGH, int (*)(int))(1);
		FN(AUTOGATING_STOP, void (*)(void))();
		if (INT(BUS_LOW_NOW)) {
			printk(KERN_EMERG "kos_kexec: the memory stays slow, restarting instead\n");
			emergency_restart();
		}
	}
	printk(KERN_EMERG "kos_kexec: starting the new kernel\n");
	mdelay(50);
	local_irq_disable();
	local_fiq_disable();
	FN(PROC_FIN, void (*)(void))();		/* caches written back and off */
	FN(SETUP_MM, void (*)(char))(0);	/* physical addresses are valid addresses now */
	stub();
}

static long kk_ioctl(struct file *f, unsigned int cmd, unsigned long arg)
{
	int r = -ENOTTY;
	mutex_lock(&lock);
	if (cmd == KK_BEGIN)
		r = begin((void __user *)arg);
	else if (cmd == KK_CHECK)
		r = check();
	else if (cmd == KK_QUIET)
		r = quiet();
	else if (cmd == KK_GO) {
		r = check();
		if (!r)
			go();
	}
	mutex_unlock(&lock);
	return r;
}

static const struct file_operations kk_fops = {
	.owner = THIS_MODULE,
	.write = kk_write,
	.unlocked_ioctl = kk_ioctl,
};

static int __init kk_init(void)
{
	int i, bad = 0;

	kallsyms_on_each_symbol(one_symbol, NULL);
	on_board = need[MACH].seen && INT(MACH) == MX50_YOSHIME;
	for (i = 0; i < NEED; i++)
		if ((on_board || !need[i].board) && need[i].seen != 1) {
			printk(KERN_ERR "kos_kexec: %s is there %d times in this kernel\n", need[i].name, need[i].seen);
			bad = 1;
		}
	if (bad)
		return -ENOENT;
	if (kk_stub_end - kk_stub > PAGE_SIZE || !proc_create("kos-kexec", 0600, NULL, &kk_fops))
		return -ENOMEM;
	printk(KERN_INFO "kos_kexec: ready, machine %d%s\n", INT(MACH), on_board ? ", Paperwhite 1" : "");
	return 0;
}

static void __exit kk_exit(void)
{
	remove_proc_entry("kos-kexec", NULL);
	forget();
}

module_init(kk_init);
module_exit(kk_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("start another kernel without writing it to the storage chip");
