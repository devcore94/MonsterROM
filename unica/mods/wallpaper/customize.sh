if [[ "$TARGET_PLATFORM" == "exynos2100" ]] && [ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]; then
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/wallpaper-res/wallpaper-res.apk"
    DELETE_FROM_WORK_DIR "system" "system/priv-app/SpriteWallpaper"
else
    # Scene resources and the live wallpaper service must come from the same build.
    for APP in wallpaper-res SpriteWallpaper; do
        ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system" "system/priv-app/$APP/$APP.apk"
    done
    unset APP
fi
