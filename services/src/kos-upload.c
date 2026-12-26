/*
 * kos-upload: the page for sending books to the reader from a browser on the home network.
 *   http://ADDRESS/  or  http://swyr-reader.local/
 *   GET /                               the page, with the folders found in documents
 *   PUT /documents/FOLDER/NAME          store a PDF or EPUB (also /documents/NAME)
 * Files go straight to the drive in 64 KB pieces, so size does not matter for memory.
 * An existing file is never replaced: "name.pdf" becomes "name (2).pdf".
 * A page on another web site cannot send files here: browsers ask permission before a PUT and get none.
 * The same process answers multicast DNS for swyr-reader.local.
 *
 * KOS_ROOT prefixes the paths and KOS_PORT changes the port (simulation only).
 */
#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64
#include <arpa/inet.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define NAME "swyr-reader"
#define MAXKIDS 4

static char docs[256], flag[256];
static int is_test;

static const char head[] =
"<!DOCTYPE html><html lang=en><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
"<title>swyr</title><link rel=icon href='data:,'><style>"
"body{background:#fff;color:#000;font:22px/1.4 system-ui,sans-serif;max-width:640px;margin:0 auto;padding:32px 20px}"
"h1{font-size:64px;line-height:1;margin:0 0 32px}label{display:block;margin:0 0 24px}"
"select,button{font:inherit;color:#000;background:#fff;border:3px solid #000;border-radius:0;padding:14px;width:100%}"
"#drop{border:3px dashed #000;padding:56px 16px;text-align:center;cursor:pointer;font-weight:700}"
"#drop.over,#drop:focus{background:#000;color:#fff;outline:0}ul{list-style:none;padding:0}li{border-bottom:2px solid #000;padding:12px 0;overflow-wrap:anywhere}"
"</style><h1>swyr</h1><label>folder<br><select id=dir><option value=''>documents</option>";
static const char tail[] =
"</select></label><div id=drop tabindex=0 role=button>drop pdf or epub files here,<br>or click to choose</div>"
"<input id=pick type=file accept='.pdf,.epub' multiple hidden><ul id=list aria-live=polite></ul><script>"
"const $=i=>document.getElementById(i),q=[];let busy=0;"
"$('dir').value=localStorage.dir||'';if($('dir').selectedIndex<0)$('dir').value='';"
"$('dir').onchange=()=>localStorage.dir=$('dir').value;"
"function add(fs){for(const f of fs){const li=document.createElement('li'),d=$('dir').value;li.textContent=f.name+': waiting';$('list').prepend(li);"
"if(!/\\.(pdf|epub)$/i.test(f.name))li.textContent=f.name+': not a pdf or epub';else q.push([f,d,li])}next()}"
"function next(){if(busy||!q.length)return;busy=1;const[f,d,li]=q.shift(),x=new XMLHttpRequest(),e=encodeURIComponent;"
"x.open('PUT','/documents/'+(d?e(d)+'/':'')+e(f.name));"
"x.upload.onprogress=p=>li.textContent=f.name+': '+Math.floor(100*p.loaded/(p.total||1))+'%';"
"x.onload=()=>li.textContent=x.status==201?x.responseText+': on the reader':f.name+': '+(x.responseText||'failed');"
"x.onerror=()=>li.textContent=f.name+': the reader stopped answering';x.onloadend=()=>{busy=0;next()};x.send(f)}"
"$('drop').onclick=()=>$('pick').click();$('drop').onkeydown=e=>{if(e.key=='Enter'||e.key==' '){e.preventDefault();$('pick').click()}};"
"$('pick').onchange=()=>{add($('pick').files);$('pick').value=''};"
"document.ondragover=e=>{e.preventDefault();$('drop').className='over'};document.ondragleave=()=>$('drop').className='';"
"document.ondrop=e=>{e.preventDefault();$('drop').className='';add(e.dataTransfer.files)};</script></html>";

