/*
 * kosd: the one background program KOReader needs in place of Amazon's
 * powerd, wifid, cmd, volumd, hal and lipc-daemon.
 *
 *  - answers the property calls KOReader makes (lipc names kept, so KOReader is unmodified)
 *  - power button, cover, sleep to RAM, timed wake, front light, battery, charger
 *  - queues wifi work for /usr/sbin/kos-wifi, hands the USB drive to /usr/sbin/kos-usb
 *
 * The same file is lipc-get-prop, lipc-set-prop and lipc-wait-event when run by those names.
 *
 * Socket protocol, one request per line on /run/kosd.sock:
 *   get SERVICE PROPERTY            -> "ok VALUE" or "err REASON"
 *   set SERVICE PROPERTY VALUE...   -> "ok" or "err REASON"
 *   wait SERVICE EVENT,EVENT        -> one line per event, "NAME ARG", until closed
 *
 * KOS_ROOT prefixes every path (simulation only) and enables the "uevent" request.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <linux/netlink.h>

#define SOCK "/run/kosd.sock"
#define FL   "/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity"
#define BATT "/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity"
#define CHG  "/sys/devices/platform/aplite_charger.0/"
#define UDC  "/sys/devices/platform/fsl-usb2-udc/"
#define NET  "/sys/class/net/usb0/carrier"  /* 1 while a computer talks to us over the cable */
#define HALL "/sys/devices/system/yoshime_hall/yoshime_hall0/hall_detect"
#define RTC  "/sys/devices/platform/mxc_rtc.0/wakeup_enable"
#define MEM  "/sys/power/state"
#define FLSAVE "/data/fl_level"
#define HEALTHY "/run/kos/healthy"
#define HOLD "/run/kos/hold"                /* jobs over the login want no sleep now: a file for each, see kos-hold */
#define LASTTIME "/data/last-time"        /* read by kos-time when the clock has lost its time */
#define REFUSED "/data/sleep-refused"     /* a restart did not make sleep work either */
#define MAXREFUSED 20
#define WIFILOCK "/run/kos/wifi.lock"     /* held by kos-wifi, and by a modprobe it started, during a change */

static const char *root = "";
static const char *full(const char *p)
{
	static char b[4][256]; static int n;
	n = (n + 1) & 3;
	snprintf(b[n], sizeof b[n], "%s%s", root, p);
	return b[n];
}
static void say(const char *fmt, ...)
{
	char t[32]; time_t now = time(NULL); va_list ap;
	strftime(t, sizeof t, "%Y-%m-%d %H:%M:%S", localtime(&now));
	fprintf(stderr, "%s kosd: ", t);
	va_start(ap, fmt); vfprintf(stderr, fmt, ap); va_end(ap);
	fputc('\n', stderr);
}
static int is(const char *a, const char *b) { return !strcmp(a, b); }
static long now_ms(void)          /* stops while asleep, which is what the timers want */
{
	static time_t base; struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	if (!base) base = t.tv_sec - 1;
	return (t.tv_sec - base) * 1000L + t.tv_nsec / 1000000L;
}

/* First whole number in a file. Copes with "87%" and "FrontLight(Intensity) = 12". */
static int rd(const char *path, int dflt)
{
	char b[128]; int fd = open(full(path), O_RDONLY | O_CLOEXEC), n, v;
	if (fd < 0) return dflt;
	n = read(fd, b, sizeof b - 1); close(fd);
	if (n <= 0) return dflt;
	b[n] = 0;
	char *p = b + strcspn(b, "0123456789");
	return sscanf(p, "%d", &v) == 1 ? v : dflt;
}
static int wr(const char *path, const char *s)
{
	int fd = open(full(path), O_WRONLY | O_CLOEXEC), e = 0;
	if (fd < 0) return errno;
	if (write(fd, s, strlen(s)) < 0) e = errno;
	close(fd);
	return e;
}
static void put(const char *path, long v)  /* a small file, whole or not at all */
{
	char tmp[264]; snprintf(tmp, sizeof tmp, "%s.new", full(path));
	FILE *f = fopen(tmp, "w");
	if (!f) return;
	fprintf(f, "%ld\n", v);
	if (fclose(f) == 0) rename(tmp, full(path));
}
static int wri(const char *path, int v) { char b[16]; snprintf(b, sizeof b, "%d\n", v); return wr(path, b); }

/* ---- clients ---------------------------------------------------------- */
#define MAXC 24
static struct client { int fd; int len; char buf[2048]; char svc[48]; char ev[256]; } cl[MAXC];

