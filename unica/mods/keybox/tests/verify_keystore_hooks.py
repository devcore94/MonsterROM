#!/usr/bin/env python3
"""Check SDK 37 keystore hook placement in a decoded framework.jar.

Run after modules have been applied:
    python3 unica/mods/keybox/tests/verify_keystore_hooks.py --smali-root \\
        out/target/t2s/apktool/system/framework/framework.jar

This checks placement, parameter registers and the unchanged service fallback.
It does not replace Android runtime verification or an on-device boot test.
"""

import argparse
from pathlib import Path
import re
import sys


SERVICE = "smali_classes9/android/system/keystore2/IKeystoreService$Stub$Proxy.smali"
LEVEL = "smali_classes9/android/system/keystore2/IKeystoreSecurityLevel$Stub$Proxy.smali"
KEYSTORE = "smali_classes9/android/security/KeyStore2.smali"
HOOKS = {
    SERVICE: {
        "deleteKey": "onDeleteKey",
        "getKeyEntry": "onGetKeyEntry",
        "getNumberOfEntries": "onGetNumberOfEntries",
        "grant": "onGrant",
        "listEntries": "onListEntries",
        "listEntriesBatched": "onListEntriesBatched",
        "ungrant": "onUngrant",
        "updateSubcomponent": "onUpdateSubcomponent",
    },
    LEVEL: {
        "createOperation": "onCreateOperation",
        "deleteKey": "onDeleteKey",
        "generateKey": "onGenerateKey",
        "importKey": "onImportKey",
    },
    KEYSTORE: {"lambda$getSecurityLevel$0": "setSecurityLevel"},
}
METHOD = re.compile(r"(?ms)^\.method ([^\n]+)\n(.*?)^\.end method(?:\n|$)")
SIGNATURE = re.compile(r"([^\s(]+)\(([^)]*)\)(\S+)$")
HOOK_CALL = re.compile(
    r"invoke-static \{([^}]*)\}, "
    r"Lio/mesalabs/unica/KeyboxImitationHooks;->(\w+)\(([^)]*)\)(\S+)"
)


def descriptor_types(descriptor):
    types = []
    pos = 0
    while pos < len(descriptor):
        start = pos
        while pos < len(descriptor) and descriptor[pos] == "[":
            pos += 1
        if pos == len(descriptor):
            raise ValueError(f"Incomplete descriptor: {descriptor}")
        if descriptor[pos] == "L":
            end = descriptor.find(";", pos)
            if end < 0:
                raise ValueError(f"Incomplete descriptor: {descriptor}")
            pos = end + 1
        elif descriptor[pos] in "ZBSCIFJD":
            pos += 1
        else:
            raise ValueError(f"Invalid descriptor: {descriptor}")
        types.append(descriptor[start:pos])
    return types


def parameter_slots(flags, descriptor):
    result = [] if re.search(r"\bstatic\b", flags) else ["this"]
    for value in descriptor_types(descriptor):
        result.append(value)
        if value in ("J", "D"):
            result.append("wide-tail")
    return result


def moved_service_baseline():
    module = Path(__file__).resolve().parents[1]
    patch = module / "smali/system/framework/framework.jar/0000-Move-keystore-classes-to-overflow-dex.patch"
    sections = re.split(r"(?m)(?=^diff --git )", patch.read_text())
    matches = [s for s in sections if s.startswith(f"diff --git a/{SERVICE} b/{SERVICE}\n")]
    if len(matches) != 1:
        raise ValueError("Could not find the moved service class in the baseline patch")
    return "".join(
        line[1:] for line in matches[0].splitlines(keepends=True)
        if line.startswith("+") and not line.startswith("+++")
    )


def verify_file(root, relative, expected):
    path = root / relative
    content = path.read_text()
    errors = []
    observed = {}
    recovered = content
    removals = []
    for method in METHOD.finditer(content):
        header, body = method.groups()
        sig = SIGNATURE.search(header)
        if not sig:
            errors.append(f"{relative}: cannot parse method: {header}")
            continue
        name, params, _ = sig.groups()
        slots = parameter_slots(header[:sig.start()], params)
        found = [m.group(2) for m in HOOK_CALL.finditer(body)]
        if found:
            observed.setdefault(name, []).extend(found)
        for line in body.splitlines():
            line = re.sub(r'"(?:\\.|[^"\\])*"', '""', line).split("#", 1)[0].strip()
            if not line or line.startswith((".", ":")):
                continue
            operands = line.split(", L", 1)[0].split(", [", 1)[0]
            for register in re.findall(r"(?<![\w/$;])p(\d+)\b", operands):
                if int(register) >= len(slots):
                    errors.append(f"{relative}: {name} has out-of-range p{register} (slots={len(slots)})")
        for call in HOOK_CALL.finditer(body):
            registers, hook, arguments, _ = call.groups()
            if relative == KEYSTORE:
                continue  # setSecurityLevel also receives a local result register.
            args = descriptor_types(arguments)
            regs = [value.strip() for value in registers.split(",") if value.strip()]
            if len(regs) != len(args):
                errors.append(f"{relative}: {name}/{hook} argument count differs")
                continue
            for register, arg in zip(regs, args):
                if not re.fullmatch(r"p\d+", register):
                    errors.append(f"{relative}: {name}/{hook} uses unexpected {register}")
                    continue
                index = int(register[1:])
                if index >= len(slots) or slots[index] != arg:
                    errors.append(f"{relative}: {name}/{hook} has incompatible {register} for {arg}")
        if relative == SERVICE and found:
            start = body.find("    invoke-static ", 0)
            marker = "    :cond_keybox_continue\n"
            end = body.find(marker, start)
            if start < 0 or end < 0 or body.count(marker) != 1:
                errors.append(f"{relative}: {name} has no unique fallback boundary")
            else:
                removals.append((method.start(2) + start, method.start(2) + end + len(marker)))
    wanted = {name: [hook] for name, hook in expected.items()}
    if observed != wanted:
        errors.append(f"{relative}: hook placement mismatch: {observed}")
    if relative == SERVICE:
        for start, end in reversed(removals):
            recovered = recovered[:start] + recovered[end:]
        if recovered != moved_service_baseline():
            errors.append(f"{relative}: donor service fallback changed")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--smali-root", type=Path, required=True)
    args = parser.parse_args()
    errors = []
    for relative, expected in HOOKS.items():
        try:
            errors.extend(verify_file(args.smali_root, relative, expected))
        except (OSError, ValueError) as exc:
            errors.append(str(exc))
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print("Keystore hooks match their SDK 37 methods and parameter types; service fallback is unchanged.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
