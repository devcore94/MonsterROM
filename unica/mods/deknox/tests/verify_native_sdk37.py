#!/usr/bin/env python3
"""Verify the S948B ZZKU DeKnox binary patches without changing the donor.

Run with a Python environment containing pyelftools, capstone and unicorn:
    python3 unica/mods/deknox/tests/verify_native_sdk37.py

Pass --system-dir if the extracted S948B system directory is elsewhere.
Git and readelf are also required. This is a host-side check, not a boot test.
"""

import argparse
import shutil
import subprocess
import tempfile
from pathlib import Path

try:
    from capstone import CS_ARCH_ARM64, CS_MODE_ARM, CS_OP_IMM, Cs
    from elftools.dwarf.callframe import FDE
    from elftools.elf.elffile import ELFFile
    from elftools.elf.relocation import RelocationSection
    from unicorn import UC_ARCH_ARM64, UC_HOOK_MEM_WRITE, UC_MODE_ARM, Uc
    from unicorn.arm64_const import (
        UC_ARM64_REG_PC, UC_ARM64_REG_Q8, UC_ARM64_REG_Q15, UC_ARM64_REG_SP,
        UC_ARM64_REG_X0, UC_ARM64_REG_X19, UC_ARM64_REG_X28, UC_ARM64_REG_X29,
        UC_ARM64_REG_X30,
    )
except ModuleNotFoundError as error:
    raise SystemExit(f"Install pyelftools, capstone and unicorn in a Python environment: {error}") from error