static void emit(const char *svc, const char *name, int arg)
{
	char line[96], want[64], have[260];
	int n = arg < 0 ? snprintf(line, sizeof line, "%s\n", name) : snprintf(line, sizeof line, "%s %d\n", name, arg);
	snprintf(want, sizeof want, ",%s,", name);
	say("event %s %d", name, arg);
	for (int i = 0; i < MAXC; i++) {
		if (cl[i].fd < 0 || strcmp(cl[i].svc, svc)) continue;
		snprintf(have, sizeof have, ",%s,", cl[i].ev);
		if (!strcmp(cl[i].ev, "*") || strstr(have, want))
			if (send(cl[i].fd, line, n, MSG_NOSIGNAL | MSG_DONTWAIT) < 0) say("listener lost an event: %s", strerror(errno));
	}
}
#define PD "com.lab126.powerd"

static void uevent(const char *msg, int len);

/* ---- helper programs -------------------------------------------------- */
#define MAXJ 16
static struct job { char verb[16]; char arg[160]; } q[MAXJ];
static int qn; static pid_t wifi_pid, usb_pid;

static pid_t run(const char *a, const char *b, const char *c)
{
	pid_t p = fork();
	if (p == 0) {
		sigset_t s; sigemptyset(&s); sigprocmask(SIG_SETMASK, &s, NULL);
		signal(SIGPIPE, SIG_DFL); signal(SIGCHLD, SIG_DFL);
		execl(a, a, b, c, (char *)NULL);
		_exit(127);
	}
	if (p < 0) say("fork: %s", strerror(errno));
	return p;
}
static void wifi_next(void)
{
	while (!wifi_pid && qn) {
		pid_t p = run(full("/usr/sbin/kos-wifi"), q[0].verb, q[0].arg[0] ? q[0].arg : NULL);
		say("wifi %s", q[0].verb);
		if (p > 0) wifi_pid = p;
		memmove(q, q + 1, sizeof q[0] * --qn);
	}
}
static int wifi_job(const char *verb, const char *arg)
{
	/* "enable" arrives more than once per tap: do not repeat the job that is already last in line */
	if (qn && !strcmp(q[qn - 1].verb, verb) && !strcmp(q[qn - 1].arg, arg)) return 0;
	if (qn == MAXJ) return -1;
	snprintf(q[qn].verb, sizeof q[0].verb, "%s", verb);
	snprintf(q[qn++].arg, sizeof q[0].arg, "%s", arg);
	wifi_next();
	return 0;
}

/* ---- front light ------------------------------------------------------
 * KOReader's levels 0..24 map to the stock curve one step up, so that level 0 is the dimmest
 * "on" step. KOReader writes 0 to the sysfs file itself when the light is to be off. */
static const unsigned char curve[25] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13, 19, 26, 36, 47, 60, 75, 90, 107, 126, 147, 170, 196, 224, 255 };
static int fl_level = 10, fl_raw_saved = -1;
static long fl_save_at;

static void fl_store(void)
{
	char b[32]; int raw = fl_raw_saved >= 0 ? fl_raw_saved : rd(FL, 0);
	char tmp[256]; snprintf(tmp, sizeof tmp, "%s.new", full(FLSAVE));
	FILE *f = fopen(tmp, "w");
	fl_save_at = 0;
	if (!f) return;
	snprintf(b, sizeof b, "%d %d\n", fl_level, raw);
	fputs(b, f);
	if (fclose(f) == 0) rename(tmp, full(FLSAVE));
}
static void fl_load(void)
{
	int l, r; FILE *f = fopen(full(FLSAVE), "r");
	if (!f) return;
	if (fscanf(f, "%d %d", &l, &r) == 2 && l >= 0 && l <= 24 && r >= 0 && r <= 255) { fl_level = l; wri(FL, r); }
	fclose(f);
}

/* ---- power ------------------------------------------------------------ */
enum { ACTIVE, SAVER, READY, ASLEEP };
static const char *const names[] = { "active", "screenSaver", "readyToSuspend", "suspended" };
static int state, slept_by, no_saver, connected, low, wifi_asleep;
static long due, chg_at, batt_at, ask_at, ready_at;
static long cable_ms = -3600000, net_ms, watch_ms;                               /* last sign of a cable; looking since, 0: not looking */
static int refused, asked, net_told;
static time_t rtc_at;
static char request[24];
static int t_sleep = 20, t_ready = 5;     /* seconds: screen saver shown -> ready, ready -> asleep */
static int t_retry = 30, t_wifi = 120;    /* refused sleep -> next try, longest wait for the radio to go off */
static int t_calm = 10;                   /* no sign of a cable for so long before a sleep */
static int t_net = 300;                   /* the cable's network is believed for so long when nothing else speaks for a cable */
static int t_batt = 60;                   /* between two looks at the battery */
static int t_ask = 10;                    /* KOReader has not come for a request: ask again, then it hangs */

