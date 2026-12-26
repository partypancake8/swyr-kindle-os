/* A pretend wifi chip for the test kernel (tests/build-test-kernel.sh), interface join0. It answers
 * wpa_supplicant the way the Kindle's ar6003 driver does (os/linux/wireless_ext.c, and the events of
 * install/STAGE-A-RUN3.txt):
 *   it refuses IW_AUTH_MFP on every join
 *   a new network name ends what is under way, and that end is reported as a disconnection while the
 *   new join is already running
 *   the same name again while a join is under way starts that join over (taken to be reported too: the
 *   record shows a second disconnection, what the chip's own program does there is not known)
 * There is an open network, "swyr-test", and one with a password (WPA2), "swyr-lock", password
 * "swyr password 1": the four messages of the handshake are answered as an access point does, so a
 * wrong password is found out. Parameters: delay, how long it takes to answer, in ms; refuse, how many
 * joins it turns down; heard, how many networks a scan returns; mute, the chip has died without a word:
 * no join and no scan is answered any more; drop, write to it and the connection is lost; scan, how
 * long a scan takes, in ms; lost, the end of how many scans gets lost on the way to the driver.
 * Requests for a scan are counted as the real driver does (ar6000_ioctl_siwscan): while one runs the 2nd
 * to 4th are swallowed, the 5th goes to the chip. What the chip does with it is not known, so anew: 1, it
 * drops the scan under way and begins again; 0, it goes on with the one it has.
 * To read: keyed, handshakes that ended well; badkey, those with a wrong password.
 * The same file is built as ar6003.ko too: loaded by kos-wifi with the driver's own options it is wlan0.
 * For testing only. */
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/netdevice.h>
#include <linux/etherdevice.h>
#include <linux/wireless.h>
#include <linux/if_arp.h>
#include <linux/timer.h>
#include <linux/delay.h>
#include <linux/crypto.h>
#include <linux/scatterlist.h>
#include <linux/random.h>
#include <linux/workqueue.h>
#include <net/iw_handler.h>

static int delay = 120, refuse, heard = 2, mute, keyed, badkey, scan = 1300, anew = 1, lost;
module_param(delay, int, 0644);
module_param(refuse, int, 0644);
module_param(heard, int, 0644);
module_param(mute, int, 0644);
module_param(scan, int, 0644);
module_param(anew, int, 0644);
module_param(lost, int, 0644);
module_param(keyed, int, 0444);
module_param(badkey, int, 0444);
static char *board_data_file;			/* what kos-wifi gives the real driver */
static int bmienable, wlaninitmode, enable_diversity;
module_param(board_data_file, charp, 0444);
module_param(bmienable, int, 0444);
module_param(wlaninitmode, int, 0444);
module_param(enable_diversity, int, 0444);

static struct net_device *dev;
static const struct place { const char *name; u8 ap[ETH_ALEN]; int locked; } nets[2] = {
	{ "swyr-test", { 2, 0, 0, 0, 0, 1 }, 0 }, { "swyr-lock", { 2, 0, 0, 0, 0, 3 }, 1 },
};
static const struct place *at = nets;		/* the network joined last */
static char name[IW_ESSID_MAX_SIZE + 1];
static int len, pending, connected;
static int scan_triggered;			/* the real driver's counter, under its name */
static void answer(unsigned long), dropped(unsigned long), scanned(unsigned long);
static void talk(struct work_struct *);
static DECLARE_WORK(work, talk);
static DEFINE_TIMER(t_answer, answer, 0, 0);
static DEFINE_TIMER(t_dropped, dropped, 0, 0);
static DEFINE_TIMER(t_scanned, scanned, 0, 0);

static void tell(int up)
{
	union iwreq_data w;
	memset(&w, 0, sizeof w);
	w.ap_addr.sa_family = ARPHRD_ETHER;
	if (up) memcpy(w.ap_addr.sa_data, at->ap, ETH_ALEN);
	wireless_send_event(dev, SIOCGIWAP, &w, NULL);
}
static void dropped(unsigned long x) { tell(0); }
static void answer(unsigned long x)
{
	int i;
	if (mute) return;
	for (i = 0; i < 2; i++) if (len == strlen(nets[i].name) && !memcmp(name, nets[i].name, len)) break;
	if (i == 2) return;						/* nobody has that name */
	pending = 0;
	if (refuse > 0) { refuse--; tell(0); return; }
	at = &nets[i];
	connected = 1; netif_carrier_on(dev); tell(1);
	if (at->locked) schedule_work(&work);
}
static void lose(void) { if (connected) { connected = 0; netif_carrier_off(dev); tell(0); } }
static int drop(const char *v, struct kernel_param *p) { lose(); return 0; }
module_param_call(drop, drop, NULL, NULL, 0200);

