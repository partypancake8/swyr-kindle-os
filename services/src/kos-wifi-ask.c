/*
 * kos-wifi-ask [INTERFACE [SECONDS]]: does the wifi chip still answer?
 *
 * Asks the chip for a scan and waits for its word that the scan is done. That word comes from the chip
 * itself, so it is the proof that it lives. The driver's other answers (address, list of networks) come
 * from its own memory and stay the same when the chip has died. Used by kos-wifi, which unloads the
 * driver only after this: unloading a dead chip restarts the Kindle.
 *
 * Prints how many networks the scan found and ends with 0. No answer in time: ends with 1.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include <linux/types.h>
#include <linux/if.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/wireless.h>

static const char *ifname = "wlan0";
static int s;

static long now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}
static int call(int what, void *buf, int len)
{
	struct iwreq r;
	memset(&r, 0, sizeof r);
	strncpy(r.ifr_name, ifname, IFNAMSIZ - 1);
	r.u.data.pointer = buf; r.u.data.length = len;
	return ioctl(s, what, &r) ? -errno : r.u.data.length;
}
static int connected(void)	/* the driver names an access point only while it is */
{
	static const char none[6]; struct iwreq r;
	memset(&r, 0, sizeof r);
	strncpy(r.ifr_name, ifname, IFNAMSIZ - 1);
	return !ioctl(s, SIOCGIWAP, &r) && memcmp(r.u.ap_addr.sa_data, none, sizeof none);
}
/* Goes through a list of wireless events: how many of this kind? */
static int count(const char *p, int len, int kind)
{
	int n = 0; struct { __u16 len, cmd; } e;
	while (len >= (int)sizeof e) {
		memcpy(&e, p, sizeof e);
		if (e.len < sizeof e || e.len > len) break;
		n += e.cmd == kind;
		p += e.len; len -= e.len;
	}
	return n;
}
static int scan_done(int nl, int ifindex)	/* is that word among the kernel's messages? */
{
	static char b[16384]; int n, found = 0;
	while ((n = recv(nl, b, sizeof b, MSG_DONTWAIT)) > 0) {
		struct nlmsghdr *h = (struct nlmsghdr *)b; unsigned left = n;
		for (; NLMSG_OK(h, left); h = NLMSG_NEXT(h, left)) {
			struct ifinfomsg *i = NLMSG_DATA(h); struct rtattr *a = IFLA_RTA(i); int al = IFLA_PAYLOAD(h);
			if (h->nlmsg_type != RTM_NEWLINK || i->ifi_index != ifindex) continue;
			for (; RTA_OK(a, al); a = RTA_NEXT(a, al))
				if (a->rta_type == IFLA_WIRELESS) found += count(RTA_DATA(a), RTA_PAYLOAD(a), SIOCGIWSCAN);
		}
	}
	return found;
}
int main(int argc, char **argv)
{
	struct sockaddr_nl a = { .nl_family = AF_NETLINK, .nl_groups = RTMGRP_LINK };
	static const int gap[2][4] = { { 1, 1, 7, 9 }, { 1, 1, 1, 15 } };	/* seconds after a request, [connected] */
	struct ifreq f; int nl, len, r, i, asked = 0, on; char *buf; long end, ask = 0, t;

	if (argc > 1) ifname = argv[1];
	end = now_ms() + (argc > 2 ? atoi(argv[2]) : 20) * 1000L;
	s = socket(AF_INET, SOCK_DGRAM, 0);
	nl = socket(AF_NETLINK, SOCK_RAW, NETLINK_ROUTE);
	memset(&f, 0, sizeof f); strncpy(f.ifr_name, ifname, IFNAMSIZ - 1);
	if (s < 0 || nl < 0 || bind(nl, (struct sockaddr *)&a, sizeof a) || ioctl(s, SIOCGIFINDEX, &f)) { perror(ifname); return 1; }
	/* The driver counts (ar6000_ioctl_siwscan): while a scan runs it swallows the 2nd to 4th request, but the
	 * 5th goes to the chip as a new scan. Asked every second, a long scan might be begun anew again and again
	 * and never end. But when the end of an earlier scan was lost the count stands still at 1 or more, and it
	 * takes up to four requests to get a scan at all. So: connected, when wpa_supplicant does not scan, four
	 * requests close together, all of them swallowed but the first if that one began a scan. Not connected, a
	 * scan of wpa_supplicant's may be running already: three, and the fourth when that one is over. The fifth
	 * after 18 s in both cases. A request that the driver turned down did not count, it is repeated after 1 s. */
	on = connected();
	for (;;) {
		if ((t = now_ms()) >= end) return 1;
		if (t >= ask) {
			if ((r = call(SIOCSIWSCAN, NULL, 0)) == -EOPNOTSUPP || r == -ENODEV) { fprintf(stderr, "%s: no scan: %s\n", ifname, strerror(-r)); return 1; }
			ask = r < 0 ? t + 1000 : asked < 4 ? t + gap[on][asked++] * 1000L : end;
		}
		struct pollfd p = { nl, POLLIN, 0 };
		if (poll(&p, 1, (ask < end ? ask : end) - t) > 0 && scan_done(nl, f.ifr_ifindex)) break;
	}
	for (i = 0, r = -E2BIG, len = 8192, buf = NULL; i < 20; i++) {
		if (r == -E2BIG && len < 65536) { len *= 2; if (len > 65535) len = 65535; buf = realloc(buf, len); }
		if (!buf) return 1;
		if ((r = call(SIOCGIWSCAN, buf, len)) >= 0) break;
		if (r != -E2BIG) usleep(200000);
	}
	/* a list that cannot be read counts as one network: no reason to unload anything */
	printf("%d\n", r < 0 ? 1 : count(buf, r, SIOCGIWAP));
	return 0;
}
