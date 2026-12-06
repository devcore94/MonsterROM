# Keep the donor One UI framework on the t2s system and product identity.
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"
TARGET_SYSTEM_BUILD_PROP="$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/build.prop"
TARGET_SYSTEM_EXT_BUILD_PROP="$FW_DIR/$TARGET_FIRMWARE_PATH/system_ext/etc/build.prop"
if [ ! -f "$TARGET_SYSTEM_EXT_BUILD_PROP" ]; then
    TARGET_SYSTEM_EXT_BUILD_PROP="$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/system_ext/etc/build.prop"
fi
TARGET_PRODUCT_BUILD_PROP="$FW_DIR/$TARGET_FIRMWARE_PATH/product/etc/build.prop"
TARGET_VENDOR_BUILD_PROP="$FW_DIR/$TARGET_FIRMWARE_PATH/vendor/build.prop"

for TARGET_BUILD_PROP in "$TARGET_SYSTEM_BUILD_PROP" "$TARGET_SYSTEM_EXT_BUILD_PROP" \
        "$TARGET_PRODUCT_BUILD_PROP" "$TARGET_VENDOR_BUILD_PROP"; do
    if [ ! -f "$TARGET_BUILD_PROP" ]; then
        ABORT "Missing target identity properties: ${TARGET_BUILD_PROP//$SRC_DIR\//}"
        return 1
    fi
done

for PARTITION in system system_ext product; do
    case "$PARTITION" in
        system) TARGET_BUILD_PROP="$TARGET_SYSTEM_BUILD_PROP" ;;
        system_ext) TARGET_BUILD_PROP="$TARGET_SYSTEM_EXT_BUILD_PROP" ;;
        product) TARGET_BUILD_PROP="$TARGET_PRODUCT_BUILD_PROP" ;;
    esac
    for PROP in brand device manufacturer model name; do
        PROP_NAME="ro.product.$PARTITION.$PROP"
        PROP_VALUE="$(GET_PROP "$TARGET_BUILD_PROP" "$PROP_NAME")"
        if [ -z "$PROP_VALUE" ]; then
            ABORT "Missing target identity property $PROP_NAME"
            return 1
        fi

        SET_PROP "$PARTITION" "$PROP_NAME" "$PROP_VALUE" || return 1
    done
done

# The unqualified alias must resolve to the t2s vendor device instead of m3q.
TARGET_DEVICE="$(GET_PROP "$TARGET_VENDOR_BUILD_PROP" "ro.product.vendor.device")"
TARGET_BUILD_PRODUCT="$(GET_PROP "$TARGET_SYSTEM_BUILD_PROP" "ro.build.product")"
if [ -z "$TARGET_DEVICE" ] || [ -z "$TARGET_BUILD_PRODUCT" ]; then
    ABORT "Missing target device or build product identity"
    return 1
fi
SET_PROP "system" "ro.product.device" "$TARGET_DEVICE" || return 1
SET_PROP "system" "ro.build.product" "$TARGET_BUILD_PRODUCT" || return 1

# Galaxy Store filters these One UI packages by the framework-visible model.
# Present the S948B donor model to framework apps while keeping the t2s vendor,
# ODM, board, and product-device identities intact for native compatibility.
if [[ "$SOURCE_FIRMWARE" == SM-S948B/* ]]; then
    SET_PROP "system" "ro.product.model" "SM-S948B" || return 1
fi

unset TARGET_FIRMWARE_PATH TARGET_SYSTEM_BUILD_PROP TARGET_SYSTEM_EXT_BUILD_PROP TARGET_PRODUCT_BUILD_PROP TARGET_VENDOR_BUILD_PROP
unset TARGET_BUILD_PROP PARTITION PROP PROP_NAME PROP_VALUE TARGET_DEVICE TARGET_BUILD_PRODUCT

# The t2s macloader writes this property during Wi-Fi initialization.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    if $TARGET_OS_BUILD_SYSTEM_EXT_PARTITION; then
        TARGET_SYSTEM_EXT_SELINUX_DIR="$WORK_DIR/system_ext/etc/selinux"
    else
        TARGET_SYSTEM_EXT_SELINUX_DIR="$WORK_DIR/system/system/system_ext/etc/selinux"
    fi
    TARGET_WIFI_SAP_PATCH="$MODPATH/selinux/0001-Restore-wifi-sap-property-context.patch"
    LOG "- Restoring the t2s Wi-Fi hotspot property context"
    if ! LC_ALL=C git apply --check --directory="$TARGET_SYSTEM_EXT_SELINUX_DIR" --unsafe-paths "$TARGET_WIFI_SAP_PATCH"; then
        ABORT "t2s Wi-Fi property context patch does not apply"
        return 1
    fi
    LC_ALL=C git apply --verbose --directory="$TARGET_SYSTEM_EXT_SELINUX_DIR" --unsafe-paths "$TARGET_WIFI_SAP_PATCH" || return 1
    unset TARGET_SYSTEM_EXT_SELINUX_DIR TARGET_WIFI_SAP_PATCH
fi
