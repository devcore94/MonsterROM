if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

if [ "$TARGET_CODENAME" != "p3s" ] || [ "$TARGET_PLATFORM" != "exynos2100" ]; then
    ABORT "Floppy BPF compatibility profile is only valid for p3s/exynos2100"
    return 1
fi

if [ ! -d "$WORK_DIR/vendor" ]; then
    ABORT "Vendor work directory is missing"
    return 1
fi

# Floppy AnyKernel reads this at install time; it cannot change an active kernel.
FKDEF_FILE="$WORK_DIR/vendor/etc/fkdef"
if [ -L "$FKDEF_FILE" ] || { [ -e "$FKDEF_FILE" ] && [ ! -f "$FKDEF_FILE" ]; }; then
    ABORT "Unexpected /vendor/etc/fkdef type"
    return 1
fi

mkdir -p "$(dirname "$FKDEF_FILE")" || return 1
if [ ! -f "$FKDEF_FILE" ]; then
    : > "$FKDEF_FILE" || return 1
fi

# Keep unrelated Floppy defaults while replacing stale or duplicate BPF modes.
sed -i "/uname_bpf_spoof=/d" "$FKDEF_FILE" || return 1
printf "%s\n" uname_bpf_spoof=2 >> "$FKDEF_FILE" || return 1
SET_METADATA "vendor" "etc/fkdef" 0 0 644 "u:object_r:vendor_configs_file:s0"

LOG "- Selecting Floppy full BPF mode 2 for the SDK 37 donor"
unset FKDEF_FILE
