"""A crash of our kernel before the power chip's driver is there (gate/GATE.txt, OFF, case 1): what does the built kernel's own code do at the end of it? Runs
panic() out of the uImage, as it lies there before any driver has started, in an emulated Cortex-A8 without translation, and writes down what reaches the chip.
usage: early-crash.py OUT-FOLDER      (uImage and System.map). Exit 0 only if every way ends in a restart
Made up: the time (delays return at once), the console, and in the second part the power chip's answers. What the real chip does with these writes only the
Kindle can show: that its watchdog, armed with bit 3 clear, restarts it that early."""
import re, struct, sys, zlib
from unicorn import *
from unicorn.arm_const import *
O = sys.argv[1]; fail = 0
def say(c, m):
    global fail
    fail |= not c; print(('ok    ' if c else 'FAIL  ') + 'early crash: ' + m, flush=True)
u = open(O + '/uImage', 'rb').read(); sym = {}
for l in open(O + '/System.map'):
    a, t, n = l.split(); sym.setdefault(n, int(a, 16))
BASE = 0xC0008000; WDOG = 0xF7E00000 + 0x98000; OUT = 0xCF000000            # AIPS1 in the kernel's own map, mach/mx5x.h
TEN = int(re.search(r'\bpanic=(\d+)', zlib.decompressobj(31).decompress(u[u.index(b'IKCFG_ST') + 8:]).decode()).group(1))   # read from the command line before any driver starts
PMIC = {}                                                                     # the power chip's registers, in the second part
def run(entry, args=(), driver=False, dog=0):
    uc = Uc(UC_ARCH_ARM, UC_MODE_ARM); uc.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_A8)
    uc.mem_map(0xC0000000, 256 << 20); uc.mem_write(BASE, u[64:]); uc.mem_write(sym['panic_timeout'], struct.pack('<I', TEN)); seen = []; r = {WDOG: dog}; end = [None]; last = [0, 0]
    def load(uc_, off, size, base): return r.get(base + off, 0)
    def store(uc_, off, size, v, base): r[base + off] = v; seen.append((base + off, v))
    uc.mmio_map(0xF0000000, 0x0FFF0000, load, 0xF0000000, store, 0xF0000000)
    reg = lambda i: uc.reg_read(UC_ARM_REG_R0 + i)
    def ret(v=0): uc.reg_write(UC_ARM_REG_R0, v & 0xFFFFFFFF); uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))
    def at(name, f):
        if name in sym: uc.hook_add(UC_HOOK_CODE, lambda *_: f(), begin=sym[name], end=sym[name])
    said = []
    def text(p):
        d = bytes(uc.mem_read(p, 200)); return d.split(b'\0')[0].decode('latin1')
    at('printk', lambda: (said.append(text(reg(0))), ret())); at('vprintk', lambda: (said.append(text(reg(0))), ret()))
    for n in '__delay', '__const_udelay', '__udelay', 'dump_stack', 'setup_mm_for_reboot': at(n, ret)      # time, a backtrace, page tables
    pin = []
    if driver:      # the driver is there: its two functions, one register at a time, answered for. The code around them is the kernel's
        PMIC.clear()
        def rd(): uc.mem_write(reg(1), struct.pack('<I', PMIC.get(reg(0), 0))); ret(0)
        def wr(): PMIC[reg(0)] = reg(1); pin.append(('power chip', reg(0), reg(1))); ret(0)
        at('pmic_read', rd); at('pmic_write', wr)
    def low(): pin.append('PIN'); end[0] = 'the pin to the power chip is pulled'; uc.emu_stop()
    at('gpio_watchdog_reboot', low)
    def idle(uc_, a, n, _):
        if n == 4 and uc.mem_read(a, 4) == b'\xfe\xff\xff\xea': end[0] = 'waits for ever'; uc.emu_stop()
    uc.hook_add(UC_HOOK_CODE, idle, begin=sym['arch_reset'] - 0x400, end=sym['arch_reset'] + 0x800)
    uc.reg_write(UC_ARM_REG_CPSR, 0x13); sp = sym['init_thread_union'] + 0x2000 - 8 - 256; uc.reg_write(UC_ARM_REG_SP, sp)
    for i, a in enumerate(args): uc.reg_write(UC_ARM_REG_R0 + i, a)
    uc.mem_write(OUT, b'early\0'); uc.reg_write(UC_ARM_REG_LR, OUT + 0x1000)
    uc.hook_add(UC_HOOK_CODE, lambda *_: (end.__setitem__(0, 'came back'), uc.emu_stop()), begin=OUT + 0x1000, end=OUT + 0x1000)
    try: uc.emu_start(entry, 0, timeout=60000000)
    except UcError as e: end[0] = end[0] or 'ERROR %s at %08x' % (e, uc.reg_read(UC_ARM_REG_PC))
    return end[0] or 'time over at %08x' % uc.reg_read(UC_ARM_REG_PC), [(a - WDOG, v) for a, v in seen if WDOG <= a < WDOG + 16], said, pin
def restarts(dog):
    """the chip's time runs, 128 s at most, bit 3 clear in every word, fed once after the last change"""
    c = [v for a, v in dog if a == 0]; s = [v for a, v in dog if a == 2]
    return c and c[-1] & 4 and not any(v & 8 for v in c) and s[-2:] == [0x5555, 0xAAAA]
for name, entry, args in ('panic()', sym['panic'], (OUT,)), ('an ordered restart', sym['emergency_restart'], ()):
    end, dog, said, pin = run(entry, args)
    if name == 'panic()': say(any('Rebooting in' in x for x in said), 'panic() of this uImage orders its restart after the ten seconds')
    say(end == 'waits for ever' and restarts(dog), '%s before the power chip\'s driver: %s%s' % (name, end, ', the chip restarts it %.1f s later, bit 3 clear' % (((dog[-3][1] >> 8) + 1) / 2) if restarts(dog) else
        '. Nothing has set an alarm: with WDIRESET = 0 that is OFF, until somebody presses the button' if 'pin' in end else ''))
    end, dog, said, pin = run(entry, args, driver=True)
    say(end.startswith('the pin') and not dog and len(pin) > 3, '%s with the driver there: as ever, the alarm is set (%d writes to the power chip), then the pin' % (name, len(pin) - 1))
print('EARLY CRASH ' + ('FAILED' if fail else 'PASSED')); sys.exit(fail)
