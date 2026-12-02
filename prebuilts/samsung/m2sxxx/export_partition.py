#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Export a mounted Android partition and UN1CA's two filesystem manifests."""
import argparse
import errno
from functools import lru_cache
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import subprocess


@lru_cache(maxsize=1)
def bionic_xattr_reader():
    # Termux Python omits os.getxattr; Android libc still exposes lgetxattr.
    import ctypes

    libc = ctypes.CDLL(None, use_errno=True)
    get = libc.lgetxattr
    get.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t)
    get.restype = ctypes.c_ssize_t

    def read(path, name):
        encoded_path, encoded_name = os.fsencode(path), os.fsencode(name)
        buffer = ctypes.create_string_buffer(512)
        n = get(encoded_path, encoded_name, buffer, len(buffer))
        if n < 0 and ctypes.get_errno() == errno.ERANGE:
            size = get(encoded_path, encoded_name, None, 0)
            if size < 0:
                code = ctypes.get_errno()
                raise OSError(code, os.strerror(code), path)
            buffer = ctypes.create_string_buffer(size)
            n = get(encoded_path, encoded_name, buffer, len(buffer))
        if n < 0:
            code = ctypes.get_errno()
            raise OSError(code, os.strerror(code), path)
        return buffer.raw[:n]

    return read


def read_xattr(path, name):
    get = getattr(os, "getxattr", None)
    if get is not None:
        return get(path, name, follow_symlinks=False)
    return bionic_xattr_reader()(path, name)


def capabilities(path):
    try:
        raw = read_xattr(path, "security.capability")
    except OSError as error:
        if error.errno == errno.ENODATA:
            return 0
        raise
    revision = int.from_bytes(raw[:4], "little") >> 24
    if (revision, len(raw)) not in ((1, 12), (2, 20), (3, 24)):
        raise ValueError(f"Unknown capability xattr on {path}")
    low = struct.unpack_from("<I", raw, 4)[0]
    high = struct.unpack_from("<I", raw, 12)[0] if revision > 1 else 0
    return high << 32 | low


NATIVE32_FILES = {"system/build.prop", "system/bin/bootstrap/linker",
                  "system/bin/linker", "system/bin/boringssl_self_test32"}
NATIVE32_DIRS = {"system", "system/bin", "system/bin/bootstrap", "system/lib"}


def selected(relative, native32_only):
    if not native32_only:
        return True
    name = relative.as_posix()
    return (name in NATIVE32_FILES or name in NATIVE32_DIRS or
            (name.startswith("system/lib/") and relative.parts[2] != "modules"))


def walk_entries(source, native32_only):
    for directory, dirs, files in os.walk(source):
        parent = Path(directory)
        dirs[:] = sorted(name for name in dirs
                         if not (parent == source and name == "lost+found")
                         and selected((parent / name).relative_to(source), native32_only))
        for name in sorted(dirs + files):
            path = parent / name
            if selected(path.relative_to(source), native32_only):
                yield path


def native32_check(mount):
    for directory in NATIVE32_DIRS:
        path = mount / directory
        if not path.is_dir() or path.is_symlink():
            raise ValueError(f"Expected real ARM32 input directory: {directory}")
    for path in NATIVE32_FILES:
        entry = mount / path
        if not (entry.is_file() or entry.is_symlink()):
            raise ValueError(f"Missing ARM32 input: {path}")
    if not any(path.name != "modules" for path in (mount / "system/lib").iterdir()):
        raise ValueError("No ARM32 libraries found")


def copy_contents(source, destination, native32_only=False):
    """Stage bytes and links without applying donor permissions on Android."""
    destination.mkdir(mode=0o700)
    hardlinks = {}
    for path in walk_entries(source, native32_only):
        target = destination / path.relative_to(source)
        info = path.lstat()
        if stat.S_ISLNK(info.st_mode):
            target.symlink_to(os.readlink(path))
        elif stat.S_ISDIR(info.st_mode):
            target.mkdir(mode=0o700)
        elif stat.S_ISREG(info.st_mode):
            key = (info.st_dev, info.st_ino)
            if info.st_nlink > 1 and key in hardlinks:
                os.link(hardlinks[key], target)
            else:
                mode = 0o700 if info.st_mode & 0o111 else 0o600
                flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL
                with path.open("rb") as src, os.fdopen(os.open(target, flags, mode), "wb") as dst:
                    shutil.copyfileobj(src, dst, 1024 * 1024)
                if info.st_nlink > 1:
                    hardlinks[key] = target
        else:
            raise ValueError(f"Unsupported special file in donor image: {path}")


def export_partition(mount, partition, output, content_only=False, metadata_only=False, native32_only=False):
    if not os.path.ismount(mount):
        raise ValueError(f"Expected a mounted image at {mount}")
    # Android system-as-root stores /system and the early root directory together.
    system_root = partition == "system" and (mount / "system").is_dir()
    destination = output / partition
    if native32_only:
        if not system_root or content_only or metadata_only:
            raise ValueError("--native32-only requires a system-as-root input and is an exclusive mode")
        native32_check(mount)
    if not content_only and not metadata_only and not native32_only:
        destination.mkdir(exist_ok=True)
        subprocess.run(["rsync", "-aH", "--delete", "--no-owner", "--no-group",
                        "--chmod=Du+rwx,Fu+rw", "--exclude=/lost+found",
                        f"{mount}/", f"{destination}/"], check=True)

    def paths():
        yield mount
        yield from walk_entries(mount, native32_only)

    with (output / f"fs_config-{partition}").open("w") as config, \
         (output / f"file_context-{partition}").open("w") as contexts:
        for path in paths():
            rel = path.relative_to(mount).as_posix()
            name = "" if rel == "." else rel
            prefix = "" if system_root else partition
            absolute = "/" + "/".join(filter(None, (prefix, name)))
            entry = absolute[1:] if name else ""
            metadata = path.lstat()
            mode = stat.S_IMODE(metadata.st_mode)
            cap = capabilities(path)
            print(f"{entry} {metadata.st_uid} {metadata.st_gid} {mode:o} capabilities={cap:#x}", file=config)
            try:
                label = read_xattr(path, "security.selinux").rstrip(b"\0").decode()
            except OSError as error:
                raise ValueError(f"Unable to read donor SELinux label at {absolute}: {error}") from error
            if label == "u:object_r:fuse:s0":
                raise ValueError(f"Host FUSE label at {absolute}; use a read-only native EROFS mount or an image-native metadata reader")
            escaped = re.sub(r"([\\.^$*+?{}\[\]()|\s])", r"\\\1", absolute)
            print(f"{escaped} {label}", file=contexts)

    if content_only or native32_only:
        copy_contents(mount, destination, native32_only)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--content-only", action="store_true")
    modes.add_argument("--metadata-only", action="store_true")
    modes.add_argument("--native32-only", action="store_true")
    parser.add_argument("mount", type=Path)
    parser.add_argument("partition")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    export_partition(args.mount, args.partition, args.output, args.content_only, args.metadata_only, args.native32_only)
