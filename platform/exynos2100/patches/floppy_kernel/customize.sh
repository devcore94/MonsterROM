if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

# Android 17 needs a 5.15 kernel, these images report that version to the BPF loader.
# boot and vendor_boot support all the exynos2100 devices, only dtbo is device specific.
# See ../floppy_bpf/README.md for the source and the patches.
for i in "boot" "vendor_boot" "dtbo"; do
    FILE="$MODPATH/$i.img"
    [ "$i" = "dtbo" ] && FILE="$MODPATH/dtbo_$TARGET_CODENAME.img"

    if [ ! -f "$FILE" ]; then
        ABORT "File not found: ${FILE//$SRC_DIR\//}"
        return 1
    fi

    LOG "- Replacing $i.img with $(basename "$FILE")"
    EVAL "cp -a \"$FILE\" \"$WORK_DIR/kernel/$i.img\"" || return 1
done

unset FILE
