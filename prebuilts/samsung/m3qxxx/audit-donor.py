#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check Ultra-payload/manifest pairing and report APEX fingerprints without writes."""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import zipfile


PARTITIONS = ("system", "system_ext", "product", "vendor", "odm")
MODEL_DIR = "SM-S948B_EUX"
BUILD = "S948BXXU6ZZKU"
STOCK_M2S = {
    "com.android.runtime": "d8d63011b480e7f99a573e7c2a859f745424f4f5bbb2e53ef33d41e5a0815b50",
    "com.android.i18n": "df3984bceb9ce6923817c0ae8bfd7ed4818aa01bd8f057b625ec039bad3a0d7c",
}
STOCK_ULTRA_RUNTIME = "bbbee7f0da4bedfe96c1be27449c9c387bb4dcc0a9618c69cd7523296deafc8f"
DEV_ULTRA_RUNTIME = "c67f43b9b38878697925f0b76220c9150c6236fc6548c1daa0ef91921270ce64"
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


def digest_file(path):
    with path.open("rb") as f:
        return sha(f)


def stage_view(donor, metadata, runtime, output, archive_sha):
    """Assemble a separate view of inputs. Never modify the source trees."""
    if digest_file(runtime) != DEV_ULTRA_RUNTIME:
        raise ValueError("Wrong Ultra development runtime APEX SHA-256")
    output = output.parent.resolve() / output.name
    if output.name != MODEL_DIR or output.exists() or output.is_symlink():
        raise ValueError(f"Staging needs a new, unused output directory named {MODEL_DIR}: {output}")
    if any(output.is_relative_to(path.resolve()) for path in (donor, metadata)):
        raise ValueError("Staging output must be separate from the donor and its manifests")
    output.parent.mkdir(parents=True, exist_ok=True)
    manifest_names = [f"{kind}-{part}" for part in PARTITIONS for kind in ("file_context", "fs_config")]
    with tempfile.TemporaryDirectory(prefix=".ultra-inputs-", dir=output.parent) as temp:
        stage = Path(temp) / MODEL_DIR
        stage.mkdir()
        for part in PARTITIONS:
            (stage / part).symlink_to(os.path.relpath((donor / part).resolve(), output),
                                      target_is_directory=True)
        for name in manifest_names:
            shutil.copyfile(metadata / name, stage / name)
        for part in PARTITIONS:
            check_manifests(stage, part)
        (stage / ".extracted").write_text(BUILD)
        (stage / ".odin-zip.sha256").write_text(archive_sha + "\n")
        apex = stage / ".runtime/system/system/apex/com.android.runtime.apex"
        apex.parent.mkdir(parents=True)
        shutil.copyfile(runtime, apex)
        if digest_file(apex) != DEV_ULTRA_RUNTIME:
            raise ValueError("Ultra development runtime failed staged SHA-256 check")
        receipt_data = {
            "build": BUILD,
            "odin_zip_sha256": archive_sha,
            "runtime_sha256": DEV_ULTRA_RUNTIME,
            "manifests_sha256": {name: digest_file(stage / name) for name in manifest_names},
        }
        (stage / ".monsterrom-ultra-inputs.json").write_text(
            json.dumps(receipt_data, indent=2, sort_keys=True) + "\n")
        if output.exists() or output.is_symlink():
            raise ValueError(f"Staging output appeared during preparation: {output}")
        stage.rename(output)
    print(f"Prepared Ultra build inputs at {output} (no ROM build has run)")


def check_prepared_view(view):
    archive_sha = receipt(view)
    receipt_data = json.loads((view / ".monsterrom-ultra-inputs.json").read_text())
    if (receipt_data["build"] != BUILD or receipt_data["odin_zip_sha256"] != archive_sha
            or receipt_data["runtime_sha256"] != DEV_ULTRA_RUNTIME):
        raise ValueError("Invalid staged Ultra input receipt")
    names = {f"{kind}-{part}" for part in PARTITIONS for kind in ("file_context", "fs_config")}
    hashes = receipt_data["manifests_sha256"]
    if set(hashes) != names or any(digest_file(view / name) != hashes[name] for name in names):
        raise ValueError("Staged Ultra manifest digests do not match")
    source = (view / "system").resolve().parent
    if source == view.resolve() or receipt(source) != archive_sha:
        raise ValueError("Staged Ultra links do not resolve to the original Odin receipt")
    for part in PARTITIONS:
        check_manifests(view, part)
        folder = view / part
        if not folder.is_dir() or folder.resolve() != source / part:
            raise ValueError(f"Incorrect staged Ultra partition link: {folder}")
    stock = view / "system/system/apex"
    for name, expected in (("runtime", STOCK_ULTRA_RUNTIME), ("i18n", STOCK_M2S["com.android.i18n"])):
        if digest_file(stock / f"com.android.{name}.apex") != expected:
            raise ValueError(f"Staged Ultra stock {name} has changed")
    if digest_file(view / ".runtime/system/system/apex/com.android.runtime.apex") != DEV_ULTRA_RUNTIME:
        raise ValueError("Staged Ultra development runtime has changed")
    print(f"Verified staged Ultra build inputs: {view}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-view", type=Path, help="verify an existing isolated view")
    parser.add_argument("--fw-dir", type=Path, default=Path("out/fw"))
    parser.add_argument("--stage-runtime", type=Path,
                        help="copy this pinned development runtime into a new input view")
    parser.add_argument("--output", type=Path,
                        help="new view directory; default: out/ultra/fw/SM-S948B_EUX")
    args = parser.parse_args()
    if args.output is not None and args.stage_runtime is None:
        parser.error("--output requires --stage-runtime")
    donor = args.fw_dir / MODEL_DIR
    native = args.fw_dir / (MODEL_DIR + "_native_metadata")
    try:
        if args.check_view is not None:
            if args.stage_runtime is not None:
                parser.error("--check-view cannot be combined with --stage-runtime")
            check_prepared_view(args.check_view)
            return
        # A complete native import may contain both payload and metadata.
        metadata = native if native.exists() else donor
        archive_sha = receipt(donor)
        if archive_sha != receipt(metadata):
            raise ValueError("Payload and metadata were produced from different Odin ZIPs")
        print(f"{BUILD}: matching payload and metadata receipts")
        for part in PARTITIONS:
            if not (donor / part).is_dir() or (donor / part).is_symlink():
                raise ValueError(f"Missing partition directory: {donor / part}")
            rows, labels = check_manifests(metadata, part)
            common = ", ".join(f"{label}={n}" for label, n in labels.most_common(3))
            print(f"{part}: {rows} rows, {len(labels)} SELinux labels ({common})")
        stock_hashes = {}
        for module, stock in STOCK_M2S.items():
            path = donor / "system/system/apex" / f"{module}.apex"
            digest, values = apex_info(path)
            stock_hashes[module] = digest
            match = "same stock S26+ input" if digest == stock else "differs from stock S26+ input"
            print(f"{module}: {digest} ({match})")
            for key, value in values.items():
                print(f"  {key}: {value}")
        if args.stage_runtime is not None:
            if (stock_hashes["com.android.runtime"] != STOCK_ULTRA_RUNTIME or
                    stock_hashes["com.android.i18n"] != STOCK_M2S["com.android.i18n"]):
                raise ValueError("Ultra donor runtime/i18n inputs do not match the validated firmware")
            output = args.output or args.fw_dir.parent / "ultra/fw" / MODEL_DIR
            stage_view(donor, metadata, args.stage_runtime, output, archive_sha)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Donor audit failed: {error}\n")


if __name__ == "__main__":
    main()
