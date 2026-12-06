#!/usr/bin/env python3
"""Verify the pinned t2s policy drops only an unreachable healthd binder call.

Run after the target, SELinux, and ROM mod modules have been applied:
  python3 unica/patches/selinux/tests/verify_vold_healthd_policy.py \
      --work-dir out/target/t2s/work_dir --secilc /path/to/host/secilc \
      --sediff /path/to/host/sediff --sesearch /path/to/host/sesearch

This checks compiled policy only. It is not an on-device storage or boot test.
"""

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from verify_legacy_assertion_policy import apply_patch, compile_policy, inputs


MODULE = Path(__file__).resolve().parents[1]
PATCH = MODULE / "policy_patches/vendor/0017-Remove-unreachable-vold-healthd-call.patch"


def search(tool, policy, *args):
    result = subprocess.run([tool, *args, str(policy)], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Policy query failed:\n{result.stderr}")
    return result.stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--secilc", default="secilc")
    parser.add_argument("--sediff", default="sediff")
    parser.add_argument("--sesearch", default="sesearch")
    args = parser.parse_args()
    work = args.work_dir.resolve()
    vendor = work / "vendor/etc/selinux"

    with tempfile.TemporaryDirectory(prefix="t2s-healthd-compare-") as temp:
        temp = Path(temp)
        previous = temp / "previous"
        previous.mkdir()
        for name in ("plat_pub_versioned.cil", "vendor_sepolicy.cil"):
            shutil.copyfile(vendor / name, previous / name)
        result = apply_patch(PATCH, previous, reverse=True)
        if result.returncode:
            raise RuntimeError(f"Cannot reconstruct pre-patch policy:\n{result.stderr}")
        before, after = temp / "before.policy", temp / "after.policy"
        compile_policy(args.secilc, inputs(work, previous / "plat_pub_versioned.cil",
                                           previous / "vendor_sepolicy.cil"), before)
        compile_policy(args.secilc, inputs(work, vendor / "plat_pub_versioned.cil",
                                           vendor / "vendor_sepolicy.cil"), after)
        result = subprocess.run([args.sediff, "--allow", str(before), str(after)],
                                capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(f"Policy permission comparison failed:\n{result.stderr}")
        changes = re.findall(r"^\s*([+*-]) allow (\S+) (\S+):(\S+) (.*);$",
                             result.stdout, re.MULTILINE)
        if len(changes) != 1 or changes[0][:4] != ("*", "vold", "healthd", "binder"):
            raise RuntimeError(f"Unexpected permission changes:\n{result.stdout}")
        permissions = changes[0][4].strip().removeprefix("{").removesuffix("}").split()
        if set(permissions) != {"transfer", "-call"}:
            raise RuntimeError(f"Unexpected vold-to-healthd permissions:\n{result.stdout}")
        for query in (
            ("-T", "-D", "healthd", "-c", "process"),
            ("-A", "-t", "healthd", "-c", "process", "-p", "transition"),
            ("-A", "-t", "healthd", "-c", "process", "-p", "dyntransition"),
        ):
            if search(args.sesearch, after, *query):
                raise RuntimeError("The healthd domain has a process transition")
        if not search(args.sesearch, after, "-A", "-s", "vold", "-t", "healthd",
                      "-c", "binder", "-p", "transfer"):
            raise RuntimeError("The vold-to-healthd binder transfer permission is missing")
    print("Only vold-to-unreachable-healthd binder call changed; transfer remains.")
    print("On-device storage and boot behavior were not tested.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, IndexError) as error:
        raise SystemExit(str(error)) from error