/* The Kindle did not go to sleep. Awake with a closed cover and a dark screen its battery would be flat
 * in a day or two and nobody would see it. So one clean restart after 20 times in a row, and if that did
 * not help the owner is told and it is tried less and less often. Never switched off for this: the Kindle would
 * be found dead. Only an empty battery does that (battery()). */
/* The next sleep in ms from now. The cable is looked at during the last t_calm seconds of that, see cable(). */
#define LOOK 250
static long sleep_at;
static long span(void) { return (t_calm < t_sleep ? t_calm : t_sleep) * 1000L; }
static void sleep_in(long ms) { watch_ms = 0; sleep_at = now_ms() + ms; due = sleep_at - (ms < span() ? ms : span()); }
static void refuse(const char *why)
{
	long wait = t_retry; int more = ++refused - MAXREFUSED;
	say("suspend refused: %s", why);
	if (more == 0 && access(full(REFUSED), F_OK)) {
		say("refused %d times in a row, restarting", refused);
		put(REFUSED, time(NULL));
		run(full("/usr/sbin/kos-shutdown"), "reboot", NULL);
		refused = 0; wait = 600;
	} else if (more >= 0) {
		if (more == 0) {
			say("refused %d times in a row, and since a restart: staying on", refused);
			run(full("/usr/sbin/kos-notice"), "This Kindle does not go to sleep. It stays on and uses up its battery. Put it on the cable or switch it off: hold the power button.", NULL);
		}
		wait = more < 6 ? t_retry * (2L << more) : t_retry * 120L;       /* 1 minute, 2, 4 ... an hour */
	}
	sleep_in(wait * 1000L);
}
static int wifi_busy(void)        /* is anybody changing the wifi driver, kosd's own job or another? */
{
	int fd = open(full(WIFILOCK), O_RDONLY | O_CLOEXEC), busy;
	if (fd < 0) return 0;
	busy = flock(fd, LOCK_EX | LOCK_NB) && errno == EWOULDBLOCK;
	close(fd);
	return busy;
}
static void to_saver(int src)
{
	if (state != ACTIVE || usb_pid) return;
	state = SAVER; slept_by = src; net_ms = net_told = 0; sleep_in(t_sleep * 1000L);
	fl_raw_saved = rd(FL, -1);
	wri(FL, 0);
	emit(PD, "goingToScreenSaver", src);
}
static void wifi_back(void) { if (wifi_asleep) { wifi_asleep = 0; wifi_job("resume", ""); } }
static void to_active(int src)
{
	if (state == ACTIVE) return;
	watch_ms = 0;
	refused = 0;                                                     /* in use: the next trouble is a first one */
	wifi_back();
	state = ACTIVE; due = 0;
	if (fl_raw_saved >= 0) wri(FL, fl_raw_saved);
	fl_raw_saved = -1;
	emit(PD, "outOfScreenSaver", src);
}
/* Ask KOReader for something its Kindle code has no event for. exitingScreenSaver does nothing
 * in stock KOReader; our patch uses it to come and read the "request" property. */
static void ask(const char *what)
{
	snprintf(request, sizeof request, "%s", what);
	emit(PD, "exitingScreenSaver", -1);
	/* The power menu is the way out of a KOReader that hangs, and KOReader draws it. So this one has
	 * to be answered. Others may wait while it is busy with a big book. */
	ask_at = is(what, "powermenu") ? now_ms() + t_ask * 1000L : 0;
	asked = 1;
}
static void unanswered(void)
{
	ask_at = 0;
	if (!is(request, "powermenu")) return;
	if (asked++ < 2) { emit(PD, "exitingScreenSaver", -1); ask_at = now_ms() + t_ask * 1000L; return; }
	request[0] = 0;
	say("KOReader did not answer the power button for %d s", 2 * t_ask);
	run(full("/usr/sbin/kos-reader"), "hung", NULL);
}
/* Asleep with power on the cable the Kindle is out of reach: only the button was seen to wake it, the cable does not
 * (2026-12-25, brand/SLEEP-SCREEN.txt). Until such sleeps have been tried with somebody beside it, there are none. One
 * reading that says "no cable" is not believed: two others have to agree, now and for t_calm seconds before, looked at
 * four times a second. NULL: no cable.
 * The network's sign says nothing about power. Alone it counts for t_net seconds of each time the picture is up: should it
 * hang at yes without a cable, the Kindle still sleeps, long before refuse() would restart it. For the empty battery only
 * power() counts. */