/* The access point's half of the WPA2 handshake (802.11i, 8.5.3). Frame: 4 bytes of EAPOL, then
 * type 1, info 2, key length 2, replay 8, nonce 32, iv 16, rsc 8, id 8, mic 16, data length 2, data. */
enum { INFO = 5, REPLAY = 9, NONCE = 17, MIC = 81, DATA = 97, HEAD = 99 };
static const u8 pmk[32] = {			/* of "swyr password 1" and the name */
	0xe7, 0x37, 0x6a, 0x44, 0xb7, 0x7f, 0x24, 0xbd, 0xbd, 0x85, 0x40, 0x41, 0xdd, 0xf0, 0xdf, 0x06,
	0xfe, 0x21, 0x01, 0xd2, 0x20, 0x5c, 0x2b, 0x87, 0xc8, 0xa2, 0x93, 0x94, 0x05, 0x51, 0xc9, 0x8a
};
static const u8 rsn[22] = { 0x30, 20, 1, 0, 0, 0x0f, 0xac, 4, 1, 0, 0, 0x0f, 0xac, 4, 1, 0, 0, 0x0f, 0xac, 2, 0, 0 };
static struct crypto_hash *sha;
static struct crypto_cipher *aes;
static struct sk_buff_head came;
static u8 anonce[32], ptk[60], replay, calc[256];
static int begun;

static void hmac(const u8 *key, int kl, const u8 *d, int n, u8 *out)
{
	struct hash_desc h = { .tfm = sha };
	struct scatterlist sg;
	crypto_hash_setkey(sha, key, kl);
	sg_init_one(&sg, d, n);
	crypto_hash_digest(&h, &sg, n, out);
}
static void derive(const u8 *snonce)
{
	const u8 *a = at->ap, *s = dev->dev_addr; int c, i;
	u8 *p = calc;
	memcpy(p, "Pairwise key expansion", 23); p += 23;	/* with its zero */
	i = memcmp(a, s, 6) < 0; memcpy(p, i ? a : s, 6); memcpy(p + 6, i ? s : a, 6); p += 12;
	i = memcmp(anonce, snonce, 32) < 0; memcpy(p, i ? anonce : snonce, 32); memcpy(p + 32, i ? snonce : anonce, 32); p += 64;
	for (c = 0; c < 3; c++) { *p = c; hmac(pmk, 32, calc, 100, ptk + 20 * c); }
}
static void sign(const u8 *f, int n, u8 *out)	/* f: a frame from its EAPOL head on */
{
	u8 d[20];
	n = min(n, (int)sizeof calc);
	memcpy(calc, f, n); memset(calc + MIC, 0, 16);
	hmac(ptk, 16, calc, n, d); memcpy(out, d, 16);
}
static void send(int info, const u8 *data, int n)
{
	struct sk_buff *skb = dev_alloc_skb(ETH_HLEN + HEAD + n + 2);
	u8 *f;
	if (!skb) return;
	skb_reserve(skb, 2);
	f = skb_put(skb, ETH_HLEN + HEAD + n); memset(f, 0, ETH_HLEN + HEAD);
	memcpy(f, dev->dev_addr, 6); memcpy(f + 6, at->ap, 6); f[12] = 0x88; f[13] = 0x8e; f += ETH_HLEN;
	f[0] = 2; f[1] = 3; f[3] = HEAD - 4 + n; f[4] = 2; f[INFO] = info >> 8; f[INFO + 1] = info; f[8] = 16;
	f[REPLAY + 7] = ++replay; memcpy(f + NONCE, anonce, 32); f[DATA + 1] = n;
	if (n) memcpy(f + HEAD, data, n);
	if (info & 0x100) sign(f, HEAD + n, f + MIC);
	skb->dev = dev; skb->protocol = eth_type_trans(skb, dev);
	netif_rx_ni(skb);
}
static void third(void)				/* install the keys; the group's key packed as RFC 3394 says */
{
	u8 r[56], b[16]; int i, j, n = 6, t = 0;
	memset(r, 0xa6, 8); memcpy(r + 8, rsn, 22);
	memcpy(r + 30, "\xdd\x16\x00\x0f\xac\x01\x01\x00swyr group key 16", 24);
	r[54] = 0xdd; r[55] = 0;
	crypto_cipher_setkey(aes, ptk + 16, 16);
	for (j = 0; j < 6; j++) for (i = 1; i <= n; i++) {
		memcpy(b, r, 8); memcpy(b + 8, r + 8 * i, 8);
		crypto_cipher_encrypt_one(aes, b, b);
		b[7] ^= ++t;
		memcpy(r, b, 8); memcpy(r + 8 * i, b + 8, 8);
	}
	send(0x13ca, r, 56);
}
static void talk(struct work_struct *w)
{
	struct sk_buff *skb;
	if (connected && at->locked && !begun) {
		begun = 1; msleep(50);
		get_random_bytes(anonce, 32); replay = 0; send(0x008a, NULL, 0);
	}
	while ((skb = skb_dequeue(&came))) {
		u8 *f = skb->data + ETH_HLEN, mic[16];
		int n = skb->len - ETH_HLEN, info = n >= HEAD ? f[INFO] << 8 | f[INFO + 1] : 0;
		if (n >= HEAD) n = min(n, HEAD + f[DATA + 1]);
		if (!mute && connected && at->locked && n >= HEAD && f[1] == 3 && (info & 0x100)) {
			if (!(info & 0x200)) derive(f + NONCE);
			sign(f, n, mic);
			if (memcmp(mic, f + MIC, 16)) { badkey++; msleep(500); lose(); }	/* it says goodbye then */
			else if (!(info & 0x200)) third();
			else keyed++;
		}
		kfree_skb(skb);
	}
}
static void scanned(unsigned long x)
{
	union iwreq_data w;
	if (mute || !scan_triggered) return;
	if (lost > 0) { lost--; return; }		/* the counter stays where it is */
	scan_triggered = 0;
	memset(&w, 0, sizeof w);
	wireless_send_event(dev, SIOCGIWSCAN, &w, NULL);
}

