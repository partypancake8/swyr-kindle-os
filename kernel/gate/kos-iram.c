/* Copies the i.MX508's own memory, F8000000, 128 KB, to standard output. u-boot ran there, and nothing has used the upper part since.
 * Reading only: /dev/mem is opened and mapped for reading, no other address is ever asked for. Whole words, as that memory likes it. */
#define _FILE_OFFSET_BITS 64
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#define SIZE 0x20000
static uint32_t copy[SIZE / 4];
static void refused(int s)
{
	static const char w[] = "kos-iram: the chip refused to be read there\n";
	(void)s; if (write(2, w, sizeof w - 1)) {} _exit(4);
}
int main(int argc, char **argv)
{
	char l[256]; int kindle = 0;
	FILE *f = fopen("/proc/cpuinfo", "r");
	while (f && fgets(l, sizeof l, f)) if (strstr(l, "MX50 YOSHIME")) kindle = 1;
	if (argc != 1 || !kindle) { fprintf(stderr, argc != 1 ? "usage: %s >FILE\n" : "%s: this is not a Paperwhite 1\n", argv[0]); return 2; }
	signal(SIGBUS, refused); signal(SIGSEGV, refused);
	int d = open("/dev/mem", O_RDONLY | O_SYNC);
	if (d < 0) { perror("/dev/mem"); return 3; }
	const volatile uint32_t *p = mmap(0, SIZE, PROT_READ, MAP_SHARED, d, 0xF8000000ll);
	if (p == MAP_FAILED) { perror("mmap"); return 3; }
	for (int i = 0; i < SIZE / 4; i++) copy[i] = p[i];
	for (size_t o = 0; o < SIZE;) {
		ssize_t n = write(1, (char *)copy + o, SIZE - o);
		if (n <= 0) { perror("write"); return 5; }
		o += n;
	}
	return 0;
}
