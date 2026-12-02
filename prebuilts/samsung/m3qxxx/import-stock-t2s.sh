#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD=G996BXXSJHZC2
MODEL=SM-G996B_AUT
PARTITIONS=(system system_ext product vendor odm vendor_dlkm odm_dlkm system_dlkm)
PARSER_FLAGS=()
EXPORT_FLAGS=(--content-only)
MIN_KIB=33554432
if [[ "${1:-}" == --fe-arm32 ]]; then
    BUILD=G990EXXSOHZH4
    MODEL=SM-G990E_THL
    PARTITIONS=(system)
    PARSER_FLAGS=(--fe-arm32)
    EXPORT_FLAGS=(--native32-only)
    MIN_KIB=25165824
    shift
fi
die() { echo "$*" >&2; exit 1; }

if [[ "$#" == 2 && "$1" == --inspect ]]; then
    exec python3 "$HERE/stock_odin.py" "${PARSER_FLAGS[@]}" "$2"
fi
[[ "$#" == 4 && "$1" == --termux-native && "$2" =~ ^[1-9][0-9]*:[1-9][0-9]*$ &&
   "$3" =~ ^[0-9a-fA-F]{64}$ ]] ||
    die "Usage: $0 [--fe-arm32] {--inspect Odin.zip | --termux-native APP_UID:APP_GID ZIP_SHA256 Odin.zip}"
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
DEST="$FW_DIR/$MODEL"
if [[ "$MODEL" == SM-G990E_THL ]]; then
    DEST+="_arm32"
fi
exec 9>"$FW_DIR/.$MODEL-import.lock"
flock 9

if [[ -e "$DEST" || -L "$DEST" ]]; then
    if [[ ! -L "$DEST" && "$(cat "$DEST/.extracted" 2>/dev/null)" == "$BUILD" &&
          "$(cat "$DEST/.odin-zip.sha256" 2>/dev/null)" == "$SHA" &&
          -s "$DEST/file_context-system" && -s "$DEST/fs_config-system" &&
          -s "$DEST/system/system/build.prop" ]]; then
        if [[ "$MODEL" == SM-G990E_THL ]]; then
            [[ -d "$DEST/system/system/lib" && -s "$DEST/.native32-subset" ]] ||
                die "Existing FE input is missing its ARM32 subset receipt"
        else
            [[ -s "$DEST/kernel/boot.img" && -s "$DEST/file_context-vendor" &&
               -s "$DEST/file_context-odm" && -s "$DEST/product/etc/build.prop" ]] ||
                die "Existing S21+ input is incomplete"
        fi
        echo "Already imported: $DEST"
        exit 0
    fi
    die "Will not replace existing firmware: $DEST"
fi
python3 "$HERE/stock_odin.py" "${PARSER_FLAGS[@]}" "$ZIP"
FREE="$(df -Pk -- "$FW_DIR" | awk 'END {print $4}')"
[[ "$FREE" =~ ^[0-9]+$ && "$FREE" -ge "$MIN_KIB" ]] ||
    die "Need at least $((MIN_KIB / 1048576)) GiB free in $FW_DIR before starting"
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
python3 "$HERE/stock_odin.py" "${PARSER_FLAGS[@]}" "$ZIP" --extract-to "$TEMP/images"
unsparse()
{
    local IMAGE="$1" RAW="$1.raw"
    if [[ "$(od -An -tx1 -N4 -- "$IMAGE" | tr -d ' \n')" == 3aff26ed ]]; then
        simg2img "$IMAGE" "$RAW"
        mv -- "$RAW" "$IMAGE"
    fi
}
SUPER="$TEMP/images/super.img"
NAMES=()
if [[ -f "$SUPER" ]]; then
    unsparse "$SUPER"
    lpdump "$SUPER" > "$TEMP/lpdump"
    mapfile -t NAMES < <(awk '$1 == "Name:" {print $2}' "$TEMP/lpdump")
    (( ${#NAMES[@]} )) || die "Could not read logical partition names"
elif [[ "$MODEL" == SM-G990E_THL && -f "$TEMP/images/system.img" ]]; then
    unsparse "$TEMP/images/system.img"
    NAMES=(system)
else
    die "Missing usable AP image"
fi
if [[ "$MODEL" == SM-G996B_AUT ]]; then
    for IMAGE in boot dt dtbo init_boot vendor_boot recovery; do
        if [[ -f "$TEMP/images/$IMAGE.img" ]]; then
            mv -- "$TEMP/images/$IMAGE.img" "$TEMP/tree/kernel/"
        fi
    done
else
    rmdir "$TEMP/tree/kernel"
fi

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
    if [[ -f "$SUPER" ]]; then
        lpunpack -p "$NAME" "$SUPER" "$TEMP/images"
    fi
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
    python3 "$HERE/../m2sxxx/export_partition.py" "${EXPORT_FLAGS[@]}" "$TEMP/mount" "$PART" "$TEMP/tree"
    unmount_image || die "Unable to safely release $PART"
    rm -- "$IMG"
    for META in fs_config file_context; do
        FILE="$TEMP/tree/$META-$PART"
        LC_ALL=C sort -o "$FILE" "$FILE"
    done
done
if [[ "$MODEL" == SM-G990E_THL ]]; then
    printf '%s\n' 'system-native32-v1' > "$TEMP/tree/.native32-subset"
fi
printf %s "$BUILD" > "$TEMP/tree/.extracted"
printf '%s\n' "$SHA" > "$TEMP/tree/.odin-zip.sha256"
chown -hR -P -- "$OWNER" "$TEMP/tree"
# Rename within out/fw; never overwrite another import.
mv -nT -- "$TEMP/tree" "$DEST"
[[ ! -e "$TEMP/tree" ]] || die "Another tree was published at $DEST"
echo "Prepared stock $BUILD at $DEST (no flash, no ROM build)"