static void put(int fd, const char *b, size_t n)
{
	while (n) { ssize_t w = send(fd, b, n, MSG_NOSIGNAL); if (w <= 0) return; b += w; n -= w; }
}
static void reply(int fd, const char *status, const char *type, const char *body)
{
	char h[256];
	int n = snprintf(h, sizeof h, "HTTP/1.1 %s\r\nContent-Type: %s; charset=utf-8\r\nContent-Length: %zu\r\n"
		"Cache-Control: no-store\r\nConnection: close\r\n\r\n", status, type, strlen(body));
	put(fd, h, n); put(fd, body, strlen(body));
}
/* Refuse a file: answer, then swallow what the browser is still sending so that it gets to read the answer. */
static void refuse(int fd, const char *status, const char *why)
{
	char b[8192]; time_t end = time(NULL) + 5; struct timeval tv = { 2, 0 };
	reply(fd, status, "text/plain", why);
	shutdown(fd, SHUT_WR);
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
	while (time(NULL) < end && recv(fd, b, sizeof b, 0) > 0) {}
}
static int drive_here(void)
{
	struct stat a, b;
	if (access(flag, F_OK) == 0) return 0;                 /* a computer has the drive */
	if (stat(docs, &a)) return 0;
	return is_test || (stat("/", &b) == 0 && a.st_dev != b.st_dev);
}
static int cmp(const void *a, const void *b) { return strcasecmp(*(char *const *)a, *(char *const *)b); }
static void page(int fd)
{
	char *names[200], *out = NULL; size_t len = 0; int n = 0; struct dirent *e; DIR *d; FILE *f;
	if (!drive_here()) { reply(fd, "503 Service Unavailable", "text/plain", "The drive is with a computer right now. Unplug the cable and reload."); return; }
	if ((d = opendir(docs))) {
		while (n < 200 && (e = readdir(d))) {
			char p[600]; struct stat s; size_t l = strlen(e->d_name);
			if (e->d_name[0] == '.' || (l > 4 && !strcasecmp(e->d_name + l - 4, ".sdr"))) continue;
			snprintf(p, sizeof p, "%s/%s", docs, e->d_name);
			if (stat(p, &s) == 0 && S_ISDIR(s.st_mode)) names[n++] = strdup(e->d_name);
		}
		closedir(d);
	}
	qsort(names, n, sizeof *names, cmp);
	if (!(f = open_memstream(&out, &len))) return;
	fputs(head, f);
	for (int i = 0; i < n; i++) {
		fputs("<option>", f);
		for (const char *c = names[i]; *c; c++)
			if (*c == '<') fputs("&lt;", f); else if (*c == '&') fputs("&amp;", f); else fputc(*c, f);
		fputs("</option>", f);
	}
	fputs(tail, f);
	fclose(f);
	reply(fd, "200 OK", "text/html", out);
}
static int hexv(int c) { return isdigit(c) ? c - '0' : isxdigit(c) ? (tolower(c) - 'a' + 10) : -1; }
static int unescape(char *s)
{
	char *o = s;
	for (; *s; s++) {
		if (*s == '%') {
			int a = hexv((unsigned char)s[1]), b = a < 0 ? -1 : hexv((unsigned char)s[2]);
			if (b < 0 || (a | b) == 0) return -1;
			*o++ = a << 4 | b; s += 2;
		} else *o++ = *s;
	}
	*o = 0;
	return 0;
}
/* One path part: no folders, nothing hidden, and characters the drive's file system cannot hold become "_". */
static int clean(char *s)
{
	if (!*s || *s == '.' || strlen(s) > 200 || strchr(s, '/')) return -1;
	for (; *s; s++) if ((unsigned char)*s < 32 || strchr("\\:*?\"<>|", *s)) *s = '_';
	return 0;
}
static void store(int fd, char *path, off_t len, int expect, const char *body, size_t have)
{
	char dir[600], final[900], part[700], stem[256], *folder = NULL, *name = path, *dot, *sl = strchr(path, '/');
	static char buf[65536]; struct stat st; struct statvfs v; int out, r = -1; off_t left = len;

	if (sl) { *sl = 0; folder = path; name = sl + 1; }
	if ((folder && (unescape(folder) || clean(folder))) || unescape(name) || clean(name)) { refuse(fd, "400 Bad Request", "this name cannot be used"); return; }
	dot = strrchr(name, '.');
	if (!dot || (strcasecmp(dot, ".pdf") && strcasecmp(dot, ".epub"))) { refuse(fd, "415 Unsupported Media Type", "not a pdf or epub"); return; }
	if (len <= 0) { refuse(fd, "411 Length Required", "the file is empty"); return; }
	if (!drive_here()) { refuse(fd, "503 Service Unavailable", "the drive is with a computer, unplug the cable first"); return; }
	snprintf(dir, sizeof dir, "%s%s%s", docs, folder ? "/" : "", folder ? folder : "");
	if (stat(dir, &st) || !S_ISDIR(st.st_mode)) { refuse(fd, "404 Not Found", "no such folder"); return; }
	if (statvfs(docs, &v) == 0 && (unsigned long long)v.f_bavail * v.f_frsize < (unsigned long long)len + (16u << 20)) {
		refuse(fd, "507 Insufficient Storage", "not enough room on the reader"); return; }

	snprintf(part, sizeof part, "%s/.upload-%d.part", docs, (int)getpid());
	if ((out = open(part, O_WRONLY | O_CREAT | O_TRUNC, 0644)) < 0) { refuse(fd, "500 Internal Server Error", "could not write to the reader"); return; }
	if (expect) put(fd, "HTTP/1.1 100 Continue\r\n\r\n", 25);
	if ((off_t)have > left) have = left;
	if (have && write(out, body, have) != (ssize_t)have) goto fail;
	left -= have;
	while (left > 0) {
		ssize_t n = recv(fd, buf, left < (off_t)sizeof buf ? (size_t)left : sizeof buf, 0);
		if (n < 0 && errno == EINTR) continue;
		if (n <= 0) { close(out); unlink(part); return; }                  /* browser went away */
		for (ssize_t o = 0, w; o < n; o += w) if ((w = write(out, buf + o, n - o)) <= 0) goto fail;
		left -= n;
	}
	if (fsync(out) || close(out)) { out = -1; goto fail; }
	out = -1;
	snprintf(stem, sizeof stem, "%.*s", (int)(dot - name), name);
	for (int i = 1; i < 1000 && r < 0; i++) {                                  /* claim a free name, then fill it */
		if (i == 1) snprintf(final, sizeof final, "%s/%s", dir, name);
		else snprintf(final, sizeof final, "%s/%s (%d)%s", dir, stem, i, dot);
		r = open(final, O_WRONLY | O_CREAT | O_EXCL, 0644);
		if (r < 0 && errno != EEXIST) goto fail;
	}
	if (r < 0) goto fail;
	close(r);
	if (rename(part, final)) { unlink(final); goto fail; }
	sync();
	reply(fd, "201 Created", "text/plain", strrchr(final, '/') + 1);
	fprintf(stderr, "stored %s\n", final);
	if (!is_test) execl("/usr/bin/lipc-set-prop", "lipc-set-prop", "-q", "kos", "request", "refresh", (char *)NULL);
	return;
fail:
	fprintf(stderr, "%s: %s\n", part, strerror(errno));
	if (out >= 0) close(out);
	unlink(part);
	refuse(fd, "500 Internal Server Error", "could not write to the reader");
}
static void serve(int fd)
{
	char b[8192 + 1], *end = NULL, *l, *url, *sv; size_t n = 0; off_t len = 0; int expect = 0;
	struct timeval tv = { 30, 0 };
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
	setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
	while (!end) {
		ssize_t r = n < 8192 ? recv(fd, b + n, 8192 - n, 0) : 0;
		if (r <= 0) return;
		n += r; b[n] = 0;
		end = strstr(b, "\r\n\r\n");
	}
	*end = 0; end += 4;
	for (l = strstr(b, "\r\n"); l; l = strstr(l, "\r\n")) {
		l += 2;
		if (!strncasecmp(l, "Content-Length:", 15)) len = atoll(l + 15);
		if (!strncasecmp(l, "Expect:", 7)) expect = 1;
	}
	url = strchr(b, ' ');
	if (!url) return;
	*url++ = 0;
	url = strtok_r(url, " ?\r\n", &sv);
	if (!url) return;
	if (!strcmp(b, "GET") && !strcmp(url, "/")) page(fd);
	else if (!strcmp(b, "PUT") && !strncmp(url, "/documents/", 11)) store(fd, url + 11, len, expect, end, b + n - end);
	else refuse(fd, "404 Not Found", "nothing here");
}

