LOG_STEP_IN "- Setting FUSE passthrough"
SET_PROP "vendor" "persist.sys.fuse.passthrough.enable" "true"
LOG_STEP_OUT

LOG_STEP_IN "- Fixing vendor display props"
LCD_DENSITY="$(GET_PROP "vendor" "ro.sf.lcd_density")"
if [ "$LCD_DENSITY" ]; then
    SET_PROP "vendor" "ro.sf.init.lcd_density" "$LCD_DENSITY"
else
    ABORT "ro.sf.lcd_density prop not found in vendor"
    return 1
fi
LOG_STEP_OUT

LOG_STEP_IN "- Relocating t2s ueventd configuration"
DELETE_FROM_WORK_DIR "vendor" "ueventd.rc"
MISCS_TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"
TARGET_UEVENTD="$FW_DIR/$MISCS_TARGET_FIRMWARE_PATH/vendor/ueventd.rc"
if [ ! -f "$TARGET_UEVENTD" ]; then
    ABORT "Missing target vendor ueventd.rc"
    return 1
fi
mkdir -p "$WORK_DIR/vendor/etc"
cp -a "$TARGET_UEVENTD" "$WORK_DIR/vendor/etc/ueventd.rc" || return 1
SET_METADATA "vendor" "etc/ueventd.rc" "0" "0" "0644" "u:object_r:vendor_configs_file:s0" || return 1
unset MISCS_TARGET_FIRMWARE_PATH TARGET_UEVENTD LCD_DENSITY
LOG_STEP_OUT
