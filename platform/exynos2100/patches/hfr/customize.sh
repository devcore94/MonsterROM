if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

SET_PROP "vendor" "ro.surface_flinger.enable_frame_rate_override" "false"
SET_PROP "system" "persist.sys.unica.seamless_optout_passive" "true"

DECODE_APK "system" "system/framework/framework.jar"
CORE_RUNE_PATH="$(find "$APKTOOL_DIR/system/framework/framework.jar" -path '*/com/samsung/android/rune/CoreRune.smali' | head -n 1)"
if [ -n "$CORE_RUNE_PATH" ]; then
    CORE_RUNE_REL="${CORE_RUNE_PATH#$APKTOOL_DIR/system/framework/framework.jar/}"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "$CORE_RUNE_REL" "replace" \
        "<clinit>()V" \
        "persist.debug.seamless_optout_passive" \
        "persist.sys.unica.seamless_optout_passive"
fi
unset CORE_RUNE_PATH CORE_RUNE_REL
