# Keep authenticated USB ADB available on release builds for first-boot diagnosis.
# Debug builds use the shared UN1CA ADB module.
if $DEBUG; then
    return 0
fi

LOG "- Enabling authenticated USB ADB for the t2s release build"

# Add adb to the partition property that currently owns the USB configuration.
for ADB_PARTITION in system product odm odm_dlkm system_dlkm vendor vendor_dlkm; do
    ADB_USB_CONFIG="$(GET_PROP "$ADB_PARTITION" "persist.sys.usb.config")"
    [ -n "$ADB_USB_CONFIG" ] || continue
    case ",$ADB_USB_CONFIG," in
        *,adb,*) continue ;;
    esac
    [ "$ADB_USB_CONFIG" != "none" ] || ADB_USB_CONFIG=""
    SET_PROP "$ADB_PARTITION" "persist.sys.usb.config" "${ADB_USB_CONFIG:+$ADB_USB_CONFIG,}adb" || return 1
done

# Preserve USB RSA authorization and keep the release build non-rootable.
SET_PROP "system" "ro.adb.secure" "1" || return 1
SET_PROP "vendor" "ro.adb.secure" "1" || return 1

# Retain kernel and Samsung logs for diagnosis of the current boot failure.
SET_PROP "system" "ro.logd.kernel" "true" || return 1
SET_PROP "system" "persist.log.semlevel" "0xFFFFFFFF" || return 1

unset ADB_PARTITION ADB_USB_CONFIG
