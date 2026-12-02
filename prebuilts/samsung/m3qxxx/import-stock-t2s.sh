#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD=G996BXXSJHZC2
die() { echo "$*" >&2; exit 1; }

if [[ "$#" == 2 && "$1" == --inspect ]]; then
    exec python3 "$HERE/stock_odin.py" "$2"
fi
[[ "$#" == 4 && "$1" == --termux-native && "$2" =~ ^[1-9][0-9]*:[1-9][0-9]*$ &&
   "$3" =~ ^[0-9a-fA-F]{64}$ ]] ||
    die "Usage: $0 --inspect Odin.zip | --termux-native APP_UID:APP_GID ZIP_SHA256 Odin.zip"
[[ "$(id -u)" == 0 && -x /system/bin/mount && -x /system/bin/losetup && -x /system/bin/umount ]] ||
    die "Run with real Android root from Termux (not PRoot)"
: "${FW_DIR:?Set FW_DIR to your project out/fw}"
OWNER="$2"
SHA="${3,,}"
ZIP="$(realpath -e -- "$4")"
for TOOL in python3 lz4 simg2img lpdump lpunpack mountpoint flock; do
    command -v "$TOOL" >/dev/null || die "Required Termux tool missing: $TOOL"
done
NATIVE_TMP="$(realpath -e -- "$(dirname -- "$BASH")/../tmp")"
[[ -d "$NATIVE_TMP" && -w "$NATIVE_TMP" ]] || die "Private Termux tmp is not writable"
mkdir -p -- "$FW_DIR"
DEST="$FW_DIR/SM-G996B_AUT"
exec 9>"$FW_DIR/.t2s-import.lock"
flock 9
PARTITIONS=(system system_ext product vendor odm vendor_dlkm odm_dlkm system_dlkm)

if [[ -e "$DEST" || -L "$DEST" ]]; then
    if [[ ! -L "$DEST" && "$(cat "$DEST/.extracted" 2>/dev/null)" == "$BUILD" &&
          "$(cat "$DEST/.odin-zip.sha256" 2>/dev/null)" == "$SHA" &&
          -s "$DEST/kernel/boot.img" && -s "$DEST/file_context-system" &&
          -s "$DEST/file_context-vendor" && -s "$DEST/file_context-odm" &&
          -s "$DEST/product/etc/build.prop" ]]; then
        echo "Already imported: $DEST"
        exit 0
    fi
    die "Will not replace existing firmware: $DEST"
fi
python3 "$HERE/stock_odin.py" "$ZIP"
FREE="$(df -Pk -- "$FW_DIR" | awk 'END {print $4}')"
[[ "$FREE" =~ ^[0-9]+$ && "$FREE" -ge 33554432 ]] ||
    die "Need at least 32 GiB free in $FW_DIR before starting"
ACTUAL="$(sha256sum < "$ZIP")"
[[ "${ACTUAL%% *}" == "$SHA" ]] || die "ZIP SHA-256 mismatch"

