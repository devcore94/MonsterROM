#!/usr/bin/env python3
"""Verify the S948B ZZKU DeKnox binary patches without changing the donor.

Run with a Python environment containing pyelftools, capstone and unicorn:
    python3 unica/mods/deknox/tests/verify_native_sdk37.py

Pass --system-dir if the extracted S948B system directory is elsewhere.
Git and readelf are also required. This is a host-side check, not a boot test.
"""

import argparse
import shutil
import struct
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
        UC_ARM64_REG_X0, UC_ARM64_REG_X8, UC_ARM64_REG_X19, UC_ARM64_REG_X28, UC_ARM64_REG_X29,
        UC_ARM64_REG_X30,
    )
except ModuleNotFoundError as error:
    raise SystemExit(f"Install pyelftools, capstone and unicorn in a Python environment: {error}") from error


MODULE = Path(__file__).resolve().parents[1]
REPO = MODULE.parents[2]
SPECS = {
    "libmdf.so": (
        ("0001-Neutralize-MDF-sdk37.patch", "0002-Disable-MDF-flags-sdk37.patch"),
        {
            "mdf_get_property": -2, "mdf_get_version": -2, "mdf_init_property": -2,
            "mdf_is_supported": 0, "mdf_is_applied": 0, "mdf_is_ready": 0,
            "mdf_is_enforced": 0, "mdf_is_enabled": 0, "mdf_is_disabled": 0,
            "getCCModeFlag": -1, "setCCModeFlag": -1, "getSBFlag": -1, "setSBFlag": -1,
            "Java_com_samsung_android_security_mdf_MdfUtils_FIPS_1Openssl_1SelfTest": -1,
        },
    ),
    "libepm.so": (
        ("0001-Disable-DualDAR-policy-writes-sdk37.patch",),
        {
            "_ZN26EnterprisePartitionManager16setDualDarPolicyEii": 0,
            "_ZN26EnterprisePartitionManager19setDualDarPolicyDirEii": 0,
            "_ZN26EnterprisePartitionManager24setDualDarPolicyInternalE": 0,
            "_ZN26EnterprisePartitionManager30setDualDarPolicyDirRecursivelyEii": 0,
        },
    ),
    "libdualdar.so": (
        ("0001-Disable-DualDAR-policy-writes-sdk37.patch",
         "0002-Disable-DualDAR-native-operations-sdk37.patch"),
        {
            "_ZN11DDARManager9setPolicyE": 0,
            "_ZN11DDARManager13dump_file_keyEii": 0,
            "_ZN11DDARManager15trace_ddar_fileEiPc": -1,
            "_ZN11DDARManager16startCryptoTasksEi": 0,
            "_ZN11DDARManager16startCryptoTasksEii": 0,
            "_ZN11DDARManager17loadVendorLibraryEiRKNSt3__112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE": 0,
            "_ZN11DDARManager17updateDeviceStateEii": 0,
            "_ZN11DDARManager21skip_inner_decryptionEiPc": -1,
            "_ZN11DDARManager23getVendorLibraryVersionERKNSt3__112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEEPh": 0,
            "_ZN11DDARManager23prepareUnitTestDirectryERKNSt3__112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEEP9dd_policy": 0,
            "_ZN11DDARManager29isVendorLibraryReadyToEncryptEi": 0,
            "_ZN11DDARManager31skip_inner_and_outer_decryptionEiPc": -1,
            "_ZN11DDARManager6addKeyEiPvi": 0,
            "_ZN11DDARManager7dumpKeyEiRKNSt3__112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE": 0,
            "_ZN6Device15trace_ddar_fileEii": 0,
            "_ZN6Device17waitCryptoRequestEPiS0_": -1,
            "_ZN6Device18registerCryptoTaskEv": 0,
            "_ZN6Device21skip_decryption_innerEii": 0,
            "_ZN6Device31skip_decryption_inner_and_outerEii": 0,
            "_ZN6Device7add_keyEiPvi": 0,
            "_ZN6Device8dump_keyEii": 0,
            "_ZN6Device8setxattrEmPKcS1_t": -22,
        },
    ),
    "aidl_comm_ddar_client.so": (
        ("0001-Disable-DualDAR-client-sdk37.patch",),
        {
            "_Z11get_tlc_ctxjPPcS_S_jjilm": 1,
            "_Z14delete_tlc_ctxjPc": 1,
            "_Z18processcommand_tlcjPhjjS_jPjS_PS_S0_": 1,
        },
    ),
    "libandroid_servers.so": (
        ("0001-Disable-ZT-tracing-sdk37.patch", "0002-Disable-HDM-native-sdk37.patch",
         "0003-Disable-Knox-parameter-native-sdk37.patch",
         "0004-Disable-blockchain-native-sdk37.patch"),
        {
            "_ZN10BpfManager12startTracingEii": -1,
            "_ZN10BpfManager26startTracingNetworkDomainsEv": -1,
            "_ZN10BpfManager25startInsecurePortsLoggingEv": -1,
            "_ZN10BpfManager23startAbnormalPktLoggingEv": -1,
            "_ZN10BpfManager22startLocalNwPktLoggingEv": -1,
            "_ZN10BpfManager24startBypassVpnPktLoggingEv": -1,
            "_ZN10BpfManager25attachSocketListenerProbeEv": -1,
            "_ZN10BpfManager24startTracingSockListenerEv": -1,
            "_ZN10BpfManager20startTracingLoopbackEv": -1,
            "_ZN10BpfManager20startPortScanLoggingEv": -1,
            (0x19c078, 0, "hdm_get_id", "([B[BZ)[B"): 0,
            (0x19c078, 1, "hdm_apply_policy", "([B[B[B[B[BZ)[B"): 0,
            (0x19c078, 2, "hdm_load", "()I"): -1,
            (0x19c078, 3, "hdm_unload", "()I"): -1,
            (0x19c078, 4, "hdm_get_key", "()I"): -1,
            (0x19c078, 5, "hdm_set_key", "([B)I"): -1,
            (0x19c078, 6, "hdm_delete_keys", "()I"): -1,
            (0x19c078, 7, "hdm_get_policy", "(Z[B[B)[B"): 0,
            (0x19c078, 8, "hdm_kg_cmd", "(I)I"): -1,
            (0x19c078, 9, "hdm_generate_nonce", "(Z)[B"): 0,
            (0x19c078, 10, "hdm_get_revocation_info", "(Z)[B"): 0,
            (0x19c078, 11, "hdm_sync_revocation_info", "(Z[B)[B"): 0,
            (0x19c078, 12, "hdm_remove_revocation_info", "()I"): -1,
            (0x19cbd0, 0, "readParamData", "()[B"): 0,
            (0x19cbd0, 1, "writeParamData", "([B)Z"): 0,
            (0x19cc18, 0, "readParamData", "()[B"): 0,
            (0x19cc18, 1, "writeParamData", "([B)Z"): 0,
            (0x19c6f0, 0, "nativePutCredential", "(I[B)Z"): 0,
            (0x19c6f0, 1, "nativeGetCredential", "(I)[B"): 0,
            (0x19c6f0, 2, "nativeSspInit", "()I"): 1,
            (0x19c6f0, 3, "nativeSspExit", "()I"): 1,
        },
    ),
    "libhidl_comm_mpos_tui_client.so": (
        ("0001-Disable-MPOS-client-sdk37.patch", "0002-Disable-MPOS-transport-sdk37.patch"),
        {
            "get_mpos_ctx": 0,
            "_Z15getISehMposAidlv": "empty_shared_ptr",
            "_Z20create_mpos_comm_ctx22TLC_COMMUNICATION_TYPEPKcjS1_jjjilm": 0,
        },
    ),
    "blockchain_aidl_comm_client.so": (
        ("0001-Disable-blockchain-AIDL-sdk37.patch",),
        {"_Z21getISehBlockchainAidlv": "empty_shared_ptr"},
    ),
    "libtlc_blockchain_comm.so": (
        ("0001-Disable-blockchain-contexts-sdk37.patch",),
        {
            "_Z26create_blockchain_comm_ctx22TLC_COMMUNICATION_TYPEPKcjS1_jjjilm": 0,
            "_Z26create_blockchain_comm_ctx22TLC_COMMUNICATION_TYPEPKcjS1_jjj": 0,
            "_Z26create_blockchain_comm_ctx22TLC_COMMUNICATION_TYPEPK13tz_process_idjj": 0,
        },
    ),
    "libtlc_blockchain_keystore.so": (
        ("0001-Disable-blockchain-client-sdk37.patch",), {"_Z16get_keystore_ctxPPcS_S_jjilm": 0},
    ),
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def file_offset(elf, address):
    for segment in elf.iter_segments():
        if segment["p_type"] == "PT_LOAD" and segment["p_vaddr"] <= address < segment["p_vaddr"] + segment["p_filesz"]:
            return segment["p_offset"] + address - segment["p_vaddr"]
    raise RuntimeError(f"Address {address:#x} is outside file-backed ELF segments")


def cstring_at(elf, data, address):
    offset = file_offset(elf, address)
    return data[offset:data.index(b"\0", offset)].decode("ascii")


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
        # AArch64 returns a C++ shared_ptr through the hidden x8 output
        # pointer. The donor's unavailable paths zero exactly two pointers.
        output = 0x30000300
        guard = bytes([0xa5]) * 48
        if result == "empty_shared_ptr":
            cpu.mem_write(output - 16, guard)
            cpu.reg_write(UC_ARM64_REG_X8, output)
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
        if result == "empty_shared_ptr":
            expected = guard[:16] + bytes(16) + guard[32:]
            require(bytes(cpu.mem_read(output - 16, 48)) == expected, description + ": wrong shared_ptr or guard")
            touched = {byte for addr, size in writes for byte in range(addr, addr + size)}
            require(touched == set(range(output, output + 16)), description + ": unexpected shared_ptr writes")
        else:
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

        for locator, result in expected.items():
            if isinstance(locator, tuple):
                table, index, method, signature = locator
                table_offset = file_offset(old, table + index * 24)
                name_ptr, sig_ptr, address = struct.unpack_from("<QQQ", before, table_offset)
                require(cstring_at(old, before, name_ptr) == method and cstring_at(old, before, sig_ptr) == signature,
                        source.name + ": unexpected JNI table entry")
                require(address in old_fdes, source.name + ": missing JNI unwind entry")
                size = old_fdes[address]["address_range"]
                name = f"JNI {method}{signature} at {address:#x}"
            else:
                candidates = [sym for sym in symbols
                              if sym["st_info"]["type"] == "STT_FUNC" and sym["st_shndx"] != "SHN_UNDEF"]
                matches = [sym for sym in candidates if sym.name == locator]
                if not matches:
                    matches = [sym for sym in candidates if sym.name.startswith(locator)]
                require(len(matches) == 1, source.name + ": ambiguous symbol " + locator)
                sym = matches[0]
                address, size = sym["st_value"], sym["st_size"]
                name = sym.name
            require(size >= 12 and address % 4 == 0, name + ": invalid function size")
            require(not [s for s in symbols if s.name != name and address < s["st_value"] < address + 12],
                    name + ": symbol enters patch")
            offset = text["sh_offset"] + address - text["sh_addr"]
            require(text["sh_offset"] <= offset <= text["sh_offset"] + text["sh_size"] - 12,
                    name + ": code outside text section")
            require(after[offset:offset + 4] == bytes.fromhex("5f2403d5"), name + ": BTI entry missing")
            allowed.update(range(offset, offset + 12))
            forbidden_targets.update((address + 4, address + 8))
            code_addresses.update(range(address, address + 12))
            fde = old_fdes[address]
            require(fde["address_range"] == size, name + ": FDE range mismatch")
            start, end = fde_program_range(old, fde, before)
            allowed.update(range(start, end))
            patched_fde = new_fdes[address]
            require(all(ins.opcode == 0 for ins in patched_fde.instructions), name + ": stale unwind instructions")
            rows = patched_fde.get_decoded().table
            require(len(rows) == 1 and rows[0]["cfa"].reg == 31 and rows[0]["cfa"].offset == 0,
                    name + ": incorrect unwind frame")
            exercise_leaf(new, address, result, name)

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


def verify_callers(system, patched_root):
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
    with (patched_root / "libandroid_servers.so/libandroid_servers.so").open("rb") as stream:
        cpu = cpu_for_text(ELFFile(stream))
        cpu.mem_write(0x30000240, b"\x7f\x7f\x7f\x7f")
        cpu.reg_write(UC_ARM64_REG_X19 + 1, 0x30000200)  # x20 object
        cpu.reg_write(UC_ARM64_REG_X19 + 2, 0x30000000)  # x21 technology pointer
        cpu.reg_write(UC_ARM64_REG_X19 + 3, 1)           # x22 native return code
        cpu.emu_start(0xbcd38, 0xbcd60, count=20)
        require(cpu.mem_read(0x30000240, 4) == bytes(4), "JNI initialized a failed context")
        cpu.emu_start(0xbcedc, 0xbcf00, count=4)
        require(cpu.reg_read(UC_ARM64_REG_PC) == 0xbcf00, "JNI did not select cleanup")

    # The context factories' callers store the result and branch to their
    # original cleanup paths when the returned pointer is null.
    for binary, start, end, object_reg in (
        ("libhidl_comm_mpos_tui_client.so", 0xb994, 0xbb30, UC_ARM64_REG_X19 + 2),
        ("libtlc_blockchain_keystore.so", 0x45f0, 0x4748, UC_ARM64_REG_X19 + 4),
    ):
        with (patched_root / binary / binary).open("rb") as stream:
            cpu = cpu_for_text(ELFFile(stream))
            cpu.mem_write(0x30000400, bytes([0xa5]) * 8)
            cpu.reg_write(object_reg, 0x30000400)
            cpu.reg_write(UC_ARM64_REG_X0, 0)
            cpu.emu_start(start, end, count=3)
            require(cpu.reg_read(UC_ARM64_REG_PC) == end
                    and cpu.mem_read(0x30000400, 8) == bytes(8),
                    binary + ": factory failure branch did not select cleanup")

    # The MPOS and blockchain constructors must reject a null context and
    # their existing cleanup functions must accept it without memory writes.
    for binary, address in (("libhidl_comm_mpos_tui_client.so", 0xbbd4),
                            ("libtlc_blockchain_keystore.so", 0x47a8)):
        with (patched_root / binary / binary).open("rb") as stream:
            cpu = cpu_for_text(ELFFile(stream))
            writes = []
            cpu.hook_add(UC_HOOK_MEM_WRITE, lambda uc, access, addr, size, value, user: writes.append((addr, size)))
            cpu.reg_write(UC_ARM64_REG_X0, 0)
            cpu.reg_write(UC_ARM64_REG_X30, 0x30000000)
            cpu.emu_start(address, 0x30000000, count=8)
            require(cpu.reg_read(UC_ARM64_REG_PC) == 0x30000000 and not writes,
                    binary + ": null context cleanup failed")
    with (patched_root / "libandroid_servers.so/libandroid_servers.so").open("rb") as stream:
        for start, end, object_reg in ((0xad320, 0xad344, UC_ARM64_REG_X19 + 1),
                                       (0xbabf4, 0xbabfc, UC_ARM64_REG_X19 + 5)):
            cpu = cpu_for_text(ELFFile(stream))
            cpu.reg_write(object_reg, 0x30000200)
            cpu.emu_start(start, end, count=4)
            require(cpu.reg_read(UC_ARM64_REG_PC) == end, "JNI accepted a null trusted-app context")
    print("S948B storage and Knox JNI failure paths passed")


def verify_dualdar_read_and_cleanup_paths(system, patched_root):
    # These methods are kept for storage state queries and safe cleanup of
    # already-existing keys and policies. Their original code must not change.
    keep = (
        "_ZN11DDARManager8clearKeyEi", "_ZN11DDARManager14clearAllSecretEi",
        "_ZN11DDARManager15stopCryptoTasksEi", "_ZN11DDARManager19unloadVendorLibraryEi",
        "_ZN11DDARManager18getDriverLockStateEv", "_ZN11DDARManager21updateDriverLockStateEb",
        "_ZN11DDARManager11getInstanceEv", "_ZN11DDARManager9getPolicyE",
        "_ZN6Device9evict_keyEi", "_ZN6Device20unregisterCryptoTaskEv",
        "_ZN11DDARManager25restore_decryption_policyEiPc", "_ZN6Device25restore_decryption_policyEii",
    )
    original = system / "lib64/libdualdar.so"
    patched = patched_root / "libdualdar.so/libdualdar.so"
    before, after = original.read_bytes(), patched.read_bytes()
    with original.open("rb") as stream:
        elf = ELFFile(stream)
        symbols = list(elf.get_section_by_name(".dynsym").iter_symbols())
        for name in keep:
            found = [sym for sym in symbols if sym.name.startswith(name)
                     and sym["st_info"]["type"] == "STT_FUNC" and sym["st_shndx"] != "SHN_UNDEF"]
            require(len(found) == 1, "Missing or ambiguous cleanup method " + name)
            sym = found[0]
            offset = file_offset(elf, sym["st_value"])
            require(before[offset:offset + sym["st_size"]] == after[offset:offset + sym["st_size"]],
                    name + ": storage cleanup or state code changed")

    # The donor crypto thread must stop when task registration fails or the
    # request wait returns -1, rather than processing uninitialized outputs.
    with patched.open("rb") as stream:
        elf = ELFFile(stream)
        for start, end, result, count in ((0x81f8, 0x8e3c, 0, 2), (0x8278, 0x8ea4, -1, 1)):
            cpu = cpu_for_text(elf)
            cpu.reg_write(UC_ARM64_REG_X0, result & 0xffffffff)
            cpu.emu_start(start, end, count=count)
            require(cpu.reg_read(UC_ARM64_REG_PC) == end, "DualDAR thread ignored native failure")
    print(f"DualDAR: {len(keep)} storage and cleanup paths unchanged; thread failure branches passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--system-dir", type=Path, default=REPO / "out/fw/SM-S948B_EUX/system/system")
    system = parser.parse_args().system_dir.resolve()
    with tempfile.TemporaryDirectory(prefix="deknox-native-") as temp:
        root = Path(temp)
        for name, (patch_names, expected) in SPECS.items():
            source = system / "lib64" / name
            dest = root / name
            dest.mkdir()
            patched = dest / name
            shutil.copyfile(source, patched)
            for index, patch_name in enumerate(patch_names):
                patch_file = MODULE / "blobs" / name / patch_name
                # Each delta must reject a different preimage without writing it.
                bad_dir = root / f"bad-{name}-{index}"
                bad_dir.mkdir()
                bad_path = bad_dir / name
                bad = bytearray(patched.read_bytes())
                bad[100] ^= 1
                bad_path.write_bytes(bad)
                result = subprocess.run(["git", "apply", "--unsafe-paths", f"--directory={bad_dir}", str(patch_file)],
                                        cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                require(result.returncode != 0 and bad_path.read_bytes() == bad,
                        patch_name + ": accepted a different preimage")
                subprocess.run(["git", "apply", "--unsafe-paths", f"--directory={dest}", str(patch_file)],
                               cwd=REPO, check=True)
            verify_library(source, patched, expected)
        verify_callers(system, root)
        verify_dualdar_read_and_cleanup_paths(system, root)
    print("All SDK 37 native DeKnox checks passed; a device boot test is still required.")


if __name__ == "__main__":
    main()
