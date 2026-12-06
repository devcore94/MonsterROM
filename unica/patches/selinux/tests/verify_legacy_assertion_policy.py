#!/usr/bin/env python3
"""Check that the API30 assertion patch does not change boot permissions.

Run after the target, SELinux, and ROM mod modules have been applied:
  python3 unica/patches/selinux/tests/verify_legacy_assertion_policy.py \
      --work-dir out/target/t2s/work_dir --secilc /path/to/host/secilc

The host compiler runs in Android init's boot mode. This is a policy comparison,
not an on-device storage or boot test.
"""

import argparse
import hashlib
import shutil
import subprocess
import tempfile
from pathlib import Path


MODULE = Path(__file__).resolve().parents[1]
PATCH = MODULE / "policy_patches/vendor/0005-Align-legacy-type-assertions.patch"


def inputs(work, versioned, vendor_policy=None):
    system = work / "system/system/etc/selinux"
    ext = work / "system_ext/etc/selinux"
    if not ext.is_dir():
        ext = work / "system/system/system_ext/etc/selinux"
    product = work / "product/etc/selinux"
    vendor = work / "vendor/etc/selinux"
    odm = work / "odm/etc/selinux"
    version = (vendor / "plat_sepolicy_vers.txt").read_text().splitlines()[0].strip()
    if version != "30.0":
        raise RuntimeError(f"Expected t2s vendor policy version 30.0, got {version!r}")
    paths = [
        system / "plat_sepolicy.cil",
        system / "mapping/30.0.cil",
        system / "mapping/30.0.compat.cil",
        ext / "system_ext_sepolicy.cil",
        ext / "mapping/30.0.cil",
        ext / "mapping/30.0.compat.cil",
    ]
    for path in (product / "product_sepolicy.cil", product / "mapping/30.0.cil"):
        if path.is_file():
            paths.append(path)
    paths.extend((versioned, vendor_policy or vendor / "vendor_sepolicy.cil"))
    if (odm / "odm_sepolicy.cil").is_file():
        paths.append(odm / "odm_sepolicy.cil")
    genfs = vendor / "genfs_labels_version.txt"
    version_text = genfs.read_text().strip() if genfs.is_file() else ""
    genfs_version = int(version_text) if version_text.isdigit() else 202404
    genfs_policy = system / f"plat_sepolicy_genfs_{genfs_version}.cil"
    if genfs_policy.is_file():
        paths.append(genfs_policy)
    for path in paths:
        if not path.is_file():
            raise RuntimeError(f"Missing policy input: {path}")
    return paths


def compile_policy(secilc, paths, output):
    command = [secilc, "-m", "-M", "true", "-G", "-N", "-c", "30"]
    command.extend(str(path) for path in paths)
    command.extend(("-o", str(output), "-f", "/dev/null"))
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Boot-mode policy compilation failed:\n{result.stderr}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--secilc", default="secilc")
    parser.add_argument("--patch", type=Path, default=PATCH,
                        help="Applied assertion patch to reverse and compare")
    args = parser.parse_args()
    work = args.work_dir.resolve()
    current = work / "vendor/etc/selinux/plat_pub_versioned.cil"

    with tempfile.TemporaryDirectory(prefix="t2s-assertion-compare-") as temp:
        temp = Path(temp)
        previous = temp / "plat_pub_versioned.cil"
        shutil.copyfile(current, previous)
        command = ["git", "apply", "--reverse", "--unidiff-zero", "--unsafe-paths",
                   f"--directory={temp}", str(args.patch.resolve())]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(f"Cannot reconstruct pre-patch policy:\n{result.stderr}")
        before, after = temp / "before.policy", temp / "after.policy"
        compile_policy(args.secilc, inputs(work, previous), before)
        compile_policy(args.secilc, inputs(work, current), after)
        before_hash = hashlib.sha256(before.read_bytes()).hexdigest()
        after_hash = hashlib.sha256(after.read_bytes()).hexdigest()
        if before_hash != after_hash:
            raise RuntimeError(f"Compiled boot policy changed: {before_hash} != {after_hash}")
    print(f"Compiled boot policy unchanged by legacy assertion patch: {after_hash}")
    print("Strict neverallow enforcement and on-device behavior were not tested.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, IndexError) as error:
        raise SystemExit(str(error)) from error
