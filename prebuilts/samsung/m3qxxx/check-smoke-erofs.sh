#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

HERE="$(cd -- "$(dirname -- "$0")" && pwd -P)"
ROOT="$(cd -- "$HERE/../../.." && pwd -P)"
WORK="$ROOT/out/ultra/smoke/t2s/work_dir"
LIMIT=11425284096
die() { echo "$*" >&2; exit 1; }

if [[ "$#" == 1 && "$1" == "--build-tool" ]]; then
    for CMD in cmake clang clang++ make git; do
        command -v "$CMD" >/dev/null || die "Required to build mkfs.erofs in Ubuntu: $CMD"
    done
    PIN="$(git -C "$ROOT" rev-parse HEAD:external/erofs-utils)"
    [[ "$PIN" =~ ^[0-9a-f]{40}$ ]] || die "Could not read the pinned EROFS source revision"
    TOOLS="$ROOT/out/ultra/tools"
    SRC="$TOOLS/erofs-$PIN/src"
    BUILD="$TOOLS/erofs-$PIN/build"
    if [[ ! -d "$SRC/.git" ]]; then
        mkdir -p -- "$SRC"
        git -C "$SRC" init -q
    fi
    if [[ "$(git -C "$SRC" rev-parse --verify HEAD 2>/dev/null || :)" != "$PIN" ]]; then
        git -C "$SRC" fetch --depth=1 https://github.com/sekaiacg/erofs-utils.git "$PIN"
        git -C "$SRC" checkout --detach "$PIN"
    fi
    git -C "$SRC" submodule update --init --recursive --depth=1 --jobs 2
    cmake -S "$SRC/build/cmake" -B "$BUILD" \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="$(uname -m)" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
        -DRUN_ON_WSL=OFF -DENABLE_FULL_LTO=OFF -DMAX_BLOCK_SIZE=4096
    cmake --build "$BUILD" --target mkfs.erofs --parallel 2
    install -D -m 755 "$BUILD/erofs-tools/mkfs.erofs" "$TOOLS/bin/mkfs.erofs"
    exec bash "$0" --check-tool
fi

[[ "$#" == 0 || ( "$#" == 1 && "$1" == "--check-tool" ) ]] ||
    die "Usage: $0 [--check-tool | --build-tool] (set MKFS_EROFS to override the selected tool)"
TOOL=""
CANDIDATES=("${MKFS_EROFS:-}")
if [[ -z "${MKFS_EROFS:-}" ]]; then
    CANDIDATES=("$ROOT/out/ultra/tools/bin/mkfs.erofs" "$ROOT/out/tools/bin/mkfs.erofs" mkfs.erofs)
fi
for CANDIDATE in "${CANDIDATES[@]}"; do
    command -v "$CANDIDATE" >/dev/null 2>&1 || continue
    HELP="$("$CANDIDATE" --help 2>&1 || :)"
    if [[ "$HELP" == *--mount-point* && "$HELP" == *--file-contexts* &&
          "$HELP" == *--fs-config-file* && "$HELP" == *lz4hc* ]]; then
        TOOL="$CANDIDATE"
        break
    fi
done
[[ -n "$TOOL" ]] || die "No Android-capable mkfs.erofs found: need --mount-point, --file-contexts, --fs-config-file and lz4hc"
echo "EROFS_TOOL_OK: $TOOL"
[[ "$#" == 0 ]] || exit 0

for P in system product vendor odm; do
    [[ -d "$WORK/$P" && ! -L "$WORK/$P" ]] || die "Missing work-tree partition: $P"
done
if [[ -d "$WORK/system/system/system_ext" && ! -L "$WORK/system/system/system_ext" ]]; then
    awk '$1 == "system/system_ext" {n++} END {exit n != 1}' "$WORK/configs/fs_config-system" ||
        die "Recreate the smoke work tree with the current branch (system_ext root metadata)"
fi
PARTS=()
for P in system system_ext product vendor odm vendor_dlkm odm_dlkm system_dlkm; do
    [[ ! -L "$WORK/$P" ]] || die "Unexpected partition symlink: $P"
    [[ -d "$WORK/$P" ]] || continue
    for M in file_context fs_config; do
        [[ -s "$WORK/configs/$M-$P" && ! -L "$WORK/configs/$M-$P" ]] ||
            die "Missing work-tree metadata: $M-$P"
    done
    PARTS+=("$P")
done
FREE="$(df -Pk -- "$WORK" | awk 'END {print $4}')"
[[ "$FREE" =~ ^[0-9]+$ && "$FREE" -ge 14680064 ]] ||
    die "Need 14 GiB free for the scratch image; no work-tree files were changed"
TEMP="$(mktemp -d "$(dirname -- "$WORK")/.erofs-metadata.XXXXXX")"
cleanup() { rm -f -- "$TEMP/probe.img"; rmdir -- "$TEMP"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# Bash reports the file-size limit in units of 1024 bytes outside POSIX mode.
set +o posix
ulimit -f 12582912
TOTAL=0
for P in "${PARTS[@]}"; do
    MOUNT="$P"
    [[ "$P" != system ]] || MOUNT=/
    echo "Measuring $P with Android metadata..."
    "$TOOL" -z lz4hc,9 -b 4096 -T 1640995200 --mount-point "$MOUNT"         --fs-config-file "$WORK/configs/fs_config-$P"         --file-contexts "$WORK/configs/file_context-$P"         "$TEMP/probe.img" "$WORK/$P" >/dev/null
    BYTES="$(stat -c %s -- "$TEMP/probe.img")"
    TOTAL=$((TOTAL + BYTES))
    printf '%s: %s bytes\n' "$P" "$BYTES"
    rm -- "$TEMP/probe.img"
done
printf 'EROFS_METADATA_TOTAL: %s bytes; %s bytes left before AVB\n' "$TOTAL" "$((LIMIT - TOTAL))"
[[ "$TOTAL" -lt "$LIMIT" ]] || die "Unsigned images alone reach or exceed the S21+ group limit"