/* ---- swyr-reader.local ------------------------------------------------ */
static struct in_addr my_ip;
static int mdns = -1;
static void mdns_say(void)
{
	static const unsigned char h[12] = { 0, 0, 0x84, 0, 0, 0, 0, 1 };
	unsigned char m[64]; int n = sizeof h, l = strlen(NAME);
	struct sockaddr_in to = { .sin_family = AF_INET, .sin_port = htons(5353) };
	to.sin_addr.s_addr = inet_addr("224.0.0.251");
	memcpy(m, h, n);
	m[n++] = l; memcpy(m + n, NAME, l); n += l;
	memcpy(m + n, "\5local", 7); n += 7;
	memcpy(m + n, "\0\1\200\1\0\0\0\170\0\4", 10); n += 10;               /* A, IN + replace old answers, 120 s, 4 bytes */
	memcpy(m + n, &my_ip, 4); n += 4;
	sendto(mdns, m, n, MSG_DONTWAIT, (struct sockaddr *)&to, sizeof to);
}
/* Wi-Fi comes and goes: look at its address now and then and (re)join the group. */
static void mdns_check(void)
{
	struct ifreq r; struct in_addr ip = { 0 }; int s = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
	memset(&r, 0, sizeof r);
	snprintf(r.ifr_name, sizeof r.ifr_name, "%s", getenv("KOS_IF") ? getenv("KOS_IF") : "wlan0");
	if (s >= 0 && ioctl(s, SIOCGIFADDR, &r) == 0) ip = ((struct sockaddr_in *)&r.ifr_addr)->sin_addr;
	if (s >= 0) close(s);
	if (ip.s_addr == my_ip.s_addr && (mdns >= 0 || !ip.s_addr)) return;
	if (mdns >= 0) close(mdns);
	mdns = -1; my_ip = ip;
	if (!ip.s_addr) return;
	int one = 1, ttl = 255; struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(5353) };
	struct ip_mreq g; g.imr_interface = ip; g.imr_multiaddr.s_addr = inet_addr("224.0.0.251");
	mdns = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
	setsockopt(mdns, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
	setsockopt(mdns, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, sizeof ttl);
	setsockopt(mdns, IPPROTO_IP, IP_MULTICAST_IF, &ip, sizeof ip);
	if (bind(mdns, (struct sockaddr *)&a, sizeof a) || setsockopt(mdns, IPPROTO_IP, IP_ADD_MEMBERSHIP, &g, sizeof g)) {
		fprintf(stderr, "mdns: %s\n", strerror(errno)); close(mdns); mdns = -1; return; }
	fprintf(stderr, "%s.local is %s\n", NAME, inet_ntoa(ip));
	mdns_say();
}
static void mdns_read(void)
{
	unsigned char m[1500]; int n;
	while ((n = recv(mdns, m, sizeof m, 0)) > 0) {
		int p = 12, q;
		if (n < 12 || (m[2] & 0x80)) continue;                             /* only questions */
		for (q = m[4] << 8 | m[5]; q > 0 && p < n; q--) {
			char name[256]; int o = 0;
			while (p < n && m[p] && m[p] < 64 && p + m[p] < n && o + m[p] + 1 < (int)sizeof name) {
				memcpy(name + o, m + p + 1, m[p]); o += m[p]; name[o++] = '.'; p += m[p] + 1;
			}
			name[o] = 0;
			if (p >= n) break;
			p += m[p] >= 192 ? 2 : 1;
			if (p + 4 > n) break;
			int type = m[p] << 8 | m[p + 1]; p += 4;
			if (!strcasecmp(name, NAME ".local.") && (type == 1 || type == 255)) { mdns_say(); break; }
		}
	}
}

