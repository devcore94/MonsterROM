#!/usr/bin/env python3
"""Verify the S948B ZZKU IORap policy cleanup affects only IORap domains.

Run after the target, SELinux, and ROM mod modules have been applied:
  python3 unica/patches/selinux/tests/verify_iorap_policy.py \
      --work-dir out/target/t2s/work_dir --secilc /path/to/host/secilc \
      --sediff /path/to/host/sediff

The check compares boot-mode compiled permissions. It does not prove that the
device boots or that a vendor service works on the phone.
"""

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from verify_legacy_assertion_policy import compile_policy, inputs


MODULE = Path(__file__).resolve().parents[1]
PATCH = MODULE / "policy_patches/vendor/0007-Remove-unused-iorap-access.patch"
IORAP_DOMAINS = {"iorapd", "iorap_prefetcherd", "iorap_inode2filename"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--secilc", default="secilc")
    parser.add_argument("--sediff", default="sediff")
    args = parser.parse_args()
    work = args.work_dir.resolve()
    vendor = work / "vendor/etc/selinux"

    with tempfile.TemporaryDirectory(prefix="t2s-iorap-compare-") as temp:
        temp = Path(temp)
        previous = temp / "previous"
        previous.mkdir()
        for name in ("plat_pub_versioned.cil", "vendor_sepolicy.cil"):
            shutil.copyfile(vendor / name, previous / name)
        command = ["git", "apply", "--reverse", "--unidiff-zero", "--unsafe-paths",
                   f"--directory={previous}", str(PATCH)]
        result = subprocess.run(command, capture_output=True, text=True)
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
        changes = re.findall(r"^\s*([+*-]) allow (\S+) \S+:", result.stdout, re.MULTILINE)
        if not changes:
            raise RuntimeError("No expected IORap permission changes were reported")
        unexpected = [(action, source) for action, source in changes
                      if action == "+" or source not in IORAP_DOMAINS]
        if unexpected:
            raise RuntimeError(f"Unexpected permission changes: {unexpected[:10]}")
    sources = ", ".join(sorted({source for _, source in changes}))
    print(f"Only inactive IORap domains changed: {sources}")
    print("On-device service, storage, and boot behavior were not tested.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, IndexError) as error:
        raise SystemExit(str(error)) from error
