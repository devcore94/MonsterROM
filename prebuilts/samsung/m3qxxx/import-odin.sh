#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD=S948BXXU6ZZKU

die()
{
    echo "$*" >&2
    exit 1
}

if [[ "$#" == 2 && "$1" == --inspect ]]; then
    exec python3 "$HERE/odin_zip.py" inspect "$2"
fi
OWNER=""
MODE="${MONSTERROM_METADATA_ONLY:-0}"
[[ "$MODE" == 0 || "$MODE" == 1 ]] || die "MONSTERROM_METADATA_ONLY must be 0 or 1"
if [[ "${1:-}" == --termux ]]; then
    die "Android FUSE returns host SELinux labels. Validate a native EROFS test mount before using --termux-native."
fi
if [[ "${1:-}" == --termux-native ]]; then
    [[ "$#" == 4 && "$2" =~ ^[1-9][0-9]*:[1-9][0-9]*$ ]] ||
        die "Usage: $0 --termux-native APP_UID:APP_GID ZIP_SHA256 Odin.zip"
    [[ "$(id -u)" == 0 && -x /system/bin/umount ]] ||
        die "--termux-native requires a real Android root shell, not PRoot"
    OWNER="$2"
    shift 2
fi
if [[ "$#" != 2 || ! "$1" =~ ^[0-9A-Fa-f]{64}$ ]]; then
    echo "Usage: $0 --inspect Odin.zip | [--termux-native APP_UID:APP_GID] ZIP_SHA256 Odin.zip" >&2
    exit 2
fi
: "${FW_DIR:?Set FW_DIR to your project out/fw directory or source buildenv.sh t2s first}"
SHA="${1,,}"
ODIN="$(realpath -e -- "$2")"
DEST="$FW_DIR/SM-S948B_EUX"
if [[ "$MODE" == 1 ]]; then
    [[ -n "$OWNER" ]] || die "Metadata-only recovery requires --termux-native"
    [[ -d "$DEST" && ! -L "$DEST" &&
          "$(cat "$DEST/.extracted" 2>/dev/null)" == "$BUILD" &&
          "$(cat "$DEST/.odin-zip.sha256" 2>/dev/null)" == "$SHA" ]] ||
        die "Metadata-only recovery needs an existing donor tree from this exact Odin ZIP"
    DEST+="_native_metadata"
fi
python3 "$HERE/odin_zip.py" inspect "$ODIN"
command -v flock >/dev/null || die "Required tool missing: flock"
mkdir -p "$FW_DIR"
exec 9>"$FW_DIR/.m3q-import.lock"
flock 9
PARTITIONS=(system system_ext product vendor odm)
check_contexts()
{
    local PART CTX
    for PART in "${PARTITIONS[@]}"; do
        CTX="$1/file_context-$PART"
        [[ -s "$CTX" ]] || die "Missing or empty donor labels for $PART at $1"
        if awk '$NF == "u:object_r:fuse:s0" { bad=1; exit } END { exit !bad }' "$CTX"; then
            die "Cached donor labels for $PART are Android FUSE host labels. Preserve this tree for reference; import again into a separate path."
        fi
    done
}

if [[ -e "$DEST" || -L "$DEST" ]]; then
    if [[ ! -L "$DEST" && "$(cat "$DEST/.extracted" 2>/dev/null)" == "$BUILD" &&
          "$(cat "$DEST/.odin-zip.sha256" 2>/dev/null)" == "$SHA" ]]; then
        check_contexts "$DEST"
        echo "The $BUILD source is already prepared at $DEST"
        exit 0
    fi
    die "A different or incomplete firmware tree exists at $DEST; move it aside"
fi
for TOOL in lz4 simg2img lpunpack mountpoint; do
    command -v "$TOOL" >/dev/null || die "Required tool missing: $TOOL"
done
COPY_FLAGS=()
LOOP=""
LOOP_DIR=""
native_mount()
{
    local LINK BYTES
    # Toybox canonicalizes the input before storing it in lo_file_name.
    # A hardlink in private Termux tmp gives it a genuinely short path.
    if [[ -z "$LOOP_DIR" ]]; then
        LOOP_DIR="$(mktemp -d "$NATIVE_TMP/m3q.XXXXXX")" || return 1
    fi
    LINK="$LOOP_DIR/i"
    BYTES="$(printf %s "$LINK" | wc -c)"
    [[ "$BYTES" -lt 64 ]] || die "Termux tmp path is too long for Android losetup: $LINK"
    ln -- "$1" "$LINK" || die "Cannot make the short loop hardlink; keep the import on the Termux data filesystem"
    LOOP="$(/system/bin/losetup -fsr "$LINK")" || return 1
    [[ "$LOOP" =~ ^/dev/(block/)?loop[0-9]+$ ]] || die "Unexpected Android loop device: $LOOP"
    /system/bin/mount -t erofs -o ro,nosuid,nodev,noexec "$LOOP" "$2"
}

