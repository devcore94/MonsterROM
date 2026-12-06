# These assertion-only patches target the assembled S948B ZZKU system and
# SM-G996B JHZC2 vendor policy. Apply after Prophide has added its domain.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] || [ "$TARGET_CODENAME" != "t2s" ] ||
        [ "$TARGET_PLATFORM" != "exynos2100" ]; then
    return 0
fi

if [[ "$SOURCE_FIRMWARE" != SM-S948B/EUX/* ]] ||
        [[ "$TARGET_FIRMWARE" != SM-G996B/AUT/* ]] ||
        ! grep -Fqx "ro.build.version.incremental=S948BXXU6ZZKU" \
            "$FW_DIR/SM-S948B_EUX/system/system/build.prop" ||
        ! grep -Fqx "ro.vendor.build.version.incremental=G996BXXSJHZC2" \
            "$FW_DIR/SM-G996B_AUT/vendor/build.prop"; then
    ABORT "Strict SELinux assertion patches require the verified S948B ZZKU / G996B JHZC2 policy"
    return 1
fi

APPLY_ASSERTION_PATCH()
{
    local POLICY_DIR="$1"
    local PATCH_FILE="$2"

    LOG "- Applying \"$(sed -n 's/^Subject: \[PATCH\] //p' "$PATCH_FILE")\""
    if ! LC_ALL=C git apply --unidiff-zero --check --unsafe-paths \
            --directory="$POLICY_DIR" "$PATCH_FILE"; then
        ABORT "SELinux assertion patch does not apply: ${PATCH_FILE//$SRC_DIR\//}"
        return 1
    fi
    LC_ALL=C git apply --unidiff-zero --verbose --unsafe-paths \
        --directory="$POLICY_DIR" "$PATCH_FILE" || return 1
}

APPLY_ASSERTION_PATCH "$WORK_DIR/system/system/etc/selinux" \
    "$MODPATH/policy_patches/system/0001-Scope-current-neverallows-to-t2s-grants.patch" || return 1
APPLY_ASSERTION_PATCH "$WORK_DIR/vendor/etc/selinux" \
    "$MODPATH/policy_patches/vendor/0001-Scope-API30-neverallows-to-t2s-grants.patch" || return 1

unset -f APPLY_ASSERTION_PATCH
