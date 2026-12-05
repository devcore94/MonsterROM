OUTDOOR_CONTROLLER_SMALI="smali_classes4/com/samsung/android/settings/display/controller/SecOutDoorModePreferenceController.smali"
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    OUTDOOR_CONTROLLER_SMALI="smali_classes3/com/samsung/android/settings/display/controller/SecOutDoorModePreferenceController.smali"
fi
SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$OUTDOOR_CONTROLLER_SMALI" "return" \
    'isAvailable()Z' \
    'true'