TEMP="$(mktemp -d "$FW_DIR/.t2s-XXXXXX")"
LOOP_DIR=""
LOOP=""
unmount_image()
{
    if mountpoint -q "$TEMP/mount"; then
        /system/bin/umount -D "$TEMP/mount" || return 1
    fi
    if [[ -n "$LOOP" ]]; then
        /system/bin/losetup -d "$LOOP" || return 1
        LOOP=""
    fi
    if [[ -n "$LOOP_DIR" ]]; then
        rm -f -- "$LOOP_DIR/i" && rmdir -- "$LOOP_DIR" || return 1
        LOOP_DIR=""
    fi
}
cleanup()
{
    unmount_image || { echo "Cleanup stopped to protect active mount: $TEMP" >&2; return 1; }
    rm -rf -- "$TEMP"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$TEMP/tree" "$TEMP/images" "$TEMP/mount" "$TEMP/tree/kernel"
python3 "$HERE/stock_odin.py" "$ZIP" --extract-to "$TEMP/images"
SUPER="$TEMP/images/super.img"
if [[ "$(od -An -tx1 -N4 -- "$SUPER" | tr -d ' \n')" == 3aff26ed ]]; then
    simg2img "$SUPER" "$TEMP/super.raw"
    rm -- "$SUPER"
    SUPER="$TEMP/super.raw"
fi
lpdump "$SUPER" > "$TEMP/lpdump"
mapfile -t NAMES < <(awk '$1 == "Name:" {print $2}' "$TEMP/lpdump")
(( ${#NAMES[@]} )) || die "Could not read logical partition names"
for IMAGE in boot dt dtbo init_boot vendor_boot recovery; do
    if [[ -f "$TEMP/images/$IMAGE.img" ]]; then
        mv -- "$TEMP/images/$IMAGE.img" "$TEMP/tree/kernel/"
    fi
done

for PART in "${PARTITIONS[@]}"; do
    NAME=""
    for CANDIDATE in "${NAMES[@]}"; do
        if [[ "$CANDIDATE" == "$PART" || "$CANDIDATE" == "${PART}_a" ]]; then
            [[ -z "$NAME" ]] || die "Ambiguous logical partition: $PART"
            NAME="$CANDIDATE"
        fi
    done
    if [[ -z "$NAME" ]]; then
        case "$PART" in system|product|vendor|odm) die "Missing required partition: $PART" ;; esac
        continue
    fi
    echo "Exporting $PART and native Android labels"
    lpunpack -p "$NAME" "$SUPER" "$TEMP/images"
    IMG="$TEMP/images/$NAME.img"
    FS=()
    if [[ "$(od -An -tx1 -j1024 -N4 -- "$IMG" | tr -d ' \n')" == e0f5e1e2 ]]; then
        FS=(-t erofs -o ro,nosuid,nodev,noexec)
    elif [[ "$(od -An -tx1 -j1080 -N2 -- "$IMG" | tr -d ' \n')" == 53ef ]]; then
        FS=(-t ext4 -o ro,noload,nosuid,nodev,noexec)
    else
        die "Unknown filesystem in $NAME"
    fi
    LOOP_DIR="$(mktemp -d "$NATIVE_TMP/t2s.XXXXXX")"
    LINK="$LOOP_DIR/i"
    [[ "$(printf %s "$LINK" | wc -c)" -lt 64 ]] || die "Native loop hardlink path is too long"
    ln -- "$IMG" "$LINK"
    DEVICE="$(/system/bin/losetup -fsr "$LINK")"
    [[ "$DEVICE" =~ ^/dev/(block/)?loop[0-9]+$ ]] || die "Unexpected Android loop device: $DEVICE"
    LOOP="$DEVICE"
    /system/bin/mount "${FS[@]}" "$LOOP" "$TEMP/mount"
    if [[ "$PART" == system ]]; then
        grep -Fxq "ro.build.version.incremental=$BUILD" "$TEMP/mount/system/build.prop" ||
            die "System is not the expected $BUILD system-as-root image"
    fi
    if [[ "$PART" == product ]]; then
        [[ -s "$TEMP/mount/etc/build.prop" ]] || die "Product is missing its build properties"
    fi
    python3 "$HERE/../m2sxxx/export_partition.py" --content-only "$TEMP/mount" "$PART" "$TEMP/tree"
    unmount_image || die "Unable to safely release $PART"
    rm -- "$IMG"
    for META in fs_config file_context; do
        FILE="$TEMP/tree/$META-$PART"
        LC_ALL=C sort -o "$FILE" "$FILE"
    done
done
printf %s "$BUILD" > "$TEMP/tree/.extracted"
printf '%s\n' "$SHA" > "$TEMP/tree/.odin-zip.sha256"
chown -hR -P -- "$OWNER" "$TEMP/tree"
# Rename within out/fw; never overwrite another import.
mv -nT -- "$TEMP/tree" "$DEST"
[[ ! -e "$TEMP/tree" ]] || die "Another tree was published at $DEST"
echo "Prepared stock $BUILD at $DEST (no flash, no ROM build)"
