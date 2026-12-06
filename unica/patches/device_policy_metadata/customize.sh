if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    APPLY_PATCH "system" "system/framework/framework.jar" "$MODPATH/framework.jar/0001-Initialize-cross-device-policy-metadata-sdk37.patch"
fi
