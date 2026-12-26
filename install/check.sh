#!/bin/bash
# Static proof that the installer is complete and keeps its safety rules.
# Written before the scripts it checks. Runs none of them and never contacts a Kindle.
#   1. every script exists and passes `sh -n`
#   2. in each install script, following the calls from mac_main in order: the model
#      and firmware guard comes first, then a backup that is compared with the
#      original, and only then the first write to the device
#   3. no script can write to the bootloader, the boot mode or the diagnostics and
#      recovery areas: the only raw disk write allowed is the main kernel slot,
#      blocks 65 to 3648 of 4096 bytes, with a length test in the same function
#   4. install-b.sh refuses without 3 recorded kexec proofs of that kernel and reads it back
#   5. the boot switch knows BOOT_STOCK, counts failed starts, and ends in exit 0
#   6. LAYOUT.txt lists every partition with node, start, size, role and a source
#   7. pass 2: the boot switch counts before it does anything else, wifi is carried over,
#      the messages say what the code does, trust only after confirmed starts
#   8. the kernel proof, the book removal, stage C and stage D
#  11. every start of Amazon's system is kept awake: the boot switch, the cron line and the job
#      really run here, in a folder that stands for the Kindle, with pretend system programs
#  12. install-a.sh takes only the image that is in MANIFEST.txt and in the review
#  13. to 17. the five items of pass 4: the checksum beside the image and the clock, the kernel of KERNEL_RIGHT,
#      whether that could write over Amazon's partition 1, the two halves of the kernel proof on a pretend
#      Kindle, the books on a small books drive
#  19. the findings of REVIEW-BOOKS1: the kernel slot is asked wherever the checksum could come back,
#      the boot switch's early exits, stage C's mark, what the book removal must not touch and when it runs
#  21. what runs on the Kindle under Amazon's system, tried with Amazon's own shell and programs, each guard with the thing it must refuse (check-amazon.sh,
#      one container, waits while three others run)
#  27. REVIEW-PROOF6 (S1 to S9), a Kindle with no saved network in reach (--cable-only), and the sweep against Amazon's own programs
#  25. no job finds the Kindle asleep half way, and none leaves sleep switched off: device/no-sleep.sh, alone and in every script
#  24. the review of the --system half: false PASS after a crash, BOOT_STOCK, the image, wifi and the other parts, the list it asks for, reasons
#  23. REVIEW-B1 and the gate (kernel/gate/GATE.txt): the whole of install-b.sh and uninstall-b.sh against a pretend Kindle whose chip, power and login fail when they are
#      told to, and which starts the kernel that the gate would take
#  22. who answers as rescue: rescue's host key is known, never learned (real ssh and sshd on this Mac's own address)
#  20. the findings of REVIEW-PROOF1: the chip before any jump, a slow rescue, the order to leave, a start on its way, wifi, a run of its own
# Exit 0 only if all of it holds.
set -u
exec python3 -I - "$(cd "$(dirname "$0")" && pwd)" <<'PY'
import os, re, subprocess, sys
D = sys.argv[1]
fail = 0
def ok(m): print('ok    ' + m)
def bad(m):
    global fail
    fail = 1
    print('FAIL  ' + m)
def test(c, good, wrong=None):
    if c: ok(good)
    else: bad(wrong or good)
    return bool(c)
def rd(n):
    try: return open(os.path.join(D, n), encoding='utf-8').read()
    except OSError: return ''

# 1. files and syntax
MAIN = ['get-root.sh', 'install-a.sh', 'install-b.sh', 'uninstall-a.sh', 'uninstall-b.sh']
MORE = ['lib.sh', 'make-persistent.sh', 'collect-facts.sh', 'device/fixup', 'device/stage.sh', 'device/restore-kernel.sh']
extra = [f for sub in ('', 'device') for f in (os.path.join(sub, x) for x in sorted(os.listdir(os.path.join(D, sub))))
         if f.endswith('.sh') and f != 'check.sh' and f not in MAIN + MORE]
SCRIPTS = MAIN + MORE + extra
for n in SCRIPTS:
    p = os.path.join(D, n)
    if not os.path.isfile(p) or not os.path.getsize(p): bad(n + ' is missing or empty'); continue
    r = subprocess.run(['sh', '-n', p], capture_output=True, text=True)
    test(r.returncode == 0, n + ' exists and passes sh -n', '%s: sh -n: %s' % (n, r.stderr.strip()))
if fail: print('CHECK FAILED'); sys.exit(1)

# code lines only: no comments, continued lines joined
def code(n):
    out, cur = [], ''
    for l in rd(n).split('\n'):
        if not cur and l.lstrip().startswith('#'): continue
        l = re.sub(r'(^|\s)#\s.*$', '', l) if '"' not in l and "'" not in l else l
        if l.endswith('\\'): cur += l[:-1] + ' '; continue
        l = cur + l; cur = ''
        if l.strip(): out.append(l)
    return out
def functions(n):
    fn, name = {None: []}, None
    for l in code(n):
        m = re.match(r'(\w+)\(\)\s*\{\s*(.*)$', l)
        if m and name is None:
            body = m.group(2)
            if body.rstrip().endswith('}'): fn[m.group(1)] = [body.rstrip()[:-1]]
            else: name = m.group(1); fn[name] = [body] if body else []
        elif l.startswith('}') and name: name = None
        else: fn[name].append(l)
    return fn
def trace(n, start):
    """the lines that run, in order, following calls (a call to the device is `dev name ...`)"""
    fn = functions(n); out = []
    def go(f, depth):
        for l in fn.get(f, []):
            s = l.strip()
            called = [m.group() for m in re.finditer(r'\w+', s) if m.group() in fn and m.group() != f and re.search(r'(?:^|[;&|({!]\s*|\b(?:dev|then|else|do|if|while|until)\s+)$', s[:m.start()])]
            out.append((f, l.strip()))
            if depth < 6:
                for c in called: go(c, depth + 1)
    go(start, 0)
    return out

VERB = re.compile(r'(?:^|[;&|({]\s*|\b(?:then|else|do)\s+)(?:/\S*/)?((?:cp|mv|rm|rmdir|ln|mkdir|chmod|chown|touch|tee|mknod|depmod|chattr)\b|tar\s+-?\w*x|sed\s+-i|mount\s+-o\s+remount|dd\b[^|;]*\bof=)')
REDIR = re.compile(r'(?<![0-9&<])>>?\s*("?[^\s;|&]+)')
HARMLESS = re.compile(r'^"?(/dev/null|/proc/sys/vm/drop_caches|\$BK|\$\{BK)')
def writes(f, l):
    """does this line change something on the device other than the backup folder?"""
    if re.search(r'(?:^|[;&|]\s*|\b(?:then|do|else)\s+)put\s', l): return True
    if not f or not f.startswith('d_'): return False
    if VERB.search(l) and '"$BK' not in l: return True
    return any(not HARMLESS.match(t) for t in REDIR.findall(l))

# 2. guard, then backup, then write
GUARD = {'serial or board number of the Wi-Fi Paperwhite 1': r'00A\*\|016\*', 'platform': r'yoshime3', 'board': r'celeste',
         'firmware': r'5\.6\.1\.1', 'kernel': r'2\.6\.31-rt11-lab126', 'processor board': r'MX50 YOSHIME'}
for n in ('install-a.sh', 'install-b.sh'):
    t = trace(n, 'mac_main')
    test(any(re.match(r'\s*mac_main\b', l) for l in functions(n)[None]), n + ' starts at mac_main')
    w = [i for i, (f, l) in enumerate(t) if writes(f, l)]
    if not test(bool(w), '%s: %d device writes found, the first is: %s' % (n, len(w), t[w[0]][1][:90] if w else ''), n + ': no device write found, the check cannot judge it'): continue
    first = w[0]
    for what, pat in GUARD.items():
        g = [i for i, (f, l) in enumerate(t) if f and f.startswith('d_guard') and re.search(pat, l) and re.search(r'\bno\b', l)]
        test(g and g[0] < first, '%s: refuses on wrong %s before any write' % (n, what), '%s: no refusal on wrong %s before the first write' % (n, what))
    test(any(re.search(r'\bexit 3\b', l) for l in functions(n).get('no', [])), n + ': a refusal stops the script')
    b = [i for i, (f, l) in enumerate(t) if re.search(r'\bcp\b.*"\$BK|>\s*"\$SAVE/', l)]
    c = [i for i, (f, l) in enumerate(t) if re.search(r'\bcmp\b.*\$(BK|SAVE)|\bsame\b.*\$(BK|SAVE)', l)]
    test(b and c and b[0] < c[0] < first, n + ': backup made and compared with the original before the first write',
         n + ': backup and comparison do not both come before the first write')

# 3. nothing reaches the bootloader, boot mode, diagnostics or recovery areas
problems = []
raw = 0
for n in [x for x in SCRIPTS if x not in ('install-d.sh', 'device/replace-diags.sh', 'check-amazon.sh')]:    # check-amazon.sh refuses to run anywhere but in its container, where the chip is a file.    # stage D exists to remove the diagnostics system, its own rules are in section 8
    for f, body in functions(n).items():
        for l in body:
            def p(m): problems.append('%s: %s: %s' % (n, m, l.strip()[:100]))
            if re.search(r'\bidme\b', l) and re.sub(r'idme --bootmode -s', '', l).count('idme'): p('idme other than the read')
            if re.search(r'mmcblk0boot|boot_config|setvar|\bfastboot\b', l) and not re.match(r'\s*(say|echo|printf)\b', l): p('bootloader access')
            if re.search(r'\b(mkfs\S*|mke2fs|tune2fs|fdisk|sfdisk|(?<!wifi-)parted|flashcp|blkdiscard)\b', l): p('partition tool')
            if re.search(r'mmcblk0p2|DIAG', l) and not re.search(r'\bdd if=', l) and not re.match(r'\s*(say|echo|printf|DIAG\w*=)', l): p('diagnostics area used for more than reading')
            for t in REDIR.findall(l):
                if re.match(r'"?/dev/(?!null|kmsg)', t) or re.match(r'"?\$\{?DISK', t): p('redirect into a device')
            if re.search(r'\b(cp|mv|tee|cat)\b[^|;]*(/dev/mmcblk|"?\$DISK)', l) and not re.search(r'\bcat /proc|\bcat /sys', l): p('copy into a device')
            for o in re.findall(r'\bof=("?[^\s"]+"?)', l):
                if o == '"$DISK"':
                    raw += 1
                    if not re.search(r'\bseek="\$KSEEK"', l) or 'bs=4096' not in l: p('raw write outside the kernel slot')
                    if not any(re.search(r'\$KMAX', x) and re.search(r'-gt|-le', x) for x in body): p('raw write without a length test')
                elif re.match(r'"?(/dev|\$DISK|\$\{)', o): p('raw write')
            for k, v in (('KSEEK', '65'), ('KMAX', '3584'), ('DISK', '/dev/mmcblk0')):
                for g in re.findall(r'\b%s=(\S+)' % k, l):
                    if g.rstrip(';') != v: p('%s changed' % k)
for m in problems: bad(m)
test(not problems, 'no script except stage D can write to the bootloader, the boot mode, or the diagnostics and recovery areas', 'unsafe writes, see above')
test(raw >= 1 and 65 + 3584 == 0xE41000 // 4096 and 65 == 0x41000 // 4096,
     '%d raw write command(s), all inside the main kernel slot (blocks 65 to 3648; diagnostics kernel starts at 3649)' % raw, 'raw write limits are wrong')

# 4. stage B
t = trace('install-b.sh', 'mac_main'); w = [i for i, (f, l) in enumerate(t) if writes(f, l)]
a = [i for i, (f, l) in enumerate(t) if re.search(r'proof_good "\$KERNEL_SUM".*-ge 3 \] \|\| no\b', l)]
test(a and w and a[0] < w[0], 'install-b.sh refuses unless this exact kernel has 3 recorded kexec proofs (replaces I_ACCEPT_KERNEL_FLASH)')
rk = '\n'.join(code('device/restore-kernel.sh'))
i = rk.find('of="$DISK"'); j = rk.find('if="$DISK"', i)
test(0 < i < j and 'drop_caches' in rk[i:j] and 'sha256sum' in rk[j:j + 200], 'the kernel writer reads the slot back from the chip and compares checksums')
test(all('restore-kernel.sh' in rd(x) for x in ('install-b.sh', 'uninstall-b.sh', 'device/write-slot.sh')), 'install-b.sh and uninstall-b.sh both use that one writer')
s = '\n'.join(code('install-b.sh'))
test('898a5d0d2c0903643b1149c1f134be89' in s and 'stock-kernel' in s, 'install-b.sh compares the saved kernel with the checksum Amazon ships')

# 5. boot switch
s = '\n'.join(code('device/stage.sh')); fx = code('device/fixup')
test('BOOT_STOCK' in s and re.search(r'-ge 3', s) and 'boot.env' in s, 'boot switch: BOOT_STOCK flag, three failed starts, boot.env')
test(code('device/stage.sh')[-1].strip() == 'exit 0' and fx[-1].strip() == 'exit 0', 'boot switch always lets the stock start go on (exit 0)')
test('fixup.orig' in '\n'.join(fx) and 'fixup.orig' in rd('uninstall-a.sh'), 'the fixup that was there before is still run, and uninstall-a.sh puts it back')

# 6. layout
want = ['bootloader', 'bist', 'idme', 'mbr', 'idme-staging', 'main-kernel', 'diags-kernel', 'waveform', 'p1', 'p2', 'p3', 'p4']
rows = {}
for l in rd('LAYOUT.txt').split('\n'):
    c = [x.strip() for x in l.split('|')]
    if len(c) == 6 and c[0] in want: rows[c[0]] = c
for k in want:
    if k not in rows: bad('LAYOUT.txt: no row for ' + k); continue
    _, node, start, size, role, src = rows[k]
    paths = re.findall(r'(/Users/[^\s;,]+)', src); gone = [q for q in paths if not os.path.exists(q)]
    test(node and start.isdigit() and size.isdigit() and int(size) > 0 and len(role) > 10 and (paths or 'https://' in src) and not gone,
         'LAYOUT.txt: %-12s %s, starts at %s, %s bytes, sourced' % (k, node, start, size), 'LAYOUT.txt: %s is incomplete or its source does not exist %s' % (k, gone))
user = [rows[k] for k in ('mbr', 'idme-staging', 'main-kernel', 'diags-kernel', 'waveform', 'p1', 'p2', 'p3', 'p4') if k in rows]
over = [a[0] + '/' + b[0] for a, b in zip(user, user[1:]) if not (a[2] + a[3] + b[2]).isdigit() or int(a[2]) + int(a[3]) > int(b[2])]
test(len(user) == 9 and not over, 'LAYOUT.txt: no two areas overlap', 'LAYOUT.txt: overlap ' + ' '.join(over))
# 7. added for pass 2, after the safety review. Everything above is unchanged.
st = functions('device/stage.sh'); top = [l.strip() for l in st[None]]
def first(pat, lines=top): return next((i for i, l in enumerate(lines) if re.search(pat, l)), -1)
RISK = r'(?:^|[;&|({!]\s*|\b(?:then|else|do)\s+)(?:mount|umount|losetup|fsck\S*|dd|cp|mkdir|hexdump|settled|initctl|modprobe|insmod|stock|undo|pivot_root)\b'
cnt = first(r'mv -f \$D/tries\.new \$D/tries'); risk = first(RISK)
early = r'^(\w+=|\[ (! )?-f \$D/(tries|boot/enabled) \]|grep -q .root=/dev/mmcblk0p1|case |if \[ -f \$D/boot/enabled \]|new=)'
odd = [l for l in top[:max(cnt, 0)] if not re.match(early, l)]
test(0 <= cnt < risk and not odd, 'boot switch: counting the start is its first action, before any mount, disk check, copy or wait (line %d of its steps, the first of those is %d)' % (cnt + 1, risk + 1),
     'boot switch: the counter is not raised before everything that can hang %s' % odd[:2])
test(cnt >= 0 and re.search(r'echo \$new >\$D/tries\.new && sync && mv -f \$D/tries\.new \$D/tries && sync', top[cnt]) and first(r'new=\$\(\(n \+ 1\)\)') in range(0, cnt),
     'boot switch: the count goes up by one and is synced to the chip before and after it is put in place', 'boot switch: the count is not raised and synced')
rb = first(r'cat \$D/tries.*= "\$new" \] && counted=1'); nc = first(r'\[ -n "\$counted" \] \|\| stock'); full = first(r'"\$n" -ge 3 \] && stock'); mnt = first(r'^mount\b|losetup')
test(0 < rb < nc < mnt, 'boot switch: the count is read back, and stock starts if it was not written', 'boot switch: a count that was not written is not noticed')
test(0 < full < mnt, 'boot switch: at three it goes to stock before it mounts anything', 'boot switch: three failed starts are not honoured before the first mount')
wd = first(r'^: >\$RUNNING'); piv = first(r'pivot_root')
test(0 < cnt < wd < mnt < piv and 'usb-host' not in '\n'.join(top), 'boot switch: its watcher runs before the first mount and has no pause', 'boot switch: the watcher starts too late or can be paused')
u = [l.strip() for l in st.get('undo', [])]; a = first(r'losetup -d \$IL', u); b = first(r'umount \$R/mnt/us', u)
test(0 <= a < b and any('mnt/us' in l and l.startswith('for') for l in u) is False, 'boot switch: on the way back the image is let go before the books drive', 'boot switch: the way back leaves the books drive mounted')

paths = rd('../PATHS.txt'); ia = functions('install-a.sh'); body = lambda f: '\n'.join(ia.get(f, []))
m = re.search(r'^/data/(wifi/\S+)\s+WRITTEN BY install/', paths, re.M); wf = m.group(1) if m else ''
flow = [l for f, l in trace('install-a.sh', 'mac_main')]
test(wf and '$B/' + wf in body('d_wifi') and 'profileData' in body('d_wifi') and 'chmod 600' in body('d_wifi') and any(re.match(r'dev d_wifi\b', l) for l in flow),
     'install-a.sh carries the present wifi network into /data/%s, the file PATHS.txt names' % wf, 'install-a.sh does not write the wifi file PATHS.txt names')
said = re.findall(r'(?:echo|printf) .*', body('d_wifi'))
leak = [l for l in said if set(re.findall(r'\$\{?(\w+)', l)) - {'got'}] + [l for l in code('install-a.sh') if re.search(r'(kssh|put)\b.*wifi/', l)]
test(said and not leak and 'set -x' not in rd('install-a.sh'), 'install-a.sh prints only how many networks it carried, and never brings the file to the Mac', 'install-a.sh could show the network: %s' % leak[:2])

