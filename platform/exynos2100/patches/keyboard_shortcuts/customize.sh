if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ] && [ -f "$WORK_DIR/system/system/app/HoneyBoard/HoneyBoard.apk" ]; then
    # SystemUI lists Meta+period for emojis and Meta+comma for Korean Hanja.
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_SIP_SUPPORT_EMOJI_SHORTCUT" "TRUE" || return 1
fi
