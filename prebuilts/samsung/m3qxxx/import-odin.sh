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
if [[ -n "$OWNER" ]]; then
    command -v mount >/dev/null || die "Missing Termux util-linux mount"
    grep -qw erofs /proc/filesystems || die "Kernel EROFS support is not available"
    MOUNT=(mount -n -t erofs -o loop,ro,nosuid,nodev,noexec)
    UNMOUNT=(umount -n)
    COPY_FLAGS=(--content-only)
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
    if mountpoint -q "$TEMP/mount"; then
        "${UNMOUNT[@]}" "$TEMP/mount" || return 1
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
    python3 "$HERE/../m2sxxx/export_partition.py" "${COPY_FLAGS[@]}" "$TEMP/mount" "$PART" "$TEMP/tree"
    "${UNMOUNT[@]}" "$TEMP/mount"
    rm "$TEMP/${PART}_a.img"
    LC_ALL=C sort -o "$TEMP/tree/fs_config-$PART" "$TEMP/tree/fs_config-$PART"
    LC_ALL=C sort -o "$TEMP/tree/file_context-$PART" "$TEMP/tree/file_context-$PART"
done

check_contexts "$TEMP/tree"

grep -Fxq "ro.build.version.incremental=$BUILD" "$TEMP/tree/system/system/build.prop" ||
    die "System build is not $BUILD"
grep -Fxq 'ro.build.version.oneui=90500' "$TEMP/tree/system/system/build.prop" ||
    die "System does not report One UI 9.5"
grep -Fxq 'ro.product.odm.device=m3q' "$TEMP/tree/odm/etc/build.prop" ||
    die "ODM does not report the S26 Ultra donor device m3q"
printf '%s' "$BUILD" > "$TEMP/tree/.extracted"
printf '%s\n' "$SHA" > "$TEMP/tree/.odin-zip.sha256"
if [[ -n "$OWNER" ]]; then
    # The manifest already holds the original Android ownership. Make the
    # exported files usable by Termux without following donor symlinks.
    chown -hR -P -- "$OWNER" "$TEMP/tree"
fi
mv -T "$TEMP/tree" "$DEST"
echo "Prepared $BUILD at $DEST (donor only; no t2s build has run)"
