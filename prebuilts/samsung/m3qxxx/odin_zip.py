#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect a Galaxy S26 Ultra Odin ZIP, or stream its AP super image."""
import argparse
from pathlib import PurePosixPath
import re
import shutil
import stat
import sys
import tarfile
import zipfile


MODEL = "SM-S948B"
BUILD = "S948BXXU6ZZKU"
CSC = "S948BOXM6ZZKU"
PATTERNS = {
    "AP": re.compile(rf"AP_{BUILD}_[A-Za-z0-9._-]+\.tar\.md5"),
    "BL": re.compile(rf"BL_{BUILD}(?:_[A-Za-z0-9._-]+)?\.tar\.md5"),
    "CP": re.compile(rf"CP_{BUILD}(?:_[A-Za-z0-9._-]+)?\.tar\.md5"),
    "CSC": re.compile(rf"CSC_OXM_{CSC}(?:_[A-Za-z0-9._-]+)?\.tar\.md5"),
}


def inventory(archive):
    parts = {key: [] for key in PATTERNS}
    for entry in archive.infolist():
        if entry.is_dir():
            continue
        path = PurePosixPath(entry.filename)
        if path.is_absolute() or ".." in path.parts or "\\" in entry.filename:
            raise ValueError(f"unsafe archive member: {entry.filename!r}")
        for key, pattern in PATTERNS.items():
            if path.name.startswith(key + "_") and path.name.endswith(".tar.md5"):
                parts[key].append(entry)
                if (not pattern.fullmatch(path.name) or not entry.file_size or
                        stat.S_ISLNK(entry.external_attr >> 16)):
                    raise ValueError(f"wrong {key} image for {MODEL}/{BUILD}: {path.name}")
    for key, members in parts.items():
        if len(members) != 1:
            raise ValueError(f"expected exactly one {key} member for {MODEL}/{BUILD}")
    return {key: members[0] for key, members in parts.items()}


def stream_super(archive, ap):
    # Read untarred data as a stream rather than storing a second copy of AP.
    with archive.open(ap) as compressed, tarfile.open(fileobj=compressed, mode="r|") as tar:
        seen = False
        for member in tar:
            if member.name not in ("super.img.lz4", "./super.img.lz4"):
                continue
            if seen or not member.isfile() or not member.size:
                raise ValueError("invalid or duplicate AP super.img.lz4")
            with tar.extractfile(member) as image:
                shutil.copyfileobj(image, sys.stdout.buffer, 1024 * 1024)
            seen = True
        if not seen:
            raise ValueError("AP does not contain super.img.lz4")
        # Consume any tar trailer to let zipfile verify the AP member CRC.
        while compressed.read(1024 * 1024):
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("inspect", "stream-super"))
    parser.add_argument("archive")
    args = parser.parse_args()
    try:
        with zipfile.ZipFile(args.archive) as archive:
            parts = inventory(archive)
            if args.action == "inspect":
                print(f"{MODEL} {BUILD} {CSC}: Odin ZIP directory")
                for key, entry in parts.items():
                    print(f"{key}: {entry.filename} ({entry.file_size:,} bytes)")
            else:
                stream_super(archive, parts["AP"])
    except (OSError, EOFError, ValueError, tarfile.TarError, zipfile.BadZipFile) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