static const char *power(void)
{
	return rd(CHG "connected", rd(UDC "connected", 0)) > 0 ? "its power is on" : rd(CHG "charging", 0) > 0 ? "the battery is being charged" : NULL;
}
static const char *cable(void)
{
	const char *s = power(); long now = now_ms();
	if (s) net_ms = net_told = 0;
	else if (rd(NET, 0) > 0) {
		if (!net_ms) net_ms = now;
		if (now - net_ms < t_net * 1000L) s = "a computer is on it";
		else if (!net_told++) say("the network over the cable is up, but nothing else speaks for a cable: not believed any more");
	}
	if (s) cable_ms = now;
	return s;
}
static void charger(int quiet)
{
	int c = rd(CHG "connected", rd(UDC "connected", 0));
	if (c) cable_ms = now_ms();
	if (c == connected) return;
	connected = c;
	refused = 0;
	if (state == SAVER && due > now_ms() + t_sleep * 1000L) sleep_in(t_sleep * 1000L);
	if (!quiet) emit(PD, c ? "charging" : "notCharging", -1);
}
static int held(void)
{
	static long last = -1; static int tidied; int on = 0; long up = 0, end, over = -1; struct dirent *e; FILE *f;
	DIR *d = opendir(full(HOLD));
	if (!d) { last = -1; return 0; }
	if ((f = fopen("/proc/uptime", "r"))) { if (fscanf(f, "%ld", &up) != 1) up = 0; fclose(f); }
	while ((e = readdir(d))) {
		char p[320];
		if (e->d_name[0] == '.') continue;
		snprintf(p, sizeof p, HOLD "/%s", e->d_name);
		if (!(f = fopen(full(p), "r"))) continue;
		if (fscanf(f, "%ld", &end) != 1) end = 0;
		fclose(f);
		if (end > up) on = 1; else if (end > over) over = end;
	}
	closedir(d);
	/* A job forgot its hold. The cover over the switch goes with the last one. Another may run out before the next look: its end is
	 * later than the last one seen, so it is cleaned up as well. Three times for each, what stays then keeps nothing awake. */
	if (over != last) { last = over; tidied = 0; }
	if (over >= 0 && tidied < 3) {
		tidied++;
		say("a hold ran out");
		run(full("/usr/sbin/kos-hold"), "tidy", NULL);
		return 1;                                                    /* time for that */
	}
	return on;
}
static void stay(long ms, const char *why)      /* back to the picture, awake, with wifi */
{
	if (state == READY) say("no sleep: %s", why);
	state = SAVER; watch_ms = 0; due = now_ms() + ms;
	wifi_back();
}
/* What the kernel has to say, the button and the cover among it */
static int events = -1;
static void kernel_events(void)
{
	char b[4096]; int r;
	while ((r = recv(events, b, sizeof b - 1, MSG_DONTWAIT)) > 0) { b[r] = 0; uevent(b, r); }
}
static void go_to_sleep(void)
{
	char b[24]; time_t t0; int e, left = 0; const char *c; long seen = cable_ms; struct pollfd pf = { events, POLLIN, 0 };
	if (fl_save_at) fl_store();
	if (rtc_at) {
		left = rtc_at - time(NULL);
		if (left < 5) left = 5;
		snprintf(b, sizeof b, "%d", left);
		if ((e = wr(RTC, b))) say("timed wake: %s", strerror(e));
	}
	put(LASTTIME, time(NULL));
	sync();
	/* The last look, half a second long. A press of the button in it, or while the lines above took their time, would else
	 * be read only after the sleep. */
	for (int i = 0; i < 5; i++) {
		if (held()) { stay(5000, "a job holds it awake"); return; }
		if ((c = cable())) { stay(t_calm * 1000L, c); return; }
		long until = now_ms() + 100, t;
		while ((t = until - now_ms()) > 0) if (poll(&pf, 1, t) > 0) kernel_events();
		if (state != READY) return;                                  /* it is wanted back */
		if (cable_ms > seen) { stay(t_calm * 1000L, "something moved at the cable"); return; }
	}
	state = ASLEEP; t0 = time(NULL);
	say("suspend (timed wake in %d s)", left);
	e = wr(MEM, "mem");
	state = SAVER; rtc_at = 0;
	if (e) refuse(strerror(e));
	else { refused = 0; unlink(full(REFUSED)); sleep_in(t_sleep * 1000L); }
	emit(PD, "wakeupFromSuspend", (int)(time(NULL) - t0));
	/* woken by the cover: do not depend on its event surviving the resume */
	if (!e && slept_by == 4 && rd(HALL, 1) == 0) to_active(6);
	chg_at = now_ms() + 500; batt_at = now_ms() + 2000;
}
static void power_due(void)
{
	const char *c; long now = now_ms();
	due = 0;
	charger(0);
	if (held()) { stay(5000, "a job holds it awake"); return; }
	if (connected || usb_pid) { stay(30000, "the cable came in"); return; }  /* never asleep with the cable in, see cable() */
	/* The other signs do not agree. Should one of them hang, the battery would pay: refuse() restarts once and then tells the owner. */
	if ((c = cable())) { state = SAVER; watch_ms = 0; refuse(c); due = sleep_at; return; }   /* the look starts again after the whole wait */
	if (state == SAVER) {
		if (!watch_ms) watch_ms = now;
		if (now < sleep_at || now < watch_ms + span() || now < cable_ms + t_calm * 1000L) { due = now + LOOK; return; }
		/* on probation the root login must stay reachable, and a sleeping Kindle is not */
		if (access(full(HEALTHY), F_OK)) { watch_ms = 0; due = now + 5000; return; }
		state = READY; ready_at = now; due = now + LOOK;
		wifi_asleep = 1; wifi_job("suspend", "");
		emit(PD, "readyToSuspend", t_ready);
	} else if (state == READY) {
		if (now < ready_at + t_ready * 1000L) { due = now + LOOK; return; }
		watch_ms = 0;
		if (wifi_pid || qn || wifi_busy()) {                             /* radio must be off first */
			if (now_ms() - ready_at < t_wifi * 1000L) { due = now + LOOK; return; }
			/* a driver load or unload cut in two by the sleep leaves a failed chip */
			if (wifi_busy()) { state = SAVER; refuse("the wifi driver is being changed"); return; }
			say("wifi job not done after %d s, sleeping all the same", t_wifi);
		}
		go_to_sleep();
	}
}
static void battery(void)
{
	batt_at = now_ms() + t_batt * 1000L;
	charger(0);
	held();
	low = (!connected && !power() && rd(BATT, 100) <= 2) ? low + 1 : 0;
	if (low == 2) { say("battery empty, asking KOReader to power off"); to_active(1); ask("poweroff"); }
	if (low >= 3) { say("battery empty, powering off"); run(full("/usr/sbin/kos-shutdown"), "poweroff", NULL); }
}
static void usb_host(void)
{
	charger(0);
	if (usb_pid || !connected || access(full(UDC "gadget/gadget-lun0/file"), F_OK)) return;
	to_active(1);
	pid_t p = run(full("/usr/sbin/kos-usb"), "drive", NULL);
	if (p > 0) usb_pid = p;
}