#define H(f) static int f(struct net_device *d, struct iw_request_info *info, union iwreq_data *w, char *extra)
H(fine) { return 0; }
H(giwname) { strcpy(w->name, "IEEE 802.11bgn"); return 0; }
H(giwmode) { w->mode = IW_MODE_INFRA; return 0; }
H(siwauth) { return (w->param.flags & IW_AUTH_INDEX) == IW_AUTH_MFP ? -1 : 0; }
H(giwap)
{
	w->ap_addr.sa_family = ARPHRD_ETHER;
	if (connected) memcpy(w->ap_addr.sa_data, at->ap, ETH_ALEN); else memset(w->ap_addr.sa_data, 0, ETH_ALEN);
	return 0;
}
H(giwrange)
{
	struct iw_range *r = (struct iw_range *)extra;
	memset(r, 0, sizeof *r);
	w->data.length = sizeof *r;
	r->we_version_compiled = WIRELESS_EXT; r->we_version_source = 18;
	r->enc_capa = IW_ENC_CAPA_WPA | IW_ENC_CAPA_WPA2 | IW_ENC_CAPA_CIPHER_TKIP | IW_ENC_CAPA_CIPHER_CCMP;
	r->scan_capa = IW_SCAN_CAPA_ESSID;
	return 0;
}
H(siwessid)
{
	int n = w->essid.flags ? w->essid.length : 0;
	if (n > IW_ESSID_MAX_SIZE) return -EINVAL;
	del_timer(&t_answer);
	if (pending || connected) mod_timer(&t_dropped, jiffies + 1);
	connected = 0; begun = 0; netif_carrier_off(dev);
	len = n; memcpy(name, extra, n);
	pending = n > 0;
	if (pending) mod_timer(&t_answer, jiffies + msecs_to_jiffies(delay));
	return 0;
}
H(giwessid) { w->essid.flags = len > 0; w->essid.length = len; memcpy(extra, name, len); return 0; }
H(siwscan)
{
	if (scan_triggered > 0 && ++scan_triggered < 5) return 0;
	if (!mute && (anew || !timer_pending(&t_scanned))) mod_timer(&t_scanned, jiffies + msecs_to_jiffies(scan));
	scan_triggered = 1;
	return 0;
}
H(giwscan)
{
	char *p = extra, *end = extra + w->data.length;
	struct iw_event e;
	int i;
	for (i = 0; i < heard && i < 2; i++) {
	memset(&e, 0, sizeof e); e.cmd = SIOCGIWAP;
	e.u.ap_addr.sa_family = ARPHRD_ETHER; memcpy(e.u.ap_addr.sa_data, nets[i].ap, ETH_ALEN);
	p = iwe_stream_add_event(info, p, end, &e, IW_EV_ADDR_LEN);
	memset(&e, 0, sizeof e); e.cmd = SIOCGIWESSID; e.u.data.flags = 1; e.u.data.length = strlen(nets[i].name);
	p = iwe_stream_add_point(info, p, end, &e, (char *)nets[i].name);
	memset(&e, 0, sizeof e); e.cmd = SIOCGIWMODE; e.u.mode = IW_MODE_INFRA;
	p = iwe_stream_add_event(info, p, end, &e, IW_EV_UINT_LEN);
	memset(&e, 0, sizeof e); e.cmd = SIOCGIWFREQ; e.u.freq.m = 2412; e.u.freq.e = 6;
	p = iwe_stream_add_event(info, p, end, &e, IW_EV_FREQ_LEN);
	memset(&e, 0, sizeof e); e.cmd = IWEVQUAL; e.u.qual.level = 256 - 79; e.u.qual.updated = IW_QUAL_ALL_UPDATED | IW_QUAL_DBM;
	p = iwe_stream_add_event(info, p, end, &e, IW_EV_QUAL_LEN);
	memset(&e, 0, sizeof e); e.cmd = SIOCGIWENCODE; e.u.data.flags = nets[i].locked ? IW_ENCODE_ENABLED | IW_ENCODE_NOKEY : IW_ENCODE_DISABLED;
	p = iwe_stream_add_point(info, p, end, &e, (char *)rsn);
	if (nets[i].locked) {
		memset(&e, 0, sizeof e); e.cmd = IWEVGENIE; e.u.data.length = sizeof rsn;
		p = iwe_stream_add_point(info, p, end, &e, (char *)rsn);
	}
	}
	w->data.length = p - extra; w->data.flags = 0;
	return 0;
}
#define F(cmd, f) [cmd - SIOCSIWCOMMIT] = f
static const iw_handler handlers[] = {
	F(SIOCGIWNAME, giwname), F(SIOCSIWFREQ, fine), F(SIOCSIWMODE, fine), F(SIOCGIWMODE, giwmode),
	F(SIOCGIWRANGE, giwrange), F(SIOCSIWAP, fine), F(SIOCGIWAP, giwap), F(SIOCSIWSCAN, siwscan),
	F(SIOCGIWSCAN, giwscan), F(SIOCSIWESSID, siwessid), F(SIOCGIWESSID, giwessid), F(SIOCSIWENCODE, fine),
	F(SIOCSIWGENIE, fine), F(SIOCSIWAUTH, siwauth), F(SIOCSIWENCODEEXT, fine), F(SIOCSIWPMKSA, fine),
};
static const struct iw_handler_def wext = { .num_standard = ARRAY_SIZE(handlers), .standard = handlers };

