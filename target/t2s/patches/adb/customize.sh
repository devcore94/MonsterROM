# Keep authenticated USB ADB available on release builds for first-boot diagnosis.
# Debug builds use the shared UN1CA ADB module.
if $DEBUG; then
    return 0
fi

LOG "- Enabling authenticated USB ADB before boot completion on t2s"

# Only the vendor's adb-only USB mode binds before sys.boot_completed.
# Drop the donor product default so it cannot override the vendor default.
SET_PROP "product" "persist.sys.usb.config" --delete || return 1
SET_PROP "vendor" "persist.sys.usb.config" "adb" || return 1

SET_PROP "system" "ro.adb.secure" "1" || return 1
SET_PROP "vendor" "ro.adb.secure" "1" || return 1
SET_PROP "system" "ro.logd.kernel" "true" || return 1
SET_PROP "system" "persist.log.semlevel" "0xFFFFFFFF" || return 1