/* ---- kernel events ---------------------------------------------------- */
static void uevent(const char *msg, int len)
{
	const char *act = "", *path = "", *hall = "";
	for (const char *p = msg; p < msg + len; p += strlen(p) + 1) {
		if (!strncmp(p, "ACTION=", 7)) act = p + 7;
		else if (!strncmp(p, "DEVPATH=", 8)) path = p + 8;
		else if (!strncmp(p, "HALLSENSOR=", 11)) hall = p + 11;
	}
	if (strstr(path, "/yoshibutton")) {
		if (usb_pid) return;
		if (!strcmp(act, "online")) state == ACTIVE ? to_saver(2) : to_active(1);
		else if (!strcmp(act, "offline")) { to_active(1); ask("powermenu"); }
	} else if (*hall) {
		if (!strcmp(hall, "closed")) to_saver(4);
		else if (!usb_pid) to_active(6);
	} else if (strstr(path, "/aplite_charger") || strstr(path, "/fsl-usb2-udc")) {
		cable_ms = now_ms();                                             /* whatever it was, it has just moved */
		if (!strcmp(act, "add") || !strcmp(act, "remove")) chg_at = now_ms() + 700;
		else if (!strcmp(act, "online") && strstr(path, "/fsl-usb2-udc")) usb_host();
	}
}

