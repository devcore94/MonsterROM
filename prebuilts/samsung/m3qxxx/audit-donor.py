#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check Ultra-payload/manifest pairing and report APEX fingerprints without writes."""
import argparse
from collections import Counter
import hashlib
from pathlib import Path
import re
import zipfile


PARTITIONS = ("system", "system_ext", "product", "vendor", "odm")
MODEL_DIR = "SM-S948B_EUX"
BUILD = "S948BXXU6ZZKU"
STOCK_M2S = {
    "com.android.runtime": "d8d63011b480e7f99a573e7c2a859f745424f4f5bbb2e53ef33d41e5a0815b50",
    "com.android.i18n": "df3984bceb9ce6923817c0ae8bfd7ed4818aa01bd8f057b625ec039bad3a0d7c",
}
ARCHIVE_X = re.compile(r"[0-9a-f]{64}")
LABEL_X = re.compile(r"u:object_r:[A-Za-z0-9_.-]+:s[0-9]+(?::[A-Za-z0-9_,.:-]+)?")


def receipt(directory):
    if not directory.is_dir() or directory.is_symlink():
        raise ValueError(f"Expected a concrete directory: {directory}")
    build = (directory / ".extracted").read_text().strip()
    checksum = (directory / ".odin-zip.sha256").read_text().strip()
    if build != BUILD or not ARCHIVE_X.fullmatch(checksum):
        raise ValueError(f"Invalid Ultra donor receipt at {directory}")
    return checksum


def check_manifests(directory, part):
    labels = Counter()
    seen = set()
    with (directory / f"file_context-{part}").open() as f:
        for index, line in enumerate(f, 1):
            try:
                entry, label = line.rstrip().rsplit(None, 1)
            except ValueError as error:
                raise ValueError(f"Malformed {part} label on line {index}") from error
            if (not entry.startswith("/") or entry in seen or not LABEL_X.fullmatch(label)
                    or label in ("u:object_r:fuse:s0", "u:object_r:unlabeled:s0")):
                raise ValueError(f"Invalid or duplicate {part} label on line {index}: {entry} {label}")
            seen.add(entry)
            labels[label] += 1
    with (directory / f"fs_config-{part}").open() as f:
        rows = sum(bool(line.strip()) for line in f)
    if not rows or rows != len(seen):
        raise ValueError(f"Mismatched {part} manifest counts: {rows} config, {len(seen)} labels")
    return rows, labels


def sha(stream):
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(chunk)
    return digest.hexdigest()


def apex_info(path):
    with path.open("rb") as f:
        digest = sha(f)
    with zipfile.ZipFile(path) as archive:
        values = {}
        for file in ("apex_manifest.pb", "apex_pubkey", "apex_payload.img"):
            with archive.open(file) as member:
                values[file] = sha(member)
    return digest, values


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fw-dir", type=Path, default=Path("out/fw"))
    args = parser.parse_args()
    donor = args.fw_dir / MODEL_DIR
    native = args.fw_dir / (MODEL_DIR + "_native_metadata")
    try:
        # A complete native import may contain both payload and metadata.
        metadata = native if native.exists() else donor
        if receipt(donor) != receipt(metadata):
            raise ValueError("Payload and metadata were produced from different Odin ZIPs")
        print(f"{BUILD}: matching payload and metadata receipts")
        for part in PARTITIONS:
            if not (donor / part).is_dir() or (donor / part).is_symlink():
                raise ValueError(f"Missing partition directory: {donor / part}")
            rows, labels = check_manifests(metadata, part)
            common = ", ".join(f"{label}={n}" for label, n in labels.most_common(3))
            print(f"{part}: {rows} rows, {len(labels)} SELinux labels ({common})")
        for module, stock in STOCK_M2S.items():
            path = donor / "system/system/apex" / f"{module}.apex"
            digest, values = apex_info(path)
            match = "same stock S26+ input" if digest == stock else "differs from stock S26+ input"
            print(f"{module}: {digest} ({match})")
            for key, value in values.items():
                print(f"  {key}: {value}")
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Donor audit failed: {error}\n")


if __name__ == "__main__":
    main()
