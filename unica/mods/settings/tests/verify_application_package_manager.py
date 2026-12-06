#!/usr/bin/env python3
"""Check register types in the patched SDK 37 package-manager initializer.

Pass the ApplicationPackageManager.smali produced by applying the settings
patch to the decoded S948B framework. This checks the straight-line initializer
that Android preloads; it is not a substitute for ART verification on-device.
"""

import argparse
import re
from pathlib import Path


def descriptors(text):
    result = re.findall(r"\[*L[^;]+;|\[*[ZBSCIFJD]", text)
    if "".join(result) != text:
        raise RuntimeError(f"Unsupported method descriptor: {text}")
    return result


def require_type(registers, register, expected, line):
    actual = registers.get(register)
    if actual == "zero":
        return
    if expected in "ZBSCIF" and len(expected) == 1:
        expected = "int"
    if actual != expected:
        raise RuntimeError(f"{line}: {register} has {actual}, expected {expected}")


def verify(smali):
    text = smali.read_text()
    match = re.search(r"(?ms)^\.method static constructor blacklist <clinit>\(\)V\n(.*?)^\.end method$", text)
    if not match:
        raise RuntimeError("SDK 37 static initializer not found")
    registers = {}
    pending = None
    initialized_features = False
    checked_invokes = 0
    for raw in match.group(1).splitlines():
        line = raw.strip()
        if not line or line.startswith((".", "#", ":")):
            continue
        op = line.split()[0]
        if op == "new-instance":
            reg, typ = (part.strip() for part in line[len(op):].split(",", 1))
            registers[reg] = typ
        elif op.startswith("const-string"):
            reg = line[len(op):].split(",", 1)[0].strip()
            registers[reg] = "Ljava/lang/String;"
        elif op.startswith("const/"):
            reg, value = (part.strip() for part in line[len(op):].split(",", 1))
            registers[reg] = "zero" if int(value, 0) == 0 else "int"
        elif op == "sget":
            registers[line[len(op):].split(",", 1)[0].strip()] = "int"
        elif op == "filled-new-array":
            array = re.fullmatch(r"filled-new-array \{([^}]+)\}, (\[L[^;]+;)", line)
            if not array:
                raise RuntimeError(f"Unsupported array instruction: {line}")
            for reg in (item.strip() for item in array.group(1).split(",")):
                require_type(registers, reg, array.group(2)[1:], line)
            pending = array.group(2)
        elif op.startswith("invoke-"):
            call = re.fullmatch(r"invoke-(?:direct|virtual) \{([^}]+)\}, (L[^;]+;)->[^\(]+\(([^)]*)\)(.+)", line)
            if not call:
                raise RuntimeError(f"Unsupported invocation: {line}")
            regs = [item.strip() for item in call.group(1).split(",")]
            expected = [call.group(2), *descriptors(call.group(3))]
            if len(regs) != len(expected):
                raise RuntimeError(f"Unexpected invocation register count: {line}")
            for reg, typ in zip(regs, expected):
                require_type(registers, reg, typ, line)
            pending = call.group(4) if call.group(4) != "V" else None
            checked_invokes += 1
        elif op == "move-result-object":
            if not pending or not pending.startswith(("L", "[")):
                raise RuntimeError(f"Unexpected object result: {line}")
            registers[line[len(op):].strip()] = pending
            pending = None
        elif op == "sput-object":
            if "->FEATURES_NEXUS:[Ljava/lang/String;" in line:
                reg = line[len(op):].split(",", 1)[0].strip()
                require_type(registers, reg, "[Ljava/lang/String;", line)
                initialized_features = True
        elif op != "return-void":
            raise RuntimeError(f"Unsupported initializer instruction: {line}")
    if not initialized_features or checked_invokes < 18:
        raise RuntimeError("Expected feature initialization and cache constructors were not checked")
    print(f"Package-manager initializer: {checked_invokes} invocations and feature array type-checked")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("smali", type=Path)
    try:
        verify(parser.parse_args().smali)
    except (OSError, RuntimeError, ValueError) as error:
        raise SystemExit(str(error)) from error