/* ---- properties ------------------------------------------------------- */
static const char *get(const char *s, const char *p)
{
	static char b[32]; int v;
	if (is(s, PD)) {
		if (is(p, "state")) return names[state];
		if (is(p, "flIntensity")) v = (fl_raw_saved >= 0 ? fl_raw_saved : rd(FL, 1)) ? fl_level : 0;
		else if (is(p, "flMaxIntensity")) v = 24;
		else if (is(p, "battLevel")) { v = rd(BATT, -1); if (v < 0) return NULL; if (v > 100) v = 100; }
		else if (is(p, "isCharging")) v = rd(CHG "charging", rd(UDC "charging", 0)) > 0;
		else if (is(p, "preventScreenSaver")) v = no_saver;
		else return NULL;
	} else if (is(s, "com.lab126.wifid")) {
		if (is(p, "scanState")) return wifi_pid || qn ? "scanning" : "idle";
		if (is(p, "enable")) v = access(full("/sys/class/net/wlan0"), F_OK) == 0;
		else return NULL;
	} else if (is(s, "com.lab126.cmd") && is(p, "wirelessEnable")) v = access(full("/sys/class/net/wlan0"), F_OK) == 0;
	else if (is(s, "com.lab126.blanket") && is(p, "load")) return "screensaver";     /* and never ad_screensaver */
	else if (is(s, "kos") && is(p, "request")) { strcpy(b, request); request[0] = 0; return b; }
	else if (is(s, "kos") && is(p, "connected")) v = connected;
	else return NULL;
	snprintf(b, sizeof b, "%d", v);
	return b;
}
static int set(const char *s, const char *p, const char *val)
{
	int v = atoi(val);
	if (is(s, PD)) {
		if (is(p, "flIntensity")) {
			fl_level = v < 0 ? 0 : v > 24 ? 24 : v;
			if (state == ACTIVE) wri(FL, curve[fl_level]); else fl_raw_saved = curve[fl_level];
			fl_save_at = now_ms() + 3000;
		}
		else if (is(p, "powerButton")) state == ACTIVE ? to_saver(2) : to_active(1);
		else if (is(p, "rtcWakeup")) rtc_at = v > 0 ? time(NULL) + v : 0;
		else if (is(p, "preventScreenSaver")) no_saver = v != 0;
		else if (!is(p, "touchScreenSaverTimeout")) return -1;           /* no timer of our own: KOReader's auto sleep decides */
		return 0;
	}
	if (is(s, "com.lab126.wifid")) {
		if (is(p, "enable")) return wifi_job(v ? "up" : "down", "");
		if (is(p, "scan")) return wifi_job("scan", "");
		if (is(p, "disconnect")) return wifi_job("disconnect", "");
		return -1;
	}
	if (is(s, "com.lab126.cmd")) {
		if (is(p, "wirelessEnable")) return 0;                           /* always sent together with wifid enable */
		if (is(p, "ensureConnection") && !strncmp(val, "wifi:", 5)) {
			char hex[160] = ""; int n = 0;
			for (const char *c = val + 5; *c && n < 64; c++) n += sprintf(hex + n, "%02x", (unsigned char)*c);
			return wifi_job("connect", hex);
		}
		return -1;
	}
	if (is(s, "kos") && is(p, "request")) { ask(val); return 0; }
	if (is(s, "com.lab126.blanket") || is(s, "com.lab126.pillow") || is(s, "com.lab126.appmgrd") || is(s, "com.lab126.wan"))
		return 0;                                                        /* parts of Amazon's screen that do not exist here */
	return -1;
}
static void request_line(struct client *c, char *line)
{
	char out[96], *sv = NULL, *w = strtok_r(line, " ", &sv), *s = strtok_r(NULL, " ", &sv), *p = strtok_r(NULL, " ", &sv);
	if (w && is(w, "uevent") && *root && s && p) {
		char m[256]; int n = snprintf(m, sizeof m, "ACTION=%s%cDEVPATH=%s%c%s", s, 0, p, 0, sv ? sv : "");
		uevent(m, n + 1); strcpy(out, "ok\n");
	} else if (!w || !s || !p) strcpy(out, "err bad request\n");
	else if (is(w, "get")) {
		const char *v = get(s, p);
		snprintf(out, sizeof out, v ? "ok %s\n" : "err no such property\n", v);
	} else if (is(w, "set")) strcpy(out, set(s, p, sv ? sv : "") ? "err cannot set\n" : "ok\n");
	else if (is(w, "wait")) {
		snprintf(c->svc, sizeof c->svc, "%s", s); snprintf(c->ev, sizeof c->ev, "%s", p);
		return;
	} else strcpy(out, "err bad request\n");
	send(c->fd, out, strlen(out), MSG_NOSIGNAL | MSG_DONTWAIT);
}

static int chld[2];
static volatile sig_atomic_t quit;
static void on_sig(int s) { int e = errno; if (s != SIGCHLD) quit = 1; if (write(chld[1], "", 1) < 0) {} errno = e; }

