if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] || [ "$TARGET_PLATFORM_SDK_VERSION" -lt 35 ]; then
    return 0
fi

CODEC2_POLICY="$WORK_DIR/vendor/etc/seccomp_policy/samsung.software.media.c2-base-policy"
if [ ! -f "$CODEC2_POLICY" ]; then
    LOG "- No Samsung software Codec2 base policy in target vendor"
    return 0
fi

if grep -Fqx "mremap: arg3 == 3 || MREMAP_MAYMOVE" "$CODEC2_POLICY"; then
    LOG "- Samsung software Codec2 mremap rule already includes MREMAP_MAYMOVE"
elif grep -Fqx "mremap: arg3 == 3" "$CODEC2_POLICY"; then
    LOG "- Extending Samsung software Codec2 mremap rule for the SDK 37 runtime"
    sed -i 's/^mremap: arg3 == 3$/mremap: arg3 == 3 || MREMAP_MAYMOVE/' "$CODEC2_POLICY"
else
    LOG "- No reviewed base mremap rule found; leaving target policy unchanged"
fi
