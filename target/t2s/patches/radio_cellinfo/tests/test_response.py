"""Run the G996B AArch64 handler from two ELF files. Requires Python Unicorn 2."""
import hashlib
import itertools
from pathlib import Path
import struct
import sys

from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn.arm64_const import (
    UC_ARM64_REG_LR, UC_ARM64_REG_SP, UC_ARM64_REG_TPIDR_EL0,
    UC_ARM64_REG_PC, UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2,
    UC_ARM64_REG_X3, UC_ARM64_REG_X4, UC_ARM64_REG_X5, UC_ARM64_REG_X6,
)

BASE, HEAP, STACK = 0x100000, 0x200000, 0x300000
RADIO, LISTENER, VTABLE = HEAP, HEAP + 0x1000, HEAP + 0x2000
DATA, VECTOR, TLS = HEAP + 0x3000, HEAP + 0x5000, HEAP + 0x6000
CALLBACK, END = HEAP + 0x7000, HEAP + 0x8000
X0, X1, X2 = UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2
X3, X4, X5, X6 = UC_ARM64_REG_X3, UC_ARM64_REG_X4, UC_ARM64_REG_X5, UC_ARM64_REG_X6


def exercise(blob, size, ptr, error, hidl15):
    vm = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    vm.mem_map(BASE, 0x100000)
    vm.mem_write(BASE, blob)
    vm.mem_map(HEAP, 0x10000)
    vm.mem_map(STACK, 0x10000)
    read = vm.reg_read

    def write64(addr, value):
        vm.mem_write(addr, struct.pack('<Q', value))

    write64(RADIO + 136, LISTENER if hidl15 else 0)
    write64(LISTENER, VTABLE)
    write64(VTABLE + 1488, CALLBACK)
    write64(TLS + 40, 0x12345678)
    for reg, value in [(X0, RADIO), (X1, 1), (X2, 0), (X3, 73), (X4, error),
                       (X5, ptr), (X6, size), (UC_ARM64_REG_LR, END),
                       (UC_ARM64_REG_SP, STACK + 0xf000), (UC_ARM64_REG_TPIDR_EL0, TLS)]:
        vm.reg_write(reg, value)
    events = []
    # Only the external library calls, vector allocator and listener are mocked.
    def hook(uc, pc, length, user):
        if pc == CALLBACK:
            response = struct.unpack('<III', uc.mem_read(read(X1), 12))
            vec, count, _ = struct.unpack('<QII', uc.mem_read(read(X2), 16))
            assert read(X0) == LISTENER and vec == (VECTOR if count else 0)
            events.append(('callback', *response, count))
        elif pc - BASE == 0x9b6b0:  # populateResponseInfo
            uc.mem_write(read(X0), struct.pack('<III', read(X2), read(X1), read(X3)))
        elif pc - BASE == 0x84bd8:  # resize the HIDL vector
            uc.mem_write(read(X0), struct.pack('<QII', VECTOR, read(X1), 0))
        elif pc - BASE == 0x9cb40:  # convert one record
            events.append(('record', read(X1) - VECTOR, read(X2) - DATA))
        elif pc - BASE == 0x9ac70:  # Android invalid-response log
            events.append(('invalid',))
        elif pc - BASE == 0x9c540:  # no V1.5 listener, forward to V1.4
            events.append(('fallback', read(X3), read(X4), read(X5), read(X6)))
        elif pc - BASE == 0x82f1c:  # original overflow rejection, before allocation
            events.append(('overflow',))
            uc.emu_stop()
            return
        elif pc - BASE not in (0x9b7f0, 0x9b110):
            return
        uc.reg_write(UC_ARM64_REG_PC, read(UC_ARM64_REG_LR))
    vm.hook_add(UC_HOOK_CODE, hook)
    vm.emu_start(BASE + 0x82d34, END, count=2000)
    assert events == [('overflow',)] or read(UC_ARM64_REG_PC) == END
    return events


stock, patched = [Path(p).read_bytes() for p in sys.argv[1:]]
assert hashlib.sha256(stock).hexdigest() == '65b887b7f0997985dee1a99898d05d0de9255fb6b1cbd5a0d3f9cb19b2fbd176'
assert len(stock) == len(patched) and stock[:0x82d8c] == patched[:0x82d8c]
assert stock[0x82d94:] == patched[0x82d94:]
cases = 0
for size, ptr, error, hidl15 in itertools.product(
        (0, 1, 1127, 1128, 1129, 2256, 1128 * (1 << 32)),
        (0, DATA), (0, 1, 6, 66), (False, True)):
    before = exercise(stock, size, ptr, error, hidl15)
    after = exercise(patched, size, ptr, error, hidl15)
    if not hidl15:
        assert before == after == [('fallback', 73, error, ptr, size)]
    elif size == 0:
        assert before == [('invalid',), ('callback', 0, 73, error or 66, 0)]
        assert after == [('callback', 0, 73, error, 0)]
    elif not ptr or size % 1128:
        assert before == after == [('invalid',), ('callback', 0, 73, error or 66, 0)]
    elif size > 1 << 32:
        assert before == after == [('overflow',)]
    else:
        n = size // 1128
        assert before == after == ([('record', 216*i, 1128*i) for i in range(n)]
                                   + [('callback', 0, 73, error, n)])
    cases += 1
print(f'{cases} stock/patched AArch64 response comparisons passed')