static int daemon_main(void)
{
	struct sockaddr_un a = { .sun_family = AF_UNIX };
	struct sockaddr_nl nl = { .nl_family = AF_NETLINK, .nl_groups = 1 };
	struct sigaction sa = { .sa_handler = on_sig, .sa_flags = SA_RESTART };
	int ls, i, big = 256 * 1024; char *e;

	if ((e = getenv("KOS_SLEEP_DELAY"))) t_sleep = atoi(e);
	if ((e = getenv("KOS_READY_DELAY"))) t_ready = atoi(e);
	if ((e = getenv("KOS_RETRY_DELAY"))) t_retry = atoi(e);
	if ((e = getenv("KOS_WIFI_WAIT"))) t_wifi = atoi(e);
	if ((e = getenv("KOS_CALM"))) t_calm = atoi(e);
	if ((e = getenv("KOS_NET_ALONE"))) t_net = atoi(e);
	if ((e = getenv("KOS_BATT_EVERY"))) t_batt = atoi(e);
	for (i = 0; i < MAXC; i++) cl[i].fd = -1;
	if (pipe2(chld, O_CLOEXEC | O_NONBLOCK)) return 1;
	sigaction(SIGCHLD, &sa, NULL); sigaction(SIGTERM, &sa, NULL); sigaction(SIGINT, &sa, NULL);
	signal(SIGPIPE, SIG_IGN); signal(SIGHUP, SIG_IGN);

	events = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_KOBJECT_UEVENT);
	if (events >= 0) {
		setsockopt(events, SOL_SOCKET, SO_RCVBUF, &big, sizeof big);
		if (bind(events, (struct sockaddr *)&nl, sizeof nl)) { say("kernel events: %s", strerror(errno)); close(events); events = -1; }
	} else say("kernel events: %s", strerror(errno));

	fl_load();
	charger(1);
	batt_at = now_ms() + t_batt * 1000L;

	snprintf(a.sun_path, sizeof a.sun_path, "%s", full(SOCK));
	unlink(a.sun_path);
	ls = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
	umask(0077);
	if (ls < 0 || bind(ls, (struct sockaddr *)&a, sizeof a) || listen(ls, 16)) { say("%s: %s", a.sun_path, strerror(errno)); return 1; }
	umask(0022);
	say("ready");
	run(full("/usr/sbin/kos-usb"), "gadget", NULL);
	wifi_job("resume", "");                                /* if an earlier kosd died with the radio put to sleep */

	while (!quit) {
		struct pollfd pf[3 + MAXC]; int map[MAXC], n = 0, k = 0; long t = now_ms(), next = t + 60000;
		long *timers[] = { &due, &chg_at, &batt_at, &fl_save_at, &ask_at };
		pf[n++] = (struct pollfd){ ls, POLLIN, 0 };
		pf[n++] = (struct pollfd){ chld[0], POLLIN, 0 };
		pf[n++] = (struct pollfd){ events, POLLIN, 0 };
		for (i = 0; i < MAXC; i++) if (cl[i].fd >= 0) { map[k++] = i; pf[n++] = (struct pollfd){ cl[i].fd, POLLIN, 0 }; }
		for (i = 0; i < 5; i++) if (*timers[i] && *timers[i] < next) next = *timers[i];
		if (poll(pf, n, next > t ? next - t : 0) < 0) for (i = 0; i < n; i++) pf[i].revents = 0;

		if (pf[1].revents) {
			char b[64]; pid_t p; int st;
			while (read(chld[0], b, sizeof b) > 0) {}
			while ((p = waitpid(-1, &st, WNOHANG)) > 0) {
				if (p == wifi_pid) { wifi_pid = 0; if (st) say("wifi job failed (%d)", WEXITSTATUS(st)); wifi_next(); }
				if (p == usb_pid) { usb_pid = 0; say("usb drive mode over (%d)", WEXITSTATUS(st)); chg_at = now_ms() + 100; }
			}
		}
		if (pf[2].revents) kernel_events();
		for (i = 0; i < k; i++) {
			struct client *c = &cl[map[i]]; int r; char *nlp;
			if (!pf[3 + i].revents || c->fd < 0) continue;
			r = recv(c->fd, c->buf + c->len, sizeof c->buf - 1 - c->len, MSG_DONTWAIT);
			if (r < 0 && (errno == EAGAIN || errno == EINTR)) continue;
			if (r <= 0) { close(c->fd); c->fd = -1; continue; }
			c->len += r; c->buf[c->len] = 0;
			while ((nlp = strchr(c->buf, '\n'))) {
				*nlp++ = 0;
				request_line(c, c->buf);
				c->len -= nlp - c->buf; memmove(c->buf, nlp, c->len + 1);
			}
			if (c->len >= (int)sizeof c->buf - 1) { close(c->fd); c->fd = -1; }
		}
		if (pf[0].revents) {
			int fd = accept(ls, NULL, NULL);               /* this C library has no accept4 */
			if (fd >= 0) fcntl(fd, F_SETFD, FD_CLOEXEC);
			for (i = 0; fd >= 0 && i < MAXC; i++) if (cl[i].fd < 0) {
				memset(&cl[i], 0, sizeof cl[i]); cl[i].fd = fd; fd = -1;
			}
			if (fd >= 0) close(fd);
		}
		t = now_ms();
		if (chg_at && t >= chg_at) { chg_at = 0; charger(0); }
		if (fl_save_at && t >= fl_save_at) fl_store();
		if (batt_at && t >= batt_at) battery();
		if (ask_at && t >= ask_at) unanswered();
		if (due && t >= due) power_due();
	}
	fl_store();
	unlink(a.sun_path);
	return 0;
}