int main(void)
{
	const char *r = getenv("KOS_ROOT"), *pt = getenv("KOS_PORT");
	struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(pt ? atoi(pt) : 80) };
	int one = 1, kids = 0, s; DIR *d; struct dirent *e;
	is_test = r != NULL;
	snprintf(docs, sizeof docs, "%s/mnt/us/documents", r ? r : "");
	snprintf(flag, sizeof flag, "%s/run/kos/usb-host", r ? r : "");
	setvbuf(stderr, NULL, _IOLBF, 0);
	if ((d = opendir(docs))) {                                                 /* pieces left by a cut-off upload */
		while ((e = readdir(d))) if (!strncmp(e->d_name, ".upload-", 8)) { char p[600]; snprintf(p, sizeof p, "%s/%s", docs, e->d_name); unlink(p); }
		closedir(d);
	}
	s = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
	setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
	if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 8)) { perror("port"); sleep(5); return 1; }
	for (;;) {
		struct pollfd pf[2] = { { s, kids < MAXKIDS ? POLLIN : 0, 0 }, { mdns, POLLIN, 0 } };
		poll(pf, 2, kids ? 1000 : 10000);
		while (kids && waitpid(-1, NULL, WNOHANG) > 0) kids--;
		mdns_check();
		if (mdns >= 0 && pf[1].revents) mdns_read();
		if (!(pf[0].revents & POLLIN)) continue;
		int fd = accept(s, NULL, NULL);
		if (fd < 0) continue;
		pid_t p = fork();
		if (p == 0) { close(s); if (mdns >= 0) close(mdns); fcntl(fd, F_SETFD, FD_CLOEXEC); serve(fd); _exit(0); }
		if (p > 0) kids++;
		close(fd);
	}
}
