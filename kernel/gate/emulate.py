"""Runs a u-boot of this board from its first instruction to a kernel's first one, or to its prompt, on an emulated Cortex-A8.
Its own code does everything but this: the eMMC's answers, serial port, timer, PLL lock bits and idme values are made up, and the memory setup
is left out (lpddr2_init). No timing, no real caches. Needs Unicorn (test/gate.sh makes the environment). See ../BOOTLOADER-START.txt"""
import gc, os, struct
from unicorn import *
from unicorn.arm_const import *
STORE = os.environ.get('KOS_STORE', '/Users/owner/kindle-build')
BASE = 0xF8007000; IRAM = 0xF8000000; DEST = 0x70008000; GATE = 0x72000000
LPGR = 0x53FA401C; WDOG = 0x53F98000; CLPCR = 0x53FD4054
HOOKED = ['mmc_read', 'mmc_write', 'mmc_switch_partition', 'find_mmc_device', 'mmc_initialize', 'mmc_init', 'udelay', 'lpddr2_init', 'hang', 'do_reset']
WFI = b'\x30\xbf'

def rd(p):
    with open(p, 'rb') as f: return f.read()
def published():
    """our build of Amazon's published source, unchanged"""
    s = {p[2]: int(p[0], 16) for p in (l.split() for l in open(STORE + '/kernel/out-uboot/System.map')) if len(p) == 3}
    return rd(STORE + '/kernel/out-uboot/u-boot.bin'), {n: s[n] for n in HOOKED}, s

def unused(memory):
    """128 KB as they were before that u-boot ran, as far as it matters: its heap's list (malloc's av_ and sbrk_base) empty again. The rest it
    changes it sets up itself at every start. Works for any build: the list is known by its pointers to itself."""
    w = list(struct.unpack('<32768I', memory)); at = lambda i: IRAM + i * 4
    for i in range(0x1C00, 0x7E00):
        if w[i + 3] == at(i) and all(w[i + 2 * k + 2] == w[i + 2 * k + 3] == at(i + 2 * k) for k in range(100, 128)):
            for k in range(128): w[i + 2 * k + 2] = w[i + 2 * k + 3] = at(i + 2 * k)
            w[i + 258] = 0xFFFFFFFF
            return struct.pack('<32768I', *w)

