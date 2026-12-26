LOG "- Installing the One UI 9.5 kernel"

KERNEL_OUT="$MODPATH"
if [ ! -f "$KERNEL_OUT/Image.gz" ]; then
    KERNEL_REPO="${FLOPPY_SOURCE:-https://github.com/aaronthetechie1/flop_exynos2100_kernel-5.10.git}"
    KERNEL_REF="${FLOPPY_REF:-refs/heads/monsterrom-oneui95}"
    KERNEL_OUT="$OUT_DIR/kernel_exynos2100"

    CLANG_DIR="${KERNEL_CLANG_DIR:-}"
    if [ -z "$CLANG_DIR" ]; then
        for d in "$HOME/clang-r596125" "/home/aaron_pc/clang-r596125" "$TOOLS_DIR/clang-r596125"; do
            if [ -x "$d/bin/clang" ]; then
                CLANG_DIR="$d"
                break
            fi
        done
    fi

    LATEST_REV="$(git ls-remote "$KERNEL_REPO" "$KERNEL_REF" 2>/dev/null | cut -f1 | head -n 1 || true)"
    CUR_REV=""
    [ -f "$KERNEL_OUT/.rev" ] && CUR_REV="$(cat "$KERNEL_OUT/.rev")"

    if [ ! -f "$KERNEL_OUT/Image.gz" ] || { [ -n "$LATEST_REV" ] && [[ "$CUR_REV" != "$LATEST_REV" ]]; }; then
        [ -n "$CLANG_DIR" ] || ABORT "Missing Android clang-r596125 toolchain (set KERNEL_CLANG_DIR)"
        LOG "- Building latest FloppyKernel from $KERNEL_REPO ($KERNEL_REF)"
        FLOPPY_SOURCE="$KERNEL_REPO" FLOPPY_REF="$KERNEL_REF" FLOPPY_REV="$LATEST_REV" \
            bash "$MODPATH/source/rebuild.sh" "$CLANG_DIR" "$KERNEL_OUT" || ABORT "FloppyKernel build failed"
    else
        LOG "- Using cached FloppyKernel (${CUR_REV:0:10})"
    fi
    unset KERNEL_REPO KERNEL_REF CLANG_DIR LATEST_REV CUR_REV
fi

mkdir -p "$TMP_DIR"
KERNEL_DIR="$(mktemp -d "$TMP_DIR/floppy.XXXXXXXX")" || ABORT
EVAL "unpack_bootimg --boot_img "$WORK_DIR/kernel/boot.img" --out "$KERNEL_DIR" --format mkbootimg -0 > "$KERNEL_DIR/args"" || ABORT
EVAL "gzip -dc "$KERNEL_OUT/Image.gz" > "$KERNEL_DIR/kernel"" || ABORT
readarray -d '' KERNEL_ARGS < "$KERNEL_DIR/args"
EVAL "mkbootimg \"\${KERNEL_ARGS[@]}\" --os_version 16.0.0 --os_patch_level 2025-11 --output \"$KERNEL_DIR/boot.img\"" || ABORT
unset KERNEL_ARGS
EVAL "mv "$KERNEL_DIR/boot.img" "$WORK_DIR/kernel/boot.img"" || ABORT
EVAL "rm -rf "$KERNEL_DIR""

unset KERNEL_DIR

DTBO_IMG="$KERNEL_OUT/dtbo-$TARGET_CODENAME.img"
if [ ! -f "$DTBO_IMG" ] && [ -f "$KERNEL_OUT/dtbo.img" ]; then
    DTBO_IMG="$KERNEL_OUT/dtbo.img"
fi
if [ -f "$DTBO_IMG" ]; then
    LOG "- Updating dtbo.img ($TARGET_CODENAME)"
    cp -f "$DTBO_IMG" "$WORK_DIR/kernel/dtbo.img" || ABORT
else
    ABORT "Missing dtbo image for $TARGET_CODENAME ($DTBO_IMG)"
fi
unset DTBO_IMG

