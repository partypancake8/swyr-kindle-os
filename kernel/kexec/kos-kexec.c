/* Loads a kernel image into kos_kexec.ko and starts it. Static, for the Kindle's CPU.
 * Every check on the file happens here, before anything is stopped. See KEXEC.txt. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <linux/types.h>
#include "kos_kexec_abi.h"

#define DEV "/proc/kos-kexec"
#define LOAD 0x70008000u

static uint32_t crc(const uint8_t *d, size_t n)
{
	uint32_t c = ~0u;
	while (n--) {
		c ^= *d++;
		for (int k = 0; k < 8; k++) c = c >> 1 ^ (c & 1 ? 0xedb88320u : 0);
	}
	return ~c;
}
static uint32_t be(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static int no(const char *why) { fprintf(stderr, "not started: %s\n", why); return 1; }
static int modules_gone(void)
{
	static const char *bad[] = { "g_ether ", "g_file_storage ", "ar6003 " };
	char l[256]; int r = 0;
	FILE *f = fopen("/proc/modules", "r");
	if (!f) return 1;
	while (fgets(l, sizeof l, f))
		for (int i = 0; i < 3; i++)
			if (!strncmp(l, bad[i], strlen(bad[i]))) { fprintf(stderr, "still loaded: %s\n", bad[i]); r = 1; }
	fclose(f);
	return !r;
}

int main(int argc, char **argv)
{
	int verify = 0, load = 0, go = 0, quiet = 0, force = 0;
	const char *file = 0, *cmdline = "";
	static struct kk_begin b;

	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--verify")) verify = 1;
		else if (!strcmp(argv[i], "--load")) load = 1;
		else if (!strcmp(argv[i], "--go")) go = 1;
		else if (!strcmp(argv[i], "--quiet")) quiet = 1;
		else if (!strcmp(argv[i], "--force")) force = 1;
		else if (!strcmp(argv[i], "--append") && i + 1 < argc) cmdline = argv[++i];
		else if (argv[i][0] != '-' && !file) file = argv[i];
		else { verify = load = go = quiet = 0; break; }
	}
	if (verify + load + go + quiet != 1 || (quiet ? !!file : !file) || strlen(cmdline) >= sizeof b.cmdline) {
		fprintf(stderr, "usage: kos-kexec --verify FILE     look at the file only\n"
			"       kos-kexec --load FILE       put it in memory, check everything, start nothing\n"
			"       kos-kexec --quiet           write all files out and make every disk read only\n"
			"       kos-kexec --go FILE         start it, now. Use kexec-boot instead, it prepares this\n"
			"FILE is a uImage or zImage. --append TEXT gives a command line, --force skips the check for busy drivers\n");
		return 2;
	}
	int d = -1;
	if (quiet) {
		if ((d = open(DEV, O_WRONLY)) < 0 || ioctl(d, KK_QUIET)) { perror(DEV); return 1; }
		return 0;
	}

	int f = open(file, O_RDONLY);
	struct stat s;
	if (f < 0 || fstat(f, &s)) { perror(file); return 1; }
	if (s.st_size < 4096 || s.st_size > 0x7F8000) return no("the size is not that of a kernel for this board");
	uint8_t *p = malloc(s.st_size);
	for (off_t o = 0; o < s.st_size; ) {
		ssize_t n = p ? read(f, p + o, s.st_size - o) : -1;
		if (n <= 0) { perror(file); return 1; }
		o += n;
	}
	uint8_t *img = p; size_t size = s.st_size; const char *kind = "zImage";
	if (be(p) == 0x27051956) {
		uint8_t h[64]; char name[33] = "";
		memcpy(h, p, 64); memset(h + 4, 0, 4);
		if (crc(h, 64) != be(p + 4)) return no("the header checksum is wrong");
		size = be(p + 12); img = p + 64; kind = "uImage";
		if (size > (size_t)s.st_size - 64) return no("the file is cut off");
		if (crc(img, size) != be(p + 24)) return no("the data checksum is wrong");
		if (p[28] != 5 || p[29] != 2 || p[30] != 2 || p[31] != 0) return no("not an uncompressed ARM Linux kernel");
		if (be(p + 16) != LOAD || be(p + 20) != LOAD) return no("it was made for another address");
		memcpy(name, p + 32, 32);
		printf("%s \"%s\", %zu bytes, both checksums good\n", kind, name, size);
	} else if (p[0x24] == 0x18 && p[0x25] == 0x28 && p[0x26] == 0x6f && p[0x27] == 0x01)
		printf("%s, %zu bytes, a zImage carries no checksum\n", kind, size);
	else return no("neither a uImage nor a zImage");
	if (verify) return 0;

	if (go && !force && !modules_gone()) return no("drivers that write to memory by themselves must be unloaded first");
	b.magic = KK_MAGIC; b.load = b.entry = LOAD; b.size = size; b.crc = crc(img, size);
	strcpy(b.cmdline, cmdline);
	if ((d = open(DEV, O_WRONLY)) < 0) { perror(DEV); return 1; }
	if (ioctl(d, KK_BEGIN, &b)) { perror("the module refuses this kernel"); return 1; }
	for (size_t o = 0; o < size; ) {
		ssize_t n = write(d, img + o, size - o);
		if (n <= 0) { perror("loading"); return 1; }
		o += n;
	}
	if (ioctl(d, KK_CHECK)) { perror("the module's check"); return 1; }
	printf("in memory, checked by the module\n");
	fflush(0);
	if (!go) return 0;
	ioctl(d, KK_GO);
	perror("start");
	return 1;
}