class Start:
    """start(code, symbols, slot): what happened is in .end ('JUMP', 'PROMPT', 'REST', ...), .regs, .mark, .kernel, .events
    code: u-boot.bin, or all 128 KB of the chip's memory. hold: yes | ignored (writes do nothing) | ones | slow (shown after 300 reads)"""
    def __init__(self, code, sym, slot, mark=0, hold='yes', mode='main', read_only=None, seconds=60):
        gc.collect()        # each has 256 MB
        user = bytearray(0x41000 + (14 << 20)); user[0x41000:0x41000 + len(slot)] = slot; boot1 = bytearray(1 << 20)
        for at, s, n in (0, 'B024000000000001', 16), (0x30, '001122334455', 12), (0x40, 'S' * 20, 20), (0x60, '00A1400000000001', 16), (0x1000, mode, 16), (0x1010, 'normal', 16):
            boot1[0x3F000 + at:0x3F000 + at + n] = s.encode().ljust(n, b'\0')
        r = {LPGR: mark, CLPCR: 0x79}; self.events = []; self.end = None; self.out = bytearray(); self.gate = False; self.reads = []; self.touched = set()
        part = [0]; ticks = [0]; slow = [0, mark]
        uc = self.uc = Uc(UC_ARCH_ARM, UC_MODE_ARM); uc.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_A8)
        uc.mem_map(IRAM, 0x20000); uc.mem_map(0x70000000, 256 << 20)
        uc.mem_write(IRAM if len(code) == 0x20000 else BASE, bytes(code))
        fixed = {0x48: 0x11, 0x53FD4048: 0, 0x53FD0004: 0x00200060, 0x53FD0008: 1, 0x53FBC098: 0x4008, 0x53FBC0B4: 0x60}
        def load(u, off, size, base):
            a = base + off
            if self.gate: self.touched.add(a)
            if a in fixed: return fixed[a]
            if a & 0xFFFF0FFF in (0x63F80000, 0x63F84000, 0x63F88000) or a == 0x53FBC084: return r.get(a, 0) | 1   # PLL locked, serial port ready
            if a == 0x53FA0024: ticks[0] += 50; return ticks[0]
            if a == LPGR and slow[0]:
                slow[0] -= 1; return slow[1]
            return r.get(a, 0)
        def store(u, off, size, v, base):
            a = base + off
            if a == 0x53FBC040:
                self.out.append(v & 0xff)
                if self.out.endswith(b'uboot > ') and self.end is None: self.end = 'PROMPT'; uc.emu_stop()
            if self.gate: self.touched.add(a); self.events.append((a, v))
            if a == LPGR:
                if hold == 'ignored': return
                if hold == 'ones': v = 0xFFFFFFFF
                if hold == 'slow': slow[:] = [300, r[a]]
            r[a] = v
        for b, n in (0, 0x100000), (0x14000000, 0x100000), (0x40000000, 0x30000000), (0xA0000000, 0x100000): uc.mmio_map(b, n, load, b, store, b)
        reg = lambda i: uc.reg_read(UC_ARM_REG_R0 + i)
        def ret(v): uc.reg_write(UC_ARM_REG_R0, v & 0xFFFFFFFF); uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))
        def mmc_read(*_):
            src, dst, n = reg(1), reg(2), reg(3); self.reads.append(('boot1' if part[0] else 'user', src, dst, n))
            d = bytes((boot1 if part[0] else user)[src:src + n])
            if read_only and not part[0] and src == 0x41000: d = d[:read_only]     # a u-boot that would read less than all of the slot
            uc.mem_write(dst, d); ret(0)
        def mmc_write(*_): self.reads.append(('WRITE', reg(1), reg(2), reg(3))); ret(0)
        def switch(*_): part[0] = reg(1); ret(0)
        def stop(why):
            def f(*_):
                if self.end is None: self.end = why
                uc.emu_stop()
            return f
        zero = lambda *_: ret(0)
        fix = dict.fromkeys(HOOKED, zero); fix.update(mmc_read=mmc_read, mmc_write=mmc_write, mmc_switch_partition=switch, find_mmc_device=lambda *_: ret(0x7FF00000),
                                                      hang=stop('HANG'), do_reset=stop('RESET'))
        for n, f in fix.items():
            if n in sym: uc.hook_add(UC_HOOK_CODE, f, begin=sym[n], end=sym[n])
        def enter(*_): self.gate = True
        g = slot[64:512]; w = g.find(WFI) if b'swyr gate' in slot[:64] else -1
        if w >= 0:
            uc.hook_add(UC_HOOK_CODE, enter, begin=GATE, end=GATE); uc.hook_add(UC_HOOK_CODE, stop('REST'), begin=GATE + w, end=GATE + w)
            for b, e in (0x70000000, GATE - 1), (GATE + 448, 0x7FFFFFFF): uc.hook_add(UC_HOOK_CODE, stop('JUMP'), begin=b, end=e)
        else: uc.hook_add(UC_HOOK_CODE, stop('JUMP'), begin=0x70000000, end=0x7FFFFFFF)
        uc.reg_write(UC_ARM_REG_CPSR, 0xD3); uc.reg_write(UC_ARM_REG_SP, 0xF801FFF0)
        entry = BASE
        if len(code) == 0x20000:                            # its first 1152 bytes were its heap and stack: begin at _start, the eight vectors
            entry = IRAM + bytes(code).find(struct.pack('<I', 0xE59FF014) * 7, BASE - IRAM) - 4
        try: uc.emu_start(entry, 0xFFFFFFFF, timeout=seconds * 1000000)
        except UcError as e: self.end = self.end or 'ERROR %s' % e
        self.end = self.end or 'TIME OVER'; self.pc = uc.reg_read(UC_ARM_REG_PC); self.lr = uc.reg_read(UC_ARM_REG_LR)
        self.mark = r[LPGR]; self.io = r
        c = lambda op: uc.reg_read(UC_ARM_REG_CP_REG, (15, 0, 0, 1, 0, 0, op, False))
        self.regs = dict(r0=reg(0), r1=reg(1), r2=reg(2), cpsr=uc.reg_read(UC_ARM_REG_CPSR) & 0x0FFFFFFF, control=c(0), aux=c(1), pc=self.pc) if self.end == 'JUMP' else None
        self.tags = bytes(uc.mem_read(0x70000100, 0x1000)) if self.end == 'JUMP' else None
        self.dog = [v for a, v in self.events if a & ~0xF == WDOG]
        self.memory = bytes(uc.mem_read(IRAM, 0x20000))
    def runs(self, kernels):
        """which of the kernels {name: uImage} lies whole at the place of the jump"""
        if self.end != 'JUMP' or self.pc != DEST: return None
        for n, d in kernels.items():
            z = struct.unpack('>I', d[12:16])[0]
            if self.uc.mem_read(DEST, z) == d[64:64 + z]: return n
        return 'NEITHER'
