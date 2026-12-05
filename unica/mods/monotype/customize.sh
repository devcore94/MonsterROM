SEC_DISPLAY_UTILS_SMALI="smali_classes4/com/samsung/android/settings/display/SecDisplayUtils.smali"
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    SEC_DISPLAY_UTILS_SMALI="smali_classes3/com/samsung/android/settings/display/SecDisplayUtils.smali"
fi
SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$SEC_DISPLAY_UTILS_SMALI" "return" \
    'isInvalidFont(Landroid/content/Context;Ljava/lang/String;)Z' \
    'false'
