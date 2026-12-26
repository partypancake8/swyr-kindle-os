/* What kos-kexec (the program) and kos_kexec.ko (the module) say to each other,
 * through ioctls on /proc/kos-kexec. */
#define KK_MAGIC 0x4b4f5331
struct kk_begin {
	__u32 magic;
	__u32 load;		/* physical address of the first byte */
	__u32 entry;		/* physical address to jump to */
	__u32 size;		/* bytes that follow through write() */
	__u32 crc;		/* zlib crc32 of those bytes */
	char cmdline[512];	/* empty: no command line, the kernel uses its own */
};
#define KK_BEGIN _IOW('K', 1, struct kk_begin)	/* start over with a new kernel */
#define KK_CHECK _IO('K', 2)	/* everything that can be refused is refused here */
#define KK_QUIET _IO('K', 3)	/* write all files out, make every disk read only */
#define KK_GO    _IO('K', 4)	/* does not come back */
