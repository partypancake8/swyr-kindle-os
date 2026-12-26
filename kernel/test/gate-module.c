/* Part of gate.sh: ../gate/kos_gate.c, unchanged, as an ordinary program with a made-up register. What does /proc/kos-gate take? (Built in a container, never loaded.) */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint32_t u32;
#define __iomem
#define __user
#define __init
#define __exit
struct clk; struct inode;
struct file { int x; };
struct file_operations { void *owner; ssize_t (*read)(struct file *, char *, size_t, loff_t *); ssize_t (*write)(struct file *, const char *, size_t, loff_t *); };
struct mutex { int x; };
#define DEFINE_MUTEX(m) struct mutex m
#define THIS_MODULE ((void *)0)
#define module_init(f) int (*run_init)(void) = f;
#define module_exit(f) void (*run_exit)(void) = f;
#define MODULE_LICENSE(x)
#define IS_ERR(p) ((uintptr_t)(p) > (uintptr_t)-4096)
#define PTR_ERR(p) ((int)(intptr_t)(p))
#define O_RDONLY 0
static u32 reg; static int writes, trial, clocks; static struct file one_file;
static void mutex_lock(struct mutex *m) { m->x++; }
static void mutex_unlock(struct mutex *m) { m->x--; }
static void clk_enable(struct clk *c) { (void)c; clocks++; }
static void clk_disable(struct clk *c) { (void)c; clocks--; }
static struct clk *clk_get(void *d, const char *n) { (void)d; (void)n; return (struct clk *)&reg; }
static void clk_put(struct clk *c) { (void)c; }
static void msleep(int n) { (void)n; }
static char page[64];
static void *ioremap(unsigned long a, int n) { (void)n; return a == 0x53FA4000 ? page : 0; }
static void iounmap(void *p) { (void)p; }
static void __raw_writel(u32 v, void *p) { if ((char *)p != page + 0x1C || !clocks) abort(); reg = v; writes++; }
static u32 __raw_readl(void *p) { if ((char *)p != page + 0x1C || !clocks) abort(); return reg; }
static void *proc_create(const char *n, int m, void *p, const struct file_operations *f) { (void)n; (void)m; (void)p; (void)f; return page; }
static void remove_proc_entry(const char *n, void *p) { (void)n; (void)p; }
static unsigned long copy_from_user(void *t, const void *f, size_t n) { memcpy(t, f, n); return 0; }
static ssize_t simple_read_from_buffer(void *t, size_t n, loff_t *at, const void *f, size_t have) { if (n > have) n = have; memcpy(t, f, n); *at += n; return n; }
static int strict_strtoul(const char *s, int base, unsigned long *v) { char *e; *v = strtoul(s, &e, base); return *e || !*s ? -EINVAL : 0; }
static struct file *filp_open(const char *n, int f, int m) { (void)f; (void)m; return trial && !strcmp(n, "/var/run/kos-gate-trial") ? &one_file : (struct file *)(intptr_t)-ENOENT; }
static void filp_close(struct file *f, void *p) { (void)f; (void)p; }
#include "kos_gate_body.c"

static int fail;
static void say(int c, const char *m) { printf("%s  module: %s\n", c ? "ok  " : "FAIL", m); fail |= !c; }
static ssize_t put(const char *s) { loff_t at = 0; return gate_write(0, s, strlen(s), &at); }
static const char *get(void) { static char b[40]; loff_t at = 0; ssize_t n = gate_read(0, b, sizeof b - 1, &at); b[n] = 0; return b; }
int main(void)
{
	char s[24]; int bad = 0;
	run_init();
	for (int i = 28; i < 32; i++) {
		for (u32 low = 0; low < 3; low++) { snprintf(s, sizeof s, "word %08x\n", (u32)1 << i | (low ? 0x06200168 >> (low - 1) : 0)); bad |= put(s) != -EINVAL; }
	}
	trial = 1;
	bad |= put("word 4b4f5331") != -EINVAL || put("word 5a4b5301") != -EINVAL || put("word ffffffff") != -EINVAL;
	say(!bad && !writes, "every word with one of the bits 31 to 28 is refused, the register was not touched");
	trial = 0;
	say(put("once\n") == -EPERM && put("word 06200168") == -EPERM && !writes, "\"once\" is refused without the trial's file, as a number too");
	trial = 1; say(put("once\n") == 5 && reg == 0x06200168 && !strcmp(get(), "06200168 once\n"), "\"once\" with it: 06200168");
	trial = 0; say(put("clear") == 5 && reg == 0 && !strcmp(get(), "00000000 none\n"), "clear");
	bad = put("word 06600168\n") != 14 || strcmp(get(), "06600168 other\n");
	reg = 0x06240168; bad |= !!strcmp(get(), "06240168 trying\n"); reg = 0x06280168; bad |= !!strcmp(get(), "06280168 failed\n"); reg = 0x062C0168; bad |= !!strcmp(get(), "062c0168 damaged\n");
	reg = 0x06300168; bad |= !!strcmp(get(), "06300168 other\n"); reg = 0x06200169; bad |= !!strcmp(get(), "06200169 other\n"); reg = 0x061C0168; bad |= !!strcmp(get(), "061c0168 other\n");
	say(!bad, "the names of the words, and a test word is \"other\"");
	say(put("") == -EINVAL && put("twice") == -EINVAL && put("word x") == -EINVAL && put("word 0000000000000000000000001") == -EINVAL && clocks == 0, "nonsense is refused, the clock is off again");
	run_exit(); return fail;
}
