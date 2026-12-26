#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

if [ "$#" -lt 1 ] || { [ "$#" -eq 1 ] && [ ! -d "$1" ]; }; then
    echo "Usage: $0 <stock-odin.zip|base-image-dir> [ota1.zip ota2.zip ...]" >&2
    echo "       $0 <verified-image-directory>" >&2
    exit 1
fi
: "${FW_DIR:?Source buildenv.sh o1s first}"
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$FW_DIR/SM-S942B_EUX"
mkdir -p "$FW_DIR"
exec 9>"$FW_DIR/.m1s-import.lock"
flock 9

TEMP="$(mktemp -d "$FW_DIR/.m1s-XXXXXX")"
cleanup()
{
    if mountpoint -q "$TEMP/mount"; then
        fusermount3 -u "$TEMP/mount" || return 1
    fi
    rm -rf -- "$TEMP"
}
trap cleanup EXIT
mkdir "$TEMP/mount" "$TEMP/tree"
PARTITIONS=(system product system_ext vendor odm)

BASE_INPUT="$(realpath "$1")"
shift

if [ -d "$BASE_INPUT" ]; then
    IMAGES="$BASE_INPUT"
else
    mkdir "$TEMP/base"
    AP_ENTRY="$(unzip -Z1 "$BASE_INPUT" 'AP_*.tar.md5' | head -n 1)"
    if [ -z "$AP_ENTRY" ]; then
        echo "AP_*.tar.md5 not found in $BASE_INPUT" >&2
        exit 1
    fi
    unzip -p "$BASE_INPUT" "$AP_ENTRY" > "$TEMP/AP.tar.md5"
    tar -xOf "$TEMP/AP.tar.md5" super.img.lz4 | lz4 -dc > "$TEMP/super.sparse"
    rm "$TEMP/AP.tar.md5"
    simg2img "$TEMP/super.sparse" "$TEMP/super.img"
    rm "$TEMP/super.sparse"
    for PART in "${PARTITIONS[@]}"; do
        lpunpack -p "${PART}_a" "$TEMP/super.img" "$TEMP/base"
        mv "$TEMP/base/${PART}_a.img" "$TEMP/base/$PART.img"
    done
    rm "$TEMP/super.img"
    IMAGES="$TEMP/base"
fi

if [ "$#" -gt 0 ]; then
    if ! command -v ota_extractor >/dev/null; then
        echo "Place LineageOS ota_extractor on PATH to apply incremental OTAs" >&2
        exit 1
    fi
    STEP=0
    for OTA_ARG in "$@"; do
        OTA="$(realpath "$OTA_ARG")"
        STEP=$((STEP + 1))
        NEXT_DIR="$TEMP/step_$STEP"
        mkdir "$NEXT_DIR"

        unzip -p "$OTA" META-INF/com/android/metadata > "$TEMP/metadata"
        grep -Fxq 'pre-device=m1s' "$TEMP/metadata"
        unzip -p "$OTA" payload.bin > "$TEMP/payload.bin"

        ota_extractor --payload="$TEMP/payload.bin" --input_dir="$IMAGES" --output_dir="$NEXT_DIR" \
            --partitions=system,product,system_ext,vendor,odm --operation_threads=3 --verity_threads=3
        rm -f "$TEMP/payload.bin" "$TEMP/metadata"
        if [ "$IMAGES" != "$BASE_INPUT" ]; then
            rm -rf "$IMAGES"
        fi
        IMAGES="$NEXT_DIR"
    done
fi

for PART in "${PARTITIONS[@]}"; do
    fuse.erofs "$IMAGES/$PART.img" "$TEMP/mount"
    python3 "$HERE/export_partition.py" "$TEMP/mount" "$PART" "$TEMP/tree"
    fusermount3 -u "$TEMP/mount"
    LC_ALL=C sort -o "$TEMP/tree/fs_config-$PART" "$TEMP/tree/fs_config-$PART"
    LC_ALL=C sort -o "$TEMP/tree/file_context-$PART" "$TEMP/tree/file_context-$PART"
done

grep -Fxq 'ro.product.odm.device=m1s' "$TEMP/tree/odm/etc/build.prop"
INCREMENTAL="$(grep -m1 '^ro.build.version.incremental=' "$TEMP/tree/system/system/build.prop" | cut -d= -f2-)"
if [ -z "$INCREMENTAL" ]; then
    echo "Could not determine ro.build.version.incremental from system/system/build.prop" >&2
    exit 1
fi

if [ -e "$DEST" ]; then
    if [ "$(cat "$DEST/.extracted" 2>/dev/null)" = "$INCREMENTAL" ]; then
        echo "The $INCREMENTAL source is already prepared at $DEST"
        exit 0
    fi
    echo "A different or incomplete firmware tree exists at $DEST" >&2
    exit 1
fi

printf '%s' "$INCREMENTAL" > "$TEMP/tree/.extracted"
mv -T "$TEMP/tree" "$DEST"
echo "Prepared $DEST ($INCREMENTAL)"
