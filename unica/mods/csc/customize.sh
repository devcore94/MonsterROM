# Enable Power off lock feature
SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali_classes6/com/samsung/android/globalactions/util/SystemPropertiesWrapper.smali" "return" \
    'isBrazilianCountryISO()Z' 'true'
if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "smali_classes2/com/android/systemui/bixby2/controller/DeviceController.smali" "return" \
        'isSupportPowerOffLock()Z' 'true'
else
    SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "smali/com/android/systemui/bixby2/controller/DeviceController.smali" "return" \
        'isSupportPowerOffLock()Z' 'true'
fi

# One UI 9.5 provides native status bar network speed support; the legacy CSC rune override is only needed on SDK 36 and earlier.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk36/system_ext/priv-app/SystemUI/SystemUI.apk/0001-Enable-real-time-network-speed-in-status-bar.patch"
fi

# One UI 9.5 removed the top-level Remote Support preference controller.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "smali_classes4/com/samsung/android/settings/homepage/TopLevelRemoteSupportPreferenceController.smali" "return" \
        'getAvailabilityStatus()I' '3'
fi

# Enable Smart View in tile visibility settings. One UI 9.5 moved QpRune to smali_classes4.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk37/system_ext/priv-app/SystemUI/SystemUI.apk/0002-Enable-Smart-View-tile-visibility-settings.patch"
else
    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
        "$MODPATH/smali_sdk36/system_ext/priv-app/SystemUI/SystemUI.apk/0002-Enable-Smart-View-tile-visibility-settings.patch"
fi

# One UI 9.5 already indexes Function Key unconditionally; keep Secure Folder available as a side-key action.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system" "priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/smali_sdk37/system/priv-app/SecSettings/SecSettings.apk/0003-Enable-quick-switch-to-Secure-Folder-feature.patch"
else
    APPLY_PATCH "system" "priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/smali_sdk36/system/priv-app/SecSettings/SecSettings.apk/0003-Enable-quick-switch-to-Secure-Folder-feature.patch"
fi
