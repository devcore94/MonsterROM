# The S948B JNI still imports the same opaque VaultKeeperManager ABI, but its
# libvkmanager.so connects to an AIDL service absent from the p3s vendor image.
# Keep the donor JNI and install the matching p3s HIDL client and interface.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

LOG "- Binding SDK 37 system VaultKeeper clients to the p3s HIDL 2.0 HAL"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libvkmanager.so" \
    0 0 644 "u:object_r:system_lib_file:s0" || return 1
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" \
    "system/lib64/vendor.samsung.hardware.security.vaultkeeper@2.0.so" \
    0 0 644 "u:object_r:system_lib_file:s0" || return 1
