# These assertion-only patches target the assembled S948B ZZKU system and
# the pinned Exynos 2100 JHZC2 vendor policies. Apply after Prophide has added
# its domain.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] ||
        [ "$TARGET_PLATFORM" != "exynos2100" ] ||
        { [ "$TARGET_CODENAME" != "t2s" ] && [ "$TARGET_CODENAME" != "p3s" ]; }; then
    return 0
fi

case "$TARGET_CODENAME:$TARGET_FIRMWARE" in
    t2s:SM-G996B/AUT/*)
        TARGET_POLICY_PROP="$FW_DIR/SM-G996B_AUT/vendor/build.prop"
        TARGET_POLICY_INCREMENTAL="G996BXXSJHZC2"
        ;;
    p3s:SM-G998B/AUT/*)
        TARGET_POLICY_PROP="$FW_DIR/SM-G998B_AUT/vendor/build.prop"
        TARGET_POLICY_INCREMENTAL="G998BXXSJHZC2"
        ;;
    *)
        ABORT "Strict SELinux assertion patches require a pinned Exynos 2100 vendor policy"
        return 1
        ;;
esac

if [[ "$SOURCE_FIRMWARE" != SM-S948B/EUX/* ]] ||
        ! grep -Fqx "ro.build.version.incremental=S948BXXU6ZZKU" \
            "$FW_DIR/SM-S948B_EUX/system/system/build.prop" ||
        ! grep -Fqx "ro.vendor.build.version.incremental=$TARGET_POLICY_INCREMENTAL" \
            "$TARGET_POLICY_PROP"; then
    ABORT "Strict SELinux assertion patches require the verified S948B ZZKU / $TARGET_CODENAME JHZC2 policy"
    return 1
fi
unset TARGET_POLICY_PROP TARGET_POLICY_INCREMENTAL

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