native_unmount()
{
    if mountpoint -q "$1"; then
        # Toybox normally detaches loops itself; keep ownership of this one
        # until the explicit losetup cleanup below.
        /system/bin/umount -D "$1" || return 1
    fi
    if [[ "$LOOP" =~ ^/dev/(block/)?loop[0-9]+$ ]]; then
        /system/bin/losetup -d "$LOOP" || return 1
    fi
    LOOP=""
    if [[ -n "$LOOP_DIR" ]]; then
        rm -f -- "$LOOP_DIR/i"
    fi
}

if [[ -n "$OWNER" ]]; then
    for TOOL in losetup mount umount; do
        [[ -x "/system/bin/$TOOL" ]] || die "Missing Android /system/bin/$TOOL"
    done
    NATIVE_TMP="$(realpath -e -- "$(dirname -- "$BASH")/../tmp")" ||
        die "Missing private Termux temporary directory"
    [[ -d "$NATIVE_TMP" && -w "$NATIVE_TMP" ]] || die "Termux temporary directory is not writable"
    grep -qw erofs /proc/filesystems || die "Kernel EROFS support is not available"
    MOUNT=(native_mount)
    UNMOUNT=(native_unmount)
    if [[ "$MODE" == 1 ]]; then
        COPY_FLAGS=(--metadata-only)
    else
        COPY_FLAGS=(--content-only)
    fi
else
    MOUNTER="$(command -v erofsfuse || command -v fuse.erofs)" ||
        die "Missing EROFS FUSE mounter (erofsfuse or fuse.erofs)"
    MOUNT=("$MOUNTER")
    if command -v fusermount3 >/dev/null; then
        UNMOUNT=(fusermount3 -u)
    elif command -v fusermount >/dev/null; then
        UNMOUNT=(fusermount -u)
    else
        die "Missing fusermount3 or fusermount"
    fi
    [[ -c /dev/fuse ]] || die "A Linux host with /dev/fuse is required for FUSE export"
    command -v rsync >/dev/null || die "Required tool missing: rsync"
fi
ACTUAL="$(sha256sum < "$ODIN")"
[[ "${ACTUAL%% *}" == "$SHA" ]] || die "SHA-256 mismatch: $ODIN"

TEMP="$(mktemp -d "$FW_DIR/.m3q-XXXXXX")"
cleanup()
{
    if [[ -n "$LOOP_DIR" || -n "$LOOP" ]] || mountpoint -q "$TEMP/mount"; then
        "${UNMOUNT[@]}" "$TEMP/mount" || return 1
    fi
    if [[ -n "$LOOP_DIR" ]]; then
        rmdir -- "$LOOP_DIR" || return 1
    fi
    rm -rf -- "$TEMP"
}
trap cleanup EXIT
mkdir "$TEMP/mount" "$TEMP/tree"
echo "Streaming $BUILD super image"
python3 "$HERE/odin_zip.py" stream-super "$ODIN" | lz4 -dc > "$TEMP/super.sparse"
simg2img "$TEMP/super.sparse" "$TEMP/super.img"
rm "$TEMP/super.sparse"

# Export donor userspace and vendor/ODM reference data. Do not select the
# Ultra's vendor, ODM, boot or modem as the target phone's firmware.
for PART in "${PARTITIONS[@]}"; do
    echo "Exporting $PART and Android filesystem metadata"
    lpunpack -p "${PART}_a" "$TEMP/super.img" "$TEMP"
    "${MOUNT[@]}" "$TEMP/${PART}_a.img" "$TEMP/mount"
    case "$PART" in
        system)
            grep -Fxq "ro.build.version.incremental=$BUILD" "$TEMP/mount/system/build.prop" ||
                die "System build is not $BUILD"
            grep -Fxq 'ro.build.version.oneui=90500' "$TEMP/mount/system/build.prop" ||
                die "System does not report One UI 9.5"
            ;;
        odm)
            grep -Fxq 'ro.product.odm.device=m3q' "$TEMP/mount/etc/build.prop" ||
                die "ODM does not report the S26 Ultra donor device m3q"
            ;;
    esac
    python3 "$HERE/../m2sxxx/export_partition.py" "${COPY_FLAGS[@]}" "$TEMP/mount" "$PART" "$TEMP/tree"
    "${UNMOUNT[@]}" "$TEMP/mount"
    rm "$TEMP/${PART}_a.img"
    LC_ALL=C sort -o "$TEMP/tree/fs_config-$PART" "$TEMP/tree/fs_config-$PART"
    LC_ALL=C sort -o "$TEMP/tree/file_context-$PART" "$TEMP/tree/file_context-$PART"
done

check_contexts "$TEMP/tree"

printf '%s' "$BUILD" > "$TEMP/tree/.extracted"
printf '%s\n' "$SHA" > "$TEMP/tree/.odin-zip.sha256"
if [[ -n "$OWNER" ]]; then
    # The manifest already holds the original Android ownership. Make the
    # exported files usable by Termux without following donor symlinks.
    chown -hR -P -- "$OWNER" "$TEMP/tree"
fi
mv -T "$TEMP/tree" "$DEST"
if [[ "$MODE" == 1 ]]; then
    echo "Prepared native metadata for $BUILD at $DEST (old donor tree unchanged)"
else
    echo "Prepared $BUILD at $DEST (donor only; no t2s build has run)"
fi