static int up(struct net_device *d) { netif_start_queue(d); return 0; }
static int down(struct net_device *d) { netif_stop_queue(d); return 0; }
static int xmit(struct sk_buff *skb, struct net_device *d)
{
	if (skb->protocol == htons(ETH_P_PAE) && !skb_linearize(skb)) { skb_queue_tail(&came, skb); schedule_work(&work); }
	else dev_kfree_skb(skb);
	return 0;
}
static const struct net_device_ops ops = { .ndo_open = up, .ndo_stop = down, .ndo_start_xmit = xmit };

static int __init in(void)
{
	int r;
	dev = alloc_etherdev(0);
	if (!dev) return -ENOMEM;
	sha = crypto_alloc_hash("hmac(sha1)", 0, CRYPTO_ALG_ASYNC); aes = crypto_alloc_cipher("aes", 0, CRYPTO_ALG_ASYNC);
	if (IS_ERR(sha) || IS_ERR(aes)) { printk(KERN_ERR "koswifi: no sha1 or aes\n"); return -ENOENT; }
	skb_queue_head_init(&came);
	strcpy(dev->name, board_data_file ? "wlan0" : "join0"); dev->netdev_ops = &ops; dev->wireless_handlers = &wext;
	memcpy(dev->dev_addr, nets[0].ap, ETH_ALEN); dev->dev_addr[5] = 2;
	netif_carrier_off(dev);
	r = register_netdev(dev);
	if (r) free_netdev(dev);
	return r;
}
static void __exit out(void)
{
	del_timer_sync(&t_answer); del_timer_sync(&t_dropped); del_timer_sync(&t_scanned);
	if (mute) printk(KERN_ERR "koswifi: unloaded although the chip is dead, the Kindle would have restarted here\n");
	unregister_netdev(dev);
	cancel_work_sync(&work); skb_queue_purge(&came);
	if (board_data_file) msleep(3000);	/* the real one takes its time too */
	free_netdev(dev); crypto_free_hash(sha); crypto_free_cipher(aes);
}
module_init(in); module_exit(out); MODULE_LICENSE("GPL");
