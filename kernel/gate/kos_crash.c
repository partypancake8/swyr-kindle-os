/* Only for jobs/mark.sh: loading it is a crash of the kernel. */
#include <linux/module.h>
#include <linux/init.h>
#include <linux/kernel.h>
static int __init crash(void) { panic("kos: made up crash, jobs/mark.sh ordered it"); return 0; }
module_init(crash);
MODULE_LICENSE("GPL");