if [ -f "$WORK_DIR/kernel/vendor_boot.img" ] && [ -d "$KERNEL_OUT/vendor/lib/modules" ]; then
    LOG "- Updating vendor_boot.img ramdisk modules and dtb"
    VB_DIR="$(mktemp -d "$TMP_DIR/vboot.XXXXXXXX")" || ABORT
    mkdir -p "$VB_DIR/rd"
    EVAL "unpack_bootimg --boot_img "$WORK_DIR/kernel/vendor_boot.img" --out "$VB_DIR" --format mkbootimg -0 > "$VB_DIR/args"" || ABORT
    (cd "$VB_DIR/rd" && gzip -dc ../vendor_ramdisk | cpio -idmu 2>/dev/null) || ABORT
    if [ -f "$KERNEL_OUT/dtb.img" ]; then
        cp -f "$KERNEL_OUT/dtb.img" "$VB_DIR/dtb" || ABORT
    fi
    rm -f "$VB_DIR/rd/lib/modules/"*.ko
    cp -a "$KERNEL_OUT/vendor/lib/modules/"*.ko "$VB_DIR/rd/lib/modules/" || ABORT
    if [ -f "$KERNEL_OUT/modules.load" ]; then
        cp -f "$KERNEL_OUT/modules.load" "$VB_DIR/rd/lib/modules/modules.load" || ABORT
    fi
    KVER="$(gzip -dc "$KERNEL_OUT/Image.gz" | grep -a -m1 -oE 'Linux version [0-9]+\.[0-9]+\.[0-9]+' | cut -d' ' -f3)"
    [ -n "$KVER" ] || ABORT "Failed to detect kernel version from Image.gz"
    mkdir -p "$VB_DIR/dep/lib/modules/$KVER"
    cp -a "$KERNEL_OUT/vendor/lib/modules/"*.ko "$VB_DIR/dep/lib/modules/$KVER/" || ABORT
    /usr/sbin/depmod -b "$VB_DIR/dep" "$KVER" || ABORT
    sed 's|\([^: ]*\.ko\)|/lib/modules/\1|g' "$VB_DIR/dep/lib/modules/$KVER/modules.dep" > "$VB_DIR/rd/lib/modules/modules.dep" || ABORT
    cp -f "$VB_DIR/dep/lib/modules/$KVER/modules.alias" "$VB_DIR/rd/lib/modules/modules.alias" || ABORT
    cp -f "$VB_DIR/dep/lib/modules/$KVER/modules.softdep" "$VB_DIR/rd/lib/modules/modules.softdep" || ABORT
    if [ -d "$WORK_DIR/vendor/lib/modules" ]; then
        sed 's|\([^: ]*\.ko\)|/vendor/lib/modules/\1|g' "$VB_DIR/dep/lib/modules/$KVER/modules.dep" > "$WORK_DIR/vendor/lib/modules/modules.dep" || ABORT
        cp -f "$VB_DIR/dep/lib/modules/$KVER/modules.alias" "$WORK_DIR/vendor/lib/modules/modules.alias" || ABORT
        cp -f "$VB_DIR/dep/lib/modules/$KVER/modules.softdep" "$WORK_DIR/vendor/lib/modules/modules.softdep" || ABORT
    fi
    unset KVER
    (cd "$VB_DIR/rd" && find . | sort | cpio -o -H newc --quiet | gzip -9 > ../vendor_ramdisk) || ABORT
    EVAL "xargs -0 -a "$VB_DIR/args" mkbootimg --vendor_boot "$VB_DIR/vendor_boot.img"" || ABORT
    EVAL "mv "$VB_DIR/vendor_boot.img" "$WORK_DIR/kernel/vendor_boot.img"" || ABORT
    EVAL "rm -rf "$VB_DIR""
    unset VB_DIR
fi

for f in "$KERNEL_OUT/vendor/lib/modules"/*; do
    [ -f "$f" ] || continue
    BASE="$(basename "$f")"
    LABEL="u:object_r:vendor_file:s0"
    [[ "$BASE" == "incrementalfs.ko" ]] && LABEL="u:object_r:vendor_incremental_module:s0"
    SET_METADATA "vendor" "lib/modules/$BASE" 0 0 644 "$LABEL"
done
unset f BASE LABEL KERNEL_OUT
