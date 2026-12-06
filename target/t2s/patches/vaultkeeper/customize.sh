# The S948B JNI still imports the same opaque VaultKeeperManager ABI, but its
# libvkmanager.so connects to an AIDL service absent from the t2s vendor image.
# Keep the donor JNI and install the matching t2s HIDL client and interface.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

SOURCE_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"
SOURCE_LIB_DIR="$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/lib64"
TARGET_LIB_DIR="$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/lib64"

CHECK_VK_BLOB()
{
    local FILE="$1"
    local EXPECTED="$2"
    local ACTUAL

    if [ ! -f "$FILE" ]; then
        ABORT "Missing VaultKeeper library: $FILE"
        return 1
    fi
    ACTUAL="$(sha256sum "$FILE")"
    ACTUAL="${ACTUAL%% *}"
    if [ "$ACTUAL" != "$EXPECTED" ]; then
        ABORT "Unreviewed VaultKeeper library: $FILE"
        return 1
    fi
    return 0
}

CHECK_VK_BLOB "$SOURCE_LIB_DIR/libvkjni.so" \
    510bb3d3b34512a781bf4f4337a554b96312caedb97a6b893a783fa5a1b3bfe6 || return 1
CHECK_VK_BLOB "$WORK_DIR/system/system/lib64/libvkjni.so" \
    510bb3d3b34512a781bf4f4337a554b96312caedb97a6b893a783fa5a1b3bfe6 || return 1
CHECK_VK_BLOB "$SOURCE_LIB_DIR/libvkmanager.so" \
    e1856e66e8cf8a5940fd5c5ed7be6b2d09a84874051650e15311299ace82a597 || return 1
CHECK_VK_BLOB "$SOURCE_LIB_DIR/libhidlbase.so" \
    d496ccf6e5b32bd56e457a5f5f62e41751e817cdc5df2ea6e359e235cc21a274 || return 1
CHECK_VK_BLOB "$TARGET_LIB_DIR/libvkmanager.so" \
    4d84d6674aa779b3460ddcf94f69459ba828ed30ffe2d00feccc500245a81aa5 || return 1
CHECK_VK_BLOB "$TARGET_LIB_DIR/vendor.samsung.hardware.security.vaultkeeper@2.0.so" \
    adb95777c6db31a45ea88cb2b554e897c6e13c5802f4c4766e4fda89b35f1602 || return 1

LOG "- Binding SDK 37 system VaultKeeper clients to the t2s HIDL 2.0 HAL"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libvkmanager.so" \
    0 0 644 "u:object_r:system_lib_file:s0" || return 1
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" \
    "system/lib64/vendor.samsung.hardware.security.vaultkeeper@2.0.so" \
    0 0 644 "u:object_r:system_lib_file:s0" || return 1

unset SOURCE_FIRMWARE_PATH TARGET_FIRMWARE_PATH SOURCE_LIB_DIR TARGET_LIB_DIR
unset -f CHECK_VK_BLOB
