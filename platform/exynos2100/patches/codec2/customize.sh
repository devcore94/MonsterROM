if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] || [ "$TARGET_PLATFORM_SDK_VERSION" -lt 35 ]; then
    return 0
fi

CODEC2_POLICY_DIR="$WORK_DIR/vendor/etc/seccomp_policy"
CODEC2_POLICY="$CODEC2_POLICY_DIR/samsung.software.media.c2-base-policy"
if [ ! -f "$CODEC2_POLICY" ]; then
    LOG "- No Samsung software Codec2 base policy in target vendor"
    return 0
fi

CODEC2_POLICY_PATCH=""
if grep -Fqx "mremap: arg3 == 3 || arg3 == MREMAP_MAYMOVE" "$CODEC2_POLICY"; then
    LOG "- Samsung software Codec2 mremap rule already includes MREMAP_MAYMOVE"
elif grep -Fqx "mremap: arg3 == 3 || MREMAP_MAYMOVE" "$CODEC2_POLICY"; then
    LOG "- Repairing malformed Samsung software Codec2 mremap rule"
    CODEC2_POLICY_PATCH="$MODPATH/seccomp/0002-Repair-malformed-mremap-rule.patch"
elif grep -Fqx "mremap: arg3 == 3" "$CODEC2_POLICY"; then
    LOG "- Extending Samsung software Codec2 mremap rule for the SDK 37 runtime"
    CODEC2_POLICY_PATCH="$MODPATH/seccomp/0001-Allow-mremap-maymove.patch"
else
    LOG "- No reviewed base mremap rule found; leaving target policy unchanged"
fi

if [ -n "$CODEC2_POLICY_PATCH" ]; then
    if ! LC_ALL=C git apply --check --directory="$CODEC2_POLICY_DIR" --unsafe-paths "$CODEC2_POLICY_PATCH"; then
        ABORT "Samsung software Codec2 policy patch does not apply"
        return 1
    fi
    LC_ALL=C git apply --directory="$CODEC2_POLICY_DIR" --unsafe-paths "$CODEC2_POLICY_PATCH" || return 1
fi