MODULE = Path(__file__).resolve().parents[1]
REPO = MODULE.parents[2]
SPECS = {
    "libmdf.so": (
        "0001-Neutralize-MDF-sdk37.patch",
        {
            "mdf_get_property": -2, "mdf_get_version": -2, "mdf_init_property": -2,
            "mdf_is_supported": 0, "mdf_is_applied": 0, "mdf_is_ready": 0,
            "mdf_is_enforced": 0, "mdf_is_enabled": 0, "mdf_is_disabled": 0,
        },
    ),
    "libepm.so": (
        "0001-Disable-DualDAR-policy-writes-sdk37.patch",
        {
            "_ZN26EnterprisePartitionManager16setDualDarPolicyEii": 0,
            "_ZN26EnterprisePartitionManager19setDualDarPolicyDirEii": 0,
            "_ZN26EnterprisePartitionManager24setDualDarPolicyInternalE": 0,
            "_ZN26EnterprisePartitionManager30setDualDarPolicyDirRecursivelyEii": 0,
        },
    ),
    "libdualdar.so": (
        "0001-Disable-DualDAR-policy-writes-sdk37.patch",
        {"_ZN11DDARManager9setPolicyE": 0},
    ),
    "aidl_comm_ddar_client.so": (
        "0001-Disable-DualDAR-client-sdk37.patch",
        {
            "_Z11get_tlc_ctxjPPcS_S_jjilm": 1,
            "_Z14delete_tlc_ctxjPc": 1,
            "_Z18processcommand_tlcjPhjjS_jPjS_PS_S0_": 1,
        },
    ),
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def cpu_for_text(elf):
    text = elf.get_section_by_name(".text")
    start = text["sh_addr"] & ~0xfff
    end = (text["sh_addr"] + text["sh_size"] + 0xfff) & ~0xfff
    cpu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    cpu.mem_map(start, end - start)
    cpu.mem_write(text["sh_addr"], text.data())
    cpu.mem_map(0x30000000, 0x20000)
    cpu.reg_write(UC_ARM64_REG_SP, 0x30010000)
    return cpu


def fde_program_range(elf, fde, original):
    """Return the file range for an FDE's CFI program, excluding augmentation."""
    eh = elf.get_section_by_name(".eh_frame")
    require(fde.cie.augmentation_dict["FDE_encoding"] == 0x1b, "Unexpected FDE encoding")
    start = eh["sh_offset"] + fde.offset
    position = start + 16  # 32-bit length, CIE pointer, relative PC and range
    length = 0
    shift = 0
    while True:
        value = original[position]
        position += 1
        length |= (value & 0x7f) << shift
        if not value & 0x80:
            break
        shift += 7
    require(original[position:position + length] == fde.augmentation_bytes, "Unexpected FDE augmentation")
    position += length
    end = start + 4 + fde["length"]
    require(position < end, "Empty FDE program")
    return position, end


def exercise_leaf(elf, address, result, description):
    for seed in (0, 1, 0x7fffffff, 0xffffffffffffffff):
        cpu = cpu_for_text(elf)
        writes = []
        cpu.hook_add(UC_HOOK_MEM_WRITE, lambda uc, access, addr, size, value, user: writes.append((addr, size)))
        saved = {}
        for reg in [*range(UC_ARM64_REG_X19, UC_ARM64_REG_X28 + 1), UC_ARM64_REG_X29]:
            saved[reg] = (0x1234567800000000 + reg + seed) & 0xffffffffffffffff
            cpu.reg_write(reg, saved[reg])
        for reg in range(UC_ARM64_REG_Q8, UC_ARM64_REG_Q15 + 1):
            saved[reg] = (0x123456789abcdef0 << 64) | ((reg + seed) & 0xffffffffffffffff)
            cpu.reg_write(reg, saved[reg])
        cpu.reg_write(UC_ARM64_REG_X0, seed)
        cpu.reg_write(UC_ARM64_REG_X30, 0x30000000)
        cpu.emu_start(address, 0x30000000, count=8)
        require(cpu.reg_read(UC_ARM64_REG_PC) == 0x30000000, description + ": no return")
        require(cpu.reg_read(UC_ARM64_REG_SP) == 0x30010000, description + ": SP changed")
        require(cpu.reg_read(UC_ARM64_REG_X30) == 0x30000000, description + ": LR changed")
        require(cpu.reg_read(UC_ARM64_REG_X0) == (result & 0xffffffff), description + ": wrong result")
        require(not writes, description + ": unexpected memory write")
        require(all(cpu.reg_read(reg) == value for reg, value in saved.items()), description + ": callee-saved register changed")


def verify_library(source, patched, expected):
    before, after = source.read_bytes(), patched.read_bytes()
    require(len(before) == len(after), source.name + ": file size changed")
    args = ["readelf", "-W", "-h", "-l", "-S", "-d", "--dyn-syms", "--relocs", "--version-info", "-n"]
    old_meta = subprocess.run([*args, str(source)], check=True, stdout=subprocess.PIPE).stdout
    new_meta = subprocess.run([*args, str(patched)], check=True, stdout=subprocess.PIPE).stdout
    require(old_meta == new_meta, source.name + ": ELF interface or metadata changed")

    with source.open("rb") as old_stream, patched.open("rb") as new_stream:
        old, new = ELFFile(old_stream), ELFFile(new_stream)
        require(old["e_machine"] == "EM_AARCH64", source.name + ": expected ARM64")
        text = old.get_section_by_name(".text")
        symbols = list(old.get_section_by_name(".dynsym").iter_symbols())
        old_fdes = {fde["initial_location"]: fde for fde in old.get_dwarf_info().EH_CFI_entries() if isinstance(fde, FDE)}
        new_fdes = {fde["initial_location"]: fde for fde in new.get_dwarf_info().EH_CFI_entries() if isinstance(fde, FDE)}
        allowed = set()
        forbidden_targets = set()
        code_addresses = set()

        for prefix, result in expected.items():
            matches = [sym for sym in symbols if sym.name.startswith(prefix)
                       and sym["st_info"]["type"] == "STT_FUNC" and sym["st_shndx"] != "SHN_UNDEF"]
            require(len(matches) == 1, source.name + ": ambiguous symbol " + prefix)
            sym = matches[0]
            address, size = sym["st_value"], sym["st_size"]
            require(size >= 12 and address % 4 == 0, sym.name + ": invalid function size")
            require(not [s for s in symbols if s.name != sym.name and address < s["st_value"] < address + 12],
                    sym.name + ": symbol enters patch")
            offset = text["sh_offset"] + address - text["sh_addr"]
            require(text["sh_offset"] <= offset <= text["sh_offset"] + text["sh_size"] - 12,
                    sym.name + ": code outside text section")
            require(after[offset:offset + 4] == bytes.fromhex("5f2403d5"), sym.name + ": BTI entry missing")
            allowed.update(range(offset, offset + 12))
            forbidden_targets.update((address + 4, address + 8))
            code_addresses.update(range(address, address + 12))
            fde = old_fdes[address]
            require(fde["address_range"] == size, sym.name + ": FDE range mismatch")
            start, end = fde_program_range(old, fde, before)
            allowed.update(range(start, end))
            patched_fde = new_fdes[address]
            require(all(ins.opcode == 0 for ins in patched_fde.instructions), sym.name + ": stale unwind instructions")
            rows = patched_fde.get_decoded().table
            require(len(rows) == 1 and rows[0]["cfa"].reg == 31 and rows[0]["cfa"].offset == 0,
                    sym.name + ": incorrect unwind frame")
            exercise_leaf(new, address, result, sym.name)

        changed = {i for i, (a, b) in enumerate(zip(before, after)) if a != b}
        require(changed and changed <= allowed, source.name + ": changes outside the specified functions and FDEs")
        decoder = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
        decoder.detail = True
        for ins in decoder.disasm(text.data(), text["sh_addr"]):
            if ins.mnemonic in ("b", "bl", "cbz", "cbnz", "tbz", "tbnz") or ins.mnemonic.startswith("b."):
                require(not any(op.type == CS_OP_IMM and op.imm in forbidden_targets for op in ins.operands),
                        source.name + f": branch at {ins.address:#x} enters a patched function")
        for section in old.iter_sections():
            if isinstance(section, RelocationSection):
                for reloc in section.iter_relocations():
                    require(reloc["r_offset"] not in code_addresses, source.name + ": relocation enters a patched function")
    print(f"{source.name}: {len(expected)} functions, ELF and unwind checks passed")


def verify_callers(system):
    # Exact S948B branches after the EPM policy calls: false must clear the
    # Binder result, rather than reporting that an encryption policy was set.
    for binary, start, end, output_reg in (
        ("installd", 0x4020c, 0x40274, UC_ARM64_REG_X19 + 1),
        ("installd", 0x40340, 0x403a8, UC_ARM64_REG_X19 + 1),
        ("vold", 0xaba7c, 0xabad4, UC_ARM64_REG_X19 + 2),
    ):
        with (system / "bin" / binary).open("rb") as stream:
            cpu = cpu_for_text(ELFFile(stream))
            cpu.mem_write(0x30000100, b"\x7f")
            cpu.reg_write(output_reg, 0x30000100)
            cpu.reg_write(UC_ARM64_REG_X0, 0)
            cpu.emu_start(start, end, count=30)
            require(cpu.reg_read(UC_ARM64_REG_PC) == end and cpu.mem_read(0x30000100, 1) == b"\0",
                    binary + ": policy failure branch did not clear the result")

    # The JNI constructor sets its initialized flag only when get_tlc_ctx
    # returns zero. Error 1 must take the existing cleanup path instead.
    with (system / "lib64/libandroid_servers.so").open("rb") as stream:
        cpu = cpu_for_text(ELFFile(stream))
        cpu.mem_write(0x30000240, b"\x7f\x7f\x7f\x7f")
        cpu.reg_write(UC_ARM64_REG_X19 + 1, 0x30000200)  # x20 object
        cpu.reg_write(UC_ARM64_REG_X19 + 2, 0x30000000)  # x21 technology pointer
        cpu.reg_write(UC_ARM64_REG_X19 + 3, 1)           # x22 native return code
        cpu.emu_start(0xbcd38, 0xbcd60, count=20)
        require(cpu.mem_read(0x30000240, 4) == bytes(4), "JNI initialized a failed context")
        cpu.emu_start(0xbcedc, 0xbcf00, count=4)
        require(cpu.reg_read(UC_ARM64_REG_PC) == 0xbcf00, "JNI did not select cleanup")
    print("S948B installd, vold and DualDAR JNI failure paths passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--system-dir", type=Path, default=REPO / "out/fw/SM-S948B_EUX/system/system")
    system = parser.parse_args().system_dir.resolve()
    with tempfile.TemporaryDirectory(prefix="deknox-native-") as temp:
        root = Path(temp)
        for name, (patch_name, expected) in SPECS.items():
            source = system / "lib64" / name
            patch_file = MODULE / "blobs" / name / patch_name
            dest = root / name
            dest.mkdir()
            patched = dest / name
            shutil.copyfile(source, patched)
            subprocess.run(["git", "apply", "--unsafe-paths", f"--directory={dest}", str(patch_file)],
                           cwd=REPO, check=True)
            verify_library(source, patched, expected)

            # A different firmware must be rejected without modifying it.
            bad = bytearray(source.read_bytes())
            bad[100] ^= 1
            patched.write_bytes(bad)
            result = subprocess.run(["git", "apply", "--unsafe-paths", f"--directory={dest}", str(patch_file)],
                                    cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            require(result.returncode != 0 and patched.read_bytes() == bad, name + ": accepted a different preimage")
        verify_callers(system)
    print("All SDK 37 native DeKnox checks passed; a device boot test is still required.")


if __name__ == "__main__":
    main()
