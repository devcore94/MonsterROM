if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

# Return an empty bounding-set bit only when the kernel does not implement the capability.
ADD_TO_WORK_DIR "m2sxxx" "system" "system/lib64/libunica_zygote_cap.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "m2sxxx" "system" "system/lib64/libcap_rust.dylib.so" 0 0 644 "u:object_r:system_lib_file:s0"

SET_PROP "system" "ro.product.cpu.abilist" "arm64-v8a"
SET_PROP "system" "ro.product.cpu.abilist64" "arm64-v8a"
SET_PROP "system" "ro.product.cpu.abilist32" ""
SET_PROP "vendor" "ro.zygote" "zygote64"

# The vendor's ARM32 crypto library still runs its boot self-test with a 64-bit app ABI.
RC="$WORK_DIR/vendor/etc/init/boringssl_self_test.rc"
if ! grep -Fxq 'on early-init && property:ro.product.cpu.abilist32=*' "$RC"; then
    ABORT "Unexpected G996B BoringSSL self-test trigger"
fi
sed -i 's/^on early-init && property:ro\.product\.cpu\.abilist32=\*$/on early-init/' "$RC"
unset RC

# The donor registers its device policies when Zygote initializes each metadata class.
PRELOAD_FILE="$WORK_DIR/system/system/etc/preloaded-classes"
POLICY_CLASS="android.app.admin.metadata.CrossDevicePolicies"
if ! grep -Fxq "$POLICY_CLASS" "$PRELOAD_FILE"; then
    LOG "- Preloading $POLICY_CLASS"
    sed -i "/^android\.app\.admin\.metadata\.BrandingPolicies$/a $POLICY_CLASS" "$PRELOAD_FILE"
    grep -Fxq "$POLICY_CLASS" "$PRELOAD_FILE" || ABORT "Missing device policy metadata group in preloaded-classes"
fi
unset PRELOAD_FILE POLICY_CLASS
