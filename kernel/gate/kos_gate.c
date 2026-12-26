/* The mark of the gate (GATE.txt), from Linux: /proc/kos-gate. Read: the word and its name. Write: once | clear | word HEX.
 * "once" starts our kernel at the next restart, so it is taken only while the file TRIAL is there, which gate-slot.sh makes when all its
 * conditions are met. No word with one of the bits 31 to 28 is ever written: they belong to the chip's own start-up program (GATE.txt, THE WORDS).
 * It is the general register of the i.MX508's clock chip (SRTC LPGR, 53FA401C). A module, because the kernel keeps that chip's bus clock
 * off, and a program that reads it through /dev/mem would hang the bus. Nothing else in that chip is touched. */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/proc_fs.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/clk.h>
#include <linux/delay.h>
#include <linux/err.h>
#include <linux/io.h>
#include <linux/mutex.h>

#define SRTC 0x53FA4000
#define LPGR 0x1C
#define ONCE 0x06200168
#define NEXT 0x00040000	/* trying, failed, damaged: each one more */
#define ROMS 0xF0000000
#define TRIAL "/var/run/kos-gate-trial"

static void __iomem *srtc;
static struct clk *clock;
static DEFINE_MUTEX(one);

static u32 mark(const u32 *new)
{
	u32 v; int i;

	mutex_lock(&one);
	clk_enable(clock);
	if (new) {
		__raw_writel(*new, srtc + LPGR);
		for (i = 0; i < 20 && __raw_readl(srtc + LPGR) != *new; i++)
			msleep(1);
		msleep(1);	/* its slow side runs at 32 kHz and needs three beats */
	}
	v = __raw_readl(srtc + LPGR);
	clk_disable(clock);
	mutex_unlock(&one);
	return v;
}

static int mine(u32 v)
{
	return !((v - ONCE) % NEXT) && (v - ONCE) / NEXT < 4;
}

static int allowed(u32 v)
{
	struct file *f;

	if (v & ROMS)
		return -EINVAL;
	if (v != ONCE)
		return 0;
	f = filp_open(TRIAL, O_RDONLY, 0);
	if (IS_ERR(f))
		return -EPERM;
	filp_close(f, NULL);
	return 0;
}

static ssize_t gate_read(struct file *f, char __user *to, size_t n, loff_t *at)
{
	static const char *const name[] = { "once", "trying", "failed", "damaged" };
	char s[32]; u32 v;

	if (*at)
		return 0;
	v = mark(NULL);
	return simple_read_from_buffer(to, n, at, s, sprintf(s, "%08x %s\n", v, mine(v) ? name[(v - ONCE) / NEXT] : v ? "other" : "none"));
}

static ssize_t gate_write(struct file *f, const char __user *from, size_t n, loff_t *at)
{
	char s[24]; u32 v; unsigned long w; int r;

	if (!n || n >= sizeof s)
		return -EINVAL;
	if (copy_from_user(s, from, n))
		return -EFAULT;
	s[n] = 0;
	if (s[n - 1] == '\n')
		s[n - 1] = 0;
	if (!strcmp(s, "once"))
		v = ONCE;
	else if (!strcmp(s, "clear"))
		v = 0;
	else if (!strncmp(s, "word ", 5) && !strict_strtoul(s + 5, 16, &w))
		v = w;
	else
		return -EINVAL;
	r = allowed(v);
	if (r)
		return r;
	return mark(&v) == v ? n : -EIO;	/* EIO: the register did not take it */
}

static const struct file_operations gate_fops = { .owner = THIS_MODULE, .read = gate_read, .write = gate_write };

static int __init gate_init(void)
{
	clock = clk_get(NULL, "rtc_clk");
	if (IS_ERR(clock))
		return PTR_ERR(clock);
	srtc = ioremap(SRTC, 0x40);
	if (!srtc || !proc_create("kos-gate", 0600, NULL, &gate_fops)) {
		if (srtc)
			iounmap(srtc);
		clk_put(clock);
		return -ENOMEM;
	}
	return 0;
}

static void __exit gate_exit(void)
{
	remove_proc_entry("kos-gate", NULL);
	iounmap(srtc);
	clk_put(clock);
}

module_init(gate_init);
module_exit(gate_exit);
MODULE_LICENSE("GPL");
