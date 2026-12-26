/* screen-text LINE...: black text on white on the e-ink screen, for the rescue
 * ramdisk. Font: the kernel's own 8x16 console font (GPL), enlarged. A line that
 * starts with '#' is a heading. Frame buffer interface: linux/mxcfb.h of 2.6.31. */
#include <fcntl.h>
#include <linux/fb.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "font.c"

struct rect { uint32_t top, left, width, height; };
struct update {
	struct rect region;
	uint32_t waveform, mode, marker, hist_bw, hist_gray;
	int temp;
	unsigned flags;
	struct { uint32_t phys, width, height; struct rect r; } alt;
};
#define SEND_UPDATE _IOW('F', 0x2E, struct update)
#define WAIT_UPDATE _IOW('F', 0x2F, uint32_t)

static uint8_t *fb;
static struct fb_var_screeninfo v;
static struct fb_fix_screeninfo f;

static void glyph(int x, int y, unsigned char c, int z, uint8_t ink)
{
	for (int r = 0; r < 16 * z; r++)
		for (int b = 0; b < 8 * z; b++)
			if (fontdata_8x16[c * 16 + r / z] & (0x80 >> (b / z)) &&
			    x + b < (int)v.xres && y + r < (int)v.yres)
				fb[(y + r + v.yoffset) * f.line_length + x + b + v.xoffset] = ink;
}

int main(int argc, char **argv)
{
	int d = open("/dev/fb0", O_RDWR), y = 48;
	uint32_t mark = 0x6b6f73;
	struct update u;

	if (d < 0 || ioctl(d, FBIOGET_VSCREENINFO, &v) || ioctl(d, FBIOGET_FSCREENINFO, &f)) { perror("/dev/fb0"); return 1; }
	if (v.bits_per_pixel != 8 || (v.yres + v.yoffset) * f.line_length > f.smem_len) { fprintf(stderr, "unexpected screen format\n"); return 1; }
	fb = mmap(0, f.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, d, 0);
	if (fb == MAP_FAILED) { perror("mmap"); return 1; }
	uint8_t paper = v.grayscale == 2 ? 0 : 255;
	for (unsigned r = 0; r < v.yres; r++)
		memset(fb + (r + v.yoffset) * f.line_length + v.xoffset, paper, v.xres);
	for (int i = 1; i < argc; i++) {
		const char *s = argv[i];
		int z = 2, x = 40;
		if (*s == '#') { z = 5; s++; }
		for (; *s; s++, x += 8 * z) {
			int word = *s == ' ' ? 1 + (int)strcspn(s + 1, " ") : 1;
			if (x + word * 8 * z > (int)v.xres - 24) {	/* wrap at the space */
				x = 40 - (*s == ' ' ? 8 * z : 0); y += 17 * z;
				if (*s == ' ') continue;
			}
			glyph(x, y, *s, z, ~paper);
		}
		y += 20 * z;
	}
	memset(&u, 0, sizeof u);
	u.region.width = v.xres; u.region.height = v.yres;
	u.waveform = u.hist_gray = 2;	/* GC16 */
	u.hist_bw = 1;			/* DU */
	u.mode = 1;			/* full */
	u.marker = mark;
	u.temp = 0x1000;		/* ambient */
	if (ioctl(d, SEND_UPDATE, &u) < 0) { perror("update"); return 1; }
	ioctl(d, WAIT_UPDATE, &mark);
	return 0;
}
