LOG "- Installing the One UI 9.5 kernel"

if [ ! -f "$MODPATH/Image.gz" ]; then
    ABORT "Missing Exynos 2100 kernel Image.gz. Build it first via platform/exynos2100/patches/kernel/source/rebuild.sh"
fi

mkdir -p "$TMP_DIR"
KERNEL_DIR="$(mktemp -d "$TMP_DIR/floppy.XXXXXXXX")" || ABORT
EVAL "unpack_bootimg --boot_img "$WORK_DIR/kernel/boot.img" --out "$KERNEL_DIR" --format mkbootimg -0 > "$KERNEL_DIR/args"" || ABORT
EVAL "gzip -dc "$MODPATH/Image.gz" > "$KERNEL_DIR/kernel"" || ABORT
EVAL "xargs -0 -a "$KERNEL_DIR/args" mkbootimg --output "$KERNEL_DIR/boot.img"" || ABORT
EVAL "mv "$KERNEL_DIR/boot.img" "$WORK_DIR/kernel/boot.img"" || ABORT
EVAL "rm -rf "$KERNEL_DIR""

unset KERNEL_DIR

DTBO_IMG="$MODPATH/dtbo-$TARGET_CODENAME.img"
if [ ! -f "$DTBO_IMG" ] && [ -f "$MODPATH/dtbo.img" ]; then
    DTBO_IMG="$MODPATH/dtbo.img"
fi
if [ -f "$DTBO_IMG" ]; then
    LOG "- Updating dtbo.img ($TARGET_CODENAME)"
    cp -f "$DTBO_IMG" "$WORK_DIR/kernel/dtbo.img" || ABORT
else
    ABORT "Missing dtbo image for $TARGET_CODENAME ($MODPATH/dtbo-$TARGET_CODENAME.img)"
fi
unset DTBO_IMG

if [ -f "$WORK_DIR/kernel/vendor_boot.img" ] && [ -d "$MODPATH/vendor/lib/modules" ]; then
    LOG "- Updating vendor_boot.img ramdisk modules and dtb"
    VB_DIR="$(mktemp -d "$TMP_DIR/vboot.XXXXXXXX")" || ABORT
    mkdir -p "$VB_DIR/rd"
    EVAL "unpack_bootimg --boot_img "$WORK_DIR/kernel/vendor_boot.img" --out "$VB_DIR" --format mkbootimg -0 > "$VB_DIR/args"" || ABORT
    (cd "$VB_DIR/rd" && gzip -dc ../vendor_ramdisk | cpio -idmu 2>/dev/null) || ABORT
    if [ -f "$MODPATH/dtb.img" ]; then
        cp -f "$MODPATH/dtb.img" "$VB_DIR/dtb" || ABORT
    fi
    rm -f "$VB_DIR/rd/lib/modules/"*.ko
    cp -a "$MODPATH/vendor/lib/modules/"*.ko "$VB_DIR/rd/lib/modules/" || ABORT
    if [ -f "$MODPATH/modules.load" ]; then
        cp -f "$MODPATH/modules.load" "$VB_DIR/rd/lib/modules/modules.load" || ABORT
    fi
    KVER="$(gzip -dc "$MODPATH/Image.gz" | grep -a -m1 -oE 'Linux version [0-9]+\.[0-9]+\.[0-9]+' | cut -d' ' -f3)"
    [ -n "$KVER" ] || ABORT "Failed to detect kernel version from Image.gz"
    mkdir -p "$VB_DIR/dep/lib/modules/$KVER"
    cp -a "$MODPATH/vendor/lib/modules/"*.ko "$VB_DIR/dep/lib/modules/$KVER/" || ABORT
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

for f in "$MODPATH/vendor/lib/modules"/*; do
    [ -f "$f" ] || continue
    BASE="$(basename "$f")"
    LABEL="u:object_r:vendor_file:s0"
    [[ "$BASE" == "incrementalfs.ko" ]] && LABEL="u:object_r:vendor_incremental_module:s0"
    SET_METADATA "vendor" "lib/modules/$BASE" 0 0 644 "$LABEL"
done
unset f BASE LABEL
