#!/usr/bin/env python3
"""Check a prepared t2s work directory's Android 17 split SELinux policy.

Example:
  python3 unica/patches/selinux/tests/verify_t2s_sdk37.py \
      --work-dir out/target/t2s/work_dir --secilc /path/to/host/secilc

Run after the target, ROM patch and ROM mod modules have been applied. This
uses Android init's boot-time secilc options, including -N; pass
--strict-neverallows separately to audit neverallow rules. It is not a boot
or SELinux denial test and does not change the prepared work directory.
"""

import argparse
import collections
import subprocess
import tempfile
from pathlib import Path


def required(path):
    if not path.is_file():
        raise RuntimeError(f"Missing policy input: {path}")
    return path


def optional(inputs, path):
    if path.is_file():
        inputs.append(path)


def context_entries(path, kind):
    if not path.is_file():
        return
    for number, line in enumerate(path.read_text().splitlines(), 1):
        line = line.partition("#")[0].strip()
        if not line:
            continue
        fields = line.split()
        if len(fields) < 2:
            raise RuntimeError(f"Malformed context at {path}:{number}")
        if kind == "file":
            mode = fields[1] if fields[1].startswith("-") else ""
            if mode and len(fields) < 3:
                raise RuntimeError(f"Malformed file context at {path}:{number}")
            context = fields[2] if mode else fields[1]
        else:
            mode = fields[2] if len(fields) > 2 and fields[2] in ("exact", "prefix") else "prefix"
            context = " ".join(fields[1:])
        yield (fields[0], mode), context, number


def check_contexts(system, system_ext, product, vendor, odm):
    dirs = (system, system_ext, product, vendor, odm)
    for kind in ("file", "property"):
        seen = collections.defaultdict(list)
        for directory in dirs:
            for path in sorted(directory.glob(f"*{kind}_contexts")):
                for key, context, number in context_entries(path, kind):
                    seen[key].append((context, path, number))
        conflicts = {key: values for key, values in seen.items()
                     if len({value[0] for value in values}) > 1}
        if conflicts:
            details = []
            for key, values in list(conflicts.items())[:10]:
                details.append(f"{key}: " + ", ".join(f"{p}:{n} {ctx}" for ctx, p, n in values))
            raise RuntimeError(f"Conflicting {kind} contexts:\n" + "\n".join(details))
        print(f"{kind.capitalize()} contexts: no exact-pattern conflicts")

    vendor_radio = [
        context for (key, _), context, _ in context_entries(
            required(vendor / "vendor_file_contexts"), "file")
        if key == "/data/misc/radio(/.*)?"
    ]
    if vendor_radio != ["u:object_r:radio_data_file:s0"]:
        raise RuntimeError("The t2s vendor radio data label is missing or ambiguous")


