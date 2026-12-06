# SDK 37 already has a disabled compaction default and reports it as off.
# The legacy constructor patch does not apply to its changed class layout.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    LOG "- Keeping the SDK 37 donor's disabled app-compaction default"
else
    LOG "- Applying \"Disable app compaction\" to /system/system/framework/services.jar"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/appcompactor/services.jar/0001-Disable-app-compaction.patch" &> /dev/null || true
fi

# Disable FM Radio country restrictions
if [[ "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FMRADIO_CONFIG_CHIP_VENDOR")" != "0" ]]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FMRADIO_CONFIG_AVOID_REGION" --delete

    SMALI_PATCH "system" "system/framework/samsungfmradiolib.jar" \
        "smali/com/samsung/frameworks/fmradio/FMRadioImpl.smali" "return" \
        'isRadioNotSupportedInRegion()Z' \
        'false'
fi

# Disable QP text marquee
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk37/system_ext/priv-app/SystemUI/SystemUI.apk/0001-Disable-QP-text-marquee.patch"
else
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/legacy/0001-Disable-QP-text-marquee.patch"
fi

# Use the One UI 9.5 colourful wave renderer path and field layout
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk37/system_ext/priv-app/SystemUI/SystemUI.apk/0002-Adjust-colourful-wave-stepX.patch"
else
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/legacy/0002-Adjust-stepX-in-MultiWaveAreaTrackRenderer.patch"
fi

# The SDK 37 sensor privacy tile still uses the legacy toggle class, with a new smali bucket.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk37/system_ext/priv-app/SystemUI/SystemUI.apk/0003-Remove-confirm-dialog-on-sensors-QS-toggle.patch"
else
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/legacy/0003-Remove-confirm-dialog-on-sensors-QS-toggle.patch"
fi

# Treat the SDK 37 Samsung haptic index as a DC motor click
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/smali_sdk37/system/framework/services.jar/0001-Fix-PM-haptics-for-DC-motors.patch"
else
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/legacy/0001-Fix-PM-haptics-for-DC-motors.patch"
fi
