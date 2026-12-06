# The Floppy t2s boot image contains KernelSU Next driver 33355.
# Source: https://github.com/KernelSU-Next/KernelSU-Next/releases/tag/v3.4.2
EXPECTED_SHA256="2771a2ae989b522b5d70f3288ad5a2f379488962d09c1fe11e13a745eba89362"
if [ "$TARGET_CODENAME" != "t2s" ] ||
        [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] ||
        ! printf '%s  %s\n' "$EXPECTED_SHA256" "$MODPATH/system/bin/ksud" | sha256sum --check --status; then
    ABORT "Missing or altered t2s KernelSU Next 33355 userspace"
    return 1
fi

SET_METADATA "system" "system/bin/ksud" "0" "0" "0755" "u:object_r:system_file:s0" || return 1
SET_METADATA "system" "system/etc/init/monsterrom-ksud.rc" "0" "0" "0644" "u:object_r:system_file:s0" || return 1
unset EXPECTED_SHA256
