# The Floppy t2s boot image contains KernelSU Next driver 33355 (UAPI 6).
# Match it with the v3.4.2-339-g8c5fcb3a userspace from the Floppy build.
EXPECTED_SHA256="064a288ada59cda580adbe8b50633271c1bf4fe60b07a6d524ac4de1a48c6973"
if [ "$TARGET_CODENAME" != "t2s" ] ||
        [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] ||
        ! printf '%s  %s\n' "$EXPECTED_SHA256" "$MODPATH/system/bin/ksud" | sha256sum --check --status; then
    ABORT "Missing or altered t2s KernelSU Next UAPI 6 userspace"
    return 1
fi

SET_METADATA "system" "system/bin/ksud" "0" "0" "0755" "u:object_r:system_file:s0" || return 1
SET_METADATA "system" "system/etc/init/monsterrom-ksud.rc" "0" "0" "0644" "u:object_r:system_file:s0" || return 1
unset EXPECTED_SHA256
