/* Writes the first sector of the main kernel slot, 512 bytes, and no other: kos-sector /dev/mmcblk0 520 <DATA.
 * One request past the page cache (O_DIRECT), so the kernel sends the storage chip one command for one block (CMD24, drivers/mmc/card/block.c), where dd would send the 4096 bytes around it. Then reads it back the same way.
 * Code 0: written and read back. 3: refused, nothing sent. 4: sent, but it does not read back. What the chip does inside with the sectors beside it nobody promises. */
#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#define N 512
#define DISK "/dev/mmcblk0"
#define AT ((off_t)520 * N)
static char new[N] __attribute__((aligned(4096))), back[N] __attribute__((aligned(4096)));
int main(int argc, char **argv)
{
	size_t n = 0; ssize_t r;
	if (argc != 3 || strcmp(argv[1], DISK) || strcmp(argv[2], "520")) { fprintf(stderr, "kos-sector: only " DISK " 520, the first sector of the kernel slot\n"); return 3; }
	while (n < N && (r = read(0, new + n, N - n)) > 0) n += r;
	if (n != N) { fprintf(stderr, "kos-sector: %zu bytes came, not 512\n", n); return 3; }
	int d = open(DISK, O_RDWR | O_DIRECT | O_SYNC);
	if (d < 0) { perror(DISK); return 3; }
	/* the disk must allow single sectors past the cache: tried by reading, before anything is written */
	if (pread(d, back, N, AT) != N) { perror("kos-sector: this disk cannot be read by single sectors"); return 3; }
	r = pwrite(d, new, N, AT);
	if (r != N) { fprintf(stderr, "kos-sector: write: %s\n", r < 0 ? strerror(errno) : "short"); return 4; }
	memset(back, 0, N);
	if (pread(d, back, N, AT) != N || memcmp(new, back, N)) { fprintf(stderr, "kos-sector: it does not read back\n"); return 4; }
	return 0;
}