def check_seapp_contexts(system, system_ext, product, vendor, odm):
    # Android rejects duplicate input selectors within the platform group or
    # within the vendor group, even when their output domains differ.
    selectors = (
        "issystemserver", "isephemeralapp", "isisolatedcomputeapp",
        "issdksandboxaudit", "issdksandboxnext", "user", "seinfo", "name",
        "isprivapp", "mintargetsdkversion", "fromrunas",
    )
    boolean = {"issystemserver", "isephemeralapp", "isisolatedcomputeapp",
               "issdksandboxaudit", "issdksandboxnext", "isprivapp", "fromrunas"}
    defaults = {"issystemserver": "false", "isisolatedcomputeapp": "false",
                "issdksandboxaudit": "false", "issdksandboxnext": "false",
                "mintargetsdkversion": "0", "fromrunas": "false"}
    seen = {}
    groups = (("platform", system), ("platform", system_ext), ("platform", product),
              ("vendor", vendor), ("vendor", odm))
    count = 0
    for group, directory in groups:
        for path in sorted(directory.glob("*seapp_contexts")):
            for number, line in enumerate(path.read_text().splitlines(), 1):
                line = line.partition("#")[0].strip()
                if not line or line.startswith("neverallow"):
                    continue
                fields = {}
                for item in line.split():
                    if "=" not in item:
                        raise RuntimeError(f"Malformed seapp context at {path}:{number}")
                    key, value = item.split("=", 1)
                    fields[key.lower()] = value
                values = []
                for key in selectors:
                    value = fields.get(key, defaults.get(key))
                    if value is not None and key in boolean:
                        value = value.lower()
                    if key == "mintargetsdkversion":
                        value = str(int(value))
                    values.append(value)
                selector = (group, *values)
                if selector in seen:
                    raise RuntimeError(f"Duplicate seapp selectors: {seen[selector]} and {path}:{number}")
                seen[selector] = f"{path}:{number}"
                count += 1
    print(f"Seapp contexts: {count} selectors checked")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--secilc", default="secilc", help="Host secilc executable")
    parser.add_argument("--strict-neverallows", action="store_true",
                        help="Also enforce neverallow rules; Android init does not use this mode")
    parser.add_argument("--diagnostics", type=Path,
                        help="Write full secilc stderr to this file")
    args = parser.parse_args()
    work = args.work_dir.resolve()
    system = work / "system/system/etc/selinux"
    system_ext = work / "system_ext/etc/selinux"
    if not system_ext.is_dir():
        system_ext = work / "system/system/system_ext/etc/selinux"
    product = work / "product/etc/selinux"
    vendor = work / "vendor/etc/selinux"
    odm = work / "odm/etc/selinux"

    versions = required(vendor / "plat_sepolicy_vers.txt").read_text().strip().splitlines()
    if not versions:
        raise RuntimeError("Empty t2s vendor policy version")
    version = versions[0]
    if version != "30.0":
        raise RuntimeError(f"Expected t2s API 30 mapping, found {version!r}")
    inputs = [
        required(system / "plat_sepolicy.cil"),
        required(system / "mapping" / f"{version}.cil"),
        required(system / "mapping" / f"{version}.compat.cil"),
        required(system_ext / "system_ext_sepolicy.cil"),
        required(system_ext / "mapping" / f"{version}.cil"),
        required(system_ext / "mapping" / f"{version}.compat.cil"),
    ]
    optional(inputs, product / "product_sepolicy.cil")
    optional(inputs, product / "mapping" / f"{version}.cil")
    inputs.extend((required(vendor / "plat_pub_versioned.cil"), required(vendor / "vendor_sepolicy.cil")))
    optional(inputs, odm / "odm_sepolicy.cil")

    # Android defaults to 202404 if this file is missing or invalid.
    genfs_version = 202404
    genfs_file = vendor / "genfs_labels_version.txt"
    if genfs_file.is_file():
        try:
            genfs_version = int(genfs_file.read_text().strip())
        except ValueError:
            pass
    optional(inputs, system / f"plat_sepolicy_genfs_{genfs_version}.cil")

    check_contexts(system, system_ext, product, vendor, odm)
    check_seapp_contexts(system, system_ext, product, vendor, odm)
    with tempfile.TemporaryDirectory(prefix="t2s-sepolicy-") as temp:
        command = [args.secilc, "-m", "-M", "true", "-G", "-c", "30"]
        if not args.strict_neverallows:
            command.append("-N")
        command.extend(map(str, inputs))
        command.extend(("-o", str(Path(temp) / "policy"), "-f", "/dev/null"))
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if args.diagnostics:
            args.diagnostics.write_text(result.stderr)
        if result.returncode:
            lines = result.stderr.splitlines()
            count = sum("neverallow check failed" in line for line in lines)
            detail = "\n".join(lines[:20])
            raise RuntimeError(f"Policy compilation failed ({count} neverallow violations):\n{detail}")
    if args.strict_neverallows:
        print("Strict split-policy compilation passed")
    else:
        print(f"Boot-mode split-policy compilation passed (genfs version {genfs_version}, -N)")
        print("Neverallow enforcement and on-device SELinux behavior were not tested")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError) as error:
        raise SystemExit(str(error)) from error
