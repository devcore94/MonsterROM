#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Read only selected members of the S21+ HZC2 Odin ZIP."""
import argparse
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import tarfile
import zipfile

BUILD = "G996BXXSJHZC2"
AP = re.compile(rf"AP_{BUILD}(?:_[A-Za-z0-9._-]+)?\.tar\.md5")
KERNEL = ("boot.img", "dt.img", "dtbo.img", "init_boot.img",
          "vendor_boot.img", "recovery.img")


def locate_ap(archive):
    aps = []
    for entry in archive.infolist():
        path = PurePosixPath(entry.filename)
        if path.is_absolute() or ".." in path.parts or "\\" in entry.filename:
            raise ValueError(f"Unsafe Odin ZIP member: {entry.filename!r}")
        if path.name.startswith("AP_") and path.name.endswith(".tar.md5"):
            if not AP.fullmatch(path.name) or not entry.file_size or entry.is_dir() or stat.S_ISLNK(entry.external_attr >> 16):
                raise ValueError(f"Wrong or invalid AP for {BUILD}: {path.name}")
            aps.append(entry)
    if len(aps) != 1:
        raise ValueError(f"Expected exactly one AP for {BUILD}, found {len(aps)}")
    return aps[0]


def extract_ap(archive, ap, output):
    wanted = {"super.img", *KERNEL}
    seen = set()
    with archive.open(ap) as zipped, tarfile.open(fileobj=zipped, mode="r|") as tar:
        for member in tar:
            name = member.name.removeprefix("./")
            stem = name.removesuffix(".lz4")
            if stem not in wanted:
                continue
            if stem in seen or not member.isfile() or not member.size:
                raise ValueError(f"Invalid or duplicate AP image: {name}")
            seen.add(stem)
            print(f"Reading AP: {name}", flush=True)
            with tar.extractfile(member) as image, (output / stem).open("xb") as dest:
                if name.endswith(".lz4"):
                    with subprocess.Popen(["lz4", "-dc"], stdin=subprocess.PIPE, stdout=dest) as child:
                        shutil.copyfileobj(image, child.stdin, 1024 * 1024)
                        child.stdin.close()
                        if child.wait() != 0:
                            raise ValueError(f"LZ4 decompression failed for {name}")
                else:
                    shutil.copyfileobj(image, dest, 1024 * 1024)
            if not (output / stem).stat().st_size:
                raise ValueError(f"Empty AP image: {name}")
        # Verify the ZIP CRC of the AP including any Odin trailer.
        while zipped.read(1024 * 1024):
            pass
    if missing := {"super.img", "boot.img"} - seen:
        raise ValueError(f"Missing AP images: {', '.join(sorted(missing))}")
    with (output / "boot.img").open("rb") as boot:
        if boot.read(8) != b"ANDROID!":
            raise ValueError("Invalid Android boot image")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--extract-to", type=Path)
    args = parser.parse_args()
    try:
        with zipfile.ZipFile(args.archive) as archive:
            ap = locate_ap(archive)
            print(f"{BUILD}: {ap.filename} ({ap.file_size:,} bytes)", flush=True)
            if args.extract_to is not None:
                extract_ap(archive, ap, args.extract_to)
    except (OSError, EOFError, ValueError, tarfile.TarError, zipfile.BadZipFile) as err:
        parser.exit(1, f"{err}\n")


if __name__ == "__main__":
    main()