stage = rd('device/stage.sh'); health = rd('../rootfs/overlay/usr/sbin/kos-health') + '\n' + rd('../rootfs/overlay/etc/kos/probation.conf')
num = lambda k, t: int((re.findall(r'^%s=(\d+)' % k, t, re.M) or [0])[-1])
msgs = '\n'.join(l for l in code('install-a.sh') if re.search(r'\b(say|die|echo|no|note)\b', l))
win = num('LOGIN_WINDOW', health); lw = num('LOGIN_WAIT', rd('lib.sh')); good = num('GOOD', rd('install-a.sh'))
test('after three starts' not in msgs and win and '%d minutes' % (win // 60) in msgs, 'messages: the login window they name is the one in the image, %d minutes' % (win // 60), 'messages: the login window is wrong or missing')
test(lw > num('TAKEOVER', stage) + win and '%d minutes' % (lw // 60) in msgs and 'LOGIN_WAIT' in '\n'.join(functions('lib.sh').get('restart_and_wait', [])),
     'messages: the Mac waits %d minutes, longer than a failed start needs, and says so' % (lw // 60), 'messages: the time the Mac waits is wrong or too short')
test('one start' in msgs and 'boot/trial' in body('d_activate') and re.search(r'boot/trial \] \|\| new=3', stage) and 'boot/trial' in body('d_count'),
     'messages: "one start is enough" is true, the switch counts a trial start as three until a start was confirmed', 'messages: what they say about failed starts is not what the switch does')
test('The install itself is complete' in msgs, 'messages: a missing login after the restart is not reported as a failed install', 'messages: a missing login reads like a failed install')
test(win < num('WAIT', stage), 'boot switch: its own limit, %d s, is longer than the login window, %d s' % (num('WAIT', stage), win), 'boot switch: its limit is shorter than the login window')
tr = [l.strip() for l in ia.get('d_trust', [])]
g = first(r'-ge "\$1" \] \|\| no', tr); h = first(r'/run/kos/healthy \] \|\| no', tr); w = first(r'>\$B/trust-boot', tr)
cf = [l for f, l in trace('install-a.sh', 'confirm')]; c1 = first(r'reach cable', cf); c2 = first(r'reach wifi', cf); c3 = first(r'dev d_trust "\$GOOD"', cf)
test(good >= 2 and 0 <= g < w and 0 <= h < w and '%d good starts' % good in msgs.replace('$GOOD', str(good)), 'confirm step: trust-boot is written only after %d good starts, and the messages say %d' % (good, good), 'confirm step: trust-boot is not tied to the stated number of good starts')
test(0 <= c1 < c2 < c3 and not any('trust-boot' in l and '>' in l for f in ia if f != 'd_trust' for l in ia[f]), 'confirm step: logs in over the cable, then wifi, before it can trust', 'confirm step: does not test cable and wifi first')
test(re.search(r'\bcmp\b|sha256sum', '\n'.join(l for l in flow if 'fixup.orig' in l and 'SAVE' in l)), 'install-a.sh compares the Mac copy of the old hook with the original', 'install-a.sh does not compare the Mac copy of the old hook')
test('trust-boot' in '\n'.join(functions('install-b.sh').get('d_guard', [])), 'install-b.sh asks for a confirmed stage A, not only for a missing counter', 'install-b.sh would take a start that went back to stock for a healthy one')
# 8. kernel proof, books, stages C and D
import shutil, tempfile
NEW = ['prove-kernel.sh', 'remove-amazon-books.sh', 'install-c.sh', 'install-d.sh', 'device/add-drivers.sh', 'device/replace-diags.sh', 'books-plan.py']
for n in NEW: test(rd(n), n + ' exists', n + ' is missing')
def order(n, *pats):
    """positions of the first line matching each pattern in the traced run of a script; None if one is missing"""
    fl = [l for f, l in trace(n, 'mac_main')]
    pos = [next((i for i, l in enumerate(fl) if re.search(p, l)), None) for p in pats]
    return pos if None not in pos else None
def rising(p): return bool(p) and all(a < b for a, b in zip(p, p[1:]))
def firstwrite(n):
    fl = trace(n, 'mac_main'); return next((i for i, (f, l) in enumerate(fl) if writes(f, l) or re.search(r'flash-root|replace-diags\.sh .*-', l)), None)

# proof_count really counts what it says: distinct starts, both kinds, this checksum, passed only
d = tempfile.mkdtemp()
import time; open(d + '/k', 'w').write('kernel'); os.utime(d + '/k', (1, 1))
line = lambda sha, kind, res, boot: time.strftime('%F %T') + ' | %s | %s | %s | host=x release=y up=9 boot=%s image=i | Linux version z\n' % (sha, kind, res, boot)
def count(rows):
    open(d + '/kernel-proof.txt', 'w').write(''.join(line(*x) for x in rows))
    p = subprocess.run(['sh', '-c', '. "$1/lib.sh"; SAVE_ROOT=$2; KERNEL=$2/k; echo "$(proof_count aaa)$(proof_good aaa i)"', 'x', D, d], capture_output=True, text=True)
    return p.stdout.strip()
full3 = [('aaa', k, 'PASS', k + str(i)) for k in ('rescue', 'full') for i in range(3)]
got = [count(full3), count(full3[:5]), count([('bbb',) + x[1:] for x in full3]), count(full3[:5] + [('aaa', 'full', 'FAIL', 'full9')]), count(full3[:5] + [full3[4]]), count([])]
test(got == ['33', '22', '00', '20', '22', '00'], 'proof record: only distinct, passed starts of this exact kernel count, for the flash also only those since its last failure, and both logins (rescue and full system) are needed 3 times', 'proof record is counted wrongly: %s' % got)
shutil.rmtree(d)

pk = rd('prove-kernel.sh')
test(not re.search(r'restore-kernel|flash-kernel|flash-root|\bof=', re.sub(r'(?ms)^d_whose\(\) \{.*?^\}$', '', '\n'.join(code('prove-kernel.sh')))), 'prove-kernel.sh writes no kernel and no partition (its test of the guard, d_whose, is looked at further down)', 'prove-kernel.sh contains a kernel write')
test(rising(order('prove-kernel.sh', r'stage_done A', r'898a5d0d2c0903643b1149c1f134be89.*\bno\b', r'image_sum away', r'dev d_guard\b', r'dev d_go\b', r'reach_kernel\b', r'^record rescue PASS\b')) and '>>"$SAVE_ROOT/kernel-proof.txt"' in '\n'.join(functions('prove-kernel.sh').get('record', [])),
     'prove-kernel.sh: stage A confirmed, Amazon\'s kernel still in the slot, the checksum away, then the start, the login, the record', 'prove-kernel.sh: steps missing or in the wrong order')
test(rising(order('prove-kernel.sh', r'^sum_away\b', r'^dev d_stock\b')) and rising(order('prove-kernel.sh', r'^sum_away\b', r'^net on\b')) and 'kindle-os.img.sha256 ]' in '\n'.join(functions('prove-kernel.sh').get('d_chip', [])), 'prove-kernel.sh puts the checksum away before it restarts anything, and the test of the chip refuses while it is there', 'prove-kernel.sh: the checksum goes away too late')
test('/proc/version' in pk and 'BANNER' in pk and 'uptime' in pk, 'prove-kernel.sh compares the running kernel with the text inside this file, and records uname and uptime', 'prove-kernel.sh does not prove which kernel runs')
test(rising(order('install-b.sh', r'^step prepare$', r'^read_back whole-amazon$', r'^step switch$', r'^read_back whole-gate$', r'^through_the_gate$', r'to_amazon restart \|\| die', r'^the_mark$', r'"00000000 none" \] \|\| die', r'^trial$', r'^step trial$', r'^step - passed$')) and re.search(r'gate_want "\$SAVE/box" "\$3"\)" \] \|\| die "the slot does not hold', rd('install-b.sh')),
     'install-b.sh: prepare, read back from the Mac, switch, read back again, an ordinary restart, the mark still empty, and only then a trial and its "passed"', 'install-b.sh could restart without a second read-back, or tries our kernel before Amazon\'s came through the gate')
callers = sorted({n for n in SCRIPTS if n != 'check-amazon.sh' and any(re.search(r'(?:^|[;&|(]\s*|\bsh )(?:/bin/)?sh (?!-n)\S*(?:gate-slot\.sh|\$G\b)', l.strip()) for l in code(n))})
test(callers == ['device/restore-kernel.sh', 'device/write-slot.sh'] and '/bin/sh "$G" - - clear' in rd('device/restore-kernel.sh') and not any('gate-slot' in l or 'kos-gate' in l or 'kos_gate' in l for l in code('device/stage.sh')),
     'gate: only device/write-slot.sh calls the gate\'s writer, restore-kernel.sh only its "clear" after Amazon\'s kernel was written, the boot switch never', 'gate: the gate\'s writer is called from %s' % callers)
test('flash-kernel /p3/kindle-os/boot/stock-kernel.img' in rd('RECOVERY.txt') and 'boot/stock-kernel.img' in rd('install-b.sh'), 'Amazon\'s kernel stays on the Kindle, RECOVERY.txt has the one line that writes it back from rescue', 'the one line restore is not documented')
test(re.search(r'-gt "?\$WINDOW', rd('device/restore-kernel.sh')) and 'WINDOW=2040' in rd('device/restore-kernel.sh'), 'the kernel writer refuses more than the bootloader can load (0x7F8000 bytes)', 'the kernel writer ignores the bootloader\'s load window')
ss = '\n'.join(code('device/stage.sh')); i = ss.find('if amazons; then'); j = ss.find('/restore-kernel.sh')
test(0 <= i < ss.find('restart\n', i) < j and all(x in '\n'.join(functions('device/stage.sh').get('amazons', [])) for x in ('count=9471', '898a5d0d2c0903643b1149c1f134be89')), 'boot switch: under a kernel started by kexec it only restarts, the slot is not rewritten', 'boot switch: would rewrite the kernel slot after a kexec test')

for n, before, what in (('install-c.sh', r'stage_done B', 'a confirmed stage B'), ('install-d.sh', r'stage_done C', 'a confirmed stage C')):
    fw = firstwrite(n); g = order(n, before, r'00A\*\|016\*', r'MX50 YOSHIME', r'mmcblk0p\d/start')
    test(fw is not None and g and max(g) < fw, '%s: needs %s and the right device before any write' % (n, what), '%s: guard missing or too late' % n)
    b = order(n, r'^\s*save_area\b', r'\bsame\b')
    test(fw is not None and b and max(b) < fw, n + ': saves to the Mac and compares before the first write', n + ': backup does not come before the first write')
c = '\n'.join(code('install-c.sh'))
test('of=' not in re.sub(r'dd if=\S+ bs=1 skip=1080[^|]*', '', c) and 'kindle-rescue' in c and rising(order('install-c.sh', r'flash-root -', r'the partition does not hold', r'leave-rescue')), 'install-c.sh writes only through the rescue system\'s own checked writer, reads back again, then restarts', 'install-c.sh: unsafe write or restart order')
test(rising(order('install-d.sh', r'rescue_used', r'replace-diags\.sh')), 'install-d.sh needs a recorded successful use of the rescue system', 'install-d.sh does not ask for a used rescue system')
rdx = code('device/replace-diags.sh'); t = '\n'.join(rdx)
outs = re.findall(r'\bof=(\S+)', t)
test(outs and set(outs) <= {'"$DISK"', '"$PART"'} and re.search(r'^DISK=/dev/mmcblk0$', t, re.M) and re.search(r'^PART=/dev/mmcblk0p2$', t, re.M) and re.search(r'^KSEEK=3649$', t, re.M) and re.search(r'^KMAX=3584$', t, re.M)
     and all('seek=' in l and 'bs=4096' in l for l in rdx if 'of="$DISK"' in l) and re.search(r'-gt "\$KMAX"', t) and re.search(r'^PMAX=16384$', t, re.M) and not re.search(r'idme|mmcblk0boot|fastboot', t)
     and (3649 + 3584) * 4096 == 0x1C41000, 'stage D can write only the diagnostics kernel area (blocks 3649 to 7232, up to the waveform) and partition 2', 'stage D: write limits are wrong')

# books: the plan made from the Mac backup itself, without a Kindle
C = '/Users/owner/kindle-tmp/kindle-control'; bk = C + '/backup/device-full/documents'
if os.path.isdir(bk) and rd('books-plan.py'):
    def is_locked(f):
        b = open(f, 'rb').read(82)
        if len(b) < 82 or b[60:68] != b'BOOKMOBI': return False
        with open(f, 'rb') as h: h.seek(int.from_bytes(b[78:82], 'big') + 12); return h.read(2) == b'\0\2'
    ls = ['t %d %s' % (os.path.getsize(os.path.join(bk, '..', x)), x) for x in os.listdir(bk + '/..') if os.path.isfile(os.path.join(bk, '..', x))]
    for r0, ds, fs in os.walk(bk):
        rel = os.path.relpath(r0, bk)
        ls += ['d ' + os.path.normpath(os.path.join(rel, x)) for x in ds] + ['f %d %s' % (os.path.getsize(os.path.join(r0, x)), os.path.normpath(os.path.join(rel, x))) for x in fs if not x.startswith('._')]
        ls += ['p ' + os.path.normpath(os.path.join(rel, x)) for x in fs if not x.startswith('._') and re.search(r'(?i)\.(azw3?|mobi|prc)$', x) and '.sdr' not in rel and is_locked(os.path.join(r0, x))]
    p = subprocess.run([sys.executable, '-I', os.path.join(D, 'books-plan.py')], input='\n'.join(ls) + '\n', capture_output=True, text=True)
    pl = [l.split('\t') for l in p.stdout.split('\n') if l]
    files = [x[2] for x in pl if x[0] == 'file']; dirs = [x[2] for x in pl if x[0] == 'dir']; why = lambda k: [x[2] for x in pl if x[1] == k and x[0] == 'file' and '.sdr/' not in x[2]]
    left = {l.split(' ', 2)[2] for l in ls if l[0] == 'f'} - set(files)
    test(p.returncode == 0 and len(why('protected')) == 39 and len([x for x in why('sample')]) == 6, 'books: 39 protected books and 6 samples are in the plan', 'books: wrong plan: %d protected, %d samples %s' % (len(why('protected')), len(why('sample')), p.stderr[-200:]))
    keep = [f for f in files + dirs if re.search(r'^dictionaries|My Clippings|\.epub$|KUAL|run_hotfix', f)]
    books = [f for f in left if re.search(r'\.azw3?$', f) and not f.startswith('dictionaries/')]
    test(not keep and not [f for f in left if not f.endswith('.lua') and ('_sample' in f or 'PSNL' in f or 'Users_Guide' in f or f.endswith('.decompressed'))] and sorted(books) == sorted(b for b in books if 'The Lantern' in b or 'Ember At Kestrel' in b) and len(books) == 2,
         'books: My Clippings, dictionaries, EPUBs and tools are not touched, and nothing listed is left behind', 'books: the plan touches or forgets something: %s %s' % (keep[:3], books[:3]))
br = '\n'.join(code('remove-amazon-books.sh'))
test(rising(order('remove-amazon-books.sh', r'device\.sha256', r'dev d_ready\b', r'^split ', r'^fetch\b', r'dev d_remove\b')) and not re.search(r'\brm\s+-\w*r|\brm\b[^;|\n]*\*', br) and 'rmdir' in br and br.count('_sample.epub') == 0,
     'books: a healthy swyr first, every file compared with the backup, removed one by one, folders only when empty', 'books: removal is not safe')
# 9. pass 3: no login, no start-up script. The step is really run here, in a folder that stands for the Kindle:
#    with both files there, then with each thing missing or not writable that would cost the login.
src = rd('install-a.sh')
def keys_step(case):
    r0 = tempfile.mkdtemp(); o = r0 + '/var/local/kindle-owner-ssh/settings/SSH'; b = r0 + '/var/local/kindle-os/ssh'
    os.makedirs(o); os.makedirs(b)
    if case != 'no host key': open(o + '/dropbear_ed25519_host_key', 'wb').write(b'\0\0\0\x0bssh-ed25519' + bytes(range(64)))
    if case != 'no key list': open(o + '/authorized_keys', 'w').write('ssh-ed25519 %s x\n' % ('OTHER' if case == 'Mac key not in the list' else 'MACKEY'))
    if case == 'old host key there': open(b + '/host_ed25519', 'w').write('old'); open(b + '/host_ed25519.pub', 'w').write('old')
    if case == 'folder cannot be written': os.chmod(b, 0o500)
    fn = '\n'.join(re.findall(r'^(?:no|d_keys|d_keys_ok)\(\) \{.*?(?:^\}|\}$)', src, re.M | re.S))
    sh = 'set -eu\nB=%s/var/local/kindle-os\n%s\nd_keys MACKEY\necho HOOK\n' % (r0, fn.replace('/var/local/kindle-owner-ssh', r0 + '/var/local/kindle-owner-ssh').replace('/proc/sys/vm/drop_caches', '/dev/null'))
    p = subprocess.run(['sh', '-c', sh], capture_output=True, text=True)
    os.chmod(b, 0o700)
    same = all(os.path.exists(b + '/' + x) and open(b + '/' + x, 'rb').read() == open(o + '/' + y, 'rb').read() for x, y in (('host_ed25519', 'dropbear_ed25519_host_key'), ('authorized_keys', 'authorized_keys')) if os.path.exists(o + '/' + y))
    r = (p.returncode, 'HOOK' in p.stdout, same, os.path.exists(b + '/host_ed25519.pub'))
    shutil.rmtree(r0); return r
good_cases = [keys_step(c) for c in ('all there', 'old host key there')]
bad_cases = [keys_step(c) for c in ('no host key', 'no key list', 'Mac key not in the list', 'folder cannot be written')]
t = trace('install-a.sh', 'mac_main'); act = [l for l in functions('install-a.sh').get('d_activate', [])]
first = lambda ls, pat: next((i for i, l in enumerate(ls) if re.search(pat, l)), 10**6)
test(all(x == (0, True, True, False) for x in good_cases) and all(x[0] != 0 and not x[1] for x in bad_cases)
     and first([l for f, l in t], r'^dev d_keys\b') < first([l for f, l in t], r'^dev d_activate\b') and first(act, r'^\s*d_keys_ok\b') < first(act, r'\$HOOK\.new') < 10**6,
     'install-a.sh stops before it replaces the start-up script if the host key or the key list was not copied into swyr\'s settings and read back',
     'install-a.sh could replace the start-up script without a working login for swyr: %s %s' % (good_cases, bad_cases))
# 10. Amazon's 2.6.31 kernel refuses ext3 with noload (first run, 2026-12-24)
mounts = [l for l in rd('device/stage.sh').split('\n') if re.search(r'^\s*mount\b.*\$IL\b', l)]
test('noload' not in rd('device/stage.sh') and len(mounts) == 1 and re.search(r'-t ext2 -o ro\b', mounts[0]),
     'the boot switch mounts the image read only as ext2, which never looks at a journal, and without the option noload',
     'the boot switch mounts the image in a way 2.6.31 refuses or that can touch a journal: %s' % mounts)
# 11. Amazon's system must stay reachable by itself, however the Kindle came back to it (2026-12-24)
def awake_world():
    r0 = tempfile.mkdtemp(); v = r0 + '/var/local'; sp = v + '/kindle-owner-spare'; b = v + '/kindle-os'
    for x in (sp, v + '/system', b + '/boot', b + '/log', r0 + '/var/run', r0 + '/mnt/rwfs/mnt/us', r0 + '/etc/crontab', r0 + '/etc/sysconfig', r0 + '/proc', r0 + '/run', r0 + '/bin', r0 + '/sysk'): os.makedirs(x)
    def w(p, t, x=False):
        open(r0 + p, 'w').write(t); os.chmod(r0 + p, 0o755 if x else 0o644)
    repl = lambda t: re.sub(r'(?<![\w$}/.])/(var/local|var/run|mnt/rwfs|mnt/us|etc/crontab|etc/sysconfig|proc/sys/kernel|proc|run/kos)\b', lambda m: r0 + ('/sysk' if m.group(1) == 'proc/sys/kernel' else '/' + m.group(1)), t).replace('PATH=/usr/local/bin:', 'PATH=%s/bin:/usr/local/bin:' % r0)
    for n, p in (('device/stay-awake', sp + '/stay-awake'), ('device/spare-login', sp + '/start'), ('device/stage.sh', b + '/boot/stage.sh')): w(p[len(r0):], repl(rd(n)), True)
    w('/proc/cmdline', 'root=/dev/mmcblk0p1\n'); w('/proc/mounts', ''); w('/proc/uptime', '12.5 1.0\n')
    w('/etc/crontab/root', '*/15 * * * * /usr/sbin/tinyrot\n' + re.search(r'^LINE="(.*)"$', rd('make-persistent.sh'), re.M).group(1).replace('$S', '/var/local/kindle-owner-spare') + '\n')
    # pretend programs: nothing of the Mac's own mount, reboot, network or disk programs can be reached
    say = 'echo "$(basename "$0") $*" >>%s/calls\n' % r0
    for x in ('umount', 'reboot', 'iptables', 'iptables-restore', 'pivot_root', 'udevadm', 'sync', 'fsck.vfat', 'ifconfig', 'lipc-set-prop', 'busybox', 'dd', 'setsid', 'modprobe'): w('/bin/' + x, '#!/bin/sh\n' + say, True)
    w('/bin/mount', '#!/bin/sh\n' + say + 'case "$*" in *ext2*) exit 1 ;; esac\n', True)
    w('/bin/losetup', '#!/bin/sh\n' + say + '[ $# -gt 1 ]\n', True)
    w('/bin/hexdump', '#!/bin/sh\necho 16\n', True); w('/bin/uname', '#!/bin/sh\necho 2.6.31-rt11-lab126\n', True); w('/bin/pidof', '#!/bin/sh\nexit 1\n', True)
    w('/bin/usleep', '#!/bin/sh\n', True); w('/bin/netstat', '#!/bin/sh\necho "tcp 0 0 0.0.0.0:2224 0.0.0.0:* LISTEN"\n', True)
    w('/bin/timeout', '#!/bin/sh\n[ "$1" != -t ] || shift 2\nexec "$@"\n', True)
    w('/bin/initctl', '#!/bin/sh\n' + say + 'case "$2" in framework) cat %s/framework ;; *) echo "$2 stop/waiting" ;; esac\n' % r0, True)
    w('/framework', 'framework start/running, process 9\n')
    return r0, sp, b, w, repl
def calls(r0):
    try: return open(r0 + '/calls').read().split('\n')
    except OSError: return []
SET = 'lipc-set-prop com.lab126.powerd preventScreenSaver 1'
def tick(r0, w, repl, up):
    '''what cron does every 2 minutes, UP seconds after power on: how often the setting was made'''
    w('/proc/uptime', '%d.10 5.0\n' % up); before = calls(r0).count(SET)
    for l in open(r0 + '/etc/crontab/root').read().split('\n'):
        if 'kindle-owner-spare' in l: subprocess.run(['sh', '-c', repl(l.split(None, 5)[5]) + '; wait'], capture_output=True)
    import time
    for _ in range(40):         # the job runs in the background
        time.sleep(0.05)
        if calls(r0).count(SET) > before: break
    return calls(r0).count(SET) - before
def back_to_amazon(how):
    '''runs the real boot switch until Amazon's system goes on, then cron. Returns what went wrong.'''
    r0, sp, b, w, repl = awake_world(); wrong = []
    keep = [sp + '/start', sp + '/stay-awake', r0 + '/etc/crontab/root']; was = [(open(p).read(), os.stat(p).st_mode) for p in keep]
    w('/var/local/kindle-os/boot/enabled', 'on\n'); reason = ''
    if how == 'hand-back': w('/var/local/kindle-os/tries', '3\n'); w('/var/local/kindle-os/boot/trial', ''); starts = 1; reason = 'did not prove good'
    if how == 'BOOT_STOCK': w('/mnt/rwfs/mnt/us/BOOT_STOCK', ''); starts = 1; reason = 'BOOT_STOCK is on the drive'
    if how == 'three failed starts':
        os.makedirs(r0 + '/mnt/rwfs/mnt/us/kindle-os'); w('/mnt/rwfs/mnt/us/kindle-os/kindle-os.img', 'x'); starts = 4; reason = 'did not prove good'
    for i in range(starts):
        p = subprocess.run(['sh', b + '/boot/stage.sh'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        if p.returncode: wrong.append('the boot switch ended with %d' % p.returncode)
    log = (open(b + '/log/boot.log').read() if os.path.exists(b + '/log/boot.log') else 'no log').strip().split('\n')
    if len(log) != starts or reason not in log[-1]: wrong.append('went another way: %s' % log[-1][:120])
    if how == 'three failed starts' and not all('image did not mount' in l for l in log[:3]): wrong.append('not three failed starts')
    c = calls(r0)
    if any(l.startswith('initctl') and ' cron' in l and 'stop' in l for l in c) or any(l.startswith(('pivot_root', 'reboot', 'busybox')) for l in c): wrong.append('cron was stopped or the start did not go on')
    if [(open(p).read(), os.stat(p).st_mode) for p in keep] != was: wrong.append('the job was changed on the way')
    got = [tick(r0, w, repl, t) for t in (130, 290, 310, 430, 3700)]
    if got != [0, 0, 1, 1, 1]: wrong.append('set at 130, 290, 310, 430, 3700 s: %s' % got)
    shutil.rmtree(r0); return wrong
for how in ('hand-back', 'BOOT_STOCK', 'three failed starts'):
    wr = back_to_amazon(how)
    test(not wr, "Amazon's system after %s: the job is still in place, does nothing before 300 s and then keeps it awake, again every 2 minutes" % how, "Amazon's system after %s could go to sleep: %s" % (how, wr))
r0, sp, b, w, repl = awake_world()
w('/framework', 'framework stop/waiting\n'); late = [tick(r0, w, repl, t) for t in (310, 410, 425)]
w('/framework', 'framework start/running, process 9\n'); os.makedirs(r0 + '/run/kos'); w('/run/kos/boot.env', 'KOS_STAGE=A\n'); swyr = tick(r0, w, repl, 900)
shutil.rmtree(r0)
test(late == [0, 0, 1] and swyr == 0, 'the keep-awake job waits for Amazon\'s reader program, but not past 7 minutes (sleep comes at 10, cron calls every 2), and does nothing under swyr', 'the keep-awake job: without reader program %s, under swyr %s' % (late, swyr))
mp = '\n'.join(code('make-persistent.sh')); un = '\n'.join(functions('uninstall-a.sh').get('d_files', []))
test('rm -f $A/stay-awake' in mp and 'start.before-awake $A/start' in mp and 'rm -f /var/local/kindle-owner-spare/stay-awake' in un and any(re.match(r'dev d_awake\b', l) for l in flow),
     'the keep-awake job can be taken away again (--remove-awake, --remove-spare, uninstall-a.sh), and install-a.sh wants it there first', 'the keep-awake job cannot be removed, or install-a.sh does not ask for it')
rb = rd('STATUS.txt'); import hashlib
sha = lambda n: hashlib.sha256(rd(n).encode()).hexdigest()
test('\nFALLBACK STAYS AWAKE: YES\n' in rb and all(re.search(sha(n) + r'  \S*/kindle-owner-spare/' + t + r'$', rb, re.M) for n, t in (('device/stay-awake', 'stay-awake'), ('device/spare-login', 'start'))),
     'STATUS.txt has the read-back from the Kindle, and it is these two files', 'STATUS.txt has no read-back of the present keep-awake files from the Kindle')
# 12. the image: file, MANIFEST.txt and review have to agree. right_file is really run here, with small files.
def image_step(reviewed, manifest='same', never=False):
    d0 = tempfile.mkdtemp(); open(d0 + '/kindle-os.img', 'w').write('image'); h = hashlib.sha256(b'image').hexdigest()
    if manifest: open(d0 + '/MANIFEST.txt', 'w').write('sha256 %s kindle-os.img\n' % (h if manifest == 'same' else 'f' * 64))
    fn = re.search(r'^right_file\(\) \{.*?^\}', src, re.M | re.S).group()
    p = subprocess.run(['sh', '-c', 'set -eu\n. "$1/lib.sh"\nNO_INSTALL=%s NO_TRUST=x IMAGE=$2/kindle-os.img REVIEWED=$3\n%s\nright_file\necho SENT' % (h[:8] if never else 'x', fn), 'x', D, d0, h if reviewed == 'right' else reviewed], capture_output=True, text=True)
    shutil.rmtree(d0); return 'SENT' in p.stdout
fl = [l for f, l in trace('install-a.sh', 'mac_main')]
test(image_step('right') and not any((image_step('e' * 64), image_step(''), image_step('right', 'other'), image_step('right', None), image_step('right', never=True)))
     and re.search(r'^NO_INSTALL=bec871e3$', src, re.M) and first(fl, r'^right_file\b') < first(fl, r'^find_login\b') < 10**6,
     'install-a.sh sends only the image whose checksum is in MANIFEST.txt and was given as reviewed, and never bec871e3', 'install-a.sh could send another image than the reviewed one')
test(not re.search(r'd14638fd|IMAGE BUILT PASS \d', rb[rb.find('PREFLIGHT\n'):rb.find('CONFIRM\n')]), 'the preflight names no image, it reads the checksum when it is run', 'the preflight still names one image by hand')
# ---- pass 4 (2026-12-24, brought to the kernel "rescue 4" on 2026-12-25, to the one of KERNEL_RIGHT on 2026-12-26) ----
import hashlib, time, zlib
KP = os.path.join(D, '..', 'kernel'); INIT = rd('../kernel/next/root/init'); UIMG = '/Users/owner/kindle-build/kernel/out-next/uImage'; KOUT = '/Users/owner/kindle-build/kernel/out/uImage'
def fun(n, *names):
    """the text of these shell functions"""
    t = rd(n) if not n.endswith('/init') else INIT; out = []
    for x in names:
        m = re.search(r'^%s\(\) \{(?:[^\n]*\}[ \t]*(?:#[^\n]*)?$|.*?^\}[^\n]*$)' % re.escape(x), t, re.M | re.S)
        out.append(m.group() if m else 'echo "function %s is missing"; exit 99' % x)
    return '\n'.join(out) + '\n'
def run(sh, *a, **k): return subprocess.run(['/bin/dash', '-c', sh, 'x'] + list(a), capture_output=True, text=True, timeout=300, **k)
def put_file(p, t, x=False):
    os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'wb' if isinstance(t, bytes) else 'w').write(t); os.chmod(p, 0o755 if x else 0o644)

# 13. install-a.sh writes the checksum beside the image, and the boot switch's clock is swyr's
def sum_step(case):
    r0 = tempfile.mkdtemp(); dr = r0 + '/kindle-os'; f = dr + '/kindle-os.img'; h = hashlib.sha256(b'new').hexdigest()
    put_file(f, 'old'); put_file(f + '.sha256', 'f' * 64 + '  kindle-os.img\n'); put_file(f + '.sha256.away', 'f' * 64)
    p = run('set -eu\nsync() { :; }\nDRIVE=%s\nno() { echo "REFUSED: $*"; exit 3; }\n%s\nd_sum_away; [ ! -e $DRIVE/kindle-os.img.sha256 ] && [ ! -e $DRIVE/kindle-os.img.sha256.away ] && echo GONE\nprintf new >$DRIVE/kindle-os.img\n%s'
            % (dr, fun('install-a.sh', 'd_sum_away', 'd_sum_new'), 'd_sum_new ' + h))
    got = open(f + '.sha256').read() if os.path.exists(f + '.sha256') else ''
    c = subprocess.run(['/sbin/sha256sum', '-c', 'kindle-os.img.sha256'], cwd=dr, capture_output=True, text=True).returncode
    left = sorted(os.listdir(dr)); shutil.rmtree(r0); return 'GONE' in p.stdout, got == h + '  kindle-os.img\n', c, left
act = '\n'.join(functions('install-a.sh').get('d_activate', []))
test(sum_step('') == (True, True, 0, ['kindle-os.img', 'kindle-os.img.sha256']) and rising(order('install-a.sh', r'^dev d_sum_away\b', r'^put "\$IMAGE"', r'^dev d_activate\b', r'^d_sum_new "\$1"', r'>\$B/boot/enabled'))
     and 0 < act.find('sha256sum $DRIVE/kindle-os.img') < act.find('d_sum_new "$1"'),
     'install-a.sh takes the old kindle-os.img.sha256 away, sends the image, compares it on the Kindle and then writes the new one, as sha256sum prints it (kernel/RESCUE.txt)', 'install-a.sh: kindle-os.img.sha256 is not written in the order kernel/RESCUE.txt gives: %s' % (sum_step(''),))
un = '\n'.join(functions('uninstall-a.sh').get('d_files', []))
test(all('/mnt/us/kindle-os/kindle-os.img' + x + ' ' in un.replace('\n', ' ') + ' ' for x in ('.sha256', '.sha256.away')), 'uninstall-a.sh takes the checksum file away with the image', 'uninstall-a.sh leaves the checksum file')
def stamp(rule, zone, start=1):
    r0, sp, b, w, repl = awake_world(); w('/var/local/kindle-os/boot/enabled', 'on\n'); w('/var/local/kindle-os/tries', '3\n')
    if rule: w('/var/local/kindle-os/boot/tz-rule', rule + '\n')
    p = subprocess.run(['sh', b + '/boot/stage.sh'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, env={'PATH': '/bin:/usr/bin', 'TZ': 'GMT-05:30'})
    t = open(b + '/log/boot.log').read()[:19]; shutil.rmtree(r0)
    now = [subprocess.run(['date', '-r', str(int(time.time()) - k), '+%Y-%m-%d %H:%M:%S'], capture_output=True, text=True, env={'TZ': zone}).stdout.strip() for k in range(8)]
    return t in now
test(stamp('', 'UTC') and stamp('CET-1CEST,M3.5.0,M10.5.0/3', 'Europe/Berlin'), "the boot switch's log has swyr's time, not Amazon's, in the default zone and after another zone was chosen", "the boot switch's log has another time than swyr")
zr = lambda z: run('D=$2 I=$3; cp() { :; }\n' + re.search(r'^zone=.*?esac$', rd('device/stage.sh'), re.M | re.S).group() + '\necho "$RULE"', *z).stdout.strip()
r0 = tempfile.mkdtemp(); os.makedirs(r0 + '/boot'); os.makedirs(r0 + '/i/usr/share'); os.symlink('/usr/share/zoneinfo', r0 + '/i/usr/share/zoneinfo')
z1 = zr((r0 + '/x', r0, r0 + '/i')); open(r0 + '/tz', 'w').write('Europe/Berlin\n'); z2 = zr((r0 + '/x', r0, r0 + '/i')); kept = open(r0 + '/boot/tz-rule').read().strip() if os.path.exists(r0 + '/boot/tz-rule') else ''; shutil.rmtree(r0)
test(z1 == 'UTC0' and z2 == kept == 'CET-1CEST,M3.5.0,M10.5.0/3', 'it learns the rule of the chosen zone from the image and keeps it for the next start', 'the rule of the time zone is not taken from the image: %r %r %r' % (z1, z2, kept))

# 14. the scripts are written for the kernel that is there now
ks = hashlib.sha256(open(UIMG, 'rb').read()).hexdigest() if os.path.exists(UIMG) else 'none'
kr = re.search(r'^KERNEL_RIGHT=(\w+)$', rd('lib.sh'), re.M); kr = kr.group(1) if kr else ''; RN = re.search(rb'rescue \d+', open(UIMG, 'rb').read(64)) if ks != 'none' else None; RN = RN.group().decode() if RN else 'none'    # its name stands in its header
test(kr == ks and re.search(r'(?m)^  the kernel +kindle-build/kernel/out-next/uImage, sha256 %s$' % ks, rd('../kernel/gate/GATE.txt')) and '"%s"' % RN in ''.join(rd('../kernel/STATUS.txt').split('\n')[:2]), 'the kernel these scripts are written for is the one that lies there and that kernel/gate/GATE.txt names', 'the scripts, the kernel file and kernel/gate/GATE.txt do not agree: %s, %s' % (kr, ks))
for n in ('prove-kernel.sh', 'install-b.sh', 'install-d.sh'): test(rising(order(n, r'^right_kernel\b|\|\| right_kernel\b', r'^find_login\b')), n + ' takes only that kernel, and asks before it logs in', n + ' would take another kernel')
u = open(UIMG, 'rb').read() if ks != 'none' else b''
lim = dict(re.findall(r'^(RETRY|AFTER_LOGIN|DARK|WINDOW|STALE|REWRITES)=(\d+)', INIT, re.M)); pk = rd('prove-kernel.sh')
test(INIT.encode() in u and ' '.join('%s=%s' % (k, lim.get(k)) for k in ('RETRY', 'AFTER_LOGIN', 'DARK', 'WINDOW', 'STALE', 'REWRITES')) in pk, 'the rescue system in it is kernel/next/root/init, and prove-kernel.sh expects its times: %s' % lim, 'the rescue system in the kernel is another one, or prove-kernel.sh expects other times')

CHIP = tempfile.mkdtemp(); AMZ = '/Users/owner/kindle-build/fw/uImage'; OURID = '6b6f732d707741318000000000000001'; AMZID = '380c7f4e6e0041a1a03f9af1686e2334'
put_file(CHIP + '/slot-amazon', bytes(65 * 4096) + open(AMZ, 'rb').read()); put_file(CHIP + '/slot-ours', bytes(65 * 4096) + b'ours' * 4096)
for n, i in (('p1-ours', OURID), ('p1-amazon', AMZID)): put_file(CHIP + '/' + n, bytes(1080) + b'\x53\xef' + bytes(46) + bytes.fromhex(i) + bytes(4096))
put_file(CHIP + '/p1-blank', bytes(8192))
def chip(r0, slot='amazon', p1='amazon'):
    os.makedirs(r0 + '/dev', exist_ok=True)
    for a, b in (('mmcblk0', 'slot-' + slot), ('mmcblk0p1', 'p1-' + p1)): os.symlink(CHIP + '/' + b, r0 + '/dev/' + a)
def takes(f): return run('die() { echo "STOP: $*"; exit 1; }\nsum() { shasum -a 256 "$1" | cut -d" " -f1; }\nKERNEL_RIGHT=%s\nKERNEL=$1\n%s\nright_kernel && echo TAKEN' % (kr, fun('lib.sh', 'right_kernel')), f).stdout
olds = [takes(KOUT + x) for x in ('', '.rescue2', '.rescue3')]
test('TAKEN' in takes(UIMG) and all('STOP' in x and 'TAKEN' not in x for x in olds) and re.search(rb'consoleblank=0[ -~]*panic=10', u), 'that kernel is taken, the ones before it (rescue 2, 3 and 4) are refused, and it restarts after a crash (panic=10 in its command line)', 'the wrong kernel is taken: %s %s' % (takes(UIMG), olds))
# 15. item 3: can rescue write our image over Amazon's partition 1? The real functions of rescue/root/init are run here on folders.
def rescue(case):
    """returns (verdict, was partition 1 written)"""
    r0 = tempfile.mkdtemp(); us = r0 + '/us'
    for x in ('/run', '/p3/kindle-os', '/newroot/sbin', '/us/kindle-os', '/bin', '/root/.ssh', '/proc'): os.makedirs(r0 + x)
    put_file(us + '/kindle-os/kindle-os.img', 'image')
    if 'sum' in case: put_file(us + '/kindle-os/kindle-os.img.sha256', hashlib.sha256(b'image').hexdigest() + '  kindle-os.img\n')
    if 'flag' in case: put_file(us + '/RESCUE', '')
    if 'mark' in case: put_file(r0 + '/newroot/usr/sbin/kos-health', '')
    if 'tries' in case: put_file(r0 + '/p3/kindle-os/tries', '3\n')
    if 'given' in case: put_file(r0 + '/p3/kindle-os/system-is-swyr', 'x')
    if 'unheard' in case: put_file(r0 + '/p3/kindle-os/unheard', '3\n')
    if 'nodrivers' not in case: put_file(r0 + '/newroot/lib/modules/2.6.31-rt11-kos/modules.dep', 'x')
    if 'nohook' not in case: put_file(r0 + '/p3/system/fixup', '# swyr boot hook\n')
    put_file(r0 + '/proc/partitions', '1 1 1 mmcblk0p4\n')
    names = ('say', 'number', 'within', 'at', 'busy', 'verdict', 'asked_for', 'system_good', 'whose', 'rewrite_system', 'copy_back', 'decide')
    t = fun('rescue/init', *names)
    head = '\n'.join(re.findall(r'^(?:P1|P3|D|IMG|RETRY|AFTER_LOGIN|DARK|REWRITES|OURS|LOG)=.*$', INIT, re.M)).replace('P1=/dev/mmcblk0p1', 'P1=%s/p1-%s' % (CHIP, 'ours' if 'ours' in case else 'blank' if 'blank' in case else 'amazon'))
    t = re.sub(r'(?<![\w$/}])/(run|p3|newroot|mnt/us|root/|proc/part)', lambda m: r0 + ('/us' if m.group(1) == 'mnt/us' else '/' + m.group(1)), head + '\n' + t)
    stubs = '''W=0; WHO=main; SKIP=%s
uname() { echo 2.6.31-rt11-kos; }; usleep() { :; }; nap() { :; }; now() { t=9; }; sync() { :; }; umount() { :; }; open_settings() { return 0; }
mounted() { case $1 in */us|/mnt/us) return 1 ;; */newroot) %s ;; *) return 0 ;; esac; }
mount() { %s; }
mount-books() { return 0; }
chroot() { %s; }
flash-root() { echo "WRITTEN over partition 1"; : >%s/written; echo "system written, sha256 $(cut -c1-64 $1.sha256)"; }
''' % ('books' if 'skip' in case else '', 'return 1' if 'nomount' in case else 'return 0', 'return 1' if 'nomount' in case else 'return 0', 'return 1' if 'noinit' in case else 'return 0', r0)
    # usleep is a stub, so "within" has to wait for its answer by itself
    t = t.replace('while [ ! -s $wf ] && [ $n -gt 0 ]; do', 'while [ ! -s $wf ] && [ $n -gt 0 ]; do sleep 0.01;')
    # a function name with a dash is not allowed in every shell: they become programs
    for x in ('mount-books', 'flash-root'):
        m = re.search(r'^%s\(\) \{ (.*) \}$' % x, stubs, re.M); put_file(r0 + '/bin/' + x, '#!/bin/sh\n' + m.group(1).replace('return', 'exit') + '\n', True); stubs = stubs.replace(m.group(), '')
    p = run('PATH=%s/bin:/sbin:/bin:/usr/bin\n%s%s\ndecide 1' % (r0, t, stubs))
    v = open(r0 + '/run/verdict').read().strip() if os.path.exists(r0 + '/run/verdict') else 'none ' + p.stderr[-200:]
    w = os.path.exists(r0 + '/written'); shutil.rmtree(r0); return v, w
got = {c: rescue(c.split()) for c in ('sum', 'sum nomount', 'sum noinit', 'sum nomount given', 'sum nomount flag skip', 'ours sum nomount', 'ours nomount', 'ours sum nomount flag', 'ours sum nomount flag skip', 'blank sum nomount', 'blank sum nomount given', 'sum nodrivers', 'nohook', 'ours nodrivers nohook', 'mark tries', 'mark tries sum', 'mark tries nodrivers', 'unheard', 'ours unheard')}
amz = [got[c] for c in ('sum nomount', 'sum noinit', 'sum nomount given', 'sum nomount flag skip')]
test(all(not w and "Partition 1 is not swyr's, it is left alone" in v for v, w in amz), "ITEM 3: rescue never writes over Amazon's partition 1, however broken it looks, also with the .sha256 there and with the mark system-is-swyr", 'ITEM 3: rescue behaves in another way than STATUS.txt says: %s' % amz)
test(got['ours sum nomount'][1] and not got['ours nomount'][1] and 'no copy of the system' in got['ours nomount'][0] and got['blank sum nomount given'][1] and not got['blank sum nomount'][1] and 'Nothing says' in got['blank sum nomount'][0], 'ITEM 3: it repairs a partition 1 that is swyr\'s, a blank one only with the mark, and nothing without the .sha256: the second lock works too', 'ITEM 3: what rescue repairs is not what STATUS.txt says: %s' % got)
test(not got['ours sum nomount flag'][1] and got['ours sum nomount flag skip'][1], 'ITEM 3: a file RESCUE alone is no lock: when looking at the books drive hung, rescue goes on without asking for it', 'ITEM 3: the file RESCUE behaves in another way than STATUS.txt says: %s' % got)
test(got['sum'] == ('go', False) and got['ours nodrivers nohook'] == ('go', False) and 'it has no drivers for 2.6.31-rt11-kos' in got['sum nodrivers'][0] and "swyr's start script is not on partition 3" in got['nohook'][0], "ITEM 3: Amazon's system is started only with our drivers and our boot hook there", "ITEM 3: rescue starts Amazon's system when it cannot live: %s" % got)
test(got['mark tries'] == ('the last three starts did not prove good', False) and 'no drivers' in got['mark tries nodrivers'][0], "with the stand-in for kos-health and the counter at 3 rescue stays in front of Amazon's partition 1 without a file RESCUE, and without the drivers it says so first", 'the proof would not reach rescue: %s %s' % (got['mark tries'], got['mark tries nodrivers']))
test(got['unheard'] == ("Amazon's system hung in its last three starts, before swyr's start script", False) and got['ours unheard'] == ('go', False) and got['mark tries'][0].startswith('the last three'), 'after three starts of Amazon\'s system that never reached the boot switch rescue stays, with that reason, and swyr\'s own starts are not measured by that', 'rescue counts the starts in another way: %s %s' % (got['unheard'], got['ours unheard']))
rb = rd('STATUS.txt'); q = re.findall(r'^\s*init:\s\s(.*)$', rb, re.M); il = [l.strip() for l in INIT.split('\n')]
test(len(q) >= 8 and all(x.strip() in il for x in q), 'STATUS.txt: the %d lines of kernel/next/root/init it rests on are really there' % len(q), 'STATUS.txt quotes lines of kernel/next/root/init that are not there: %s' % [x for x in q if x.strip() not in il])
def sumfile(where, *steps, slot='amazon', p1='amazon'):
    r0 = tempfile.mkdtemp(); chip(r0, slot, p1); f = r0 + '/mnt/us/kindle-os/kindle-os.img'; put_file(f, 'image'); h = hashlib.sha256(b'image').hexdigest(); put_file(f + '.sha256', h + '  kindle-os.img\n')
    put_file(r0 + '/proc/mounts', 'x /mnt/us vfat rw 0 0\n'); put_file(r0 + '/proc/sys/vm/drop_caches', '')
    for x, c in (('hostname', 'echo ' + where), ('sync', ':'), ('mount-books', 'echo "$1" >>%s/books' % r0)): put_file(r0 + '/bin/' + x, '#!/bin/sh\n' + c + '\n', True)
    s = rd('device/image-sum.sh').replace('PATH=', 'PATH=%s/bin:/sbin:' % r0).replace('F=/mnt/us', 'F=%s/mnt/us' % r0).replace('/proc/', r0 + '/proc/').replace('if=/dev/', 'if=%s/dev/' % r0); out = []
    for st in steps:
        if st == 'other image': open(f, 'w').write('another'); continue
        p = run(s, *st.replace('SUM', h).split()); out.append((p.returncode, os.path.exists(f + '.sha256')))
    books = open(r0 + '/books').read().split() if os.path.exists(r0 + '/books') else []; shutil.rmtree(r0); return out, books
test(sumfile('kindle', 'away', 'away', 'back', 'back') == ([(0, False), (0, False), (0, True), (0, True)], []) and sumfile('kindle-rescue', 'away', 'back SUM') == ([(0, False), (0, True)], ['rw', 'off', 'rw', 'off']) and sumfile('kindle', 'away', 'other image', 'back')[0] == [(0, False), (3, False)],
     'the checksum file goes away and comes back, in Amazon\'s system and in rescue, and never comes back beside another image', 'device/image-sum.sh does not do what it says')
test(rising(order('install-b.sh', r'^image_sum away\b.*\|\| die', r'^step prepare$')) and 'image_sum back' not in rd('install-b.sh') and re.search(r'^\t+\[ ! -e /mnt/us/kindle-os/kindle-os\.img\.sha256 \] \|\| no', fun('device/write-slot.sh', 'gate'), re.M) and fun('device/write-slot.sh', 'gate').find('.sha256 ] || no') < fun('device/write-slot.sh', 'gate').find('/bin/sh $B/gate/gate-slot.sh'),
     'install-b.sh puts the checksum file away before it writes the kernel, refuses if it is still there, and does not bring it back', 'install-b.sh leaves rescue a way to write over Amazon\'s partition 1')
test(re.search(r'^\[ \$STAGE = A \] \|\| .*mv -f \$R/mnt/us/\$IMAGE\.sha256 \$R/mnt/us/\$IMAGE\.sha256\.away$', rd('device/stage.sh'), re.M), 'the boot switch, which runs only in front of Amazon\'s partition 1, puts it away again at every start under our kernel', 'the boot switch does not look after the checksum file')
wr = [l.strip() for l in functions('install-c.sh').get('write_root', [])]; at = lambda pat: next((i for i, l in enumerate(wr) if re.search(pat, l)), 10**6)
test(at(r'^image_sum away \|\| die') < at(r'flash-root -') < at(r'the partition does not hold') < at(r'\[ -n "\$RESTORE" \] \|\| image_sum back "\$\(sum "\$1"\)"') < at(r'leave-rescue') < 10**6, 'install-c.sh brings it back only after partition 1 was read back as swyr, and on --restore puts it away before Amazon\'s system is written', 'install-c.sh: the checksum file comes and goes at the wrong moment')
test('image_sum back' in rd('uninstall-b.sh') and "grep -a -q 'NAME=swyr'" in rd('lib.sh') and "grep -a -q 'kos-health'" not in rd('install-c.sh'), 'uninstall-b.sh brings it back once Amazon\'s kernel is in the slot, and install-c.sh does not take the proof\'s stand-in for a sign of swyr', 'uninstall-b.sh or install-c.sh is not in line with the proof')

# 16. the kernel proof. The whole script runs against a pretend Kindle: a folder with the device's files, a clock of its own, and
#     the rules of rescue, the boot switch and the watchdog for what comes after which start. The d_ functions are the real ones.
# what device/no-sleep.sh needs of a pretend Kindle: a cover over /sys/power/state is a line in /proc/mounts, and swyr's own hold a file
def hold_bin(r0, swyr=True, lease=False):
    for x, c in (('mount', 'case "$1 $2 $3" in "-o bind /dev/null") echo "null $4 devtmpfs rw 0 0" >>$M/proc/mounts; echo cover >>$M/holds ;; esac'), ('umount', 'if [ "$1" = -l ]; then shift; elif [ -e $M/busy ]; then echo "umount: cannot umount $1: Device or resource busy" >&2; exit 1; fi; grep -v " $1 " $M/proc/mounts >$M/mounts.new; cat $M/mounts.new >$M/proc/mounts'), ('setsid', 'exec "$@"' if lease else ':')): put_file(r0 + '/bin/' + x, '#!/bin/dash\nM=%s\n%s\n' % (r0, c), True)
    if swyr: put_file(r0 + '/usr/sbin/kos-hold', '#!/bin/dash\nM=%s\ncase $1 in on) case $2 in *[!0-9]*) echo "for how many seconds?" >&2; exit 2 ;; esac; n=$2; shift 2; echo "$(($(cut -d. -f1 $M/proc/uptime) + n)) $*" >$M/run/kos/hold; set -- on $n; echo "swyr $2" >>$M/holds; echo "on: no sleep for $2 s more" ;; off) rm -f $M/run/kos/hold; echo "off: sleep is as it was set" ;; esac\n' % r0, True)
def held(r0): return os.path.exists(r0 + '/run/kos/hold') or ' %s/sys/power/state ' % r0 in open(r0 + '/proc/mounts').read()
SIDE = os.environ.get('KOS_CHECK_OLD', D)	# another install folder, to see these trials fail on it
WORLD = r'''
M=__R__; KOS_BUILD=__BUILD__; SAVE_ROOT=$M/save; KOS_KEY2=$M/key2
clock() { cat $M/clock; }
sleep() { echo $(($(cat $M/clock) + $1)) >$M/clock; tick; }
is() { [ "$(cat $M/state)" = "$1" ]; }
later() { echo "$(($(cat $M/clock) + $1)) $2" >$M/event; }
feed() { echo $1 >$M/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed; }
poke() {	# our kernel did something to partition 4 that it should not
	d=$M/dev/mmcblk0p4
	case "$(cat $M/case)" in
	"p4 count in $1") $M/bin/start-note put looks "books 1" ;;
	"p4 screen in $1") $M/bin/start-note put screen "screen 1" ;;
	"p4 table in $1") printf x | dd of=$d bs=1 seek=470 conv=notrunc 2>/dev/null ;;
	"p4 volume in $1") printf x | dd of=$d bs=1 seek=8292 conv=notrunc 2>/dev/null ;;
	"p4 bytes in $1") printf x | dd of=$d bs=1 seek=100 conv=notrunc 2>/dev/null ;;
	"p4 gone in $1") mv $d $d.gone ;;
	"p4 note-off in $1") echo "partition 4 cannot be read" >$M/var/local/kindle-os/start-note-off ;;
	esac
}
enter() {	# a system is up
	rm -f $M/armed $M/run/kos/proof-word $M/noway $M/run/leaving $M/slow $M/slowfb $M/asleep $M/prevent $M/var/run/kindle-owner-awake
	for x in $M/run/kos/jobs-awake/* $M/var/run/jobs-awake/*; do [ ! -f "$x" ] || rm "$x"; done
	rm -f $M/run/kos/hold $M/run/kos/hold-before $M/run/kos/job-awake $M/var/run/kos-job-awake; [ ! -s $M/proc/mounts ] || $M/bin/umount $M/sys/power/state
	echo $1 >$M/state; cat $M/clock >$M/since; rm -f $M/event $M/run/kos/boot.env $M/run/kos/healthy $M/run/button
	echo "id$(cat $M/clock)" >$M/proc/sys/kernel/random/boot_id; echo "$1 $(cat $M/clock)" >>$M/history
	case $1 in
	amazon) echo kindle >$M/h; echo 2.6.31-rt11-lab126 >$M/u; echo "Kindle 5.6.1.1 (x)" >$M/etc/prettyversion.txt ;;
	rescue) $M/bin/start-note put looks "settings 1"; $M/bin/start-note put looks ""; echo "0 left #6" >$M/var/local/kindle-os/kernel-starts; poke rescue; cp $M/fb.$2 $M/dev/fb0; cp $M/why.$2 $M/run/why; echo $2 >$M/reason; feed 0; echo kindle-rescue >$M/h; echo 2.6.31-rt11-kos >$M/u; rm -f $M/etc/prettyversion.txt; cat $M/clock >$M/quiet; echo 600 >$M/limit
		[ "$(cat $M/case)" != "slow look" ] || { : >$M/run/why; cp $M/fb.slow $M/dev/fb0; echo 0 >$M/slow; } ;;
	swyrA|swyrB) echo swyr >$M/h; rm -f $M/etc/prettyversion.txt; echo KOS_STAGE=A >$M/run/kos/boot.env; : >$M/run/kos/healthy; echo 1 >$M/var/local/kindle-os/tries
		if [ $1 = swyrA ]; then echo 2.6.31-rt11-lab126 >$M/u; else
			echo 2.6.31-rt11-kos >$M/u; rm -f $M/var/local/kindle-os/unheard; feed always; poke swyr
			# the restart job sees the word and gives the start 30 minutes, then the chip acts
			case "$(cat $M/case)" in "no word") feed 250; later 420 off ;; *) echo always >$M/run/kos/proof-word; feed 1800; later 1927 off
				case "$(cat $M/case)" in *"read only") ;; *) ! grep -q 'mnt/us/BOOT_STOCK' $M/etc/upstart/kos-proof.conf || : >$M/mnt/us/BOOT_STOCK ;; esac ;; esac
			[ "$(cat $M/case)" != "swyr has no cable" ] || : >$M/noway
			f=$M/sys/devices/system; case "$(cat $M/case)" in *"light gone under ours") rm -f $f/fl_tps6116x/fl_tps6116x0/fl_intensity ;; *"light elsewhere under ours") mkdir -p $f/fl_other/fl_other0; [ ! -e $f/fl_tps6116x/fl_tps6116x0/fl_intensity ] || mv $f/fl_tps6116x/fl_tps6116x0/fl_intensity $f/fl_other/fl_other0/; echo 7 >$f/fl_other/fl_other0/fl_intensity ;; esac
		fi
		if [ "$1 $(cat $M/case)" = "swyrB blank screen" ]; then /bin/dd if=/dev/zero of=$M/dev/fb0 bs=768 count=1024 2>/dev/null; else cp $M/fb.counter $M/dev/fb0; fi
		printf 'mxc_epdc_fb 1 0\nar6003 1 0\n' >$M/proc/modules; [ "$1 $(cat $M/case)" = "swyrB no touch" ] || echo "cyttsp 1 0" >>$M/proc/modules ;;
	esac
}
power_on() {	# Amazon's kernel is in the slot, so this is what every restart leads to
	count=$(cat $M/var/local/kindle-os/tries 2>/dev/null || echo 0)
	if [ -e $M/mnt/us/BOOT_STOCK ] || [ "$count" -ge 3 ]; then later 60 amazon; else later 60 swyrA; fi
	echo dark >$M/state
}
tick() {
	n=$(cat $M/clock)
	if [ -s $M/event ]; then read at what <$M/event; [ $n -lt $at ] || case $what in
		kernel) if [ -e $M/mnt/us/RESCUE ]; then echo RESCUE >>$M/history; enter rescue counter; echo 99999999 >$M/limit
			elif [ ! -s $M/lib/modules/2.6.31-rt11-kos/modules.dep ] && [ "$(cat $M/case)" != "guard B is blind" ]; then enter rescue drivers
			elif [ -e $M/usr/sbin/kos-health ] && [ "$(cat $M/var/local/kindle-os/tries 2>/dev/null)" -ge 3 ]; then enter rescue counter
			elif [ "$(cat $M/case)" = "rescue stays" ]; then enter rescue counter
			elif [ -e $M/mnt/us/BOOT_STOCK ]; then rm -f $M/event; power_on
			elif echo 1 >$M/var/local/kindle-os/unheard; [ "$(cat $M/case)" = "Amazon hangs" ]; then rm -f $M/event; echo "Amazon hangs" >>$M/history; later 420 off
			elif [ "$(cat $M/case)" = "swyr fails" ]; then echo 3 >$M/var/local/kindle-os/tries; : >$M/mnt/us/BOOT_STOCK; rm -f $M/event; later 900 off
			elif case "$(cat $M/case)" in "rescue opens "*) [ ! -e $M/opened ] ;; *) false ;; esac; then	# on its way to swyr, its login is open and it has no reason to stay
				: >$M/opened; enter rescue counter; rm $M/run/why; w=$(cat $M/case); later ${w##* } kernel
			else rm -f $M/opened; enter swyrB; fi ;;
		off) rm -f $M/event; power_on ;;
		jump) rm -r $M/proc/77; echo dark >$M/state; rm -f $M/event; later 60 kernel ;;
		*) enter $what ;;
		esac; fi
	if is swyrB && [ "$(cat $M/case)" = "swyr stops" ] && [ $((n - $(cat $M/since))) -ge 30 ]; then : >$M/noway; fi
	if is swyrB; then case "$(cat $M/case)" in "our kernel dies"*|"round 2 dies"*) d=$(cat $M/case); d=${d##* }; case $d in *[!0-9]*) d=100 ;; esac; case "$(cat $M/case) $(grep -c '^swyrB' $M/history)" in "round 2 dies"*" 2"|"our kernel"*) ;; *) d=99999 ;; esac; if [ $((n - $(cat $M/since))) -ge $d ]; then echo dark >$M/state; echo "our kernel dies $n" >>$M/history; later 10 off; fi ;; esac; fi
	if is rescue; then
		[ ! -e $M/armed ] || [ $((n - $(cat $M/since))) -lt 1500 ] || : >$M/run/button
		if [ -e $M/run/button ] || [ $((n - $(cat $M/quiet))) -ge $(cat $M/limit) ]; then
			rm -f $M/run/button; case "$($M/bin/start-note get looks)" in *" 3") $M/bin/start-note put looks "books 2" ;; esac; [ "$(cat $M/reason)" = drivers ] || echo 2 >$M/var/local/kindle-os/tries; echo 0 >$M/var/local/kindle-os/rescue-dark; power_on
		fi
	fi
	case $(cat $M/state) in swyr*) [ $((n - $(cat $M/since))) -lt 320 ] || rm -f $M/var/local/kindle-os/tries ;; esac
	if [ -e $M/reboot ]; then rm -f $M/reboot; [ -e $M/mnt/us/kindle-os/kindle-os.img.sha256 ] && echo there >>$M/offs || echo away >>$M/offs
		if [ "$(cat $M/state) $(cat $M/case)" = "swyrB slow restart" ]; then echo dark >$M/state; later 150 off
		elif rm -f $M/repaired; case "$(cat $M/state) $(cat $M/case) $(grep -c '^swyrB' $M/history)" in "swyrB "*"restart crashes late "*|"swyrB "*"one crashes late 1") ;; "swyrB "*"restart crashes early "*) : >$M/repaired; false ;; *) false ;; esac; then echo dark >$M/state; later 10 off	# panic=10
		else power_on; fi; fi
	if [ -e $M/hung ]; then rm -f $M/hung; echo hung >$M/state; echo "hung $n" >>$M/history; later 127 off; fi
	if [ -e $M/crashed ]; then rm -f $M/crashed; echo dark >$M/state; echo "crashed $n" >>$M/history; [ "$(cat $M/case)" = "crash waits" ] && later 137 off || later 12 off; fi
	case "$(cat $M/state) $(cat $M/case)" in
	"amazon no job") ;;
	amazon*"falls asleep") [ $((n - $(cat $M/since))) -lt 600 ] || : >$M/asleep ;;
	amazon*) [ $((n - $(cat $M/since))) -lt 308 ] || echo "308 s after power on: preventScreenSaver set, code 0" >$M/var/run/kindle-owner-awake ;;
	esac
	if [ -s $M/slowfb ] && [ $n -ge $(($(cat $M/slowfb) + 6)) ]; then rm -f $M/slowfb; cp $M/fb.$(cat $M/reason) $M/dev/fb0; fi
	if is rescue && [ -e $M/run/leaving ] && [ "$(cat $M/case)" = "cable dies" ]; then : >$M/nocable; fi
	if [ -e $M/chip-now ]; then rm -f $M/chip-now; echo dark >$M/state; echo "chip sum=$([ -e $M/mnt/us/kindle-os/kindle-os.img.sha256 ] && echo there || echo away)" >>$M/history; [ "$(cat $M/case)" = "chip dead" ] && later 150 off || later 80 off; fi
	if [ -e $M/kexec-now ] && [ "$(cat $M/case)" = "login breaks" ]; then rm -f $M/kexec-now; mkdir $M/proc/77; printf '/bin/sh\0/dev/shm/kos-kexec/kexec-boot\0--now\0' >$M/proc/77/cmdline; echo "kexec moving" >>$M/history; later 40 jump; fi
	if [ -e $M/kexec-now ]; then rm -f $M/kexec-now; echo dark >$M/state; echo "kexec sum=$([ -e $M/mnt/us/kindle-os/kindle-os.img.sha256 ] && echo there || echo away) net=$([ -e $M/etc/upstart/kos-proof.conf ] && echo on || echo off)" >>$M/history
		case "$(cat $M/case)" in "hangs early") later 90 off ;; "no cable network") later 60 kernel; : >$M/nousb ;; *) later 60 kernel ;; esac; fi
}
mac_awake() { : ; }
port_open() { [ ! -e $M/nocable ] && [ ! -e $M/asleep ] || return 1; case $(cat $M/state) in amazon|swyr*) [ ! -e $M/noway ] ;; rescue) [ ! -e $M/nousb ] ;; *) return 1 ;; esac; }
wifi_open() { [ ! -e $M/asleep ] || return 1; case "$(cat $M/case)" in *away*|*"no login over wifi"*) return 1 ;; esac; case $(cat $M/state) in amazon|swyrA) ;; swyrB) [ ! -e $M/noway ] ;; *) return 1 ;; esac; }
reached() { if [ "$KOS_HOST" = "$KOS_WIFI" ]; then wifi_open; else port_open; fi; }
try_login() {
	KOS_PORT=2223
	for KOS_HOST in $KOS_HOSTS; do reached || continue
	case "$KOS_ALIAS" in kindle-rescue) is rescue || return 1; clock >$M/quiet; echo 3600 >$M/limit ;; *) ! is rescue || return 1 ;; esac
	echo "login $KOS_HOST" >>$M/logins; kssh "$FIRST_WORDS"; return; done
	return 1
}
kssh() {
	reached || { tick; return 255; }
	lead=; ! is rescue || [ -e $M/run/leaving ] || lead=1
	echo "$(($(clock) - $(cat $M/since))).0 1" >$M/proc/uptime
	echo $(clock) >$M/sys/class/rtc/rtc0/since_epoch
	if grep -q kos $M/u; then banner "$KERNEL"; else echo "Linux version 2.6.31-rt11-lab126"; fi >$M/proc/version
	case "$*" in
	true) ! grep -q "refuse $KOS_KEY" $M/case ;;
	'/bin/sh -s --'*) shift 3; perl -pe "$SWAP" | /bin/dash -s -- "$@" ;;
	'/bin/sh '*add-drivers.sh*) echo index >$M/lib/modules/2.6.31-rt11-kos/modules.dep; echo "drivers in place" ;;
	*'skip=65 count=1184'*) echo "898a5d0d2c0903643b1149c1f134be89  -" ;;
	'cat /proc/version') if grep -q kos $M/u; then banner "$KERNEL"; else echo "Linux version 2.6.31-rt11-lab126"; fi ;;
	*) printf '%s\n' "$*" | perl -pe "$SWAP" >$M/cmd; PATH=$M/bin:$PATH /bin/dash $M/cmd ;;
	esac
	r=$?
	if [ -n "$lead" ]; then if [ -e $M/run/leaving ]; then echo "first leave" >>$M/history; else echo "first other" >>$M/history; fi; fi
	case "$(cat $M/case) $*" in "login breaks "*d_go*) r=255 ;; "script ends "*d_word*) kill -TERM $$ ;; esac
	k=0; case "$*" in *d_hang*) k=hung ;; *d_crash*) k=crashed ;; *d_stock*|*d_restart*|*'; reboot'*) k=reboot ;; esac		# they do it 2 s after the login is gone
	j=0; while [ $k != 0 ] && [ ! -e $M/$k ] && [ $j -lt 1000 ]; do j=$((j + 1)); /bin/sleep 0.02; done
	tick
	return $r
}
SWAP='s#\bP=;#P='$M';#; s#\bkill -9 #'$M'/bin/killed #; s#\( sleep 1500; : >/run/button \)#( : >'$M'/armed )#; s#dd if=/dev/zero .*/run/fill#: >'$M'/crashed#; s#PATH=/#PATH='$M'/bin:/sbin:/#; s#(?<![\w\$\}/.])/(mnt/us|var/local|var/run|usr/sbin/kos|etc/upstart|etc/pretty|etc/crontab|run/|proc/|sys/|dev/shm|dev/fb0|dev/mmcblk0|init\b|data\b)#'$M'/$1#g; s#'$M'/data\b#'$M'/var/local/kindle-os#g'
'''
# swyr's kos-wifi, as much as device/wifi-state.sh asks of it. Three networks are there, the saved one only when the case says so
KOSWIFI = r'''#!/bin/sh
M=%s; c="$(cat $M/state) $(cat $M/case)"
case $1 in
saved) case "$c" in *"none saved"*) ;; *) echo "486f6d654e6574 0" ;; esac ;;
scan) echo OK; echo scan >>$M/scans ;;
results) echo "bssid / frequency / signal level / flags / ssid"
	case "$c" in *"nothing heard"*|swyrB*"deaf under ours"*) exit 0 ;; esac
	printf '02:00:00:00:00:0%%s\t2412\t-60\t[WPA2-PSK-CCMP][ESS]\t%%s\n' 1 One 2 'HomeNet 2' 3 '\\x00'
	case "$c" in *"home in reach"*) h=1 ;; *"home at the third start"*) [ $(grep -c "^swyrA" $M/history) -lt 3 ] || h=1 ;; esac
	[ -z "${h:-}" ] || printf '02:00:00:00:00:04\t2412\t-60\t[WPA2-PSK-CCMP][ESS]\tHomeNet\n' ;;
failed) case "$c" in *"chip failed"*|swyrB*"chip fails under ours"*) exit 0 ;; esac; exit 1 ;;
status) case "$c" in *"no supplicant"*) echo "Failed to connect to non-global ctrl_ifname: wlan0" ;; *) echo "wpa_state=SCANNING" ;; esac ;;
esac
'''
RTEXT = ('#swyr rescue', '', 'Why: the last three starts did not prove good.', '', 'It tries a normal start by itself after 10 minutes, again and again. To try now, press the power button.', '',
         'Without power from the cable it switches off after 30 minutes.', '', 'To log in, connect the USB cable to the Mac. Address 192.168.15.244, port 2223:', '', 'ssh -i ~/.ssh/kindle-login-owner -p 2223 root@192.168.15.244', '', 'To leave rescue, run there: leave-rescue')
FONT = '/Users/owner/kindle-build/kernel/rescue/font/font_8x16.c'
def draw(text, xres=758, stride=768, yres=1024):
    """what kernel/rescue/screen-text.c leaves in the frame buffer, line by line the same steps"""
    s = re.sub(r'/\*.*?\*/', '', open(FONT, encoding='latin1').read(), flags=re.S); fd = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]{2}\b', s[s.index('fontdata_8x16[FONTDATAMAX]'):])]
    fb = bytearray(b'\0' * (stride * yres)); y = 48
    for a in text:
        z, x = 2, 40
        if a[:1] == '#': z, a = 5, a[1:]
        for i, c in enumerate(a):
            word = 1 + len(a[i + 1:].split(' ')[0]) if c == ' ' else 1
            if x + word * 8 * z > xres - 24:
                x = 40 - (8 * z if c == ' ' else 0); y += 17 * z
                if c == ' ': x += 8 * z; continue
            for r in range(16 * z):
                for b in range(8 * z):
                    if fd[ord(c) * 16 + r // z] & (0x80 >> (b // z)) and x + b < xres and y + r < yres: fb[(y + r) * stride + x + b] = 255
            x += 8 * z
        y += 20 * z
    return bytes(fb)
def pretend_kernel(panic):
    """the kernel the scripts are written for, from the build folder, with or without panic=10 in its command line, and valid checksums. A copy, so a build that runs meanwhile does not matter"""
    o = os.path.dirname(UIMG); k = u
    for x in sorted(os.listdir(o)) if os.path.isdir(o) else []:
        if x.startswith('uImage') and hashlib.sha256(open(o + '/' + x, 'rb').read()).hexdigest() == kr: k = open(o + '/' + x, 'rb').read()
    m = re.search(rb'consoleblank=0[ -~]*', k[64:]); t = re.sub(rb'panic=\d+', lambda q: b' ' * len(q.group()), m.group())
    if panic: t = t.replace(b'user_debug=0x1', b'panic=10      ')
    d = k[64:64 + m.start()] + t + k[64 + m.end():]; h = k[:4] + bytes(4) + k[8:24] + zlib.crc32(d).to_bytes(4, 'big') + k[28:64]
    return h[:4] + zlib.crc32(h).to_bytes(4, 'big') + h[8:] + d
PK = {x: pretend_kernel(x) for x in (True, False)}
FB = {'counter': draw(RTEXT), 'drivers': draw([x.replace('the last three starts did not prove good', "Amazon's system cannot run under this kernel, it has no drivers for 2.6.31-rt11-kos") for x in RTEXT]), 'slow': draw(('#swyr', '', 'Checking the settings partition', '', 'Then it starts by itself.'))}
ROWS = [('rescue', 'PASS')] * 3 + [(k, 'PASS') for k in ('guard', 'hang', 'crash', 'alone')]
# 8192 bytes as they are on the Kindle, then the start of the volume. Then what can be wrong with them: name, byte, new bytes
P4GOOD = bytes(450) + bytes.fromhex('0b03d0ff10000000f0af2a00') + bytes(48) + b'\x55\xaa' + bytes(7680) + b'\xeb\x58\x90' + b'MSDOS5.0\x00\x02' + bytes(497) + b'\x55\xaa' + bytes(512)
P4BAD = {'count': (('', 4096, b'swyr note books 3\n'),), 'foreign': (('', 4096, b'something'),), 'near': (('', 1024, b'x'),), 'table': (('', 466, b'\x0b'),), 'start': (('', 454, b'\x08'),), 'volume': (('', 8192, b'\0\0\0'),), 'jump': (('', 0, b'\xeb\x3c\x90'),), 'fat': (('', 54, b'FAT16'),), 'fat32': (('', 82, b'FAT32'),), 'sectors': (('', 11, b'\0\2'),), 'torn': (('', 4608, b'swyr no'),)}
def world(case='', image='', tries=None, system=False, chip_seen='yes', rows=ROWS):
    r0 = tempfile.mkdtemp(); R = lambda p, t='', x=False: put_file(r0 + p, t, x)
    for x in ('/run/kos', '/var/run', '/save', '/dev/shm', '/tmp'): os.makedirs(r0 + x)
    chip(r0, 'ours' if case == 'slot is ours' else 'amazon', 'ours' if case == 'guard A is blind' else 'amazon'); put_file(r0 + '/var/local/system/fixup', '#!/bin/sh\n# swyr boot hook\n' if case != 'no hook' else '#!/bin/sh\n')
    inst = r0 + '/project/install'; shutil.copytree(SIDE, inst, ignore=shutil.ignore_patterns('*.txt'))
    b = r0 + '/build'
    kern = PK[case != 'no panic']; kh = hashlib.sha256(kern).hexdigest(); put_file(b + '/kernel/out-next/uImage', kern); os.utime(b + '/kernel/out-next/uImage', (time.time() - 86400,) * 2); put_file(b + '/kernel/out-next/SHA256SUMS', kh + '  uImage\n')
    for a in ('kernel/out-next/modules', 'kernel/rescue/font', 'kernel/rescue/host_ed25519.pub'):
        os.makedirs(os.path.dirname(b + '/' + a), exist_ok=True); os.symlink('/Users/owner/kindle-build/' + a, b + '/' + a)
    img = b'image ' + image.encode(); put_file(b + '/out/kindle-os.img', img); h = hashlib.sha256(img).hexdigest()
    md = b + '/kernel/out-next/modules'; mods = [os.path.join(p, f) for p, _, fs in os.walk(md, followlinks=True) for f in fs if f.endswith('.ko')]
    put_file(b + '/out/MANIFEST.txt', 'sha256 %s kindle-os.img\n' % h + ''.join('644 1 %s %s\n' % (hashlib.sha256(open(f, 'rb').read()).hexdigest() if case != 'other drivers' else 'e' * 64, f[len(md):]) for f in mods))
    put_file(r0 + '/mnt/us/kindle-os/kindle-os.img', img); R('/mnt/us/kindle-os/kindle-os.img.sha256', h + '  kindle-os.img\n')
    R('/proc/board_id', '00A1\n'); R('/proc/cpuinfo', 'MX50 YOSHIME\n'); R('/proc/mounts', '/dev/loop0 %s/mnt/us vfat rw 0 0\n' % r0); R('/proc/sys/kernel/random/boot_id'); R('/proc/sys/kernel/panic', '10\n'); R('/proc/sys/kernel/panic_on_oops', '1\n'); R('/proc/sys/vm/panic_on_oom', '0\n'); R('/proc/sys/vm/drop_caches')
    R('/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed', '0\n'); R('/proc/9999991/cmdline', 'usleep\x0010000000\0'); R('/proc/9999991/status', 'Name:\tusleep\nPPid:\t9999990\n'); R('/lib/modules/2.6.31-rt11-kos/modules.dep', 'old\n')
    for k, y in (('counter', 'the last three starts did not prove good'), ('drivers', "Amazon's system cannot run under this kernel, it has no drivers for 2.6.31-rt11-kos")): R('/why.' + k, y + '\n'); R('/fb.' + k, FB[k])
    R('/fb.slow', FB['slow'])
    p4 = bytearray(P4GOOD); w = case[10:] if case.startswith('p4 before ') else ''
    for k, at, y in P4BAD.get(w, ()): p4[at:at + len(y)] = y
    R('/dev/mmcblk0p4', bytes(p4)[:4096 if w == 'short' else None]); R('/bin/start-note', rd('../kernel/next/root/sbin/start-note').replace('#!/bin/busybox sh', '#!/bin/sh').replace('| wc -c)', "| wc -c | tr -d ' ')").replace('${KOS_BOOKSDEV:-/dev/mmcblk0p4}', '%s/dev/mmcblk0p4; KOS_BOOKSDEV=x' % r0), True)
    R('/bin/leave-rescue', '#!/bin/sh\nM=%s\nrm -f $M/var/local/kindle-os/tries; $M/bin/start-note clear; echo "leave-rescue" >>$M/history; : >$M/reboot\n' % r0, True)
    R('/sys/block/mmcblk0/mmcblk0p1/start', '65536\n'); R('/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity', '80%\n'); R('/sys/devices/platform/aplite_charger.0/connected', '1\n')
    R('/sys/class/graphics/fb0/stride', '768\n'); R('/sys/class/graphics/fb0/pan', '0,0\n'); R('/run/screen.done'); R('/init', INIT.replace('P1=/dev/', 'P1=%s/dev/' % r0))
    R('/var/local/kindle-os/boot/stage.sh', rd('device/stage.sh')); R('/var/local/kindle-os/boot/enabled', 'on\n'); R('/var/local/kindle-os/trust-boot', 'x\n'); R('/var/local/kindle-os/log/boot.log', 'the log\n')
    R('/var/local/kindle-owner-spare/stay-awake', '', True); R('/etc/crontab/root', '*/2 * * * * [ ! -x /var/local/kindle-owner-spare/start ] || /var/local/kindle-owner-spare/start\n'.replace('/var', r0 + '/var')); os.makedirs(r0 + '/etc/upstart'); os.makedirs(r0 + '/usr/sbin')
    for x in ('usr', 'lib', 'etc/upstart', 'var/local'): os.makedirs(os.path.dirname(r0 + '/run/kos/stock/' + x), exist_ok=True); os.symlink(r0 + '/' + x, r0 + '/run/kos/stock/' + x)
    R('/run/kos/stock/etc/prettyversion.txt', 'Kindle 5.6.1.1 (x)\n')
    R('/key2', 'k'); R('/case', case + '\n'); R('/clock', '1000\n'); R('/since', '0\n'); R('/sys/class/rtc/rtc0/since_epoch', '1000\n'); R('/history')
    R('/save/kernel-proof.txt', ''.join(time.strftime('%F %T') + ' | %s | %s | %s | pretend boot=p%d | x\n' % (kh, k, x, i) for i, (k, x) in enumerate(rows)) if system else ''); R('/proc/bus/input/devices', 'N: Name="cyttsp"\n'); fl = '/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity'
    if 'no light' not in case: R(fl, '3\n' if 'plain light' in case else 'FrontLight(Intensity) = 1\n')
    R('/save/stages.txt', '2026-12-24 00:00:00 | A | confirmed | pretend\n')
    for x, c in (('hostname', 'cat $M/h'), ('uname', 'cat $M/u'), ('mount', ':'), ('sync', ':'), ('reboot', ': >$M/reboot'), ('sleep', '[ ! -e $M/slow ] || { n=$(($(cat $M/slow) + $1)); echo $n >$M/slow; [ $n -lt 100 ] || { rm $M/slow; cp $M/why.$(cat $M/reason) $M/run/why; cp $M/clock $M/slowfb; }; }'), ('killed', '[ "$*" = 9999990 ] && : >$M/hung'), ('mount-books', ':'), ('timeout', 'shift 2; "$@"'), ('lipc-set-prop', 'case "$(cat $M/case)" in *"falls asleep") exit 1 ;; esac; echo $3 >$M/prevent'), ('lipc-get-prop', 'cat $M/prevent'), ('dmesg', 'echo "a message"; echo "ssid=secret"; [ ! -e $M/repaired ] || echo "<6>EXT3-fs: recovery complete."'), ('ip', 'case "$(cat $M/state) $(cat $M/case)" in "swyrB no wifi"|*"no wifi now"|*away*) ;; *) echo "    inet 192.0.2.10/24 brd x" ;; esac'), ('ifconfig', 'case "$(cat $M/case)" in *away*) ;; *) echo "   inet addr:192.0.2.10  Bcast:x" ;; esac')): R('/bin/' + x, '#!/bin/sh\nM=%s\n%s\n' % (r0, c), True)
    hold_bin(r0); os.makedirs(r0 + '/sys/class/net/wlan0'); R('/usr/sbin/kos-wifi', KOSWIFI % r0, True)
    if 'wifi off' in case: R('/run/kos/wifi-off')
    if 'left over' in case: R('/mnt/us/BOOT_STOCK'); R('/usr/sbin/kos-health')
    if 'no cable power' in case: R('/sys/devices/platform/aplite_charger.0/connected', '0\n')
    R('/kexec/kexec-boot', '#!/bin/sh\n[ "$1" != --check ] || { echo "check passed"; exit 0; }\nM=%s\ncase "$1" in --system) : >$M/kexec-now; echo "log of start $(grep -c "^kexec" $M/history)" >$M/var/local/kexec-boot.log ;; --chip) : >$M/chip-now ;; --chip-result) [ "$(cat $M/case)" != "chip dead" ] || { echo "chip: NOT PROVEN, the script restarted the Kindle, not the chip"; exit 1; }; t=$(($(cat $M/clock) - $(cat $M/since))); echo "asked $t awake=$([ -e $M/var/run/kindle-owner-awake ] && echo yes || echo no)" >>$M/history; [ $t -lt 48 ] || { echo "chip: NOT PROVEN, the clock was set"; exit 1; }; echo "chip: PASSED, this start began 17 seconds after the record" ;; esac\n' % r0); R('/kexec/kos-kexec', 'x'); R('/kexec/kos_kexec.ko', 'x')
    tools = hashlib.sha256(b''.join(open(r0 + '/kexec/' + x, 'rb').read() for x in ('kexec-boot', 'kos-kexec', 'kos_kexec.ko'))).hexdigest()[:12]
    if chip_seen != 'no' and case != 'chip not proven':
        with open(r0 + '/save/kernel-proof.txt', 'a') as f0: f0.write(time.strftime('%F %T') + ' | %s | chip | PASS | pretend kindle=%s tools=%s | x\n' % (kh, hashlib.sha256(b'00A1\n').hexdigest()[:12] if chip_seen != 'other Kindle' else 'e' * 12, tools if chip_seen != 'other tools' else 'e' * 12))
    if case == 'moving': R('/proc/77/cmdline', '/bin/sh\0/dev/shm/kos-kexec/kexec-boot\0--now\0'); R('/mnt/us/BOOT_STOCK')
    with open(inst + '/lib.sh', 'a') as f: f.write(WORLD.replace('__R__', r0).replace('__BUILD__', b) + 'KERNEL_RIGHT=%s\n' % kh)
    s = open(inst + '/prove-kernel.sh').read(); open(inst + '/prove-kernel.sh', 'w').write(s.replace('caffeinate -ims', ': caffeinate'))
    if tries: R('/var/local/kindle-os/tries', tries)
    subprocess.run(['/bin/sh', '-c', '. "$1/lib.sh"; enter %s; echo 400 >$M/clock; echo 0 >$M/since' % ('swyrA' if case.startswith('from swyr') else 'amazon'), 'x', inst], capture_output=True)
    return r0, inst
def prove(*args, case='', image='', rounds='3', chip_seen='yes', rows=ROWS, key=True):
    r0, inst = world(case, image, system='--system' in args, chip_seen=chip_seen, rows=rows)
    if not key: os.remove(r0 + '/build/kernel/rescue/host_ed25519.pub')
    p = subprocess.run(['/bin/sh', inst + '/prove-kernel.sh', '--here', *args, '--kexec', r0 + '/kexec', '--rounds', rounds], capture_output=True, text=True, timeout=600, stdin=subprocess.DEVNULL)
    ex = lambda x: os.path.exists(r0 + x); proof = r0 + '/save/kernel-proof.txt'
    rec = [tuple(l.split(' | ')[2:4]) for l in open(proof) if '| pretend' not in l] if os.path.exists(proof) else []
    res = dict(code=p.returncode, out=p.stdout + p.stderr, rec=rec, full=[l for l in open(proof) if ' | full | PASS | ' in l] if os.path.exists(proof) else [], lines=[l for l in open(proof) if '| pretend' not in l] if os.path.exists(proof) else [], p4=open(r0 + '/dev/mmcblk0p4', 'rb').read() if ex('/dev/mmcblk0p4') else b'', copy=[open(os.path.join(d, f), 'rb').read() for d, _, fs in os.walk(r0 + '/save') for f in fs if f == 'partition4-first-8192.bin'], hist=open(r0 + '/history').read().split('\n')[:-1], state=open(r0 + '/state').read().strip(), sum=ex('/mnt/us/kindle-os/kindle-os.img.sha256'),
               logs={f: open(os.path.join(d, f)).read() for d, _, fs in os.walk(r0 + '/save') for f in fs if f.startswith('kexec-boot')},
               left=[x for x in ('/usr/sbin/kos-health', '/etc/upstart/kos-proof.conf', '/mnt/us/BOOT_STOCK', '/mnt/us/RESCUE', '/var/local/kindle-os/rescue-dark', '/lib/modules/2.6.31-rt11-kos/modules.dep.away', '/var/local/kindle-os/unheard', '/var/local/kindle-os/kernel-starts', '/var/local/kindle-os/boot/add-drivers.sh', '/var/local/kindle-os/boot/modules.tar') if ex(x)] + ([] if ex('/lib/modules/2.6.31-rt11-kos/modules.dep') else ['no modules.dep']), held=held(r0), holds=open(r0 + '/holds').read().split('\n')[:-1] if ex('/holds') else [], logins=open(r0 + '/logins').read().split('\n')[:-1] if ex('/logins') else [], offs=open(r0 + '/offs').read().split() if ex('/offs') else [], secs=int(open(r0 + '/clock').read()), proof=open(proof).read() if os.path.exists(proof) else '')
    shutil.rmtree(r0); return res
NOWORD = 'rescue/settings-in-ram'; NEWIMG = NOWORD + '\nF=/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed; [ ! -e $F ] || echo always >$F\n'
a = rl = prove('--rescue', case='panic=10', chip_seen='no')
test(a['code'] == 0 and a['rec'] == [('chip', 'PASS'), ('guard', 'PASS')] + [('rescue', 'PASS')] * 3 + [('hang', 'PASS'), ('crash', 'PASS'), ('alone', 'PASS')] and a['state'] == 'amazon' and a['sum'] and not a['left'], 'prove-kernel.sh --rescue: the chip without a jump, both guards, 3 logins, a watchdog restart, a crash and a start nobody touched, all back on Amazon\'s kernel, everything cleaned up (pretend Kindle, %d minutes of its time)' % (a['secs'] // 60), 'prove-kernel.sh --rescue does not go through: %s %s %s' % (a['code'], a['rec'], a['out'][-600:]))
test(a['hist'].count('kexec sum=away net=on') == 7 and not [x for x in a['hist'] if x.startswith(('kexec sum=there', 'RESCUE')) or 'net=off' in x], 'at each of the 7 starts the checksum file was away, the restart job there and no file RESCUE on the drive', 'a start of the proof had no net: %s' % a['hist'])
f = prove('--system', image=NEWIMG)
test(a['hist'].count('first leave') == 6 and not any('first other' in x for x in a['hist'] + f['hist']), 'finding 5: at each of the 6 starts somebody logs in to, the very first command of the first login tells rescue to leave by itself after 25 minutes, should this Mac go away', 'rescue is not told to leave by itself: %s' % a['hist'])
test(f['code'] == 0 and f['rec'] == [('full', 'PASS')] * 3 and f['state'] == 'amazon' and f['sum'] and not f['left'] and not [x for x in f['hist'] if 'there' in x], 'prove-kernel.sh --system: 3 starts of swyr under our kernel, each back to Amazon\'s kernel, everything cleaned up', 'prove-kernel.sh --system does not go through: %s %s %s' % (f['code'], f['rec'], f['out'][-600:]))
old = [prove('--system', image='pass 5'), prove('--system', image=NEWIMG, case='other drivers'), prove('--system', image=NOWORD)]
test(all(x['code'] == 3 and 'too old' in x['out'] and not x['rec'] and len(x['hist']) == 1 for x in old) and 'watchdog' in old[2]['out'], '--system refuses an image without this kernel\'s drivers, one that does not know what rescue hands over, and one that never says its word to the watchdog, before it logs in', '--system would take an old image: %s' % [x['out'][-200:] for x in old])
g = prove('--rescue', case='no panic'); g2 = prove('--rescue', rounds='1')
test(g['code'] == 3 and 'panic=10' in g['out'] and 'nothing ends that' in g['out'] and len(g['hist']) == 1 and g2['code'] == 0, 'a kernel without panic=10, which could stand still for ever after a crash, is refused, one with it is taken', 'a kernel that could need a hand: %s %s' % (g['out'][-300:], g2['out'][-300:]))
gb = {c: prove('--rescue', case=c, rounds='1') for c in ('guard A is blind', 'guard B is blind', 'crash waits')}
test(all(x['code'] == 1 and x['rec'][-1] == (k, 'FAIL') and x['state'] == 'amazon' and x['sum'] and not x['left'] for x, k in zip(gb.values(), ('guard', 'guard', 'crash'))) and 'PASS' not in str(gb['guard A is blind']['rec'] + gb['guard B is blind']['rec']),
     'a rescue that takes partition 1 for swyr\'s, one that would start Amazon\'s system without drivers, and a crash that only the watchdog ends: each is a FAIL, and the Kindle comes back', 'a broken guard is not noticed: %s' % [(x['code'], x['rec'], x['state'], x['left'], x['out'][-300:]) for x in gb.values()])
# 20. REVIEW-PROOF1, findings 3 to 7 and 9
cd, cs = prove('--rescue', case='chip dead', rounds='1', chip_seen='no'), {x: prove('--system', image=NEWIMG, chip_seen=x) for x in ('no', 'other Kindle', 'other tools')}
kx = lambda x: [y for y in x['hist'] if y.startswith('kexec')]; h0 = [y.split()[0] for y in a['hist']]
test(h0.index('chip') < h0.index('kexec') and h0.count('chip') == 1 and cd['code'] == 1 and cd['rec'] == [('chip', 'FAIL')] and not kx(cd) and cd['state'] == 'amazon' and cd['sum'] and not cd['left'], 'finding 3: the test of the chip comes before every jump, and when the chip does not restart the Kindle there is no jump: written down as FAIL, the Kindle comes back and is cleaned up', 'the test of the chip: %s %s %s' % (cd['code'], cd['rec'], cd['out'][-400:]))
test(all(x['code'] == 3 and not kx(x) and len(x['hist']) == 1 and 'chip' in x['out'] for x in cs.values()) and re.match(r'\s*chip_proven \|\| no ', fun('prove-kernel.sh', 'start_kernel').split('\n', 1)[1]) and len(re.findall(r'dev d_go\b', pk)) == 1, 'finding 3: every jump refuses without a passed test of the chip, on this Kindle and with this kexec-boot', 'a jump without the test of the chip: %s' % [(k, x['code'], x['hist'], x['out'][-200:]) for k, x in cs.items()])
q3 = [l for f, l in trace('prove-kernel.sh', 'attempt_chip') if f == 'attempt_chip']; q3 = [next((i for i, l in enumerate(q3) if re.search(x, l)), None) for x in (r'^back \|\|', r'--chip-result <"\$KEXEC/kexec-boot"', r'record chip PASS .*; rest; return 0')]
test([x for x in a['hist'] if x.startswith('asked')] and all(int(x.split()[1]) < 48 and x.endswith('awake=no') for x in a['hist'] if x.startswith('asked')) and None not in q3 and rising(q3),
     'the answer of the chip test is asked at the first login after it, before Amazon\'s system sets the clock at about 48 s, and then comes the rest', 'the answer of the chip test is asked too late: %s %s' % (q3, a['hist'][:6]))
nj, fa = prove('--rescue', case='no job', rounds='1'), prove('--rescue', case='from swyr, falls asleep', rounds='1')
test([x for x in a['hist'] if x.startswith('chip')] == ['chip sum=away'] and nj['code'] == 0 and nj['state'] == 'amazon', 'after every return to Amazon\'s system the proof rests until 300 s and until the keep-awake job has run, and sets it by hand when the job does not come', 'the rest in Amazon\'s system: %s %s' % (nj['code'], nj['out'][-400:]))
test(fa['code'] == 1 and not kx(fa) and fa['rec'] == [] and fa['state'] == 'swyrA' and fa['sum'] and not fa['left'] and fa['offs'][:1] == ['away'], 'when nothing keeps Amazon\'s system awake, nothing is started, everything is cleaned up and swyr runs again before it would sleep', 'Amazon\'s system falls asleep during the proof: %s %s %s %s' % (fa['code'], fa['state'], fa['offs'], fa['out'][-500:]))
kb = rd('../kernel/kexec/kexec-boot')
test(all(x in kb for x in ('--chip-result', 'chip: PASSED', 'NOT PROVEN', '--now-chip', 'wdog_rst', 'panic_on_oops')), 'finding 3: kernel/kexec/kexec-boot has the test and the words prove-kernel.sh looks for, and what findings 1 and 2 ask for', 'kernel/kexec/kexec-boot does not have what prove-kernel.sh calls')
sl4 = prove('--rescue', case='slow look', rounds='1')
test(sl4['code'] == 0 and ('rescue', 'PASS') in sl4['rec'] and ('guard', 'PASS') in sl4['rec'], 'finding 4: a rescue that needs 100 seconds to look at the storage, and shows that on the screen until later, is waited for and passes', 'a slow rescue is a false FAIL: %s %s' % (sl4['rec'], sl4['out'][-400:]))
mv, br = prove('--clean', case='moving'), prove('--rescue', case='login breaks', rounds='1')
test(mv['code'] == 1 and 'on its way' in mv['out'] and '/mnt/us/BOOT_STOCK' in mv['left'], 'finding 6: --clean takes nothing away while a start is on its way', '--clean cuts into a start: %s %s' % (mv['left'], mv['out'][-300:]))
test(br['code'] != 0 and 'kexec moving' in br['hist'] and [x.split()[0] for x in br['hist']] == ['amazon', 'kexec', 'rescue', 'amazon'] and br['state'] == 'amazon' and br['sum'] and not br['left'], 'finding 6: when the login breaks off while a start is being ordered, the script waits for its end and cleans up only then', 'a login that breaks off: %s %s %s' % (br['hist'], br['left'], br['out'][-400:]))
cb7 = prove('--rescue', case='cable dies', rounds='1')
test(cb7['code'] == 1 and cb7['rec'] == [('guard', 'FAIL')] and cb7['state'] == 'amazon' and cb7['sum'] and not cb7['left'] and cb7['logins'][-1] == 'login 192.0.2.10' and cb7['logins'][0] == 'login 10.55.0.2', 'finding 7: when this Mac\'s USB stops for good, the Kindle is found again over wifi and cleaned up there', 'without the cable the Kindle counts as lost: %s %s %s' % (cb7['rec'], cb7['left'], cb7['out'][-400:]))
def alone(cut):
    """started the ordinary way. The session it was started in is killed, then only --status is asked, as a later session would"""
    r0, inst = world('panic=10'); s0 = open(inst + '/prove-kernel.sh').read()
    if not cut: open(inst + '/prove-kernel.sh', 'w').write(s0.replace(': caffeinate -w $$', '/bin/sleep 3001'))
    with open(inst + '/lib.sh', 'a') as f0: f0.write('eval "$(declare -f tick | sed "1s/tick/tick0/")"; tick() { /bin/sleep 0.03; tick0; }\n')
    c0 = ['/bin/sh', inst + '/prove-kernel.sh']; p = subprocess.Popen(c0 + ['--rescue', '--kexec', r0 + '/kexec', '--rounds', '3'], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, start_new_session=True)
    o = p.communicate(timeout=60)[0]
    try: os.killpg(p.pid, 9)
    except OSError: pass
    ask = lambda: subprocess.run(c0 + ['--status'], capture_output=True, text=True, stdin=subprocess.DEVNULL); q = ask(); second = subprocess.run(c0 + ['--rescue', '--kexec', r0 + '/kexec'], capture_output=True, text=True, stdin=subprocess.DEVNULL); mid = q; n = 0
    pid = int(re.search(r'^pid: (\d+)', q.stdout, re.M).group(1)); ps = lambda: subprocess.run(['ps', '-axo', 'ppid=,command='], capture_output=True, text=True).stdout; awake = re.search(r'^ *%d /bin/sleep 3001' % pid, ps(), re.M)
    if cut and mid.returncode == 5: os.kill(pid, 9); time.sleep(0.5); q = ask()
    while q.returncode == 5 and n < 600: time.sleep(0.5); n += 1; q = ask()
    logs = [x for x in os.listdir(r0 + '/save') if x.startswith('proof-2')]; log = open(r0 + '/save/' + logs[0] + '/log.txt').read()
    res = p.returncode, o, mid, second, q, log, bool(awake), 'sleep 3001' in ps(), len(logs); shutil.rmtree(r0, ignore_errors=True); return res
al, ct = alone(False), alone(True)
test(al[0] == 0 and 'runs on by itself' in al[1] and al[2].returncode == 5 and 'state: running' in al[2].stdout and al[4].returncode == 0 and 'state: passed' in al[4].stdout and 'chip:' not in al[5] and 'alone: PASS' in al[5] and al[8] == 1, 'finding 9: the run goes on after the session it was started in is killed, writes its log, and --status says from outside: running, later passed', 'the run is tied to its session: %s %s %s' % (al[0], al[1][-300:], al[4].stdout[-300:]))
test(al[3].returncode == 3 and 'running already' in al[3].stderr, 'finding 9: no second run beside it', 'two runs at once: %s' % al[3].stderr[-300:])
test(al[6] and not al[7] and 'caffeinate -ims -w $$ &' in pk, 'finding 9: what keeps this Mac awake is a child of the run and gone when it ends', 'caffeinate: child %s, left behind %s' % (al[6], al[7]))
test(ct[2].returncode == 5 and ct[4].returncode == 1 and 'CUT OFF' in ct[4].stdout and '--clean' in ct[4].stdout, 'finding 9: a run that was killed is called cut off by --status, with what to do', 'a killed run is not noticed: %s' % ct[4].stdout[-300:])
dw = fun('prove-kernel.sh', 'd_whose'); cb = fun('rescue/init', 'copy_back')
test(re.search(r'command -v flash-root.*= \$x/flash-root.*exit 1', dw) and dw.find('command -v flash-root') < dw.find('if copy_back') and 'PATH=$x:$PATH /bin/sh $x/test' in dw and re.findall(r'\$P1|of=|flash-\w+(?= \$IMG)', cb) == ['flash-root'],
     'the guard is asked without danger: the only program copy_back writes with is flash-root, and the test stops unless that is the stand-in', 'the test of guard A could write')
bad_ends = {c: prove('--rescue', case=c, rounds='1') for c in ('hangs early', 'no cable network', 'refuse KEY2')}
fs = prove('--system', case='swyr fails', image=NEWIMG, rounds='1')
np = prove('--system', image=NEWIMG, case='chip not proven')
test(np['code'] == 3 and '--rescue first' in np['out'] and len(np['hist']) == 1, '--system does not begin before the chip has shown in --rescue that it restarts this Kindle', '--system leans on a chip nobody has tried: %s' % np['out'][-300:])
hc = {c: prove('--system', case=c, image=NEWIMG, rounds='1') for c in ('Amazon hangs', 'swyr has no cable', 'swyr stops', 'no word')}
test(all(x['code'] == 1 and x['rec'] == [('full', 'FAIL')] and x['state'] in ('amazon', 'swyrA') and x['sum'] and not x['left'] and 'nothing answers' not in x['out'] for x in hc.values()),
     '--system: Amazon\'s start-up that hangs before its first job, a swyr without cable network, one that stops after the login and one that never says its word: all FAIL, all back without a hand, all cleaned up (%s minutes)' % ', '.join(str(x['secs'] // 60) for x in hc.values()), '--system still needs a hand: %s' % [(k, x['code'], x['rec'], x['state'], x['left'], x['out'][-300:]) for k, x in hc.items()])
r0k = [x for x in list(bad_ends.values()) + [fs]]
test(all(x['code'] == 1 and x['state'] == 'amazon' and x['sum'] and not x['left'] and x['rec'] and x['rec'][0][1] == 'FAIL' for c, x in list(bad_ends.items())[:2] + [('swyr fails', fs)]), 'a start that hangs, one nobody can reach and a swyr that does not come up: written down as FAIL, the Kindle comes back by itself and is cleaned up', 'a failed start is not caught: %s' % [(x['code'], x['state'], x['left'], x['rec'], x['out'][-200:]) for x in r0k])
sw = prove('--rescue', case='from swyr', rounds='1')
test(sw['code'] == 0 and sw['state'] == 'swyrA' and not sw['left'], 'when swyr ran before, it runs again afterwards', 'swyr does not come back after the proof: %s %s' % (sw['state'], sw['out'][-300:]))
r0 = tempfile.mkdtemp(); open(r0 + '/r', 'wb').write(b'768 1024\n' + draw(RTEXT)); p = subprocess.run([sys.executable, '-I', os.path.join(D, 'screen-read.py'), FONT, r0 + '/r', r0 + '/p.png'], capture_output=True, text=True)
open(r0 + '/e', 'wb').write(b'768 1024\n' + bytes(768 * 1024)); e = subprocess.run([sys.executable, '-I', os.path.join(D, 'screen-read.py'), FONT, r0 + '/e', r0 + '/e.png'], capture_output=True, text=True); shutil.rmtree(r0)
test(p.stdout.strip() == ' '.join(x.lstrip('#') for x in RTEXT if x) and e.returncode, 'the text on the rescue screen is read back letter by letter from the picture, and an empty screen is no pass', 'the screen is read wrongly: %r' % p.stdout[:300])
job = re.search(r"<<'JOB'\n(.*?)\nJOB$", open(SIDE + '/device/proof-net.sh').read(), re.S | re.M).group(1); js = re.search(r'^script\n(.*)^end script', job, re.S | re.M).group(1)
def guard(kernel, there, word=None, power='1', event=(0, ':'), drive=True, most=90):
    """the job on a pretend clock. event: what happens before pause number N. How often it paused 5 s, everything else it did, code, the chip's feed, whether it noted the word, and whether BOOT_STOCK is on the drive"""
    r0 = tempfile.mkdtemp(); [put_file(r0 + x, '') for x in there]; f = r0 + '/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed'
    os.makedirs(r0 + '/run/kos', exist_ok=True); os.makedirs(r0 + '/mnt/us') if drive else None; put_file(r0 + '/proc/uptime', '0.0 1\n')
    if word: put_file(f, word + '\n')
    put_file(r0 + '/sys/devices/platform/aplite_charger.0/connected', power + '\n')
    p = run('uname() { echo %s; }\nn=0; t=0; sleep() { echo "sleep $1"; n=$((n + 1)); t=$((t + $1)); echo "$t.0 1" >%s/proc/uptime; [ $n != %d ] || { cd %s; %s; cd /; }; [ $n -lt %d ] || exit 0; }\nsync() { :; }\nreboot() { echo REBOOT; }\nbusybox() { echo "$1 $([ -e /run/kos/healthy ] && echo sleepy || echo awake)"; }\nset -e\n' % (kernel, r0, event[0], r0, event[1], most) + re.sub(r'(?<=[ =>])/(run|var|sys|proc|mnt/us)/', lambda m: r0 + m.group(), js)); w = r0 + '/run/kos/proof-word'
    res = p.stdout.count('sleep 5\n'), [x for x in p.stdout.split('\n')[:-1] if x != 'sleep 5'], p.returncode, open(f).read().strip() if word else None, os.path.exists(w), os.path.exists(r0 + '/mnt/us/BOOT_STOCK'); shutil.rmtree(r0); return res
KJ = '2.6.31-rt11-kos'; EV = ['/run/kos/boot.env']
g4 = guard('2.6.31-rt11-lab126', [], 'always'), guard(KJ, [], '200'), guard(KJ, ['/var/run/kos-switch'], '200')
test(g4 == ((0, [], 0, 'always', False, False), (49, ['sleep 10', 'REBOOT'], 0, '200', False, False), (90, [], 0, '200', False, False)),
     'the restart job does nothing under Amazon\'s kernel, and under ours restarts after 4 minutes only if the boot switch was not reached', 'the restart job is wrong: %s' % (g4,))
HL = EV + ['/run/kos/healthy']; on, off = guard(KJ, HL, 'always'), guard(KJ, HL, 'always', '0')
test(on == (1, ['sleep 3'] * 89, 0, '1800', True, True) and off == (2, ['sleep 3', 'sleep 2', 'reboot awake'], 0, '1800', True, True) and guard(KJ, EV, '200') == (90, [], 0, '200', False, False), 'once swyr has said its word the job gives the start 30 minutes by the chip, restarts at once when the cable gives no power, before swyr can sleep, and never says the word for swyr', 'the restart job does not limit swyr\'s start: %s %s' % (on, off))
FD = 'sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed'; lt = guard(KJ, ['/var/run/kos-switch'], '300', event=(58, 'rm var/run/kos-switch; : >run/kos/boot.env; echo always >' + FD)); ag = guard(KJ, HL, 'always', event=(30, 'echo always >' + FD)); ro = guard(KJ, HL, 'always', drive=False)
test(on[5] and off[5] and not guard(KJ, EV, '200')[5] and ro[:5] == on[:5], 'system-2: with swyr\'s word BOOT_STOCK goes on the books drive, so that a start that ends without power is followed by Amazon\'s system, which stays awake, and a drive that is read only does not end the job', 'system-2: after a loss of power swyr comes back and falls asleep: %s %s' % (off, ro))
test(lt[0] == 58 and lt[3:] == ('1800', True, True) and ag[3].isdigit() and 1500 < int(ag[3]) < 1800, 'system-4: a word that comes later than 4 minutes gets its 30 minutes too, and one that is said again only what is left of them', 'system-4: the start has no limit: %s %s' % (lt, ag))
# the boot switch says the word for Amazon's start-up, and only then. The real one, run at the exit "switched off"
def word(kernel, slot='', writes=True):
    r0, sp, b, w, repl = awake_world(); f = r0 + '/feed'; t = open(b + '/boot/stage.sh').read(); a = 'WORD=/sys/devices/platform/mxc_wdt.0/mxc_wdt_kernel_feed\n'
    if a not in t: shutil.rmtree(r0); return 'no such line'
    open(b + '/boot/stage.sh', 'w').write(t.replace(a, 'WORD=%s\n' % f)); w('/var/local/kindle-os/unheard', '2\n'); w('/bin/uname', '#!/bin/sh\necho %s\n' % kernel, True); w('/bin/sleep', '#!/bin/sh\n/bin/sleep 0.05\n', True)
    if kernel == KJ: open(f, 'w').write('250\n')
    else: w('/var/local/kindle-os/boot/enabled', 'on\n'); w('/var/local/kindle-os/tries', '3\n')
    w('/bin/dd', '#!/bin/sh\n:\n', True); w('/bin/md5sum', '#!/bin/sh\necho %s  -\n' % (slot or 'x'), True); w('/bin/reboot', '#!/bin/sh\nkill -9 $PPID\n', True)
    w('/var/local/kindle-os/boot/restore-kernel.sh', 'echo "KERNEL feed=$(cat %s)" >>%s/calls\nexit %d\n' % (f, r0, 0 if writes else 1))
    p = subprocess.run(['sh', b + '/boot/stage.sh'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    res = p.returncode, [x for x in calls(r0) if x.startswith('KERNEL')], open(f).read().strip() if os.path.exists(f) else None, os.path.exists(b + '/unheard'); shutil.rmtree(r0, ignore_errors=True); return res
wd = word(KJ), word(KJ, writes=False), word(KJ, slot='898a5d0d2c0903643b1149c1f134be89'), word('2.6.31-rt11-lab126')
test(wd[0] == (-9, ['KERNEL feed=always'], 'always', False) and wd[1] == (0, ['KERNEL feed=always'], 'always', False), 'boot switch: under our kernel it says "always" before it writes a kernel or lets Amazon\'s start-up go on, and takes rescue\'s count (unheard) away', 'boot switch: the watchdog could cut in: %s' % (wd[:2],))
test(wd[2] == (-9, [], '250', False), 'boot switch: before a plain restart, as in the proof, it leaves the chip\'s limit in place', 'boot switch: %s' % (wd[2],))
test(wd[3] == (0, [], None, True), 'boot switch: under Amazon\'s own kernel nothing of this happens', 'boot switch: it touches Amazon\'s system under its own kernel: %s' % (wd[3],))
def net(*steps, real=False):
    r0 = tempfile.mkdtemp(); put_file(r0 + '/etc/prettyversion.txt', 'Kindle 5.6.1.1 (x)\n'); os.makedirs(r0 + '/etc/upstart'); os.makedirs(r0 + '/usr/sbin'); m = r0 + '/lib/modules/2.6.31-rt11-kos/'; put_file(m + 'modules.dep', 'x'); out = []
    if real: put_file(r0 + '/usr/sbin/kos-health', 'program')
    for st in steps:
        if st == 'new index': put_file(m + 'modules.dep', 'new'); continue
        p = run('mount() { :; }\nsync() { :; }\n' + rd('device/proof-net.sh').replace('P=; [ ! -e /run', 'P=%s; [ ! -e /none' % r0), st); out.append((p.returncode, sorted(os.listdir(r0 + '/etc/upstart') + os.listdir(r0 + '/usr/sbin') + os.listdir(m))))
    shutil.rmtree(r0); return out
DEP = 'modules.dep'
test(net('on', 'mark', 'off') == [(0, ['kos-proof.conf', DEP]), (0, ['kos-health', 'kos-proof.conf', DEP]), (0, [DEP])] and net('off', real=True)[0][1] == ['kos-health', DEP] and net('nodrivers', 'off') == [(0, [DEP + '.away']), (0, [DEP])] and net('nodrivers', 'new index', 'off')[-1] == (0, [DEP]),
     'what the proof puts on Amazon\'s partition goes away again, hidden drivers come back, and a real kos-health would stay', 'device/proof-net.sh leaves something behind')
allcode = '\n'.join('\n'.join(code(n)) for n in [x for x in SCRIPTS if x != 'check-amazon.sh'] + ['device/image-sum.sh', 'device/proof-net.sh', 'device/no-sleep.sh', 'device/wifi-state.sh']); allcode = re.sub(r'(?m)(?<= )/sys/power/state(?=$| 2>/dev/null \|\| umount| \|\| return 1|"| )|/sys/power/state (?=/proc/mounts|\" /proc|could|is still)', '', allcode)	# no-sleep.sh lays a cover over it and takes that away, and writes no word to it
test(not re.search(r'power/state|rtcwake|wakealarm|echo mem\b|suspend', allcode), 'no script puts the Kindle to sleep', 'a script could put the Kindle to sleep')
test(rising(order('install-b.sh', r'^for k in guard hang crash alone; do', r'^proof_last \$k "\$KERNEL_SUM" \|\| no', r'^find_login\b')) and 'kos-proof.conf' in fun('install-b.sh', 'd_guard') and "'^RESCUE" in fun('install-b.sh', 'd_guard'), 'install-b.sh also wants both guards, the hang, the crash and the start alone proven, and no left over of the proof or file RESCUE on the Kindle', 'install-b.sh does not ask for the whole proof')

cg = [l for f, l in trace('install-c.sh', 'mac_main')]
kw = lambda t: run('say() { echo "$*"; }\n' + fun('lib.sh', 'knows_rescue') + '\nknows_rescue "$1"', t).returncode
r0 = tempfile.mkdtemp(); ki = [NEWIMG, NOWORD, NEWIMG.split('\n')[1], NOWORD + '\nF=/sys/x/mxc_wdt_kernel_feed; [ ! -e $F ] || echo 300 >$F\n']; [open('%s/%d' % (r0, n), 'w').write(t) for n, t in enumerate(ki)]
kn = [kw('%s/%d' % (r0, n)) for n in range(4)]; shutil.rmtree(r0)
bg = [l for f, l in trace('install-b.sh', 'mac_main')]
test(kn == [0, 1, 1, 1] and 0 <= first(cg, r'knows_rescue "\$IMAGE"\) \|\| no\b') < first(cg, r'^use_rescue\b') < 10**6 and 0 <= first(bg, r'knows_rescue "\$IMAGE"\) \|\| no\b') < first(bg, r'^find_login\b') < first(bg, r'dev d_image\).*\|\| no\b') < first(bg, r'^step prepare$'),
     'install-b.sh and install-c.sh take no image that never says "always" to the watchdog or is too old in another way, and install-b.sh looks which one is on the Kindle', 'an image that this kernel restarts every 7 minutes would be taken: %s' % kn)
rows = rb[rb.find('\nITEM 4 '):rb.find('\nITEM 5 ')]
test(all(x in rows for x in ('4 minutes', '90 seconds', '250 seconds', '430 seconds', '127 seconds', '25 minutes', '10 seconds', '10 minutes', '1 hour', '30 minutes')) and 'accept-button' not in rows, 'STATUS.txt: every way a start of the proof can go wrong, what brings the Kindle back and how long that takes', 'STATUS.txt: the list of failure cases is not complete')

# 17. the books. The whole script runs on a small books drive made here, and the plan is made from the Mac backup as before.
def book(kind, text=b''):    # the first bytes of a Mobi file: name, type at 60, record 0 at 78, encryption at +12
    return b'x' * 60 + b'BOOKMOBI' + b'\0' * 10 + (100).to_bytes(4, 'big') + b'\0' * 18 + b'\0\1' + b'\0' * 10 + kind.to_bytes(2, 'big') + text
CR = 'cvm_1234_035-juno_6011_celeste_yoshime3-268989_crash_Jan_01_12.00.00_2026'; IX = 'Indexer_1235_035-juno_6011_celeste_yoshime3-268989'; ID = 'Indexer_Dump_1700000000000.txt'
def drive():
    r0 = tempfile.mkdtemp(); us = r0 + '/mnt/us/documents/'; bk = r0 + '/kc/backup/device-full/documents/'; go, stay, only = {}, {}, {}
    for p, t in (("Fiction/It's Locked_B000000001.azw3", book(2, b'a')), ("Fiction/It's Locked_B000000001.sdr/x.azw3r", b'side'), ('Fiction/Part_B000000003_sample.azw3', book(0, b's')), ('Old_B000000004.sdr/y.phl', b'orphan'), ('Kindle_Users_Guide.azw3', book(0, b'g')), ('Music/Only This_B000000010.azw3', book(2, b'n')), ('Music/Only This_B000000010.sdr/x.phl', b'n'), ('A Letter_PSNL!X!y.azw', book(0, b'l'))): go[p] = t
    for p, t in ((CR + '.tgz', b'dump'), (CR + '.txt', b'dump text'), (IX + '_crash_Jan_02_12.00.00_2026.tgz', b'dump 2'), ('Fiction/New One_B000000005.azw3', book(2, b'bought later'))): only[p] = t
    for p, t in (('Reference/A New Book - Some Author.epub', b'epub'), ('Reference/A New Book - Some Author.sdr/metadata.epub.lua', b'place'), ('Fiction/Free_B000000006.azw3', book(0, b'f')), ('Fiction/Read_B000000007.azw3', book(2, b'r')), ('Fiction/Read_B000000007.sdr/metadata.azw3.lua', b'koreader'),
                 ('dictionaries/Big_B000000008.azw', book(2, b'd')), ('dictionaries/Big_B000000008.sdr/z.mbs', b'd'), ('My Clippings.txt', b'mine'), ('KUAL-KDK-2.0.azw2', b'PK'), ('Start-KOReader-Connection.sh', b'sh'), ('Science/x.epub', b'e'), ('Reference/my_crash_story_2026.txt', b't'), ('Fiction/Own Notes_sample.txt', b'notes'), ('Fiction/Loud - Author.EPUB', b'E'), ('Fiction/Paper - Author.PDF', b'P'), ('Fiction/Indexer_Dump_5.txt', b'not at the top'),
                 ('Reference/The Lantern (Harbor Town Book 2)_B000000020.azw3', book(0, b'm')), ('Reference/The Lantern (Harbor Town Book 2)_B000000020.sdr/x.azw3f', b'm')): stay[p] = t
    go['Science/Ember At Kestrel (A Distant Harbor)_B000000021.sdr/x.azw3f'] = b'v'
    go['Fiction/Read_B000000007.azw3'] = stay.pop('Fiction/Read_B000000007.azw3')
    for s in (go, stay, only):
        for p, t in s.items(): put_file(us + p, t)
    for s in (go, stay):
        for p, t in s.items(): put_file(bk + p, t)
    put_file(us + 'Fiction/It\'s Locked_B000000001.sdr/x.azw3r', b'read on since the backup')    # differs from the backup
    top = {'system/version.txt': b'v', 'koreader/crash.log': b'k', 'kindle-os/kindle-os.img': b'i', 'Notes_crash.txt': b'n'}
    for p, t in top.items(): put_file(r0 + '/mnt/us/' + p, t)
    put_file(r0 + '/mnt/us/' + IX + '.core', b'core'); put_file(r0 + '/mnt/us/' + ID, b'index'); os.makedirs(us + 'Empty Shelf'); os.makedirs(us + 'dictionaries/Oxford.sdr')
    put_file(r0 + '/kc/backup/device.sha256', ''.join('%s  ./documents/%s\n' % (hashlib.sha256(t).hexdigest(), p) for s in (go, stay) for p, t in s.items()))
    put_file(r0 + '/run/kos/boot.env', 'KOS_STAGE=A\n'); put_file(r0 + '/run/kos/healthy', 'login\n'); chip(r0)
    for x, c in (('hostname', 'cat %s/h' % r0), ('uname', 'cat %s/u' % r0)): put_file(r0 + '/bin/' + x, '#!/bin/sh\n' + c + '\n', True)
    put_file(r0 + '/h', 'kindle\n'); put_file(r0 + '/u', '2.6.31-rt11-lab126\n'); hold_bin(r0); put_file(r0 + '/sys/devices/platform/aplite_charger.0/connected', '1\n')
    put_file(r0 + '/proc/board_id', '00A1\n'); put_file(r0 + '/proc/mounts', '/dev/loop0 %s/mnt/us vfat rw 0 0\n' % r0); put_file(r0 + '/proc/uptime', '900.0 1\n'); os.makedirs(r0 + '/save')
    put_file(r0 + '/bin/stat', '#!/bin/sh\n[ "$1 $2" = "-c %s" ] && exec /usr/bin/stat -f %z "$3"\n', True); put_file(r0 + '/bin/sync', '#!/bin/sh\n', True); os.makedirs(r0 + '/tmp')
    inst = r0 + '/install'; shutil.copytree(D, inst, ignore=shutil.ignore_patterns('*.txt'))
    s = open(inst + '/remove-amazon-books.sh').read(); open(inst + '/remove-amazon-books.sh', 'w').write(s.replace('KC=/Users/owner/kindle-tmp/kindle-control', 'KC=%s/kc' % r0))
    open(inst + '/lib.sh', 'a').write(BOOKS_LIB.replace('__R__', r0))
    return r0, us, inst, go, stay, only
BOOKS_LIB = r'''
M=__R__; SAVE_ROOT=$M/save
try_login() { KOS_HOST=sim; KOS_PORT=0; }
SWAP='s#PATH=/#PATH='$M'/bin:/sbin:/#; s#(?<![\w\$\}/.])/(mnt/us|var/local|run/kos|proc/|sys/|usr/sbin/kos|tmp/kos|dev/mmcblk0)#'$M'/$1#g'
kssh() { case "$*" in '/bin/sh -s -- '*) shift 3; perl -pe "$SWAP" | /bin/dash -s -- "$@" ;; *) printf '%s\n' "$*" | perl -pe "$SWAP" >$M/cmd; PATH=$M/bin:/sbin:/usr/bin:/bin /bin/dash $M/cmd ;; esac; }
'''
def tree(us): return {os.path.relpath(os.path.join(p, f), us): open(os.path.join(p, f), 'rb').read() for p, _, fs in os.walk(us) for f in fs}
r0, us, inst, go, stay, only = drive(); usroot = r0 + '/mnt/us/'
before = tree(usroot); p1 = subprocess.run(['/bin/sh', inst + '/remove-amazon-books.sh', '--plan'], capture_output=True, text=True, stdin=subprocess.DEVNULL)
test(p1.returncode == 0 and tree(usroot) == before and os.listdir(r0 + '/save') == [] and not os.listdir(r0 + '/tmp') and all(x in p1.stdout for x in list(go) + list(only) + [IX + '.core', ID, 'Music\n']) and not any('goes' in l and x in l for x in stay for l in p1.stdout.split('\n')),
     'books: --plan prints what would go and writes nothing, neither on the Kindle nor here', 'books: --plan does more than print, or the plan is wrong: %s %s' % (p1.stdout[-500:], p1.stderr[-300:]))
p2 = subprocess.run(['/bin/sh', inst + '/remove-amazon-books.sh'], capture_output=True, text=True, stdin=subprocess.DEVNULL); after = tree(usroot)
sv = [x for x in os.listdir(r0 + '/save') if x.startswith('books-')]; cp = tree(r0 + '/save/' + sv[0] + '/copied') if sv and os.path.isdir(r0 + '/save/' + sv[0] + '/copied') else {}
want = {k: v for k, v in before.items() if not (k in (IX + '.core', ID) or k.startswith('documents/') and (k[10:] in go or k[10:] in only))}
extra = {k: v for k, v in after.items() if k not in want}
test(p2.returncode == 0 and all(after.get(k) == v for k, v in want.items()) and not extra,
     'books: exactly the encrypted books with their side files, the samples, the leftovers and the dumps went; every EPUB, reading place, dictionary, clipping, tool and all of system/ is byte for byte the same', 'books: something else happened: %s, extra %s %s' % ([k for k, v in want.items() if after.get(k) != v][:4], list(extra)[:5], (p2.stdout + p2.stderr)[-500:]))
need = {'documents/' + k: v for k, v in only.items()}; need[IX + '.core'] = b'core'; need[ID] = b'index'; need["documents/Fiction/It's Locked_B000000001.sdr/x.azw3r"] = b'read on since the backup'
shelves = sorted(x for x in os.listdir(us) if os.path.isdir(us + x))
test(shelves == ['Empty Shelf', 'Fiction', 'Reference', 'Science', 'dictionaries'] and os.path.isdir(us + 'dictionaries/Oxford.sdr'), 'books: a folder that lost everything goes, one that was empty before and all of dictionaries stay', 'books: the wrong folders are there: %s' % shelves)
test(cp == need, 'books: what the Mac backup does not hold, or holds in another state, was copied off and compared first: %d files' % len(need), 'books: not everything was safe on the Mac: %s' % sorted(set(need) ^ set(cp)))
p3 = subprocess.run(['/bin/sh', inst + '/remove-amazon-books.sh'], capture_output=True, text=True, stdin=subprocess.DEVNULL)
test(p3.returncode == 0 and tree(usroot) == after, 'books: a second run changes nothing', 'books: a second run changes something: %s' % (p3.stdout + p3.stderr)[-300:]); shutil.rmtree(r0)
# one copy arrives damaged: nothing may be removed
r0, us, inst, go, stay, only = drive(); before = tree(r0 + '/mnt/us/')
s = open(inst + '/remove-amazon-books.sh').read(); open(inst + '/remove-amazon-books.sh', 'w').write(s.replace('&& cat "./$p"; }', '&& cat "./$p" | tail -c +2; }'))
p4 = subprocess.run(['/bin/sh', inst + '/remove-amazon-books.sh'], capture_output=True, text=True, stdin=subprocess.DEVNULL)
test('| tail -c +2' in open(inst + '/remove-amazon-books.sh').read() and p4.returncode == 1 and tree(r0 + '/mnt/us/') == before, 'books: when one copy arrives damaged, nothing is removed', 'books: goes on after a damaged copy'); shutil.rmtree(r0)
bs = rd('remove-amazon-books.sh') + rd('books-plan.py')
test('MAP.txt' not in bs and re.search(r'd_list >"\$SAVE/listing-all\.txt"', bs), 'books: no list of titles is used, the plan comes from the Kindle at that moment', 'books: the plan rests on an old list')
def gate(**w):
    r0, us, inst, go, stay, only = drive(); before = tree(r0 + '/mnt/us/')
    for k, v in w.items():
        q = r0 + {'healthy': '/run/kos/healthy', 'env': '/run/kos/boot.env', 'conf': '/run/kos/stock/etc/upstart/kos-proof.conf', 'h': '/h', 'u': '/u'}[k]
        if v is None: os.remove(q)
        else: put_file(q, v)
    p = subprocess.run(['/bin/sh', inst + '/remove-amazon-books.sh'], capture_output=True, text=True, stdin=subprocess.DEVNULL); same = tree(r0 + '/mnt/us/') == before; shutil.rmtree(r0); return p.returncode, same
g = [gate(healthy=None), gate(env=None), gate(h='kindle-rescue\n'), gate(conf='x'), gate(u='2.6.31-rt11-kos\n')]
test(g == [(3, True)] * 5, 'books: it removes nothing on a start that is not healthy, from Amazon\'s system, in rescue and during a kernel proof', 'books: it runs when it should not: %s' % g)
def by_hand(names):    # the second line of defence: d_remove gets a list it should never get
    r0, us, inst, go, stay, only = drive(); t = ''
    for n in names: put_file(r0 + '/mnt/us/' + n, b'z'); t += 'f %s %s\n' % (hashlib.sha256(b'z').hexdigest(), n)
    put_file(r0 + '/tmp/kos-books.txt', t); sw = re.search(r"^SWAP=(.*)$", BOOKS_LIB, re.M).group(1)
    p = run('M=%s; SWAP=%s\nperl -pe "$SWAP" "$1" | /bin/dash -s -- --on-device d_remove' % (r0, sw), inst + '/remove-amazon-books.sh')
    left = [n for n in names if os.path.exists(r0 + '/mnt/us/' + n)]; shutil.rmtree(r0); return left, p.stdout + p.stderr
bh = ['documents/a.epub', 'documents/b.EPUB', 'documents/c.Pdf', 'documents/d.LUA', 'documents/e.lua.old', 'documents/Dictionaries/f.azw', 'documents/MY CLIPPINGS.txt', 'system/g.azw3', 'h.txt']
lf, o = by_hand(bh + ['documents/i.azw3', 'Indexer_Dump_7.txt'])
test(lf == bh, 'books: the part on the Kindle refuses EPUB, PDF and LUA in any spelling, dictionaries, clippings and everything outside documents/ also when the list names them', 'books: d_remove would take or keep the wrong file: %s %s' % (lf, o[-300:]))
bc = '\n'.join(code('remove-amazon-books.sh'))
test('converted' not in bc and 'copy_book' not in bc and not [l for l in bc.split('\n') if re.search(r'\bput\s', l) and '$LIST' not in l], 'books: the script puts no book on the Kindle, only its own list in memory', 'books: the script still adds something')

# 19. the guard of partition 1, REVIEW-BOOKS1 findings 6 to 9
sl = {(s0, p0): (sumfile('kindle', 'away', 'back', slot=s0, p1=p0), sumfile('kindle-rescue', 'away', 'back SUM', slot=s0, p1=p0)[0]) for s0 in ('amazon', 'ours') for p0 in ('amazon', 'ours')}
test(all((v[0][0] == v[1] == [(0, False), (3, False)]) == (k == ('ours', 'amazon')) and (k == ('ours', 'amazon') or v[0][0] == v[1] == [(0, False), (0, True)]) for k, v in sl.items()),
     'the checksum comes back only when partition 1 is swyr\'s or Amazon\'s kernel is in the slot, whoever asks', 'device/image-sum.sh brings the checksum back at the wrong time: %s' % sl)
def guarded(n, slot):    # d_guard of install-a.sh or uninstall-a.sh on the pretend Kindle
    r0 = tempfile.mkdtemp(); chip(r0, slot)
    for a, t in (('/proc/board_id', '00A1\n'), ('/proc/cpuinfo', 'MX50 YOSHIME\n'), ('/etc/prettyversion.txt', 'Kindle 5.6.1.1 (x)\n'), ('/proc/cmdline', 'root=/dev/mmcblk0p1\n')): put_file(r0 + a, t)
    os.makedirs(r0 + '/mnt/rwfs'); os.makedirs(r0 + '/var/local/kindle-os')
    t = re.sub(r'(?<![\w$/}])/(proc|etc|mnt|run|var|dev/mmcblk0 )', lambda m: r0 + m.group(), fun(n, *(['d_guard'] if n == 'install-a.sh' else ['d_paths', 'd_guard'])).replace('$P/var', '/var'))
    p = run('no() { echo "REFUSED: $*"; exit 3; }\nuname() { echo 2.6.31-rt11-lab126; }\nid() { echo 0; }\nd_ask() { case $1 in f_platform) echo yoshime3 ;; *) echo celeste ;; esac; }\n' + t + 'd_guard'); shutil.rmtree(r0); return p.returncode, p.stdout
gs = [guarded(n, x) for n in ('install-a.sh', 'uninstall-a.sh') for x in ('amazon', 'ours')]
test([x[0] for x in gs] == [0, 3, 0, 3] and all('kernel slot' in x[1] for x in gs[1::2]) and rising(order('install-a.sh', r'^dev d_guard\b', r'^dev d_sum_away\b')) and rising(order('uninstall-a.sh', r'^dev d_guard\b', r'^dev d_off\b')),
     'install-a.sh and uninstall-a.sh read the kernel slot first and refuse while our kernel would start next, also when Amazon\'s still runs', 'install-a.sh or uninstall-a.sh does not look at the slot: %s' % gs)
cl = {c: prove('--clean', case=c) for c in ('', 'slot is ours')}
test(cl['']['code'] == 0 and cl['slot is ours']['code'] == 1 and 'does not hold Amazon' in cl['slot is ours']['out'], 'prove-kernel.sh --clean does nothing when our kernel is in the slot', 'prove-kernel.sh --clean: %s' % [(x['code'], x['out'][-300:]) for x in cl.values()])
nh = prove('--rescue', case='no hook')
test(nh['code'] == 3 and 'boot hook' in nh['out'] and len(nh['hist']) == 1, 'the proof does not start when swyr\'s hook is not in Amazon\'s start-up', 'the proof starts without the hook: %s' % nh['out'][-300:])
def early(why, there=True, hang=False):
    '''the real boot switch under our kernel, at an exit before it mounts the drive. What happened, in order'''
    r0, sp, b, w, repl = awake_world(); f = r0 + '/mnt/rwfs/kindle-os/kindle-os.img.sha256'
    if why == 'three': w('/var/local/kindle-os/boot/enabled', 'on\n'); w('/var/local/kindle-os/tries', '3\n')
    os.makedirs(os.path.dirname(f))
    if there: open(f, 'w').write('x')
    w('/bin/uname', '#!/bin/sh\necho 2.6.31-rt11-kos\n', True); w('/bin/sleep', '#!/bin/sh\n/bin/sleep %s\n' % ('0.05' if hang else '0.5'), True)
    w('/var/local/kindle-os/boot/restore-kernel.sh', 'echo "KERNEL $([ -e %s ] && echo there || echo gone)" >>%s/calls\n' % (f, r0))
    if hang: w('/bin/mount', '#!/bin/sh\n/bin/sleep 6\n', True)
    p = subprocess.run(['sh', b + '/boot/stage.sh'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    c = calls(r0); log = open(b + '/log/boot.log').read()
    if hang: time.sleep(5)
    shutil.rmtree(r0, ignore_errors=True); return p.returncode, [x for x in c if x.startswith(('KERNEL', 'mount', 'umount', 'losetup -', 'reboot'))], 'did not answer' in log
e1, e2, e3, e4 = early('off'), early('three'), early('off', there=False), early('three', hang=True)
want = lambda e: e[0] == 0 and 'KERNEL gone' in e[1] and any('remount,rw' in x for x in e[1]) and [x.split()[0] for x in e[1]][-4:] == ['umount', 'losetup', 'KERNEL', 'reboot'] and not e[2]
test(want(e1) and want(e2), 'boot switch: under our kernel the checksum file is put away and the drive let go before the exits "switched off" and "three failed starts" write Amazon\'s kernel back', 'boot switch: an early exit leaves the checksum file: %s %s' % (e1, e2))
test(e3[0] == 0 and not any('remount' in x for x in e3[1]) and 'KERNEL gone' in e3[1] and e4[0] == 0 and 'KERNEL there' in e4[1] and 'reboot -n -f' in e4[1] and e4[2],
     'boot switch: it writes nothing to the drive when the file is not there, and a drive that hangs does not keep Amazon\'s kernel from being written back', 'boot switch: %s %s' % (e3, e4))
def mark(step, p1, mounts=True):
    r0 = tempfile.mkdtemp(); chip(r0, 'ours', p1); os.makedirs(r0 + '/p3/kindle-os'); put_file(r0 + '/proc/sys/vm/drop_caches', '')
    if step == 'd_unmark': put_file(r0 + '/p3/kindle-os/system-is-swyr', 'x')
    t = 'OURS=%s\nMARK=/p3/kindle-os/system-is-swyr\n' % re.search(r'^OURS=(\w+)', rd('install-c.sh'), re.M).group(1) + fun('install-c.sh', step)
    p = run('no() { exit 3; }\nsync() { echo "sync $([ -e %s/p3/kindle-os/system-is-swyr ] && echo there || echo gone)"; }\nmount() { %s; }\n' % (r0, ':' if mounts else 'return 1') + re.sub(r'(?<![\w$/}])/(p3/|proc/|dev/mmcblk0)', lambda m: r0 + m.group(), t) + step)
    there = os.path.exists(r0 + '/p3/kindle-os/system-is-swyr'); shutil.rmtree(r0); return p.returncode, there, p.stdout.strip()
mk = [mark('d_mark', 'ours'), mark('d_mark', 'amazon'), mark('d_unmark', 'amazon'), mark('d_unmark', 'ours', mounts=False)]
test(mk[0] == (0, True, 'sync there') and mk[1][:2] == (3, False) and mk[2] == (0, False, 'sync gone') and mk[3][:2] == (3, True), 'install-c.sh: the mark system-is-swyr is written only when partition 1 has swyr\'s number, taken away with a sync, and a partition 3 that does not open is an error', 'install-c.sh: the mark is wrong: %s' % mk)
test(at(r'image_sum away') < at(r'^\[ -z "\$RESTORE" \] \|\| dev d_unmark \|\| die') < at(r'flash-root -') < at(r'the partition does not hold') < at(r'^\[ -n "\$RESTORE" \] \|\| dev d_mark\b') < at(r'leave-rescue') < 10**6,
     'install-c.sh: with --restore the mark goes before the write, otherwise it comes after partition 1 was read back', 'install-c.sh: the mark comes and goes at the wrong moment')
test(first(cg, r'skip=1128.*= "\$OURS" \] \|\| no') < first(cg, r'^use_rescue\b') < 10**6 and OURID in rd('install-c.sh') and all(OURID in x for x in (rd('device/image-sum.sh'), INIT)) and '6b6f732d-7077-4131-8000-000000000001' in rd('../rootfs/assemble.sh'),
     'the number of swyr\'s file system is the same in rootfs/assemble.sh, rescue, image-sum.sh and install-c.sh, and an image without it is not written', 'the number of swyr\'s file system differs between the files')
# 24. the review of the --system half
sy = lambda case='', **k: prove('--system', case=case, image=NEWIMG, rounds=k.pop('rounds', '1'), **k); tell = lambda x: (x['code'], x['rec'], x['state'], x['left'], x['out'][-260:])
bk = {c: sy(c) for c in ('our kernel dies', 'our kernel dies, drive read only')}
test(all(x['code'] == 1 and x['rec'] == [('full', 'FAIL')] and 'did not stay up' in x['out'] and x['sum'] and not x['left'] for x in bk.values()), 'system-1: a kernel that crashes 100 s after the first login is a FAIL at once, also when swyr on Amazon\'s kernel answers next and clears the counter', 'system-1: a kernel that crashes in every start passes: %s' % [tell(x) for x in bk.values()])
hb = [x.split()[0] for x in bk['our kernel dies']['hist']]
test(hb[:5] == ['amazon', 'kexec', 'swyrB', 'our', 'amazon'], 'system-2: after a crash behind swyr\'s word Amazon\'s system comes, not swyr on Amazon\'s kernel', 'system-2: what came after the crash: %s' % hb)
fr = sy('from swyr'); fi = 'image=' + hashlib.sha256(b'image ' + NEWIMG.encode()).hexdigest()
test(fr['code'] == 0 and len(fr['full']) == 1 and all(' ' + x in fr['full'][0].replace(' | ', ' ') for x in (fi, 'wifi=login', 'screen=yes', 'touch=yes', 'battery=yes', 'light=yes', 'restart=', 'word=always')) and '192.168' not in fr['full'][0] and fr['state'] == 'swyrA', 'system-3 and 5: a PASS names the image, wifi, screen, touch, battery, light and how long the ordered restart took', 'system-3, 5: the PASS does not say what it stands for: %s %s' % (fr['full'], tell(fr)))
def good_for(img):
    d = tempfile.mkdtemp(); open(d + '/k', 'w').write('x'); os.utime(d + '/k', (1, 1)); open(d + '/kernel-proof.txt', 'w').write(''.join('%s | aaa | %s | PASS | boot=%s%d image=%s | v\n' % (time.strftime('%F %T'), k, k, i, 'one' if k == 'full' else '') for k in ('rescue', 'full') for i in range(3)))
    p = subprocess.run(['sh', '-c', '. "$1/lib.sh"; SAVE_ROOT=$2; KERNEL=$2/k; proof_good aaa ' + img, 'x', SIDE, d], capture_output=True, text=True); shutil.rmtree(d); return p.stdout.strip()
test((good_for('one'), good_for('two'), good_for('on')) == ('3', '0', '0') and 'proof_good "$KERNEL_SUM" "$(sum "$IMAGE")"' in open(SIDE + '/install-b.sh').read(), 'system-3: starts of another image do not count for the flash', 'system-3: a proof made with one image counts for another: %s' % [good_for(x) for x in ('one', 'two')])
pt = {c: sy(c) for c in ('no wifi', 'no touch', 'blank screen', 'slow restart')}
test(all(x['code'] == 1 and x['rec'] == [('full', 'FAIL')] and x['state'] == 'amazon' and not x['left'] for x in pt.values()), 'system-5: a start without wifi, without touch, with an empty screen, or one that does not restart when it is told to is a FAIL', 'system-5: a start with a dead part passes: %s' % [(c, tell(x)) for c, x in pt.items()])
nw = sy('from swyr, no wifi now')
test(nw['code'] == 3 and nw['hist'] == ['swyrA 1000'] and 'wifi' in nw['out'], 'system-5: when swyr has no wifi on Amazon\'s kernel either, the half does not begin', 'system-5: %s' % (tell(nw),))
g6 = {'no ' + k: sy(rows=[x for x in ROWS if x[0] != k]) for k in ('guard', 'crash', 'alone')}; g6['2 rescue'] = sy(rows=ROWS[1:]); g6['crash failed'] = sy(rows=ROWS + [('crash', 'FAIL')]); g6['no rounds'] = sy(rounds='0')
test(all(x['code'] in (1, 3) and not kx(x) and len(x['hist']) == 1 for x in g6.values()) and sy(rows=ROWS + [('full', 'FAIL')])['code'] == 0, 'system-6: --system begins only when all of --rescue has passed, the last time it was made, and not with 0 rounds. A failure of its own does not ask for --rescue again', 'system-6: --system jumps without the whole of --rescue: %s' % {k: (x['code'], len(kx(x))) for k, x in g6.items()})
rs, se = sy('rescue stays'), sy('script ends')
test(rs['code'] == 1 and 'rescue stays because: the last three starts did not prove good' in rs['out'] and not rs['left'], 'system-7: when rescue stays instead of starting swyr, its reason is fetched before its button is pressed', 'system-7: nobody hears why rescue stayed: %s' % (tell(rs),))
test(se['code'] == 143 and se['state'] == 'amazon' and se['sum'] and not se['left'] and 'NOT CLEANED UP' not in se['out'], 'system-7: a script that is ended while swyr runs under our kernel restarts into Amazon\'s system and cleans up', 'system-7: swyr is left behind under our kernel: %s' % (tell(se),))
dy = run('R=%s; hostname() { echo kindle; }\n' % 'x' + 'dmesg() { echo "a good line"; echo "connected to ssid HomeNet"; echo "psk=abc"; }\n' + fun('prove-kernel.sh', 'd_why') + '\nd_why').stdout if SIDE == D else ''
test(SIDE != D or 'a good line' in dy and 'HomeNet' not in dy and 'abc' not in dy, 'system-7: no line about a wifi network or its key comes to this Mac', 'the name of the wifi network gets into a log: %s' % dy)
nk = prove('--rescue', rounds='1', key=False)
test(nk['code'] == 1 and len(nk['hist']) == 1 and "public key is not in" in nk['out'], 'REVIEW-PROOF5 S4: when rescue\'s key is not on this Mac the proof ends before it touches the Kindle', 'the missing key is found only when a start is on its way: %s' % nk['hist'])
# 22. REVIEW of stage C, MUST 1: who answers as rescue. Real ssh and sshd on this Mac's own address, no Kindle
def host_keys(d):
    """public halves of the host key files in the rescue system inside a kernel (an uncompressed cpio archive in the uImage)"""
    out = []
    for m in re.finditer(rb'070701([0-9a-fA-F]{104})/?etc/dropbear/host_ed25519\0', d):
        f = [int(m.group(1)[8 * j:8 * j + 8], 16) for j in range(13)]; a0 = m.start() + (110 + f[11] + 3) // 4 * 4; out.append(d[a0:a0 + f[6]][-32:])
    return out
import base64, socket
RP = os.path.dirname(UIMG) + '/../rescue/host_ed25519'
test(ks == kr and host_keys(u) == [base64.b64decode(open(RP + '.pub').read().split()[1])[-32:]], 'rescue\'s host key: the one host key file inside this uImage has exactly the public half that is in host_ed25519.pub', 'host_ed25519.pub is not the key inside this kernel')
def who_is_rescue(lib):
    """use_rescue of this lib.sh asks: another system's login, rescue's, the other one again, all at one address and port. Then the entry it keeps"""
    r0 = tempfile.mkdtemp(); W = lambda n, t: (open(os.open(r0 + '/' + n, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), 'wb').write(t))
    q = lambda x: len(x).to_bytes(4, 'big') + x
    s0 = open(RP, 'rb').read(); s0 = s0[19:]; pubk = s0[-32:]; kt = b'ssh-ed25519'		# dropbear's form: type, then 64 bytes. OpenSSH wants its own
    sec = b'\1\2\3\4' * 2 + q(kt) + q(pubk) + q(s0) + q(b''); sec += bytes(range(1, 1 + -len(sec) % 8))
    W('rescue', b'-----BEGIN OPENSSH ' + b'PRIVATE KEY-----\n' + base64.encodebytes(b'openssh-key-v1\0' + q(b'none') + q(b'none') + q(b'') + (1).to_bytes(4, 'big') + q(q(kt) + q(pubk)) + q(sec)) + b'-----END OPENSSH ' + b'PRIVATE KEY-----\n')
    for x in ('amazon', 'login'): subprocess.run(['ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-f', r0 + '/' + x], stdin=subprocess.DEVNULL)
    shutil.copy(r0 + '/login.pub', r0 + '/auth'); l = socket.socket(); l.bind(('127.0.0.1', 0)); port = str(l.getsockname()[1]); l.close(); out = []
    for who in ('amazon', 'rescue', 'amazon'):
        W('conf', ('Port %s\nListenAddress 127.0.0.1\nHostKey %s/%s\nAuthorizedKeysFile %s/auth\nPidFile none\nStrictModes no\nUsePAM no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n' % (port, r0, who, r0)).encode())
        d = subprocess.Popen(['/usr/sbin/sshd', '-D', '-e', '-f', r0 + '/conf'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(50):
            try: socket.create_connection(('127.0.0.1', int(port)), 1).close(); break
            except OSError: time.sleep(0.1)
        p = run('HERE=%s; . "$1"; SAVE_ROOT=%s/save; KOS_CABLE=127.0.0.1; KOS_USER=$(id -un); KOS_KEY=%s/login; use_rescue; KOS_PORTS=%s; if try_login; then echo rescue; else echo "not rescue"; fi' % (D, r0, r0, port), lib); out.append(p.stdout.strip()); d.terminate(); d.wait()
    e = r0 + '/save/rescue-known-hosts'; kept = open(e).read() if os.path.exists(e) else ''; shutil.rmtree(r0); return out, kept.split()[:3] == ['kindle-rescue'] + open(RP + '.pub').read().split()[:2] and kept.count('\n') == 1
wr = who_is_rescue(os.path.join(D, 'lib.sh'))
test(wr == (['not rescue', 'rescue', 'not rescue'], True), 'whoever answers at rescue\'s address with another key (Amazon\'s system, swyr) is not rescue and is not remembered, rescue\'s own key is taken, also afterwards (real ssh and sshd)', 'the wrong machine is taken for rescue, or rescue is locked out: %s' % (wr,))
def ask_c(name):
    m = fun('install-c.sh', 'mac_main'); m = m[m.index('\tuse_rescue\n'):m.index('\tenter_rescue\n')]
    return run('RESTORE=; IMAGE=x\nsay() { :; }\nsum() { echo s; }\nuse_rescue() { :; }\nuse_system() { :; }\ntry_login() { :; }\nfind_login() { :; }\nkssh() { [ "$*" != hostname ] || echo %s; }\ndev() { echo "$*"; }\n' % name + m).stdout.strip()
test(ask_c('kindle') == 'd_guard B s' and ask_c('kindle-rescue') == '', 'install-c.sh leaves its guard out only when the machine itself says it is rescue', 'install-c.sh takes any login for rescue and leaves its guard out')
# 23. REVIEW-B1 and the gate (kernel/gate/GATE.txt): the whole of install-b.sh and uninstall-b.sh against a pretend Kindle whose chip, power and login fail when they are told
#     to, and which starts what the bootloader and the gate would start from the bytes in its slot
FLASH = r'''
M=__R__; KOS_BUILD=$M/build; SAVE_ROOT=$M/save; LOGIN_WAIT=1500; SLOW=$M/clock
clock() { cat $M/clock; }
sleep() { echo $(($(cat $M/clock) + $1)) >$M/clock; /bin/sleep 0.05; }
find_login() { KOS_HOST=x; KOS_PORT=2223; }
mac_awake() { : ; }
away() { [ -e $M/down ] || [ -e $M/away ]; }	# down: it is starting. away: how many logins fail after that
try_login() { echo asked >>$M/tries.mac; KOS_HOST=x; KOS_PORT=2223; [ ! -e $M/down ] || return 1; [ ! -e $M/away ] || { n=$(($(cat $M/away) - 1)); if [ $n -gt 0 ]; then echo $n >$M/away; else rm $M/away; fi; return 1; }; }
image_sum() { case $1 in away) rm -f $M/mnt/us/kindle-os/kindle-os.img.sha256 ;; esac; }
kssh() {
	! away || return 255
	case "$*" in
	'/bin/sh '*add-drivers.sh*) return 0 ;;
	*"mv "*write-slot.sh*) case "$(cat $M/case)" in "power goes") echo 0 >$M/sys/devices/platform/aplite_charger.0/connected ;;
		"file damaged") for f in boot/swyr-kernel.img gate/box/ours.img; do [ ! -e $M/var/local/kindle-os/$f ] || echo x >>$M/var/local/kindle-os/$f; done ;;
		"other file") [ ! -e $M/var/local/kindle-os/gate/box ] || cp $M/other.img $M/var/local/kindle-os/gate/box/ours.img; cp $M/other.img $M/var/local/kindle-os/boot/swyr-kernel.img; sum $M/other.img >$M/var/local/kindle-os/boot/swyr-kernel.img.sha256 ;; esac ;;
	esac
	case "$*" in '/bin/sh -s -- '*) shift 3; perl -pe "$SWAP" >$M/script.$$; set -- /bin/dash $M/script.$$ "$@" ;; *) printf '%s\n' "$*" | perl -pe "$SWAP" >$M/script.$$; set -- /bin/dash $M/script.$$ ;; esac
	python3 -I $M/session.py $M "$@"
}
SWAP='s#PATH=/#PATH='$M'/bin:/sbin:/#; s#\[ -b /#[ -f /#; s#\bP=;#P='$M';#; s#(?<![\w\$\}/.])/(mnt/us|var/local|var/run|etc/|run/|proc/|sys/|usr/sbin/kos|lib/modules/2|dev/mmcblk0|data/)#'$M'/$1#g'
'''
SESSION = '''import os, select, subprocess, sys
M = sys.argv[1]; p = subprocess.Popen(sys.argv[2:], stdout=subprocess.PIPE, env=dict(os.environ, PATH=M + '/bin:/sbin:' + os.environ['PATH']), cwd=M, start_new_session=True)
while True:	# a login: hands the words on until the program ends or the line is cut. Then nobody reads them any more, and the program finds that out at its next word
    if os.path.exists(M + '/cut'): os.remove(M + '/cut'); open(M + '/away', 'w').write('3'); p.stdout.close(); sys.exit(255)
    if not select.select([p.stdout], [], [], 0.02)[0]: continue
    b = os.read(p.stdout.fileno(), 65536)
    if not b: sys.exit(p.wait())
    sys.stdout.buffer.write(b); sys.stdout.buffer.flush()
'''
# A restart: which kernel comes out of the slot, by the rules of GATE.txt, and which system then, by those of the boot switch and kos-health
BOOT = '''import hashlib, os, sys
M = sys.argv[1]; K = M + '/var/local/kindle-os/'; ex = os.path.exists; rd = lambda p: open(M + p, 'rb').read()
def wr(p, t): os.makedirs(os.path.dirname(M + p), exist_ok=True); open(M + p, 'w').write(t)
def rm(*l):
    for p in l:
        if ex(p): os.remove(p)
case = rd('/case').decode().strip(); s = rd('/dev/mmcblk0')[266240:]; O = rd('/build/kernel/out-next/uImage'); at = lambda a, n: s[a:a + n]
whole = lambda first: hashlib.md5(first + at(512, 4849152)).hexdigest() == '898a5d0d2c0903643b1149c1f134be89'
hist = lambda t: open(M + '/history', 'a').write(t + chr(10)); system = None; wr('/down', ''); __import__('time').sleep(1.5); mark = rd('/lpgr').decode().strip()
for n in range(8):
    if at(32, 9) == b'swyr gate':
        a = whole(at(4849664, 512)); o = at(5242880, len(O)) == O
        want = {'06200168': 'ours', '06240168': 'amazon', '06280168': 'amazon'}.get(mark, 'ours' if at(5177344, 4) == b'ours' else 'amazon')
        if mark == '06240168': mark = '06280168'
        if want == 'ours' and not o: want = 'amazon'; mark = '062C0168'
        if want == 'amazon' and not a: want = 'ours' if o else None
        if want == 'ours': mark = '06240168'
    else: want = 'amazon' if whole(at(0, 512)) else 'ours' if at(0, len(O)) == O else None
    wr('/lpgr', mark)
    if not want: hist('DARK'); sys.exit()
    if want == 'ours' and case == 'our kernel hangs': hist('ours hangs'); continue
    for p in os.listdir(M + '/var/run'):
        p = M + '/var/run/' + p; os.path.isdir(p) and [os.remove(p + '/' + x) for x in os.listdir(p)]; os.rmdir(p) if os.path.isdir(p) else os.remove(p)
    c = int(open(K + 'tries').read()) if ex(K + 'tries') else 0
    stock = ex(M + '/mnt/us/BOOT_STOCK') or c >= 3 or not ex(K + 'boot/enabled')
    if want == 'ours' and stock: hist('ours to stock'); continue
    system = 'amazon' if stock else 'swyr'; hist(want + ' ' + system); break
wr('/release', '2.6.31-rt11-' + ('kos' if want == 'ours' else 'lab126')); wr('/proc/uptime', '400.5 1'); wr('/proc/mounts', 'x %s/mnt/us vfat rw 0 0' % M + chr(10)); wr('/proc/sys/kernel/panic', '0')
rm(M + '/proc/kos-gate', *(M + '/run/kos/' + x for x in ('boot.env', 'healthy', 'login-ok')))
if system == 'amazon': wr('/var/run/kindle-owner-awake', '301 s after power on: preventScreenSaver set, code 0' + chr(10))
if system == 'swyr':
    wr('/run/kos/boot.env', 'KOS_STAGE=' + ('B' if want == 'ours' else 'A') + chr(10)); open(K + 'tries', 'w').write('3' if ex(K + 'boot/trial') else str(c + 1))
    if case != 'not good': wr('/run/kos/login-ok', 'mac'); wr('/run/kos/healthy', 'root login'); rm(K + 'tries')
wr('/boots', rd('/boots').decode() + 'x'); wr('/proc/sys/kernel/random/boot_id', 'boot%d' % len(rd('/boots'))); wr('/away', '3'); os.remove(M + '/down')
'''
AMAZON = open('/Users/owner/kindle-build/fw/uImage', 'rb').read(); OTHER = open(KOUT, 'rb').read(); pad = lambda b: b + bytes(-len(b) % 4096)
GD = os.path.dirname(D) + '/kernel/gate'; r0 = tempfile.mkdtemp(); subprocess.run(['python3', '-I', GD + '/slot.py', r0 + '/b', UIMG], stdout=subprocess.DEVNULL, check=True)
BOX = {n: open(r0 + '/b/' + n, 'rb').read() for n in os.listdir(r0 + '/b')}; shutil.rmtree(r0); G1, O1 = (hashlib.sha256(BOX[x]).hexdigest() for x in ('gate.4k', 'ours.img'))
JOBS = {'iram-2.txt': 'REGISTER: 00000000 none, free, as the gate needs it\ntried with gate.4k %s\nBOOTLOADER: IT TAKES THE GATE AND BOTH KERNELS, 9 of 62828 bytes differ from the published source\n' % G1, 'rest-2.txt': 'sha256 %s, 9830400 bytes, slot bytes 4849664 to 14680063\nREST: UNUSED, every byte is 00, in this read and 3 earlier ones\n' % hashlib.sha256(bytes(9830400)).hexdigest(), 'mark-2.txt': '12:00:00 MARK: HOLDS over: ordered chip timeout\n'}
SAID = "chip: PASSED, Amazon's kernel says reset=hard, this start began 17 seconds after the record"
class Flash:
    """a pretend Kindle in Amazon's system, for the scripts of folder src. lose: which writes of the slot come out wrong, counted from 0. cut: the login goes in the first one"""
    def __init__(s, case='', lose=(), cut=False, record=None, src=D, jobs={}, chip='PASS', img=NEWIMG, **sysfs):
        s.r0 = r0 = tempfile.mkdtemp(); R = s.R = lambda p, t='', x=False: put_file(r0 + p, t, x); b = '/var/local/kindle-os'; s.src = src
        s.inst = inst = r0 + '/install'; shutil.copytree(src, inst, ignore=shutil.ignore_patterns('*.txt')); now = lambda d=0: time.strftime('%F %T', time.localtime(time.time() - 86400 * d))
        R('/build/kernel/out-next/uImage', u); os.utime(r0 + '/build/kernel/out-next/uImage', (time.time() - 5 * 86400,) * 2); R('/build/kernel/out-next/SHA256SUMS', kr + '  uImage\n'); R('/build/kernel/out-next/modules/lib/modules/2.6.31-rt11-kos/modules.dep', 'x'); R('/build/fw/uImage', AMAZON)
        img = img.encode(); R('/build/out/kindle-os.img', img); R('/mnt/us/kindle-os/kindle-os.img', img); R('/mnt/us/kindle-os/kindle-os.img.sha256', 'x'); R('/mnt/us/BOOT_STOCK'); R('/other.img', pad(OTHER))
        ok3 = [(1, k, 'PASS', '%s%d' % (k, i)) for k in ('rescue', 'full') for i in range(3)] + [(1, k, 'PASS', k) for k in ('guard', 'hang', 'crash', 'alone', 'restart')]
        R('/save/kernel-proof.txt', '%s | x | chip | %s | %s, asked 30 s after power on, kindle=x tools=y | v\n' % (now(9), chip, SAID) + ''.join('%s | %s | %s | %s | x, wifi=%s screen=yes boot=%s image=%s | v\n' % (now(d), kr, k, res, 'heard 3 networks, no login (cable only)' if i.endswith('c') else 'login', i, hashlib.sha256(img).hexdigest()) for d, k, res, i in (ok3 if record is None else record(ok3)))); R('/save/stages.txt', 'x | A | confirmed | x\n')
        s.jobs(iram_1='BOOTLOADER: NOT USABLE FOR THE GATE\n'); os.utime(r0 + '/save/gate/iram-1.txt', (1, 1)); [R('/save/gate/' + k, v) for k, v in dict(JOBS, **jobs).items() if v]
        chip0 = bytes(266240) + pad(AMAZON); R('/dev/mmcblk0', chip0 + bytes((3649 + 3584) * 4096 - len(chip0))); R('/dev/mmcblk0p2', b'diags')
        R('/proc/board_id', '00A1\n'); R('/proc/cpuinfo', 'MX50 YOSHIME\n'); R('/proc/cmdline', 'root=%s/dev/mmcblk0p1\n' % r0); R('/proc/uptime', sysfs.get('uptime', '400') + '.5 1\n'); R('/proc/sys/vm/drop_caches'); R('/proc/sys/kernel/panic', '10\n'); R('/proc/sys/kernel/random/boot_id', 'boot0\n'); R('/etc/prettyversion.txt', 'Kindle 5.6.1.1 (x)\n'); R('/sys/block/mmcblk0/mmcblk0p1/start', '65536\n')
        R('/etc/upstart/functions', 'f_platform() { echo yoshime3; }\nf_board() { echo celeste; }\n'); R('/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity', sysfs.get('battery', '80%') + '\n'); R('/sys/devices/platform/aplite_charger.0/connected', sysfs.get('power', '1') + '\n')
        os.makedirs(r0 + '/var/run'); os.makedirs(r0 + '/run/kos')
        if sysfs.get('awake', '0'): R('/var/run/kindle-owner-awake', '301 s after power on: preventScreenSaver set, code %s\n' % sysfs.get('awake', '0'))
        for x, t in (('/boot/enabled', 'on\n'), ('/boot/stage.sh', 'x\n'), ('/trust-boot', 'x\n'), ('/log/boot.log', 'the log\n')): R(b + x, t)
        os.symlink(r0 + b, r0 + '/data'); R('/lib/modules/2.6.31-rt11-kos/modules.dep', 'x'); R('/clock', '1000\n'); R('/case', case + '\n'); R('/n', '0'); R('/lose', ' %s ' % ' '.join(map(str, lose))); R('/session.py', SESSION); R('/boot.py', BOOT); R('/history'); R('/boots'); R('/writes'); R('/lpgr', '00000000'); R('/release', '2.6.31-rt11-lab126')
        for x, c in (('uname', 'exec /bin/cat $M/release'), ('idme', 'echo main'), ('df', 'echo x 1 1 99999999 1% /'), ('sync', ':'), ('hostname', 'echo kindle'), ('stat', 'exec /usr/bin/stat -f %z "$3"'), ('sleep', 'exec /bin/sleep 0.1'), ('usleep', 'exec /bin/sleep 0.05'),
                     ('setsid', "case \"$*\" in *'sleep 3600'*) exit 0 ;; esac; exec python3 -I -c 'import os, sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])' \"$@\""), ('reboot', 'python3 -I $M/boot.py $M; /bin/kill -9 -$(/bin/ps -o pgid= -p $$ | tr -d " ")'),
                     # the module of the mark: /proc/kos-gate takes a word over when it is read, "once" only for a trial (as in kernel/test/gate-writer.sh)
                     ('cat', '[ "$*" = $M/proc/kos-gate ] || exec /bin/cat "$@"\nread -r a b <$M/proc/kos-gate; n=$(/bin/cat $M/lpgr)\ncase $a in once) [ ! -e $M/var/run/kos-gate-trial ] || n=06200168 ;; clear) n=00000000 ;; esac\nprintf %s $n >$M/lpgr\n'
                      'case $n in 00000000) w=none ;; 06200168) w=once ;; 06240168) w=trying ;; 06280168) w=failed ;; *) w=other ;; esac; echo "$n $w" >$M/proc/kos-gate; echo "$n $w"'),
                     ('insmod', 'case $(/bin/cat $M/release):$1 in *lab126:*/kos_gate-amazon.ko|*-kos:*/kos_gate-ours.ko) [ -s $1 ] && echo x >$M/proc/kos-gate ;; *) exit 1 ;; esac'), ('rmmod', 'rm $M/proc/kos-gate'),
                     ('dd', 'case "$*" in *seek=*) ;; *) exec /bin/dd "$@" ;; esac\nn=$(/bin/cat $M/n); echo $((n + 1)) >$M/n; for s in "$@"; do case $s in if=*) f=${s##*/} ;; seek=*) k=${s#seek=} ;; esac; done; echo "$((k - 65)) $f" >>$M/writes\n[ ! -e $M/cutnow ] || { mv $M/cutnow $M/cut; /bin/sleep 0.3; }\n/bin/dd "$@" conv=notrunc\ncase "$(/bin/cat $M/lose)" in *" $n "*) echo BAD | /bin/dd of=$M/dev/mmcblk0 bs=4096 seek=$k conv=notrunc ;; esac')): R('/bin/' + x, '#!/bin/dash\nM=%s\n%s\n' % (r0, c), True)
        sw = lambda t: subprocess.run(['perl', '-pe', re.search(r"^SWAP='(.*)'$", FLASH, re.M).group(1).replace("'$M'", r0)], input=t, capture_output=True, text=True).stdout
        # the scripts that lie on the Kindle find their way in the pretend one
        for f in ('restore-kernel.sh', 'write-slot.sh', 'stage.sh'):
            if os.path.exists(inst + '/device/' + f): R('/install/device/' + f, sw(open(src + '/device/' + f).read()))
        shutil.copytree(GD, r0 + '/kernel/gate', ignore=shutil.ignore_patterns('*.txt', 'jobs', 'kos-sector', 'gate-slot.sh')); R('/kernel/gate/gate-slot.sh', sw(open(GD + '/gate-slot.sh').read()))
        R('/kernel/gate/kos-sector', '#!/bin/dash\nM=%s\nn=$(/bin/cat $M/n); echo $((n + 1)) >$M/n; echo "sector $(($2 - 520))" >>$M/writes\n/bin/dd of="$1" bs=512 seek=$2 count=1 conv=notrunc 2>/dev/null\ncase "$(/bin/cat $M/lose)" in *" $n "*) echo BAD | /bin/dd of=$1 bs=512 seek=$2 conv=notrunc 2>/dev/null ;; esac\n' % r0, True)
        with open(inst + '/lib.sh', 'a') as f: f.write(FLASH.replace('__R__', r0) + ('stage_done() { cp $M/other.uImage "$KERNEL"; }\n' if case == 'file changes' else '')); R('/other.uImage', OTHER)
        hold_bin(r0 + '/x')
        for x in ('mount', 'umount'): R('/bin/' + x, open(r0 + '/x/bin/' + x).read().replace('M=%s/x' % r0, 'M=' + r0), True)
        R('/proc/mounts', 'x %s/mnt/us vfat rw 0 0\n' % r0)
        if cut: R('/cutnow')
    def jobs(s, **k): [s.R('/save/gate/%s.txt' % n.replace('_', '-'), t) for n, t in k.items()]
    def ex(s, x): return os.path.exists(s.r0 + x)
    def rd(s, x): return open(s.r0 + x).read() if s.ex(x) else ''
    def go(s, n, *a, **k):
        for x in ('/n', '/writes', '/history'): s.R(x, '0' if x == '/n' else '')
        for x, v in k.items(): s.R('/' + x, v)
        p = subprocess.run(['/bin/sh', s.inst + '/' + n, *a], capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL); time.sleep(0.5)
        c = open(s.r0 + '/dev/mmcblk0', 'rb').read()[266240:]; b = '/var/local/kindle-os'
        whole = lambda f: hashlib.md5(f + c[512:4849664]).hexdigest() == '898a5d0d2c0903643b1149c1f134be89'
        slot = 'OURS' if c.startswith(pad(u)) else 'AMAZON' if whole(c[:512]) else 'GATE' if c[:4096] == BOX['gate.4k'] and whole(c[4849664:4850176]) else 'OTHER' if c.startswith(OTHER) else 'NEITHER'
        st = [l.split(' | ', 1)[1] for l in s.rd('/save/stages.txt').split('\n') if l]
        return dict(stages=st, code=p.returncode, out=p.stdout + p.stderr, slot=slot, word=c[5177344:5177348].decode('latin-1').strip('\0'), rest=c[5242880:].startswith(pad(u)), writes=int(s.rd('/n')), wrote=s.rd('/writes').split('\n')[:-1], hist=s.rd('/history').split('\n')[:-1], mark=s.rd('/lpgr'),
                    good=len(re.findall('^PASSED gate=%s ours=%s ' % (G1, O1), s.rd(b + '/gate/trials'), re.M)), noted=[x for x in st if x.startswith('B |')][-1:], marks=[x for x in ('trust-boot', 'boot/trial') if s.ex(b + '/' + x)] + (['BOOT_STOCK'] if s.ex('/mnt/us/BOOT_STOCK') else []),
                    busy=s.ex('/var/run/kos-slot'), held=held(s.r0), holds=s.rd('/holds').split())
    def end(s): shutil.rmtree(s.r0, ignore_errors=True)
def flash(case='', then=None, args=(), **k):
    """install-b.sh once. then: uninstall-b.sh after it, on a chip that is good again"""
    w = Flash(case, **k); res = w.go('install-b.sh', *args)
    if then: w.R('/cutnow'); res = res, w.go('uninstall-b.sh', lose='')
    w.end(); return res
short = lambda x: (x['code'], x['slot'], x['writes'], x['hist'], x['out'][-250:])
BEFORE = ['trust-boot', 'BOOT_STOCK']; PREPARED = ['1264 choice-amazon.4k', '1184 copy.4k', '1280 ours.img']; UP = ['amazon amazon', 'ours swyr']
w0 = Flash(src=SIDE); s0 = w0.go('install-b.sh')
test(s0['code'] == 0 and (s0['slot'], s0['word'], s0['rest']) == ('GATE', 'amzn', True) and s0['wrote'] == PREPARED + ['sector 0'] and s0['hist'] == UP and s0['mark'] == '00000000' and s0['good'] == 1 and s0['noted'][0].startswith('B | trial | passed, 1 good') and s0['marks'] == ['boot/trial'] and not s0['busy'],
     'install-b.sh from beginning to end on a pretend Kindle: our kernel goes behind Amazon\'s, one sector of gate in front, an ordinary restart brings Amazon\'s kernel, the trial ours, and it is counted. No write from the start of the slot', 'the straight road does not work: %s %s' % (s0['wrote'], short(s0)))
x1 = w0.go('uninstall-b.sh'); x2 = w0.go('uninstall-b.sh', '--restart')
test(x1['code'] == 3 and x1['writes'] == 0 and x1['hist'] == [] and x1['slot'] == 'GATE' and x2['code'] == 0 and (x2['slot'], x2['mark'], x2['wrote']) == ('AMAZON', '00000000', ['1264 choice-amazon.4k', 'sector 0']) and 'kernel=' not in x2['out'] and x2['hist'][0] == 'amazon amazon' and x2['noted'][0].startswith('B | withdrawn') and 'BOOT_STOCK' not in x2['marks'],
     'uninstall-b.sh while our kernel runs behind the gate: refuses without --restart, with it goes to Amazon\'s system, and takes the gate out by its own steps. No gate, Amazon\'s kernel whole, the mark cleared', 'uninstall-b.sh with a gate: %s %s %s' % (short(x1), short(x2), x2['wrote'])); w0.end()
m1 = flash(lose=[0], cut=True, src=SIDE), flash(lose=[3, 4, 5], cut=True, src=SIDE), flash(lose=range(3, 12), then=True, src=SIDE)
test(short(m1[0])[:4] == (0, 'GATE', 5, UP), 'M1: the login goes during the write and the first try was not good: the Kindle writes again by itself, and the Mac reads how it ended over a new login', 'M1: a lost login ends the write: %s' % (short(m1[0]),))
test(short(m1[1])[:4] == (1, 'AMAZON', 7, []) and 'can be restarted' in m1[1]['out'] and m1[1]['marks'] == BEFORE and m1[1]['noted'][0].startswith('B | writing'), 'M1: the gate does not go in with three tries: Amazon\'s first sector is back in the slot, nobody had to be there, nothing is restarted', 'M1: Amazon\'s kernel is not put back: %s' % (short(m1[1]),))
m1u = m1[2][1] if isinstance(m1[2], tuple) else m1[2]
test(m1[2][0]['slot'] == 'NEITHER' and 'DO NOT RESTART' in m1[2][0]['out'] and m1[2][0]['hist'] == [] and short(m1u)[:4] == (0, 'AMAZON', 1, []) and m1u['wrote'] == ['0 stock-kernel.img'], 'M1: a slot that is not good is said, and uninstall-b.sh writes the whole of Amazon\'s kernel, also when its login goes in the middle', 'M1: uninstall-b.sh: %s %s' % (short(m1[2][0]), short(m1u)))
m3 = flash('file changes', src=SIDE), flash('other file', src=SIDE)
test(short(m3[0])[:3] == (3, 'AMAZON', 0) and 'has changed' in m3[0]['out'], 'M3: a kernel file that changes after it was looked at is not taken, nothing is written', 'M3: another kernel than the proven one goes through: %s' % (short(m3[0]),))
test(short(m3[1])[:3] == (1, 'AMAZON', 0) and 'ours.img is damaged' in m3[1]['out'], 'M3: the Kindle itself refuses any file but the box that was made from the proven kernel', 'M3: the Kindle writes another kernel: %s' % (short(m3[1]),))
R4 = {'a failure after them': lambda x: x + [(0, 'full', 'FAIL', 'f')], 'a failure between them': lambda x: x[:4] + [(1, 'crash', 'FAIL', 'f')] + x[4:], 'guard failed last': lambda x: x + [(0, 'guard', 'FAIL', 'f')] + [(0,) + y[1:3] + ('n' + y[3],) for y in x[:6]],
      'too old': lambda x: [(8,) + y[1:] for y in x], 'older than the file': lambda x: [(6,) + y[1:] for y in x], 'one test too old': lambda x: x[:-1] + [(8,) + x[-1][1:]]}
m4 = {k: flash(record=v, src=SIDE) for k, v in R4.items()}; m4g = flash(record=lambda x: x + [(0, 'full', 'FAIL', 'f')] + [(0,) + y[1:3] + ('n' + y[3],) for y in x[:6]], src=SIDE)
test(all(short(x)[:3] == (3, 'AMAZON', 0) for x in m4.values()) and m4g['code'] == 0, 'M4: a proof with a failure after or among it, one older than 7 days or than the kernel file, and a guard, hang, crash or start alone that failed the last time are refused. Three new passes of both halves answer a failure', 'M4: the record is read wrongly: %s %s' % ({k: x['code'] for k, x in m4.items()}, short(m4g)))
s1 = {k: flash(src=SIDE, **v) for k, v in {'no cable power': dict(power='0'), 'not awake': dict(awake=''), 'awake failed': dict(awake='1'), 'just started': dict(uptime='200'), 'battery': dict(battery='49%')}.items()}; s1g = flash('power goes', src=SIDE)
test(all(short(x)[:3] == (3, 'AMAZON', 0) for x in s1.values()) and short(s1g)[:3] == (1, 'AMAZON', 0) and 'no power from the cable' in s1g['out'], 'S1: no power from the cable, no keep-awake note, an Amazon system that is up for less than 5 minutes and a battery below 50 % are refused, and the Kindle asks again right before it writes', 'S1: not asked: %s %s' % ({k: x['code'] for k, x in s1.items()}, short(s1g)))
s2 = flash('file damaged', src=SIDE)
test(short(s2)[:3] == (1, 'AMAZON', 0) and s2['marks'] == BEFORE, 'S2: a refusal before the write leads to no write, Amazon\'s kernel stays in the slot as it was', 'S2: the slot is written although nothing had to be: %s' % (short(s2),))
g1 = {k: flash(src=SIDE, **v) for k, v in {'no job a': dict(jobs={'iram-2.txt': ''}), 'no job b': dict(jobs={'rest-2.txt': ''}), 'no job c': dict(jobs={'mark-2.txt': ''}), 'job a says no': dict(jobs={'iram-3.txt': 'BOOTLOADER: NOT USABLE FOR THE GATE\n', 'iram-2.txt': ''}), 'register in use': dict(jobs={'iram-2.txt': JOBS['iram-2.txt'].replace('00000000', '00000400')}),
      'job a put together on the Mac': dict(jobs={'iram-2.txt': '', 'iram-2-checked.txt': JOBS['iram-2.txt']}), 'job b says no': dict(jobs={'rest-2.txt': 'REST: IN USE\n'}), 'job c says no': dict(jobs={'mark-2.txt': '12:00:00 MARK: LOST over ordered\n'}), 'chip failed last': dict(chip='FAIL')}.items()}
test(all(short(x)[:4] == (3, 'AMAZON', 0, []) and x['noted'] == [] for x in g1.values()), 'gate-4: without a yes of the jobs a, b and c, the newest of each, and without kexec-boot --chip PASSED as the last word about it, nothing is written and nothing sent', 'gate-4: goes on without: %s' % {k: short(x)[:4] for k, x in g1.items()})
g2 = flash(jobs={'iram-2.txt': JOBS['iram-2.txt'].replace(G1, '0' * 64)}, src=SIDE)
test(short(g2)[:4] == (1, 'AMAZON', 3, []) and 'takes this gate' in g2['out'], 'gate-4: a result of job a that was made with another gate stops before the switch, Amazon\'s kernel starts as before', 'gate-4: an old result counts: %s' % (short(g2),))
wf = Flash('our kernel hangs', src=SIDE); f1 = wf.go('install-b.sh'); f2 = wf.go('install-b.sh', '--trial'); f3 = wf.go('install-b.sh', '--trial', '--looked', case=''); f4 = wf.go('install-b.sh', '--trial'); f5 = wf.go('install-b.sh')
test(f1['code'] == 1 and f1['hist'] == ['amazon amazon', 'ours hangs', 'amazon swyr'] and f1['slot'] == 'GATE' and f1['mark'] == '06280168' and 'THE TRIAL FAILED' in f1['out'] and f1['good'] == 0 and f1['noted'][0].startswith('B | failed'), 'gate-7: a kernel that hangs on its trial: Amazon\'s comes back by itself, the trial does not count, the mark stays', 'gate-7: a failed trial: %s' % (short(f1),))
test(f2['code'] == 3 and f2['writes'] == 0 and f2['hist'] == ['amazon amazon'] and 'run this with --looked' in f2['out'] and f2['mark'] == '06280168' and f3['code'] == 0 and f3['good'] == 1 and f3['mark'] == '00000000' and f3['hist'] == ['ours swyr'], 'gate-7: no new trial and no clearing of "failed" without the word of somebody who has looked', 'gate-7: "failed" is cleared by a program: %s %s' % (short(f2), short(f3)))
test(f4['code'] == 0 and f4['good'] == 2 and f4['hist'] == ['amazon amazon', 'ours swyr'] and f4['writes'] == 0 and f5['code'] == 3 and f5['writes'] == 0, 'gate: --trial goes to Amazon\'s system by itself, and nothing in the slot is written for it. A second install over a gate is refused', 'gate: another trial: %s %s' % (short(f4), short(f5)))
nd = wf.go('install-b.sh', '--default-ours'); PASSES = NEWIMG + '\nGATE=/data/gate\t\t# here\n\t\tsetsid sh $GATE/gate-slot.sh - - passed >$RUN/gate.log 2>&1 </dev/null; c=$?\n'
test(nd['code'] == 3 and nd['hist'] == [] and nd['writes'] == 0 and 'STATUS.txt, THE GATE' in nd['out'], 'gate-7: ours does not become the default with an image that never says "passed" by itself', 'gate-7: default-ours with this image: %s' % (short(nd),)); wf.end()
wd = Flash(img=PASSES, src=SIDE); d1 = wd.go('install-b.sh'); d2 = wd.go('install-b.sh', '--default-ours'); [wd.go('install-b.sh', '--trial') for i in range(2)]; wd.jobs(mark_3='12:00:00 MARK: HOLDS over: ordered chip\n'); d3 = wd.go('install-b.sh', '--default-ours'); wd.jobs(mark_4='12:00:00 MARK: HOLDS over: ordered chip timeout\n'); d4 = wd.go('install-b.sh', '--default-ours')
test(d2['code'] == 3 and 'only 1 good' in d2['out'] and d3['code'] == 3 and 'timeout' in d3['out'] and d2['writes'] == d3['writes'] == 0 and d4['code'] == 0 and (d4['slot'], d4['word'], d4['wrote']) == ('GATE', 'ours', ['1264 choice-ours.4k']) and d4['hist'][-1] == 'ours swyr' and d4['noted'][0].startswith('B | default | ours'), 'gate-7: with an image that says "passed", 3 good trials and job c with the restart a hang makes, ours becomes the default', 'gate-7: default-ours: %s %s %s' % (short(d2), short(d3), short(d4)))
d5 = wd.go('install-b.sh', '--default-amazon'); test(d5['code'] == 0 and d5['word'] == 'amzn' and d5['slot'] == 'GATE' and d5['wrote'] == ['1264 choice-amazon.4k'], 'gate: Amazon\'s kernel is made the default again', 'gate: default-amazon: %s' % (short(d5),))
c1 = open(wd.r0 + '/dev/mmcblk0', 'r+b'); c1.seek(266240 + 2000000); c1.write(b'BAD'); c1.close(); d6 = wd.go('uninstall-b.sh')
test(d6['code'] == 0 and (d6['slot'], d6['mark'], d6['wrote'][-1:]) == ('AMAZON', '00000000', ['0 stock-kernel.img']) and 'first=damaged' in d6['out'], 'gate-6: Amazon\'s kernel damaged behind the gate: uninstall-b.sh sees it, writes the whole of it, and the gate and its mark are gone', 'gate-6: uninstall-b.sh with a damaged kernel behind the gate: %s' % (short(d6),)); wd.end()
wi = Flash(src=SIDE); wi.go('install-b.sh'); wi.R('/save/stages.txt', 'x | A | confirmed | x\nx | B | switched | x\n'); i1 = wi.go('install-b.sh', '--trial'); i2 = wi.go('install-a.sh', '--confirm'); wi.R('/lpgr', '06280168'); i3 = wi.go('uninstall-b.sh', '--restart')
test(i1['code'] == 0 and i1['hist'] == ['amazon amazon', 'amazon amazon', 'ours swyr'], 'gate: a run that ended between the switch and the ordinary restart: the ordinary restart comes before any trial', 'gate: a trial without the ordinary restart: %s' % (short(i1),))
test(i2['code'] != 0 and 'runs on trial' in i2['out'] and i2['hist'] == [] and 'trust-boot' not in i2['marks'], 'gate: install-a.sh --confirm does not confirm stage B while our kernel only runs on trial', 'gate: a trial is confirmed: %s' % (short(i2),))
test(i3['code'] == 0 and (i3['slot'], i3['mark']) == ('AMAZON', '00000000'), 'gate: uninstall-b.sh after a failed trial leaves no gate and no mark', 'gate: uninstall-b.sh leaves something: %s %s' % (short(i3), i3['mark'])); wi.end()
wn = Flash('not good', src=SIDE); n1 = wn.go('install-b.sh'); wn.end()
test(n1['code'] == 1 and n1['good'] == 0 and n1['mark'] == '06240168' and n1['noted'][0].startswith('B | failed'), 'gate-7: a login alone does not make a trial good: as long as swyr has not called the start good nothing is counted and "trying" stays', 'gate-7: counted without a good start: %s' % (short(n1),))
wr = Flash(src=SIDE); c1 = open(wr.r0 + '/dev/mmcblk0', 'r+b'); c1.seek(266240 + 9000000); c1.write(b'theirs'); c1.close(); r1n = wr.go('install-b.sh'); wr.end()
test(short(r1n)[:4] == (1, 'AMAZON', 0, []) and 'not what job B read' in r1n['out'], 'gate2-N4: when something lies in the rest of the slot that job b did not see, the first step refuses and nothing is written', 'gate2-N4: somebody\'s data is written over: %s' % (short(r1n),))
wm = Flash(src=SIDE); wm.go('install-b.sh'); wm.R('/var/local/kindle-os/boot/stock-kernel.img', 'damaged'); r2n = wm.go('install-b.sh', '--trial'); wm.end()
test(r2n['code'] == 1 and r2n['writes'] == 0 and "copy of Amazon's kernel on the Kindle is damaged" in r2n['out'] and 'ours swyr' not in r2n['hist'], 'gate2: no trial without the whole copy of Amazon\'s kernel on partition 3', 'gate2: a trial with no copy of Amazon\'s kernel: %s' % (short(r2n),))
def books(kernel, word=None):
    """may books be removed, with this kernel running and this in the slot?"""
    r0 = tempfile.mkdtemp(); a = pad(AMAZON); put_file(r0 + '/dev/mmcblk0', bytes(266240) + (a if not word else BOX['gate.4k'] + a[4096:] + BOX['copy.4k'] + bytes(79 * 4096) + BOX['choice-%s.4k' % word] + bytes(15 * 4096) + BOX['ours.img']))
    for x in ('/run/kos/boot.env', '/run/kos/healthy'): put_file(r0 + x, 'x')
    p = run('no() { echo "REFUSED: $*"; exit 3; }\nhostname() { echo kindle; }\nuname() { echo %s; }\nmd5sum() { md5 -q; }\n' % kernel + re.sub(r'(?<![\w$/}])/(run|dev/mmcblk0)', lambda m: r0 + m.group(), re.search(r'(?ms)^d_ready\(\) \{.*?^\}$', open(SIDE + '/remove-amazon-books.sh').read()).group()) + '\nd_ready')
    shutil.rmtree(r0); return p.returncode
bg = books('2.6.31-rt11-lab126'), books(KJ), books(KJ, 'amazon'), books(KJ, 'ours')
test(bg == (0, 3, 3, 0), 'gate2: no book is removed while our kernel only runs on trial, behind the gate as in a proof', 'gate2: books go during a trial: %s' % (bg,))
# 25. no job finds the Kindle asleep half way, and none leaves sleep switched off
NS = open(SIDE + '/device/no-sleep.sh').read() if os.path.exists(SIDE + '/device/no-sleep.sh') else 'exit 9'
# the hold of pass 11 in short: a mark for each name
NAMED = r'''#!/bin/sh
M=/run/kos/hold; do=$1; shift; name=job; case "${1-0}" in *[!0-9]*) name=$1; shift ;; esac; t=$(cut -d. -f1 /proc/uptime)
case $do in on) mkdir -p $M; n=$1; shift; echo "$((t + n)) $*" >$M/$name; echo "on: no sleep for $n s more. $* [$name]" ;; off) rm -f $M/$name; rmdir $M 2>/dev/null; echo "off or not" ;; *) exit 2 ;; esac
'''
def nosleep(system, *calls, power='1', kos_hold=False):
    """what no-sleep.sh says, whether sleep is held after each call, and whether anything outside memory was written"""
    r0 = tempfile.mkdtemp(); hold_bin(r0, kos_hold, lease=True); put_file(r0 + '/proc/mounts', 'x / ext3 ro 0 0\n'); put_file(r0 + '/proc/uptime', '900.1 1\n'); put_file(r0 + '/sys/devices/platform/aplite_charger.0/connected', power + '\n')
    put_file(r0 + '/bin/hostname', '#!/bin/sh\necho %s\n' % ('kindle-rescue' if system == 'rescue' else 'kindle'), True); os.makedirs(r0 + '/var/run'); os.makedirs(r0 + '/run/kos'); os.makedirs(r0 + '/data')
    if system == 'swyr': put_file(r0 + '/run/kos/boot.env', 'KOS_STAGE=A\n')
    if kos_hold in ('named', 'image'): put_file(r0 + '/usr/sbin/kos-hold', re.sub(r'(?<![\w$}/.])/(run/kos|sys|proc)\b', lambda m: r0 + '/' + m.group(1), NAMED if kos_hold == 'named' else rd('../rootfs/overlay/usr/sbin/kos-hold')).replace('#!/bin/sh', '#!/bin/dash'), True)
    t = re.sub(r'(?<![\w$}/.])/(var/run|run/kos|usr/sbin/kos|sys|proc)\b', lambda m: r0 + '/' + m.group(1), NS).replace('PATH=/usr', 'PATH=%s/bin:/usr' % r0); out = []
    for c in calls:
        if c == 'busy': put_file(r0 + '/busy', ''); continue
        if c == 'look': h = open(r0 + '/run/kos/hold').read().split(None, 1) if os.path.exists(r0 + '/run/kos/hold') else ['900', '']; out.append('%d %s' % (int(h[0]) - 900, h[1].strip())); continue
        if c.startswith('old '): put_file(r0 + ('/run/kos/job-awake' if system == 'swyr' else '/var/run/kos-job-awake'), '4242-%s\n' % c[4:]); subprocess.run([r0 + '/bin/mount', '-o', 'bind', '/dev/null', r0 + '/sys/power/state'], capture_output=True); put_file(r0 + '/bin/sleep', '#!/usr/bin/perl\nfor (1..$ARGV[0]) { last unless -d "%s/bin"; sleep 1 }\n' % r0, True); continue
        if c == 'late': put_file(r0 + '/proc/uptime', '4600.1 1\n'); continue
        if c.startswith('hold '): subprocess.run([r0 + '/usr/sbin/kos-hold', 'on'] + c.split()[1:], capture_output=True); continue
        if c.startswith('wait'): time.sleep(float(c[5:])); out.append(held(r0)); continue
        p = run(t, *c.split()); out.append((p.returncode, held(r0)))
    res = out, os.listdir(r0 + '/data'); shutil.rmtree(r0, ignore_errors=True); return res
n1 = {k: nosleep(k, 'on 5', 'off') for k in ('amazon', 'swyr')}; n1['pass 10'] = nosleep('swyr', 'on 5', 'off', kos_hold=True)
test(all(x == ([(0, True), (0, False)], []) for x in n1.values()) and nosleep('rescue', 'on 5', power='0') == ([(0, False)], []), 'no sleep while a job runs, in Amazon\'s system, in an old swyr and with the hold of pass 10, and at its end it is as before, with nothing written that a restart keeps', 'no-sleep.sh: %s' % n1)
n2 = nosleep('swyr', 'on 5', power='0'), nosleep('amazon', 'on 5', power='0'), nosleep('swyr', 'again 5', power='0'), nosleep('swyr', 'on 5', power='0', kos_hold=True)
test([x[0] for x in n2] == [[(3, False)], [(3, False)], [(0, True)], [(3, False)]], 'no job begins without power from the cable, and one that lost it in its middle holds the Kindle awake all the same', 'no-sleep.sh without power: %s' % (n2,))
n3 = nosleep('amazon', 'on 1', 'wait 2.5'), nosleep('amazon', 'on 1', 'on 5', 'wait 2.5', 'off')
test(n3[0][0] == [(0, True), False] and n3[1][0] == [(0, True), (0, True), True, (0, False)], 'a job that dies leaves no hold behind: it runs out by itself, and an old one does not end a newer one', 'the hold does not run out: %s' % (n3,))
side = lambda f: open(SIDE + '/' + f).read()
FIRST = {'install-a.sh': r'^\tdev d_backup\b', 'uninstall-a.sh': r'^\tdev d_off\b', 'install-b.sh': r'^\tsave_area ', 'uninstall-b.sh': r'^\tput ', 'install-c.sh': r'^\tenter_rescue$', 'install-d.sh': r'^\tsave_area ', 'make-persistent.sh': r'dev d_cable\b', 'remove-amazon-books.sh': r'dev d_ready\b'}
def before(f, what):
    m = side(f); m = m[m.index('\nmac_main() {'):] if f != 'install-a.sh' else m[m.index('\ninstall_it() {'):]; a, b = re.search(r'\bkeep_awake\b', m), re.search(what, m, re.M); return bool(a and b and a.start() < b.start())
n4 = [f for f, w in FIRST.items() if not before(f, w)]
cf = side('install-a.sh'); cf = cf[cf.index('\nconfirm() {'):cf.index('\nmac_main() {')]
test(not n4 and -1 < cf.find('keep_awake') < cf.find('dev d_fresh') and "trap - EXIT; no_sleep off" in side('lib.sh') and re.search(r'HOLDING" \] \|\| no_sleep again', side('lib.sh')), 'every script that changes something on the Kindle holds it awake before its first change, again after a restart, and gives sleep back at its end', 'these begin without: %s' % n4)
np0 = {h: prove(h, case='no cable power', image=NEWIMG, rounds='1') for h in ('--rescue', '--system')}
test(all(x['code'] == 3 and 'no power from the cable' in x['out'] and x['holds'] == [] and x['sum'] and len(x['hist']) == 1 for x in np0.values()), 'the proof does not begin without power from the cable, and has changed nothing then', 'the proof begins on battery: %s' % {k: (x['code'], x['holds'], x['hist']) for k, x in np0.items()})
al = {'passed': fr, 'crashed': bk['our kernel dies'], 'script ended': se, 'rescue half': rl, 'swyr did not come': fs}
test(all(x['holds'] and not x['held'] for x in al.values()) and fr['holds'].count('swyr 3600') >= 2, 'a proof that passed, failed or was ended in the middle leaves no hold, and held every system that came in between', 'the proof leaves a hold or made none: %s' % {k: (x['held'], x['holds']) for k, x in al.items()})
nf = {'done': flash(src=SIDE), 'refused': flash('file damaged', src=SIDE), 'no power': flash(src=SIDE, power='0')}
test(set(nf['done']['holds']) == {'cover'} and nf['refused']['holds'] == ['cover'] and nf['no power']['holds'] == [] and not any(x['held'] for x in nf.values()), 'install-b.sh the same, done or refused', 'install-b.sh and sleep: %s' % {k: (x['holds'], x['held'], x['code'], x['out'][-200:]) for k, x in nf.items()})
# 26. the reviews of stage C and D: install-c.sh and install-d.sh as a whole on a pretend Kindle that restarts into whatever lies on its chip
LAND = r'''
M=__R__; KOS_BUILD=$M/build; SAVE_ROOT=$M/save; LOGIN_WAIT=60
clock() { cat $M/clock; }
sleep() { echo $(($(cat $M/clock) + $1)) >$M/clock; /bin/sleep 0.05; }
no_sleep() { [ ! -e $M/nohold ]; }
try_login() { KOS_HOST=x; KOS_PORT=2223; case "$(cat $M/state)" in dead) return 1 ;; rescue) [ "$KOS_ALIAS" = kindle-rescue ] ;; *) [ "$KOS_ALIAS" != kindle-rescue ] ;; esac; }
kssh() {
	try_login || return 255
	case "$*" in '/bin/sh -s -- '*) shift 3; perl -pe "$SWAP" >$M/script; set -- /bin/dash $M/script "$@" ;; *) printf '%s\n' "$*" | perl -pe "$SWAP" >$M/script; set -- /bin/dash $M/script ;; esac
	( cd $M; PATH=$M/bin:/sbin:$PATH "$@" ); land_code=$?
	[ ! -d $M/tmp ] || [ $(du -sk $M/tmp | cut -f1) -le 32768 ] || echo full >$M/tmpfull
	return $land_code
}
SWAP='s#PATH=/#PATH='$M'/bin:/sbin:/#; s#^/bin/sh #/bin/dash #; s#(?<![\w\$\}/.])/(mnt/us|p3\b|run/|proc/|sys/|data\b|lib/modules|tmp/|dev/mmcblk0)#'$M'/$1#g'
'''
START = r'''import os, sys
M = sys.argv[1]; b = open(M + '/dev/mmcblk0', 'rb'); b.seek(266240); slot = b.read(64) == open(M + '/uImage', 'rb').read(64)
p = open(M + '/dev/mmcblk0p1', 'rb').read(1144)[1128:].hex(); ours = p.startswith('6b6f73')
s = ('rescue' if os.path.exists(M + '/mnt/us/RESCUE') else 'C' if ours else 'B') if slot else ('dead' if ours else 'A')
open(M + '/state', 'w').write(s); open(M + '/hist', 'a').write(s + '\n'); e = M + '/run/kos/boot.env'
os.path.exists(e) and os.remove(e)
if s in 'ABC': open(e, 'w').write('KOS_STAGE=%s\n' % s)
if os.path.exists(M + '/run/asked'): os.remove(M + '/run/asked')
if s == 'rescue': open(M + '/run/asked', 'w')
'''
FLASHROOT = r'''import gzip, os, sys
M = sys.argv[1]; d = gzip.decompress(sys.stdin.buffer.read()); cut = os.path.exists(M + '/cutroot')
open(M + '/seen', 'a').write('%s %s\n' % (os.path.exists(M + '/mnt/us/RESCUE'), os.path.exists(M + '/run/asked')))
with open(M + '/dev/mmcblk0p1', 'r+b') as f: f.write(d[:len(d) // 4] if cut else d)
if cut: sys.exit('THE SYSTEM PARTITION IS NOT GOOD')
print('system written and read back')
'''
P1 = 8 * 1048576; AMID, SWID = bytes.fromhex('380c7f4e6e0041a1a03f9af1686e2334'), bytes.fromhex(OURID)
def fsys(ident, size, *words, fill=0x5a):
    b = bytearray(bytes([fill]) * size); b[1080:1082] = b'\x53\xef'; b[1128:1144] = ident
    for at_, t in words: b[at_:at_ + len(t)] = t
    return bytes(b)
AM1 = fsys(AMID, P1, (P1 - 900000, b'Kindle 5.6.1.1 (x)'), (P1 - 800000, b'2.6.31-rt11-kos')); SW1 = fsys(SWID, P1 // 2, (P1 // 4 + 99, b'NAME=swyr'), (P1 // 4 + 200000, b'\n' + NEWIMG.encode() + b'\n'), fill=0x33)
AMK = (pad(AMAZON) + b'\xa5' * (3584 * 4096))[:3584 * 4096]; AMP = fsys(b'diagnosticsystem', 16384 * 4096)
class Land:
    """a pretend Kindle. p1, slot: amazon, swyr or mixed. state: what runs. Other words: files that differ from a healthy one, None takes one away"""
    def __init__(self, state, p1='amazon', slot='ours', stages='', files={}, saves={}):  # slot: ours | amazon | gate
        r0 = self.r0 = tempfile.mkdtemp(); R = lambda p, t='', x=False: put_file(r0 + p, t, x); inst = r0 + '/install'; shutil.copytree(SIDE, inst, ignore=shutil.ignore_patterns('*.txt'))
        t = open(inst + '/install-c.sh').read(); open(inst + '/install-c.sh', 'w').write(t.replace('PSIZE=367001600', 'PSIZE=%d' % P1))
        R('/uImage', u); R('/build/kernel/out-next/uImage', u); R('/build/kernel/out-next/SHA256SUMS', kr + '  uImage\n'); R('/build/kernel/rescue/host_ed25519.pub', 'ssh-ed25519 AAAA x\n'); R('/build/out/kindle-os.img', SW1); R('/mnt/us/kindle-os/kindle-os.img', SW1)
        self.b1 = {'amazon': AM1, 'swyr': SW1 + AM1[len(SW1):], 'mixed': SW1[:P1 // 8] + AM1[P1 // 8:]}; h = hashlib.sha256(SW1).hexdigest()
        if p1 == 'swyr': R('/mnt/us/kindle-os/kindle-os.img.sha256', h + '  kindle-os.img\n'); R('/p3/kindle-os/system-is-swyr', 'x\n')
        else: R('/mnt/us/kindle-os/kindle-os.img.sha256.away', h + '  kindle-os.img\n')
        R('/dev/mmcblk0p1', self.b1[p1]); R('/dev/mmcblk0p2', AMP); k = pad({'ours': u, 'amazon': AMAZON, 'gate': BOX['gate.4k'] + pad(AMAZON)[4096:] + BOX['copy.4k'] + bytes(79 * 4096) + BOX['choice-ours.4k'] + bytes(15 * 4096) + BOX['ours.img']}[slot]); self.tail = b'\x77' * 65536
        R('/dev/mmcblk0', bytes(266240) + k + bytes(3584 * 4096 - len(k)) + AMK + self.tail)
        R('/save/stages.txt', ''.join('2026-12-25 00:00:00 | %s | %s\n' % (x, 'x') for x in stages.split(', ') if x)); os.makedirs(r0 + '/tmp'); os.makedirs(r0 + '/run/kos'); os.symlink('p3/kindle-os', r0 + '/data')
        R('/save/kernel-proof.txt', ''.join('2026-12-25 00:00:00 | %s | %s | PASS | x boot=%s%d | v\n' % (kr, k, k, i) for k in ('rescue', 'full') for i in range(3)))
        for x, c in (('/proc/board_id', '00A1'), ('/proc/cpuinfo', 'MX50 YOSHIME'), ('/proc/sys/vm/drop_caches', ''), ('/proc/mounts', 'x %s/mnt/us vfat' % r0), ('/sys/block/mmcblk0/mmcblk0p1/start', '65536'), ('/sys/block/mmcblk0/mmcblk0p1/size', '716800'), ('/sys/block/mmcblk0/mmcblk0p2/start', '782336'),
                     ('/sys/block/mmcblk0/mmcblk0p2/size', '131072'), ('/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity', '80%'), ('/sys/devices/platform/aplite_charger.0/connected', '1'), ('/lib/modules/2.6.31-rt11-kos/modules.dep', 'x'), ('/run/kos/healthy', 'x'), ('/run/why', 'x'), ('/p3/kindle-os/trust-boot', 'x'), ('/clock', '1000')): R(x, c + '\n')
        for x, c in (('hostname', '[ "$(cat $M/state)" = rescue ] && echo kindle-rescue || echo kindle'), ('uname', '[ "$(cat $M/state)" = A ] && echo 2.6.31-rt11-lab126 || echo 2.6.31-rt11-kos'), ('df', 'echo x 1 1 32768 1% /'), ('sync', ':'), ('sleep', ':'), ('reboot', 'exec python3 -I $M/start.py $M'), ('stat', 'exec /usr/bin/stat -f %z "$3"'),
                     ('mount', 'case "$*" in "-o remount,"*/p3) [ ! -e $M/p3gone ] || exit 1; case "$2" in *rw) [ ! -e $M/p3ro ] || exit 1 ;; esac ;; esac'), ('mount-books', ':'), ('leave-rescue', 'rm -f $M/mnt/us/RESCUE $M/p3/kindle-os/tries; echo leave >>$M/hist; exec python3 -I $M/start.py $M'), ('flash-root', 'exec python3 -I $M/flashroot.py $M'),
                     ('dd', 'case "$*" in *seek=*) echo "$*" >>$M/writes; if [ -e $M/ddfails ]; then case "$*" in *"$(cat $M/ddfails)"*) echo "dd: no space" >&2; exit 1 ;; esac; fi ;; esac\ncase "$*" in *seek=*) case "$*" in *conv=notrunc*) ;; *) exit 9 ;; esac ;; esac; exec /bin/dd "$@"')): R('/bin/' + x, '#!/bin/dash\nM=%s\n%s\n' % (r0, c), True)
        R('/start.py', START); R('/flashroot.py', FLASHROOT); self.swap = re.search(r"^SWAP='(.*)'$", LAND, re.M).group(1).replace("'$M'", r0)
        f = inst + '/device/replace-diags.sh'; open(f, 'w').write(subprocess.run(['perl', '-pe', self.swap], input=open(SIDE + '/device/replace-diags.sh').read(), capture_output=True, text=True).stdout)
        with open(inst + '/lib.sh', 'a') as g: g.write(LAND.replace('__R__', r0))
        R('/state', state); R('/hist', state + '\n'); R('/run/kos/boot.env', 'KOS_STAGE=%s\n' % state) if state in 'ABC' else None
        for n, t in files.items(): os.remove(r0 + n) if t is None else R(n, t)
        for n, (t, good) in saves.items(): R('/save/' + n, t); R('/save/' + n + '.sha256', (hashlib.sha256(t).hexdigest() if good else 'x') + '\n')
        self.first = self.area()
    def area(self):
        b = self.read('/dev/mmcblk0'); return b[:3649 * 4096], b[3649 * 4096:7233 * 4096], self.read('/dev/mmcblk0p2'), b[7233 * 4096:]
    def read(self, p): return open(self.r0 + p, 'rb').read() if os.path.exists(self.r0 + p) else b''
    def ex(self, p): return os.path.exists(self.r0 + p)
    def go(self, n, *a):
        p = subprocess.run(['/bin/sh', self.r0 + '/install/' + n, *a], capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL); time.sleep(0.2)
        self.code, self.out = p.returncode, p.stdout + p.stderr; self.state = self.read('/state').decode().strip(); self.hist = self.read('/hist').decode().split(); self.p1 = next((k for k, v in self.b1.items() if v == self.read('/dev/mmcblk0p1')), 'other')
        self.stages = [l.split(' | ')[1:] for l in self.read('/save/stages.txt').decode().split('\n') if l]; self.saves = sorted(os.path.relpath(os.path.join(p, f), self.r0 + '/save') for p, _, fs in os.walk(self.r0 + '/save') for f in fs); return self
    def __str__(self): return str((self.code, self.p1, self.hist, self.stages, self.saves, self.out[-300:]))
    def end(self): shutil.rmtree(self.r0, ignore_errors=True)
HA = {'stage-c-20260101-000000/partition1.img': (AM1, True)}; TRUST = '/p3/kindle-os/trust-boot'; BAT = '/sys/devices/system/yoshi_battery/yoshi_battery0/battery_capacity'
c = Land('B', stages='A | confirmed, B | confirmed').go('install-c.sh')
test(c.code == 0 and c.p1 == 'swyr' and c.hist == ['B', 'rescue', 'leave', 'C'] and c.read('/seen') == b'True True\n' and c.ex('/mnt/us/kindle-os/kindle-os.img.sha256') and c.ex('/p3/kindle-os/system-is-swyr') and not c.ex(TRUST) and any(x.endswith('/partition1.img') for x in c.saves),
     'install-c.sh from beginning to end on a pretend Kindle: Amazon\'s partition 1 saved, swyr on it, into swyr of stage C', 'stage C, the straight road: %s' % c); c.end()
c = [Land('rescue', slot='amazon', stages='A | confirmed, B | confirmed'), Land('B', slot='amazon', stages='A | confirmed, B | confirmed')]; [x.go('install-c.sh') for x in c]
test(all(x.code == 3 and x.p1 == 'amazon' and 'slot' in x.out and len(x.hist) == 1 and not x.ex('/mnt/us/RESCUE') for x in c), 'stage-c-2: with Amazon\'s kernel in the slot partition 1 is not given to swyr, from rescue and from swyr, and no file RESCUE stays behind', 'stage-c-2: %s %s' % tuple(c)); [x.end() for x in c]
c = [Land('rescue', slot='gate', stages='A | confirmed, B | confirmed'), Land('B', slot='gate', stages='A | confirmed, B | confirmed')]; [x.go('install-c.sh') for x in c]
test(all(x.code == 3 and x.p1 == 'amazon' and 'stage C is forbidden' in x.out and len(x.hist) == 1 and not x.ex('/mnt/us/RESCUE') for x in c), 'gate: install-c.sh refuses while the gate is in the slot, from swyr and from rescue, and says that the gate has no rule for stage C yet', 'gate: stage C with the gate in the slot: %s %s' % tuple(c)); [x.end() for x in c]
c = Land('rescue', p1='swyr', slot='gate', stages='A | confirmed', saves=HA); c.go('install-c.sh', '--restore', c.r0 + '/save/' + list(HA)[0])
test(c.code == 0 and c.p1 == 'amazon' and 'in the kernel slot: the gate' in c.out, 'gate: the way back of stage C is not refused because of it', 'gate: --restore with the gate in the slot: %s' % c); c.end()
c = Land('rescue', p1='swyr', slot='amazon', stages='A | confirmed', saves=HA); c.go('install-c.sh', '--restore', c.r0 + '/save/' + list(HA)[0])
test(c.code == 0 and c.p1 == 'amazon' and c.state == 'A' and "in the kernel slot: Amazon's" in c.out, 'stage-c-2: the way back is not refused because of the slot, it only says which kernel is there', 'stage-c-2: the only way out is refused: %s' % c); c.end()
c = [Land('B', stages=x) for x in ('A | confirmed, B | confirmed, B | withdrawn', 'A | confirmed, B | confirmed, B | writing', 'A | confirmed, B | withdrawn, B | confirmed')]; [x.go('install-c.sh') for x in c]
test([x.code for x in c] == [3, 3, 0] and "\tstage_note B withdrawn" in side('uninstall-b.sh').split('slot_job "$where" amazon')[0] and '\tstage_note B writing' in side('install-b.sh').split('\tstep prepare')[0] and [x for x in m1u['stages'] if x.startswith('B |')][-1].startswith('B | withdrawn'),
     'stage-c-2: writing a kernel withdraws "B confirmed" before the write, in install-b.sh and in uninstall-b.sh, and the last line about a stage counts', 'stage-c-2: an old "B confirmed" stays good: %s %s' % ([str(x) for x in c], m1u['stages'])); [x.end() for x in c]
c = [Land('rescue', stages='B | confirmed', files={k: v}) for k, v in ((BAT, '30%\n'), ('/sys/block/mmcblk0/mmcblk0p1/start', '65000\n'), ('/proc/board_id', '0120\n'))]; [x.go('install-c.sh') for x in c]
test(all(x.code == 3 and x.p1 == 'amazon' for x in c), 'stage-c-2: a run that begins in rescue asks for battery, board number and the place of partition 1 too', 'stage-c-2: not asked in rescue: %s' % [str(x) for x in c]); [x.end() for x in c]
c = Land('rescue', stages='B | confirmed'); os.remove(c.r0 + '/run/asked') if c.ex('/run/asked') else None; c.go('install-c.sh')
d = Land('rescue', stages='B | confirmed', files={'/mnt/us/kindle-os/kindle-os.img.sha256.away': None}); os.chmod(d.r0 + '/mnt/us', 0o555); d.go('install-c.sh'); os.chmod(d.r0 + '/mnt/us', 0o755)
test(c.code == 0 and c.read('/seen') == b'True True\n' and c.state == 'C' and d.code == 1 and d.p1 == 'amazon' and not d.ex('/seen'), 'stage-c-4: the file RESCUE is there and rescue holds itself before the first byte goes to partition 1, also when rescue ran for another reason. Without the file nothing is written', 'stage-c-4: written without RESCUE: %s %s | %s' % (c.read('/seen'), c, d)); c.end(); d.end()
c = Land('C', p1='swyr', stages='B | confirmed', saves=HA, files={'/run/kos/healthy': None, TRUST: None}); c.go('install-c.sh', '--restore', c.r0 + '/save/' + list(HA)[0])
test(c.code == 0 and c.p1 == 'amazon' and c.state == 'B' and not c.ex('/mnt/us/kindle-os/kindle-os.img.sha256') and not c.ex('/p3/kindle-os/system-is-swyr') and c.stages[-1][0:2] != ['C', 'confirmed'] and any(x.endswith('/partition1-swyr.img') for x in c.saves), 'stage-c-5: Amazon\'s partition 1 goes back also from a stage C that was never confirmed', 'stage-c-5: the way back is refused: %s' % c)
d = Land('C', p1='swyr', stages='B | confirmed', saves=HA); put_file(d.r0 + '/copy.img', d.b1['swyr']); put_file(d.r0 + '/copy.img.sha256', hashlib.sha256(d.b1['swyr']).hexdigest() + '\n'); d.go('install-c.sh', '--restore', d.r0 + '/copy.img')
test(d.code == 3 and d.hist == ['C'] and list(HA)[0] in d.out, 'stage-c-6: a copy of swyr is not taken for Amazon\'s partition 1, and the right one is named', 'stage-c-6: swyr is put back as Amazon\'s: %s' % d); c.end(); d.end()
c = Land('rescue', p1='mixed', stages='B | confirmed').go('install-c.sh'); d = Land('rescue', p1='mixed', stages='B | confirmed', saves=HA).go('install-c.sh')
test(c.code == 3 and c.p1 == 'mixed' and any(x.endswith('/partition1-mixed.img') for x in c.saves) and d.code == 0 and d.p1 == 'swyr' and "Amazon's system: %s/save/%s" % (d.r0, list(HA)[0]) in d.out, 'stage-c-6: a partition 1 that is half overwritten does not count as the saved Amazon system, and gets another name', 'stage-c-6: a mixture is taken for Amazon\'s: %s | %s' % (c, d)); c.end(); d.end()
c = [Land('B', stages='B | confirmed', files={k: ''}).go('install-c.sh') for k in ('/p3ro', '/p3gone')]
test(all(x.code == 0 and x.p1 == 'swyr' and x.state == 'C' and x.ex(TRUST) and 'does not open for writing' in x.out and 'still holds the confirmation' in x.out for x in c), 'stage-c-7: when trust-boot cannot be taken away the script says so and why, and goes on to its end', 'stage-c-7: %s | %s' % tuple(c)); [x.end() for x in c]
c = Land('B', stages='B | confirmed', files={'/cutroot': ''}).go('install-c.sh'); os.remove(c.r0 + '/cutroot') if c.ex('/cutroot') else None; x1 = str(c), c.code, c.p1, c.hist[-1], c.ex('/mnt/us/RESCUE'); subprocess.run(['python3', '-I', c.r0 + '/start.py', c.r0]); c.go('install-c.sh')
test(x1[1:] == (1, 'mixed', 'rescue', True) and c.code == 0 and c.p1 == 'swyr' and c.state == 'C', 'install-c.sh: a write that is cut off, a restart, and a second run that ends well', 'install-c.sh after a cut: %s | %s' % (x1[0], c)); c.end()
# stage D
SC = 'A | confirmed, B | confirmed, C | confirmed, rescue | used'; EMPTY = bytes(16384 * 4096); OURK = pad(u) + bytes(3584 * 4096 - len(pad(u)))
back = lambda x: (re.findall(r'Way back: install-d\.sh --restore (\S+)', x.out) or ['none'])[-1]
def writes_of(x): n = x.read('/writes').decode().split('\n')[:-1]; x.ex('/writes') and os.remove(x.r0 + '/writes'); return n
d = Land('C', p1='swyr', stages=SC).go('install-d.sh'); a1 = d.area(); w1 = back(d); t1 = str(d); same_rest = lambda x: (x.area()[0], x.area()[3]) == (x.first[0], x.first[3])
test(d.code == 0 and a1[1] == OURK and a1[2] == EMPTY and same_rest(d) and w1 == d.r0 + '/save/' + next(x for x in d.saves if x.endswith('/diags-system.img')).split('/')[0] and d.stages[-1][:2] == ['D', 'done'], 'install-d.sh from beginning to end on a pretend chip: our kernel and nothing else in the diagnostics kernel area, partition 2 empty, every byte beside them as it was', 'stage D, the straight road: %s' % t1)
writes_of(d); d.go('install-d.sh', '--restore', w1 if w1 != 'none' else d.r0)
test(d.code == 0 and d.area() == d.first and not d.ex('/tmpfull') and d.stages[-1][:2] == ['D', 'restored'] and not os.listdir(d.r0 + '/tmp'), 'stage-d-1: --restore puts Amazon\'s diagnostics system back byte by byte with the 32 MB that /tmp has, and leaves nothing there', 'stage-d-1: the way back does not run: %s' % d)
writes_of(d); d.go('install-d.sh'); w2 = back(d); d.go('install-d.sh'); w3 = back(d); n3 = writes_of(d); good = lambda f: os.path.exists(f + '/diags-system.img') and open(f + '/diags-system.img', 'rb').read() == AMP and open(f + '/diags-kernel-slot.img', 'rb').read() == AMK
test(d.code == 0 and good(w2) and good(w3) and len(n3) <= 3 and 'done already' in d.out, 'stage-d-2: stage D once more after it is done writes nothing and still names a folder with Amazon\'s own', 'stage-d-2: a second run names a way back without anything of Amazon\'s: %s' % d)
f3 = [x.split('/')[0] for x in d.saves if 'diags-system.img' in x and not x.endswith('.sha256')]; last = d.r0 + '/save/' + max(f3); [os.rename(last + '/' + x, last + '/' + x.replace('not-amazon-', '')) for x in os.listdir(last)]; d.go('install-d.sh', '--restore', last)
test(d.code == 3 and d.area()[2] == EMPTY and 'The one to take: ' + d.r0 + '/save/' in d.out, 'stage-d-2: --restore refuses a folder that does not hold Amazon\'s diagnostics system, and names the one that does', 'stage-d-2: our own kernel and zeros are written back as Amazon\'s: %s' % d); d.end()
d = Land('C', p1='swyr', stages=SC, files={'/ddfails': 'mmcblk0p2 '}).go('install-d.sh'); x1 = d.code, d.area()[1] == OURK, d.area()[2] == AMP, str(d); os.remove(d.r0 + '/ddfails'); time.sleep(1); d.go('install-d.sh')
test(x1[:3] == (1, True, True) and d.code == 0 and d.area()[1:3] == (OURK, EMPTY) and good(back(d)) and back(d) in ' '.join(d.stages[-1]), 'stage-d-2: a run after one that was cut off between the two parts goes on, and names the first save as the way back', 'stage-d-2: after a cut: %s | %s' % (x1[3], d)); d.end()
IMGF, MRK = '/mnt/us/kindle-os/kindle-os.img', '/p3/kindle-os/system-is-swyr'
d = {k: Land('C', p1='swyr', stages=SC, files=v).go('install-d.sh') for k, v in {'no mark': {MRK: None}, 'no .sha256': {IMGF + '.sha256': None}, 'damaged image': {IMGF: SW1[:-1]}, 'other partition 1': {'/dev/mmcblk0p1': AM1[:4096] + SW1[4096:] + AM1[len(SW1):]}, 'no cable power': {'/sys/devices/platform/aplite_charger.0/connected': '0\n'}}.items()}
test(all(x.code == 3 and x.area() == x.first for x in d.values()) and 'no power from the cable' in d['no cable power'].out, 'stage-d-4 and 10: stage D refuses when rescue lacks something for a repair of partition 1 (mark, image, checksum, or another system there), and without power from the cable', 'stage-d-4, 10: not asked: %s' % {k: str(x)[:300] for k, x in d.items()}); [x.end() for x in d.values()]
DS = {'stage-d-20260101-000000/diags-kernel-slot.img': (AMK, True), 'stage-d-20260101-000000/diags-system.img': (AMP, True)}
d = Land('B', stages='D | done, C | withdrawn', saves=DS, files={'/dev/mmcblk0p2': EMPTY, TRUST: None}); d.go('install-d.sh', '--restore', d.r0 + '/save/stage-d-20260101-000000')
test(d.code == 0 and d.area()[1:3] == (AMK, AMP) and 'install-d.sh --restore' in side('install-c.sh') and 'before or after install-c.sh --restore' in rd('RECOVERY.txt'), 'stage-d-5: the diagnostics system goes back from swyr of any stage, so also after Amazon\'s partition 1 went back', 'stage-d-5: %s' % d); d.end()
def refused_key(ram):
    r0 = tempfile.mkdtemp(); hold_bin(r0); put_file(r0 + '/bin/nc', '#!/bin/sh\ncase "$*" in *10.55.0.2*2223) exit 0 ;; esac; exit 1\n', True); put_file(r0 + '/key', '')
    put_file(r0 + '/bin/ssh', '#!/bin/sh\necho "$*" >>' + r0 + '/asked\ncase "$*" in *StrictHostKeyChecking=no*) echo kindle; %s ;; *) exit 255 ;; esac\n' % ('echo SETTINGS IN RAM' if ram else ':'), True)
    p = run('PATH=%s/bin:$PATH; . %s/lib.sh; KOS_KEY=%s/key; SAVE_ROOT=%s; FIRST_WORDS="echo first-words"; find_login' % (r0, SIDE, r0, r0)); a = [l for l in open(r0 + '/asked').read().split('\n') if 'StrictHostKeyChecking=no' in l]; shutil.rmtree(r0); return p.returncode, p.stdout + p.stderr, a
k6 = refused_key(True), refused_key(False)
test(all(x[0] == 1 for x in k6) and 'partition 3 of the Kindle does not open' in k6[0][1] and 'another host key' in k6[1][1] and 'partition 3' not in k6[1][1] and 'PARTITION 3 DOES NOT OPEN' in rd('RECOVERY.txt'), 'stage-d-6: a login that is there but shows another host key is named, with the reason when partition 3 does not open', 'stage-d-6: only "no login": %s' % (k6,))
d = [Land('C', p1='swyr', stages=SC, files={'/ddfails': x}).go('install-d.sh') for x in ('if=/dev/zero of=', 'mmcblk0p2 ')]
test(all(x.code == 1 and 'WRITING FAILED' in x.out and 'no space' in x.out for x in d) and d[0].area()[2] == AMP, 'stage-d-8: a write that fails is said, with dd\'s own words, also the one of the empty rest behind the kernel, and the whole area is read back', 'stage-d-8: %s | %s' % tuple(d)); [x.end() for x in d]
# 27. REVIEW-PROOF6 (S1 to S9), a Kindle with no saved network in reach, and the sweep against Amazon's own programs
kx = lambda x: [y for y in x['hist'] if y.startswith('kexec')]; tell = lambda x: (x['code'], x['rec'], x['state'], x['left'], x['out'][-260:])
r1 = {n: sy('rescue opens for %d' % n) for n in (3, 6, 20)}
test(all(x['code'] == 0 and x['rec'] == [('full', 'PASS')] and 'rescue' in ' '.join(x['hist']) for x in r1.values()), 'proof6 S1: a good start on whose way rescue lets somebody in for 3, 6 or 20 seconds is a PASS. Only a rescue with a reason to stay counts as stayed', 'proof6 S1: a good start is called a FAIL: %s' % {k: tell(x) for k, x in r1.items()})
r2 = {n: sy('our kernel dies at %d' % n) for n in (335, 345, 500, 1400)}; r2g = sy(rounds='2')
test(all(x['code'] == 1 and x['rec'] == [('full', 'FAIL')] and x['state'] == 'amazon' and not x['left'] for x in r2.values()) and r2g['code'] == 0 and r2g['out'].count('this round goes on until') == 2, 'proof6 S2: a round runs for 25 minutes, so a kernel that dies after 335, 345, 500 or 1400 s is a FAIL', 'proof6 S2: a kernel that dies after six minutes passes: %s %s' % ({k: tell(x) for k, x in r2.items()}, tell(r2g)))
T, F = (0, True), (0, False)
r3 = {k: nosleep(k.split()[0], 'on 5 one', 'on 5 two', 'off one', 'off two', 'on 5', 'on 5 two', 'off', 'off two', kos_hold='hold' in k)[0] for k in ('amazon', 'swyr', 'swyr hold')}
r3d = nosleep('amazon', 'on 1 one', 'on 5 two', 'wait 2.5', 'off two')[0], nosleep('amazon', 'on 2 one', 'on 1 two', 'wait 3.5')[0]
test(all(x == [T, T, T, F, T, T, T, F] for x in r3.values()) and r3d == ([T, T, True, F], [T, T, False]), 'proof6 S3: two jobs at once, each has its own mark, and sleep comes back with the end of the last one, also when one dies. A job without a name works as before', 'proof6 S3: the end of one job takes the hold from another: %s %s' % (r3, r3d))
r3n = {k: (nosleep('swyr', 'on 5 one', 'on 5 two', 'off one', 'off two', 'on 5', 'off', kos_hold=k)[0], nosleep('swyr', 'hold 4000 by hand', 'on 5', 'off', kos_hold=k)[0], nosleep('swyr', 'on 5', power='0', kos_hold=k)[0], nosleep('swyr', 'again 5', 'off', power='0', kos_hold=k)[0]) for k in ('named', 'image')}
test(all(x == ([T, T, T, F, T, F], [T, T], [(3, False)], [T, F]) for x in r3n.values()), 'proof6 S3: with the hold of pass 11, which has a mark for each name, and with the one that lies in rootfs/ now, the same', 'proof6 S3: no-sleep.sh and kos-hold of the image do not fit: %s' % r3n)
r3h = [nosleep('swyr', *x, kos_hold=True)[0] for x in (('hold 4000 by hand', 'on 5', 'look', 'off', 'look'), ('hold 3 by hand', 'on 5', 'look', 'off', 'look'), ('on 50 one', 'on 5 two', 'look', 'off one', 'off two', 'look'))]
test(r3h[0] == [T, '4000 by hand', (0, True), '4000 by hand'] and r3h[1] == [T, '5 a job of install/', T, '3 by hand'] and r3h[2] == [T, T, '50 a job of install/', T, F, '0 '], 'proof6 S3: with the hold of pass 10, which knows one mark, the longest job counts. A hold that somebody set by hand is not shortened and not ended by our jobs', 'proof6 S3: a hold set by hand is lost: %s' % r3h)
r4 = nosleep('amazon', 'on 5', 'busy', 'off')[0], nosleep('amazon', 'on 1', 'busy', 'wait 2.5')[0]
test(r4 == ([T, F], [T, False]), 'proof6 S4: the cover goes also while a program has the switch open, at the end of a job and when its time runs out', 'proof6 S4: sleep stays switched off: %s' % (r4,))
r5 = prove('--clean', case='no cable power, left over')
test(r5['code'] == 0 and not r5['left'] and r5['sum'] and not r5['held'], 'proof6 S5: --clean works without power from the cable', 'proof6 S5: nothing is cleaned up on battery: %s' % (tell(r5),))
wh = Flash(lose=range(3, 12), src=SIDE); r5b = [wh.go('install-b.sh')]; wh.R('/sys/devices/platform/aplite_charger.0/connected', '0\n'); wh.R('/bin/mount', '#!/bin/sh\necho "mount: permission denied" >&2; exit 1\n', True); r5b.append(wh.go('uninstall-b.sh', lose='')); wh.end()
test(r5b[0]['slot'] == 'NEITHER' and r5b[1]['code'] == 0 and r5b[1]['slot'] == 'AMAZON' and 'WARNING: sleep could not be held off' in r5b[1]['out'], 'amazon-programs-1: uninstall-b.sh repairs a bad slot without power from the cable and with a cover that is refused, and says that sleep was not held off', 'amazon-programs-1: the repair of a bad slot refuses: %s %s' % (short(r5b[0]), short(r5b[1])))
lc = Land('C', p1='swyr', stages=SC).go('install-d.sh'); bd = back(lc); put_file(lc.r0 + '/nohold', ''); lc.go('install-d.sh', '--restore', bd); lf = Land('C', p1='swyr', stages=SC, files={'/nohold': ''}).go('install-d.sh')
test(lc.code == 0 and lc.area() == lc.first and lf.code == 3 and lf.area() == lf.first and len(re.findall(r'keep_awake \$\{RESTORE:\+anyway\}', side('install-c.sh') + side('install-d.sh'))) == 2 and all(re.search(r'^\tkeep_awake anyway\b', side(x), re.M) for x in ('uninstall-a.sh', 'uninstall-b.sh')), 'amazon-programs-1: no way back refuses because sleep could not be held off (uninstall-a.sh, uninstall-b.sh, install-c.sh and install-d.sh with --restore), and the way forward still does', 'amazon-programs-1: a way back refuses: %s | %s' % (lc, lf)); lc.end(); lf.end()
hd = side('prove-kernel.sh').split('\nset -eu\n')[0]
test('not that it was clean' in hd and 'no proof that it was clean' in side('prove-kernel.sh').split('\nset -eu\n')[1] and 'Awake is not the same as reachable' in hd, 'proof6 S6 and S8: the script says that a restart in time is no proof of a clean one, and that awake is not reachable', 'proof6 S6, S8: the words promise more than was seen')
r7 = sy('the drive is read only')
test(r7['code'] == 1 and r7['rec'] == [('full', 'FAIL')] and 'BOOT_STOCK is not on the books drive' in r7['out'] and not r7['left'], 'proof6 S7: a round looks whether BOOT_STOCK is really on the drive', 'proof6 S7: the net after swyr\'s word is only believed: %s' % (tell(r7),))
r9 = refused_key(False)[2]
test(len(r9) == 1 and 'echo first-words ; hostname;' in r9[0], 'proof6 S9: also the login that only asks who is there begins with the first words', 'proof6 S9: other_key leaves rescue with a login that keeps it: %s' % r9)
# no saved network in reach
# REVIEW-PROOF7
p2 = sy('round 2 dies at 500', rounds='2')
test(p2['code'] == 1 and p2['rec'] == [('full', 'PASS'), ('full', 'FAIL')] and p2['state'] == 'amazon' and not p2['left'], 'proof7 S2: every round lasts 25 minutes, so a kernel that dies after 500 s in the second one only is a FAIL', 'proof7 S2: a kernel that dies now and then passes: %s' % (tell(p2),))
p3 = {k: sy('from swyr, ' + k, rounds=n) for k, n in (('restart crashes late', '2'), ('restart crashes early', '2'), ('one crashes late', '2'), ('all well', '1'))}; p3n = sy(rounds='1')
test(all(p3[k]['code'] == 1 and p3[k]['rec'] == [('full', 'PASS')] * 2 + [('restart', 'FAIL')] and p3[k]['out'].count('WARNING: that looks like a crash') == 2 and not p3[k]['left'] and p3[k]['sum'] for k in ('restart crashes late', 'restart crashes early')),
     'proof7 S3: a kernel that crashes at every ordered restart is found, by the 10 seconds more or by a partition 3 that Amazon\'s kernel has to repair, and the run ends with code 1, cleaned up', 'proof7 S3: a kernel that crashes at every restart passes: %s' % {k: tell(x) for k, x in p3.items()})
test(p3['one crashes late']['code'] == 0 and p3['one crashes late']['rec'][-1] == ('restart', 'PASS') and p3['one crashes late']['out'].count('WARNING: that looks like a crash') == 1 and p3['all well']['rec'] == [('full', 'PASS'), ('restart', 'PASS')] and 'WARNING' not in p3['all well']['out'] and p3n['rec'] == [('full', 'PASS')] and 'were not judged' in p3n['out'],
     'proof7 S3: one such restart of several is a warning, a clean one is not, and a run that did not begin in swyr has nothing to compare with and says so', 'proof7 S3: the restarts are judged wrongly: %s %s' % ({k: tell(x) for k, x in p3.items()}, tell(p3n)))
nr = {'none': flash(record=lambda x: [y for y in x if y[1] != 'restart'], src=SIDE), 'failed': flash(record=lambda x: x + [(0, 'restart', 'FAIL', 'r')], src=SIDE)}
test(all(short(x)[:4] == (3, 'AMAZON', 0, []) and 'told to restart' in x['out'] for x in nr.values()), 'proof7 S3: install-b.sh refuses a kernel whose ordered restart was not judged, or that crashed at it. The other proofs keep counting', 'proof7 S3: install-b.sh takes a kernel that crashes at a restart: %s' % {k: short(x) for k, x in nr.items()})
def rest_a(*ups):
    """install-a.sh waits for Amazon's system. UPTIME[a]: a: its keep-awake job has run. How often it slept, and its code"""
    if 'settled() {' not in side('install-a.sh'): return 'no wait'
    r0 = tempfile.mkdtemp(); q = [x for x in ups]; f = fun('install-a.sh', 'd_settled', 'settled').replace('/proc/uptime', r0 + '/up').replace('/var/run/', r0 + '/')
    put_file(r0 + '/list', '\n'.join(q) + '\n')
    p = run('next() { l=$(head -n 1 %s/list); [ "$(wc -l <%s/list)" -le 1 ] || { sed 1d %s/list >%s/l2; mv %s/l2 %s/list; }; echo "${l%%a}.0 1" >%s/up; case $l in *a) echo "308 s after power on: preventScreenSaver set, code 0" >%s/kindle-owner-awake ;; esac; }\nsay() { :; }\ntry_login() { :; }\nsleep() { echo slept; }\ndev() { next; "$@"; }\n' % ((r0,) * 8) + f + '\nsettled')
    shutil.rmtree(r0); return p.stdout.count('slept'), p.returncode
ra = rest_a('500'), rest_a('310a'), rest_a('20', '20', '150', '305', '312a'), rest_a('20', '20', '300', '424', '425'), rest_a('20')
ia = side('install-a.sh'); ia = ia[ia.index('\ninstall_it() {'):]
test(ra == ((0, 0), (0, 0), (3, 0), (3, 0), (59, 1)) and 0 < ia.find('dev d_guard') < ia.find('settled ||') < ia.find('dev d_backup') and all(re.search(r'^\tmac_awake$', side(x), re.M) for x in ('install-a.sh', 'install-b.sh')) and 'caffeinate -ims -w $$' in side('lib.sh'), 'proof7 S4: install-a.sh waits until Amazon\'s system has run for 5 minutes and is kept awake, or for 425 s without that job, and gives up after 10 minutes with nothing changed. It and install-b.sh keep this Mac awake', 'proof7 S4: install-a.sh begins too early, or this Mac may sleep: %s' % (ra,))
tells = [(f, l.strip()[:90]) for f in os.listdir(SIDE) + ['device/' + x for x in os.listdir(SIDE + '/device')] if f.endswith('.sh') and not f.startswith('check') for l in open(SIDE + '/' + f) if not l.lstrip().startswith('#') and re.search(r'\b(press|push|plug|unplug|pull)( in)? (the|it|its|in|out)\b|\bhold (the|it|its)\b|power button', re.sub(r'\s# .*', '', l), re.I)]
test(not tells, 'proof7 S5: no script tells anybody to press, hold or plug in something', 'proof7 S5: somebody is sent to the Kindle: %s' % tells)
s7 = {k: nosleep(k, 'old 890', 'on 5', 'off', 'late', 'on 5', 'off')[0] for k in ('amazon', 'swyr')}; s7o = nosleep('amazon', 'old 890', 'late', 'on 5', 'off')[0]; s7t = nosleep('amazon', 'late', 'old 1002', 'on 30', 'off', 'wait 9')[0]
test(all(x == [(0, True), (0, True), (0, True), (0, False)] for x in s7.values()) and s7o == [(0, True), (0, False)] and s7t == [(0, True), (0, True), False], 'proof7 S7: a mark of the version before counts for the rest of its hour and no longer. Its cover goes then by itself, or with the next job that ends', 'proof7 S7: an old mark counts for ever: %s %s %s' % (s7, s7o, s7t))
# after the run of pass 11 on the Kindle, 2026-12-26
L = {k: sy('from swyr' + k) for k in ('', ', plain light', ', no light', ', light gone under ours', ', light elsewhere under ours')}; one = lambda k: L[k]['full'][0] if L[k]['full'] else ''
test(L['']['code'] == 0 and ' light=yes light-read=named@fl_tps6116x0 ' in one('') and ' light=yes light-read=plain@fl_tps6116x0 ' in one(', plain light') and ' light=yes light-read=plain@fl_other0 ' in one(', light elsewhere under ours') and 'NOT PROVEN' not in one('') + L['']['out'] and L[', light gone under ours']['code'] == 1 and 'light does not work' in L[', light gone under ours']['out'],
     'run-1: the front light is read as this Kindle says it, "FrontLight(Intensity) = 1", and as a plain number, also below another name, and the record says which it was. Gone under our kernel only is a FAIL', 'run-1: the front light is not looked at: %s' % {k: (x['code'], one(k)[-330:]) for k, x in L.items()})
n0 = L[', no light']
test(n0['code'] == 0 and "WARNING: NOT PROVEN, no under Amazon's kernel too: light," in one(', no light') and 'light=no light-read=none' in one(', no light') and 'already on Amazon' in n0['out'] and 'WARNING: not proven by this run' in n0['out'], 'run-1: a part that is "no" on both kernels is a warning in the PASS line, at the beginning and at the end, no silence', 'run-1: a part nobody saw passes without a word: %s' % ((n0['code'], one(', no light')),))
def parts(**files):
    """d_parts of prove-kernel.sh on a small tree"""
    r0 = tempfile.mkdtemp(); [put_file(r0 + '/sys/devices/system/' + k.replace('__', '/'), v) for k, v in files.items()]; f = re.search(r'(?ms)^d_parts\(\) \{.*?^\}$', side('prove-kernel.sh')).group(); m = re.search(r'(?ms)^light\(\) \{.*?^\}$', side('prove-kernel.sh')); f = (m.group() if m else '') + '\n' + f
    p = run('ip() { :; }\ndmesg() { :; }\n' + re.sub(r'(?<![\w$}/.])/(sys|proc|run|dev/fb0)\b', lambda q: r0 + '/' + q.group(1), f) + '\nd_parts'); shutil.rmtree(r0); return p.stdout.strip()
pa = parts(yoshi_battery__yoshi_battery0__battery_capacity='98%\n', fl_tps6116x__fl_tps6116x0__fl_intensity='FrontLight(Intensity) = \n'), parts(fl_tps6116x__fl_tps6116x0__fl_intensity='on\n'), parts(fl_tps6116x__fl_tps6116x0__fl_intensity='FrontLight(Intensity) = 0\n')
test('battery=yes light=no light-read=unknown@fl_tps6116x0 ' in pa[0] and 'light=no light-read=unknown@' in pa[1] and 'light=yes light-read=named@' in pa[2], 'run-1: a light file without a number is no light, and the record says that its form is not known. Switched off is a number', 'run-1: the light file is read wrongly: %s' % (pa,))
la = {k: sy('from swyr', rounds='3') if k == 'rounds' else sy('from swyr, light gone under ours') for k in ('rounds', 'failed')}
test(not la['rounds']['left'] and not la['failed']['left'] and la['rounds']['code'] == 0, 'run-2: neither add-drivers.sh nor its archive stays on the Kindle after a proof, passed or failed', 'run-2: something of the proof stays: %s %s' % (la['rounds']['left'], la['failed']['left']))
test(la['rounds']['logs'] == {'kexec-boot-%d-full.log' % i: 'log of start %d\n' % (i - 1) for i in (1, 2, 3)} and list(la['failed']['logs'].values()) == ['log of start 0\n'] and 'right in Amazon\'s system only' in la['rounds']['out'],
     'run-3: kexec-boot\'s own log comes to the proof\'s folder on the Mac after each start, the failed one too, and the words say where its path holds', 'run-3: the log stays on the Kindle and goes with the next start: %s' % (la['rounds']['logs'],))
def device(f, setup, dd='', *args):
    """one device function of prove-kernel.sh on a small tree, with the whole on-device half. setup: files. Returns code, words, and a reader"""
    r0 = tempfile.mkdtemp(); [put_file(r0 + k, v) for k, v in setup.items()]; os.makedirs(r0 + '/mnt/us', exist_ok=True)
    s = side('prove-kernel.sh'); s = s[s.index('\nW=/dev/shm'):s.index('# ---------------------------------------------------------------- on the Mac')]
    s = re.sub(r'(?<![\w$}/.])/(dev/(?!null|zero)|run/|mnt/us|var/local|proc/|sys/|etc/|usr/sbin/kos)', lambda q: r0 + '/' + q.group(1), s).replace('P=/run', 'P=%s/run' % r0).replace('$P/var', '${P:-%s}/var' % r0).replace("sed -i 's", "sed -i '' 's").replace('B=/data', 'B=%s/data' % r0)
    p = run('no() { echo "REFUSED: $*"; exit 3; }\nsync() { :; }\n' + (dd or DD) + s + '\n' + ' '.join((f,) + args)); g = {k: open(r0 + k, 'rb').read() if os.path.exists(r0 + k) else None for k in set(setup) | {'/var/local/kindle-os/looking'}}; left = os.path.exists(r0 + '/kexeced'); shutil.rmtree(r0); return p.returncode, p.stdout + p.stderr, g
DD = 'dd() { case "$*" in *of=*) command dd "$@" conv=notrunc ;; *) command dd "$@" ;; esac; }\n'	# a file would get shorter, a partition does not
KL = {'swyr': {'/run/kos/boot.env': 'x', '/run/kos/stock/var/local/kexec-boot.log': 'far\n', '/data/log/boot.log': 'b\n'}, 'amazon': {'/var/local/kexec-boot.log': 'far\n', '/var/local/kindle-os/log/boot.log': 'b\n'}, 'stage C': {'/run/kos/boot.env': 'x', '/run/kos/p3/kexec-boot.log': 'far\n', '/data/log/boot.log': 'b\n'}}
kl = {k: device('d_log', v)[:2] for k, v in KL.items()}
test(all(x == (0, 'far\nb\n') for x in kl.values()), 'run-3: the log is found from Amazon\'s system, from swyr beside it, where Amazon\'s root is /run/kos/stock, and from swyr in stage C', 'run-3: the log is looked for at the path of another system: %s' % kl)
K4 = '/dev/mmcblk0p4'; KO = '/var/local/kindle-os/'
def p4(a=b'', b=b'', c=b'', start=16):
    x = bytearray(os.urandom(12288)); x[454:458] = start.to_bytes(4, 'little'); x[4096:5632] = b''.join(y.ljust(512, b'\0') for y in (a, b, c)); return bytes(x)
def notes(old, dd='', f='d_clear', **more): return device(f, dict({K4: old, KO + 'looking': '3\n', KO + 'tries': '3\n'}, **more), dd)
N3 = p4(b'', b'swyr note screen 2\n'); none = p4(); CONF = {'/etc/upstart/kos-proof.conf': 'x'}; SH = DD + 'sh() { echo "STARTED $*"; }\n'
g3 = notes(N3), notes(none), notes(N3, SH, 'd_go full', **CONF), notes(none, SH, 'd_go full', **CONF), notes(none, SH, 'd_go rescue', **dict(CONF, **{'/usr/sbin/kos-health': 'x'}))
test(all(x[2][KO + 'looking'] is None for x in g3[:2] + g3[3:]) and all(x[2][K4] == w for x, w in zip(g3, (N3, none, N3, none, none))) and [x[0] for x in g3] == [0, 0, 3, 0, 0] and 'still stands' in g3[0][1] and 'still stands' not in g3[1][1],
     'run-4 (GATE3 S3): the clean-up and each start of a proof take the count of rescue 5 away, the file "looking". The gap of partition 4 is only read, the clean-up says when a note stands there', 'run-4: a count of rescue stays, or partition 4 is written: %s' % [(x[0], x[1][-130:], x[2][KO + 'looking']) for x in g3])
test('STARTED' not in g3[2][1] and 'counted crashes' in g3[2][1] and all('STARTED' in x[1] for x in g3[3:]), 'run-4: nothing is started while the next rescue has a note there', 'run-4: a start goes on into a rescue that may stay: %s' % [(x[0], x[1][-120:]) for x in g3])
# no saved network in reach, on the cable only
cab = lambda case: prove('--system', '--cable-only', image=NEWIMG, rounds='1', case=case); AW = 'from swyr, away'
c1 = cab(AW); c1n = sy(AW); names = lambda x: any(y in x for y in ('HomeNet', '486f6d65', '02:00:00'))
test(c1['code'] == 0 and len(c1['full']) == 1 and 'wifi=heard 3 networks, no login (cable only) screen=yes' in c1['full'][0] and 'still missing for the flash' in c1['out'] and not names(c1['out'] + c1['proof']) and c1n['code'] == 3 and not kx(c1n), '--system --cable-only: with no saved network in reach a round passes on the cable, the record says so, and that a round with a login is still missing. Without the word the half refuses as before, and no name of a network comes to this Mac', '--system --cable-only: %s %s %s' % (tell(c1), c1['full'], tell(c1n)))
c2 = {k: cab(AW + ', ' + k) for k in ('home in reach', 'nothing heard', 'chip failed', 'none saved', 'no supplicant', 'wifi off')}; c2['address'] = cab('from swyr, no login over wifi'); c2['amazon'] = cab('away')
test(all(x['code'] == 3 and not kx(x) and not x['left'] for x in c2.values()), '--system --cable-only refuses with a saved network in reach, nothing heard, a failed chip, nothing saved, no wpa_supplicant, wifi switched off, with an address, and when Amazon\'s system runs', '--system --cable-only takes a broken wifi for a Kindle that is away: %s' % {k: tell(x) for k, x in c2.items()})
c3 = {k: cab(AW + ', ' + k) for k in ('deaf under ours', 'chip fails under ours')}
test(all(x['code'] == 1 and x['rec'] == [('full', 'FAIL')] and not x['left'] and x['sum'] and 'no login over wifi, and' in x['out'] for x in c3.values()), '--system --cable-only: a round whose wifi hears nothing or whose chip fails under our kernel is a FAIL', '--system --cable-only passes a dead wifi: %s' % {k: tell(x) for k, x in c3.items()})
co = lambda x, only=range(9): [y[:3] + (y[3] + 'c',) if y[1] == 'full' and int(y[3][-1]) in only else y for y in x]
c4 = {'all three': flash(record=co, src=SIDE), 'a login before a FAIL': flash(record=lambda x: x + [(0, 'full', 'FAIL', 'f')] + [(0,) + y[1:3] + ('n' + y[3],) for y in co(x)[:6]], src=SIDE)}; c4g = flash(record=lambda x: co(x, (0, 2)), src=SIDE)
test(all(short(x)[:4] == (3, 'AMAZON', 0, []) and 'had a login over wifi. Missing is one good round' in x['out'] for x in c4.values()) and short(c4g)[:4] == (0, 'GATE', 4, UP), 'install-b.sh refuses a proof made on the cable only and says which round is missing. One round with a login over wifi since the last FAIL is enough', 'install-b.sh flashes a kernel that never joined a network: %s %s' % ({k: short(x) for k, x in c4.items()}, short(c4g)))
def trust(case, *args):
    """install-a.sh --confirm on the pretend Kindle: code, words, trust-boot, the good starts, stages.txt, the starts, the record on the Mac"""
    r0, inst = world(case); put_file(r0 + '/save/installed-image.txt', 'x | %s | x\n' % hashlib.sha256(open(r0 + '/mnt/us/kindle-os/kindle-os.img', 'rb').read()).hexdigest()); os.remove(r0 + '/var/local/kindle-os/trust-boot')
    t = open(inst + '/install-a.sh').read(); open(inst + '/install-a.sh', 'w').write(t.replace('$(date +%s)', '$(clock)'))
    p = subprocess.run(['/bin/sh', inst + '/install-a.sh', '--confirm', *args], capture_output=True, text=True, timeout=600, stdin=subprocess.DEVNULL); g = lambda x: open(r0 + x).read() if os.path.exists(r0 + x) else ''
    res = dict(code=p.returncode, out=p.stdout + p.stderr, trust=g('/var/local/kindle-os/trust-boot'), good=len(g('/var/local/kindle-os/boot/good-starts').split()), stages=g('/save/stages.txt').split('\n')[-2], hist=[x.split()[0] for x in g('/history').split('\n')[:-1]], record=''.join(g('/save/' + x) for x in os.listdir(r0 + '/save') if x.startswith('confirm-')), held=held(r0), wifi='login 192.168' in g('/logins'))
    shutil.rmtree(r0); return res
says = lambda x: (x['code'], x['trust'], x['good'], x['stages'], x['out'][-300:]); day = time.strftime('%Y')
t1 = trust(AW, '--cable-only')
test(t1['code'] == 0 and t1['trust'].startswith('confirmed by cable only, no wifi address from the Mac after 3 good starts, ') and day in t1['trust'] and t1['good'] == 3 and t1['hist'] == ['swyrA'] * 3 and 'confirmed by cable only, no wifi address, in 3 of 3 good starts, stage A' in t1['stages'] and t1['stages'].startswith(day) and re.search(r'^%s-.*confirmed by cable only, no wifi address' % day, t1['record'], re.M) and t1['record'].count('saved=1 heard=3 reach=0') == 3 and not names(t1['record'] + t1['out']) and not t1['held'],
     'install-a.sh --confirm --cable-only: three good starts, each with a login over the cable and with swyr\'s own word that its wifi is well and no saved network in reach. trust-boot, stages.txt and the record say "confirmed by cable only, no wifi address" with the date', 'install-a.sh --confirm --cable-only: %s %s' % (says(t1), t1['hist']))
t2 = trust('from swyr', '--cable-only'), trust('from swyr')
test(all(x['code'] == 0 and x['trust'].startswith('confirmed from the Mac after 3') and 'cable only' not in x['trust'] + x['stages'] + x['record'] and x['wifi'] for x in t2), 'install-a.sh --confirm: with an address the old rule holds, both logins in every start, also with --cable-only', 'install-a.sh --confirm with an address: %s' % [says(x) for x in t2])
t3 = {k: trust(k, '--cable-only') for k in [AW + ', ' + x for x in ('home in reach', 'nothing heard', 'chip failed', 'none saved', 'no supplicant', 'wifi off')] + ['from swyr, no login over wifi']}; t3['no word'] = trust(AW); t4 = trust(AW + ', home at the third start', '--cable-only')
test(all(x['code'] == 1 and not x['trust'] and not x['good'] and 'Nothing was trusted' in x['out'] and 'nknown option' not in x['out'] for x in t3.values()) and t4['code'] == 1 and not t4['trust'] and t4['good'] == 2, 'install-a.sh --confirm --cable-only does not count a start with a saved network in reach, nothing heard, a failed chip, nothing saved, no wpa_supplicant, wifi switched off or an address nobody can log in to, and two starts are not enough', 'install-a.sh --confirm trusts a broken wifi: %s %s' % ({k: says(x) for k, x in t3.items()}, says(t4)))
# 21. the same with Amazon's own programs
def words(t):
    """a script without comments, every quoted text replaced by QQ. What stands in $( ) inside of quotes is kept"""
    out, st, i, n = [], ['c'], 0, len(t)
    while i < n:
        c = t[i]; m = st[-1]
        if m == 'q':
            if c == '\\': i += 2; continue
            if c == '"': st.pop(); out.append('QQ')
            elif t.startswith('$((', i): st.append('a'); i += 3; continue
            elif t.startswith('$(', i): st.append('s'); out.append('\n$('); i += 2; continue
            i += 1; continue
        if m == 'a':
            if t.startswith('$(', i) and not t.startswith('$((', i): st.append('s'); out.append('\n$('); i += 2; continue
            if t.startswith('((', i): st.append('a'); i += 2; continue
            if c == '(': st.append('b')
            if t.startswith('))', i): st.pop(); i += 2; continue
            i += 1; continue
        if m == 'b':
            if c == ')': st.pop()
            i += 1; continue
        if c == '\\': out.append(' '); i += 2; continue
        if c == "'":
            j = t.index("'", i + 1); out.append('QQ'); i = j + 1; continue
        if c == '"': st.append('q'); i += 1; continue
        if c == '#' and (i == 0 or t[i - 1] in ' \t\n;'):
            j = t.find('\n', i); i = n if j < 0 else j; continue
        if t.startswith('$((', i): out.append('0'); st.append('a'); i += 3; continue
        if t.startswith('$(', i): st.append('s'); out.append('\n$('); i += 2; continue
        if c == '(' : st.append('p')
        if c == ')' and m in 'sp':
            st.pop(); out.append(')' if m == 'p' else ')')
            if m == 's': out.append(' ')
            i += 1; continue
        out.append(c); i += 1
    return ''.join(out)
RESCUE_ONLY = ('d_rescue_state', 'd_whose', 'd_screen', 'd_word', 'd_button', 'd_hang', 'd_crash', 'd_still', 'd_parts', 'd_why')	# they run in rescue or in swyr, with BusyBox 1.36
def on_kindle(n):
    """the part of a script that runs on the Kindle under Amazon's system"""
    t = rd(n)
    if n == 'get-root.sh': return t[t.index('<<END\n') + 6:t.index('\nEND\n')].replace('\\$', '$')	# the script it leaves on the drive
    if n == 'collect-facts.sh': t = t[:t.index('\nmac_main() {')]
    if n.startswith('install-') or n.startswith('uninstall-') or n in ('prove-kernel.sh', 'make-persistent.sh', 'remove-amazon-books.sh'): t = t[t.index('------- on the Kindle'):t.index('------- on the Mac')]; t = t[t.index('\n'):]
    for f in RESCUE_ONLY: t = re.sub(r'(?ms)^%s\(\) \{(?:[^\n]*\}[^\n]*$|.*?^\})' % f, '', t)
    return re.sub(r"(?ms)<<'?(\w+)'?\n(.*?)^\1$", lambda m: '\n' + (m.group(2) if m.group(1) == 'JOB' else ''), t)
ONK = ['prove-kernel.sh', 'install-a.sh', 'install-b.sh', 'uninstall-a.sh', 'uninstall-b.sh', 'make-persistent.sh', 'remove-amazon-books.sh', 'collect-facts.sh', 'get-root.sh'] + ['device/' + x for x in sorted(os.listdir(D + '/device'))] + ['../kernel/kexec/kexec-boot']
KEYS = set('if then else elif fi for while until do done case esac in script end start respawn EOF END JOB'.split()); found = {}
for n in ONK:
    t = on_kindle(n); w = re.sub(r'(?m)(\bin|;;|^)(\s*)[^\s()$;&]+\)', r'\1\2;', words(t)); mine = set(re.findall(r'(?m)^\s*(\w+)\(\)', rd(n))) | {'mount-books'}	# a word of rescue's
    for m in re.finditer(r'(?m)(?:^|[;&|({!`]|\b(?:then|else|elif|do|if|while|until)(?=\s)|\$\()\s*(?:!\s*)?((?:\w+=\S*\s+)*)([a-z][\w.-]*)(?=[\s;)|&]|$)((?:\s+-{1,2}[A-Za-z][\w-]*)*)', w):
        c, o = m.group(2), ' '.join(m.group(3).split())
        if c in KEYS or c in mine or w[m.end():m.end() + 1] == ')' and not o and '$(' not in w[max(0, m.start() - 3):m.end()] or c in ('kexec-boot', 'kos-kexec', 'f_board', 'f_platform'): continue	# f_: Amazon's own shell functions
        for k in {(c, ''), (c, o)}: found.setdefault(k, n)
        rest = re.split(r'[\n;|&]', w[m.end(2):])[0]	# words without a dash that not every BusyBox knows either
        for q in re.findall(r'(?<=\s)(?:conv|iflag|oflag)=[\w,]+', rest) if c == 'dd' else ['5 true'] if c == 'timeout' and re.match(r'\s+\d', rest) else []: found.setdefault((c, q), n)
        if c in ('timeout', 'setsid', 'exec', 'chroot'):
            for q in re.finditer(r'\s([a-z][\w-]+)((?:\s+-{1,2}[A-Za-z][\w-]*)*)', w[m.end():w.find('\n', m.end())].split(';')[0].split('|')[0]): found.setdefault((q.group(1), ' '.join(q.group(2).split())), n) if q.group(1) in ('initctl', 'lipc-set-prop', 'lipc-get-prop') else None
probe = '\n'.join('%s\t%s\t%s' % (n, c, o) for (c, o), n in sorted(found.items()) if not (o and c in ('reboot', 'kill', 'exec', 'sh', 'set', 'echo', 'read', 'local', 'cd', 'trap')))
test(all(n in ONK for n in ('make-persistent.sh', 'remove-amazon-books.sh', 'collect-facts.sh', 'get-root.sh')) and all(k in found for k in (('dd', 'conv=notrunc'), ('grep', '-q'), ('sha256sum', ''), ('hexdump', '-v -e'), ('timeout', '-t'), ('losetup', '-o'), ('stat', '-c'), ('setsid', ''))), 'the commands of the scripts were found: %d with their options, in %d files' % (len(found), len(ONK)), 'the commands of the scripts were not found: %s' % sorted(found)[:40])
DE = dict(os.environ)
def dock(*x, **k): return subprocess.run(['docker', *x], env=DE, capture_output=True, text=True, stdin=subprocess.DEVNULL, **k)
import time; t0 = time.time(); free = False
while time.time() - t0 < 5400 and not free:
    q = dock('ps', '-q'); free = q.returncode != 0 or len(q.stdout.split()) < 3
    if not free: time.sleep(10)
# the files go in by tar, because the container sees the project itself but no worktree of it
tb = subprocess.run(['tar', '-C', os.path.dirname(D), '--no-xattrs', '-cf', '-', 'install', 'kernel/gate', 'kernel/kexec'], capture_output=True).stdout
am = subprocess.run(['docker', 'run', '-i', '--rm', '--name', 'kos-install-amazon', '-v', '/Users/owner/kindle-build:/S:ro', 'kindle-os-tools', 'bash', '-c', 'mkdir -p /P && tar xf - -C /P && exec bash /P/install/check-amazon.sh "$1" </dev/null', 'x', probe], env=DE, input=tb, capture_output=True)
am.stdout, am.stderr = am.stdout.decode(errors='replace'), am.stderr.decode(errors='replace')
al = [l for l in am.stdout.split('\n') if l]
for l in al: test(l[:6] == 'ok    ' or l.startswith('AMAZON PASSED'), l[6:] if l[:2] == 'ok' else l, l[6:] if l[:4] == 'FAIL' else l)
test(am.returncode == 0 and bool(al) and al[-1].startswith('AMAZON PASSED') and sum(l[:2] == 'ok' for l in al) >= 9, 'all of part 21 ran in Amazon\'s own root', 'part 21 did not run to its end: code %s %s' % (am.returncode, am.stderr[-400:]))
# 25. the kernel in one line, and partition 4 (REVIEW-GATE4 part 6, N3, N4, N5)
p4o = lambda x: x['out'][-500:]; p4started = lambda x: [h for h in x['hist'] if h.startswith('kexec')]
p4all = prove('--rescue', rows=()); p4k = [l.split(' | ')[2] for l in p4all['lines']]
test(p4all['code'] == 0 and p4k == ['guard'] + ['rescue'] * 3 + ['hang', 'crash', 'alone'] and all(' | PASS | ' in l and 'p4: read=7680 gap=0 foreign=0 begins=16 table=0b03d0ff10000000f0af2a00' in l and 'volume=eb5890' in l and 'count: looks="" screen="" dark=""' in l for l in p4all['lines']) and p4all['copy'] == [P4GOOD[:8192]] and p4all['p4'] == P4GOOD and p4all['out'].count('p4: read=7680') >= 9 and not p4all['left'],
     'partition 4: the proof reads the first 8192 bytes of partition 4 before the first start and after each of guard, rescue, hang, crash and alone, each PASS line holds them, a copy lies on the Mac, and none of these stages leaves a count', 'partition 4: partition 4 is not read around every stage: %s %s %s' % (p4k, p4all['left'], p4o(p4all)))
p4sys = prove('--system', image=NEWIMG)
test(p4sys['code'] == 0 and len(p4sys['full']) == 3 and all('p4: read=7680 gap=0' in l and re.search(r'image=\w{64}', l) for l in p4sys['full']) and p4sys['p4'] == P4GOOD and not p4sys['left'], 'partition 4: the same after every full start', 'partition 4: full starts do not read partition 4: %s %s' % (p4sys['left'], p4o(p4sys)))
p4bad = {k: prove(h, case='p4 before ' + k, image=NEWIMG) for k, h in (('count', '--rescue'), ('foreign', '--rescue'), ('near', '--rescue'), ('table', '--rescue'), ('start', '--system'), ('volume', '--system'), ('short', '--rescue'), ('jump', '--rescue'), ('fat', '--rescue'), ('fat32', '--rescue'), ('sectors', '--rescue'), ('torn', '--rescue'))}
test(all(x['code'] == 3 and not p4started(x) and 'Nothing was started' in x['out'] and not x['lines'] for x in p4bad.values()) and 'books 3' in p4bad['count']['out'] and '--clear-count' in p4bad['count']['out'] and '--clear-count' in p4bad['torn']['out'] and 'screen="torn"' in p4bad['torn']['out'], 'partition 4: with a count there, something foreign, another table, another beginning, no books volume, one that begins at the very start, half a count or bytes that cannot be read, no kernel is started, and the count is named',
     'partition 4: a kernel is started in front of a partition 4 that is not right: %s' % {k: (x['code'], len(p4started(x)), x['out'][-160:]) for k, x in p4bad.items()})
p4aft = {k: prove('--system' if 'swyr' in k else '--rescue', case='p4 ' + k, image=NEWIMG) for k in ('count in rescue', 'screen in rescue', 'table in rescue', 'bytes in rescue', 'gone in rescue', 'note-off in rescue', 'count in swyr', 'volume in swyr')}
test(all(x['code'] == 1 and len(p4started(x)) == 1 and x['rec'] == [('full' if 'swyr' in k else 'guard', 'FAIL')] and x['state'] == 'amazon' and not x['left'] and 'p4: ' in x['lines'][-1] for k, x in p4aft.items()) and 'looks="books 1"' in p4aft['count in rescue']['lines'][-1] and 'screen="screen 1"' in p4aft['screen in rescue']['lines'][-1] and 'first sector of the books volume has changed' in p4aft['volume in swyr']['out'] and 'table of partition 4 has changed' in p4aft['table in rescue']['out'] and 'could not be read' in p4aft['gone in rescue']['out'] and 'found no place for its count' in p4aft['note-off in rescue']['out'],
     'partition 4: a count that is left, a changed table, a changed first sector of the books volume, any other changed byte, a read that fails or a word of rescue that it found no place for its count is a FAIL of that stage, with the words in the record, no further start, and the Kindle cleaned up on Amazon\'s kernel', 'partition 4: the proof goes on although partition 4 changed: %s' % {k: (x['code'], len(p4started(x)), x['rec'], x['state'], x['left'], x['out'][-200:]) for k, x in p4aft.items()})
p4clr = prove('--rescue', '--clear-count', case='p4 before count'); p4no = prove('--rescue', '--clear-count'); p4half = prove('--rescue', '--clear-count', case='p4 before torn', rounds='1')
test(p4clr['code'] == 0 and p4clr['p4'] == P4GOOD and p4half['code'] == 0 and p4half['p4'] == P4GOOD and 'leave-rescue' in p4clr['hist'] and p4clr['rec'].count(('rescue', 'PASS')) == 3 and not p4clr['left'] and p4no['code'] == 0 and 'no count to take away' in p4no['out'] and 'leave-rescue' not in p4no['hist'] and prove('--system', '--clear-count', image=NEWIMG)['code'] == 1,
     "partition 4: --rescue --clear-count lets rescue's own leave-rescue take an old count away and goes on, nobody writes it from outside", 'partition 4: the count is not taken away: %s %s %s' % (p4clr['p4'] == P4GOOD, p4clr['hist'][:6], p4o(p4clr)))
# what the notes look like is asked of the real start-note, and what leave-rescue does of the real one
test('start-note clear\necho "restarting"' in rd('../kernel/next/root/sbin/leave-rescue') and re.search(r"^put\(\) \{ # put SECTOR TEXT\n\t\{ \[ -z \"\$2\" \] \|\| echo \"swyr note \$2\"", rd('../kernel/next/root/sbin/start-note'), re.M) and re.search(r'(?m)^notes_over\(\) \{.*start-note put looks ""', INIT), "partition 4: its start-note, init and leave-rescue write and clear the notes as the proof expects", 'partition 4: its notes changed, read d_p4 in prove-kernel.sh again')
on = {f: re.findall(r'\b[0-9a-f]{64}\b|\b(?:%s|%d|%d)\b' % (kr[:8], len(u), len(pad(u))), rd(f)) for f in [os.path.relpath(os.path.join(p, f), D) for p, _, fs in os.walk(D) for f in fs if f.endswith(('.sh', '.py')) or p.endswith('/device')] + ['STATUS.txt', 'RECOVERY.txt']}; on = {k: [x for x in v if x in (kr, kr[:8], str(len(u)), str(len(pad(u))))] for k, v in on.items()}
test({k: v for k, v in on.items() if v} == {'lib.sh': [kr]}, 'the kernel is named in one line of install/, KERNEL_RIGHT in lib.sh. No other script and no text has its sum or its size', 'the kernel is named in more than one place: %s' % {k: v for k, v in on.items() if v})
# records of rescue 4 open nothing for this one, only the chip's carries over
OLDSUM = hashlib.sha256(open(KOUT, 'rb').read()).hexdigest()
def of_rescue4(half):
    r0, inst = world(image=NEWIMG); f = r0 + '/save/kernel-proof.txt'; t0 = open(f).read(); new = t0.split(' | ')[1]
    open(f, 'w').write(t0 + ''.join(time.strftime('%F %T') + ' | %s | %s | PASS | old boot=o%s%d image=%s | x\n' % (OLDSUM, k, k, i, hashlib.sha256(b'image ' + NEWIMG.encode()).hexdigest()) for i in range(3) for k in ('rescue', 'full', 'guard', 'hang', 'crash', 'alone', 'restart')))
    p = subprocess.run(['/bin/sh', inst + '/prove-kernel.sh', '--here', half, '--kexec', r0 + '/kexec', '--rounds', '3'], capture_output=True, text=True, timeout=600, stdin=subprocess.DEVNULL)
    rec = [l.split(' | ')[2] for l in open(f) if ' | %s | ' % new in l and '| pretend' not in l]; h = open(r0 + '/history').read(); shutil.rmtree(r0); return p.returncode, rec, 'kexec' in h, p.stdout + p.stderr
o4 = of_rescue4('--system'); o4r = of_rescue4('--rescue')
test(OLDSUM.startswith('c14b9822') and o4[0] == 3 and not o4[2] and 'have not passed' in o4[3] and o4r[0] == 0 and o4r[1] == ['guard', 'rescue', 'rescue', 'rescue', 'hang', 'crash', 'alone'], 'partition 4: a full record of rescue 4 opens nothing, every stage is run again, only "chip" carries over', 'partition 4: records of rescue 4 count: %s' % ((o4[0], o4[2], o4r[0], o4r[1], o4r[3][-300:]),))
# the names, all together, and the box for the gate
nk = {n: re.findall(r'\$KOS_BUILD/kernel/(out[\w-]*)/(\w+)', rd(n)) for n in ('install-b.sh', 'install-d.sh', 'prove-kernel.sh')}
test(nk == {'install-b.sh': [('out-next', 'uImage'), ('out-next', 'modules')], 'install-d.sh': [('out-next', 'uImage')], 'prove-kernel.sh': [('out-next', 'uImage'), ('out-next', 'modules')]} and re.search(r'KEXEC=\$\(dirname "\$HERE"\)/kernel/kexec;', pk) and 'S/kernel/out/' not in rd('check-amazon.sh').replace('OLD=/S/kernel/out/uImage', '') and 'kernel/out/modules' not in rd('../PATHS.txt') and 'gate_box "$SAVE/box" "$SAVE/uImage"' in rd('install-b.sh') and BOX['ours.img'] == pad(u) and BOX['ours.img'][:len(u)] == u,
     'partition 4: every script, the container check and PATHS.txt name kernel/out-next, the starter stays the proven kexec-boot, and the box for the gate is made of that uImage', 'partition 4: a script still names another kernel: %s, box %d' % (nk, len(BOX['ours.img'])))
# N3: nothing here writes to partition 4 or to a device on it. The one program that may is Amazon's own repair of the file system, before the boot switch mounts it
P4REPAIR = 'fsck.vfat -a $UL >$D/log/fsck-boot.log 2>&1'
def p4_writes(text):
    bad = []; name = r'(?:\S*/dev/(?:mmcblk0p4|loop/?0)\b|\$\{?(?:USERDEV|UL|KOS_USERDEV|KOS_USERLOOP)\b\}?)'
    for f in re.split(r'(?m)^(?=[\w-]+\(\) \{)', text):
        own = [v for v, _ in re.findall(r'\b(\w+)=["\']?(%s)' % name, f)]; nm = name if not own else r'(?:%s|\$\{?(?:%s)\b\}?)' % (name, '|'.join(own))
        for l in f.split('\n'):
            l = re.sub(r'(^|\s)#.*', '', l).strip()
            if l != P4REPAIR and (re.search(r'\bof=["\']?' + nm, l) or re.search(r'>\s*["\']?' + nm, l) or re.search(r'\b(?:mkfs[\w.]*|mkdosfs|mke2fs|fsck[\w.]*|dosfsck|e2fsck|tune2fs|tee|cp|mv|shred|truncate|flash-\w+|blockdev|open)\b[^|;&]*' + nm, l) or re.search(r'\bstart-note\s+(?:put|clear)', l)): bad.append(l)
    return bad
p4f = [os.path.join(p, f) for p, _, fs in os.walk(D) for f in fs if not f.startswith('check') and f.endswith(('.sh', '.py')) or p.endswith('/device')]
p4w = {os.path.relpath(f, D): p4_writes(open(f, errors='replace').read()) for f in p4f}; p4w = {k: v for k, v in p4w.items() if v}
P4EVIL = ('dd if=/dev/zero of=/dev/mmcblk0p4 bs=512 seek=8 count=3', 'd=/dev/mmcblk0p4\ndd if=/dev/zero of=$d bs=512 seek=8', 'cat x >/dev/mmcblk0p4', 'USERDEV=/dev/mmcblk0p4\ndd if=x of="$USERDEV"', 'mkfs.vfat $UL', 'printf x >$KOS_USERDEV', 'fsck.vfat -a -w /dev/mmcblk0p4', 'start-note clear', 'cp x /dev/loop/0')
test(len(p4f) >= 25 and not p4w and all(p4_writes(x) for x in P4EVIL) and not p4_writes('dd if=/dev/mmcblk0p4 bs=512 count=1 2>/dev/null | hexdump -C >x') and rd('device/stage.sh').count(P4REPAIR) == 1, 'N3: none of the %d scripts writes to partition 4 or a device on it, other than through the mounted file system (and its repair in the boot switch), and the rule sees %d ways to do it' % (len(p4f), len(P4EVIL)),
     'N3: a script writes to partition 4: %s, not seen: %s' % (p4w, [x for x in P4EVIL if not p4_writes(x)]))
# N5
n5 = {n: [l.strip() for l in rd(n).split('\n') if re.search(r'\brm -f\b.*\$[BD]/tries\b', l)] for n in ('install-a.sh', 'uninstall-a.sh', 'prove-kernel.sh', 'install-b.sh', 'uninstall-b.sh', 'install-c.sh', 'install-d.sh', 'uninstall-d.sh') if os.path.exists(os.path.join(D, n))}
test([len(n5[x]) for x in ('install-a.sh', 'uninstall-a.sh', 'prove-kernel.sh')] == [1, 1, 2] and all('/kernel-starts' in l for v in n5.values() for l in v), 'N5: wherever an installer or a clean-up takes "tries" away, kernel-starts goes too, so rescue counts no start as good that nobody called good', 'N5: "tries" goes without kernel-starts: %s' % {k: [l for l in v if '/kernel-starts' not in l] for k, v in n5.items()})
# S5 again, for all that is new
test(not re.search(r'(?i)\b(press|hold|plug|unplug|pull|push)\b', ' '.join(re.findall(r'"([^"]*)"', '\n'.join(functions('prove-kernel.sh').get(x, ['']) if isinstance(functions('prove-kernel.sh').get(x), str) else '\n'.join(functions('prove-kernel.sh').get(x, [])) for x in ('p4_first', 'p4_same', 'p4_read', 'attempt_clear'))))) and all(functions('prove-kernel.sh').get(x) for x in ('p4_first', 'p4_same', 'attempt_clear')), 'partition 4: nothing new asks anybody to do something at the Kindle', 'partition 4: a message asks for a hand')
# 18. STATUS.txt says it
br1 = rd('BOOKS-RUN1.txt').split('\n')
test(rb.startswith('STATE: INSTALL WRITTEN FOR THE KERNEL OF KERNEL_RIGHT IN lib.sh, NOT PROVEN ON THE KINDLE YET\n') and all(re.search(r'^POINT %s  ' % x, rb, re.M) for x in ('M2', 'S3', 'S4')) and all(re.search(r'^FINDING %d  ' % i, rb, re.M) for i in range(1, 13)) and '\nBOOKS WITHOUT A CONFIRMED STAGE A, WHY THAT IS SAFE\n' in rb and all('\nITEM %d ' % i in rb for i in range(1, 6)), 'STATUS.txt: pass 8 with this kernel, one line for each point of REVIEW-PROOF2 and each finding of REVIEW-PROOF1, all five items, and why the books may go', 'STATUS.txt is not that of pass 8')
test(re.match(r'BOOK REMOVAL: (DONE, \d+ files and \d+ folders removed, 33 books and all reading places intact|STOPPED, .+)$', br1[0]) and "STILL AMAZON'S ON THE BOOKS DRIVE" in '\n'.join(br1), 'BOOKS-RUN1.txt says what became of the books and what of Amazon is left on the drive', 'BOOKS-RUN1.txt is missing or not finished')
od = re.search(r'^THE ORDER OF --rescue.*?\n(.*?)\n(?=[A-Z]{4})', rb, re.S | re.M); st = re.split(r'(?m)^(?= ?\d+\. )', od.group(1))[1:] if od else []
test(len(st) >= 12 and [int(x.split('.')[0]) for x in st] == list(range(1, len(st) + 1)) and all('WAIT' in x and 'IF NOT' in x for x in st), 'STATUS.txt: the order of --rescue as a numbered list, with the wait and the fallback at each of its %d steps' % len(st), 'STATUS.txt: the order of --rescue is missing or a step has no wait or no fallback: %d' % len(st))
vb = '/Users/owner/kindle-build/device-backup/'; vl = [vb + x for x in os.listdir(vb) if re.fullmatch(r'var-local-\d{8}\.(tar|list)', x)]
test(len(vl) >= 2 and all(os.stat(x).st_mode & 0o777 == 0o600 and os.path.getsize(x) for x in vl) and not [x for p, _, fs in os.walk(os.path.dirname(D)) for x in fs if x.startswith('var-local-')], 'finding 8: the copy of partition 3 is on this Mac, readable by its owner only, and not in the project', 'the copy of partition 3 is missing or open to others')
shutil.rmtree(CHIP)
print('CHECK FAILED' if fail else 'CHECK PASSED'); sys.exit(fail)
PY