/* ---- command line clients --------------------------------------------- */
static int client(int forever)
{
	struct sockaddr_un a = { .sun_family = AF_UNIX };
	snprintf(a.sun_path, sizeof a.sun_path, "%s", full(SOCK));
	for (int i = 0; i < 20 || forever; i++) {   /* the service may still be starting */
		int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
		if (fd >= 0 && connect(fd, (struct sockaddr *)&a, sizeof a) == 0) return fd;
		if (fd >= 0) close(fd);
		usleep(250000);
	}
	fprintf(stderr, "kosd is not running\n");
	exit(1);
}
static int cli(const char *me, int argc, char **argv)
{
	int o, multi = 0, quiet = 0, secs = 0, fd; char b[2048]; FILE *f;
	while ((o = getopt(argc, argv, "+aeiqsmtr:x:")) != -1) {
		if (o == 'm') multi = 1;
		else if (o == 'q') quiet = 1;
		else if (o == 's' && !strcmp(me, "lipc-wait-event") && optind < argc) secs = atoi(argv[optind++]);
	}
	argc -= optind; argv += optind;
	int setp = !strcmp(me, "lipc-set-prop"), waitp = !strcmp(me, "lipc-wait-event");
	if (argc < (setp ? 3 : 2)) { fprintf(stderr, "usage: %s SERVICE PROPERTY%s\n", me, setp ? " VALUE" : ""); return 2; }
	fd = client(0);
	snprintf(b, sizeof b, "%s %s %s%s%s", waitp ? "wait" : setp ? "set" : "get", argv[0], argv[1], setp ? " " : "", setp ? argv[2] : "");
	for (char *c = b; *c; c++) if (*c == '\n') *c = ' ';
	dprintf(fd, "%s\n", b);
	if (waitp) {
		if (secs > 0) alarm(secs);
		setvbuf(stdout, NULL, _IOLBF, 0);
		for (;;) {
			char line[256];
			f = fdopen(fd, "r");
			while (fgets(line, sizeof line, f)) { fputs(line, stdout); if (!multi) return 0; }
			if (!multi) return 1;
			fclose(f);                 /* kosd was restarted: KOReader must not lose the buttons over it */
			usleep(250000);
			fd = client(1);
			dprintf(fd, "%s\n", b);
		}
	}
	f = fdopen(fd, "r");
	if (!fgets(b, sizeof b, f)) return 1;
	b[strcspn(b, "\n")] = 0;
	if (strncmp(b, "ok", 2)) { if (!quiet) fprintf(stderr, "%s: %s %s: %s\n", me, argv[0], argv[1], b); return 1; }
	if (!setp) puts(b[2] ? b + 3 : "");
	return 0;
}

int main(int argc, char **argv)
{
	const char *me = strrchr(argv[0], '/'), *r = getenv("KOS_ROOT");
	me = me ? me + 1 : argv[0];
	if (r) root = r;
	if (!strncmp(me, "lipc-", 5)) return cli(me, argc, argv);
	if (argc == 4 && *root && !strcmp(argv[1], "uevent")) {      /* simulation only: kosd uevent ACTION "DEVPATH [KEY=VALUE]" */
		char b[256]; int fd = client(0);
		dprintf(fd, "uevent %s %s\n", argv[2], argv[3]);
		return read(fd, b, sizeof b) > 0 ? 0 : 1;
	}
	return daemon_main();
}
