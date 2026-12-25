# [
GET_FINGERPRINT_SENSOR_TYPE()
{
    if [[ "$1" == *"ultrasonic"* ]]; then
        echo "ultrasonic"
    elif [[ "$1" == *"optical"* ]]; then
        echo "optical"
    elif [[ "$1" == *"side"* ]]; then
        echo "side"
    else
        ABORT "Unknown fingerprint sensor type: \"$1\". Aborting"
    fi
}

LOG_MISSING_PATCHES()
{
    local MESSAGE="Missing SPF patches for condition ($1: [${!1}], $2: [${!2}])"

    if $DEBUG; then
        LOGW "$MESSAGE"
    else
        ABORT "${MESSAGE}. Aborting"
    fi
}

# Up to SDK 36 the runes are derived from the HFR mode when the class is loaded.
# In SDK 37 R8 folded them into constants for the donor's own mode 4 panel.
SDK37_PATCH_HFR_MODE_RUNES()
{
    local RUNE="Lcom/samsung/android/rune/CoreRune;"
    local PMU="Lcom/android/server/power/PowerManagerUtil;"
    local FIELD
    local PATCHES

    if [[ "$SOURCE_LCD_CONFIG_HFR_MODE" != "4" ]] || [[ "$TARGET_LCD_CONFIG_HFR_MODE" != [123] ]]; then
        LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_HFR_MODE" "TARGET_LCD_CONFIG_HFR_MODE"
        return 0
    fi

    # <field> <source register> <target register>, v5 is true and v6 is false
    PATCHES="FW_VRR_DISCRETE v5 v6
        FW_VRR_SEND_TOUCH_HINT v7 v5
        FW_DVRR_TOOLKIT_POLICY v5 v6
        FW_DVRR_TOOLKIT_REQUESTED_REFRESH_RATE v5 v6
        FW_ARR_SUPPORT_DIRTY_HINT v5 v6
        FW_DVRR_TOOLKIT_SUPPORT_HRR v2 v6
        FW_DVRR_TOOLKIT_PRIORITIZE_HIGH_HINT v5 v6
        FW_DVRR_TOOLKIT_PROLONG_TOUCH_BOOST v5 v6
        FW_ARR_FLING_FLEXIBLE_FRAME_RATE v5 v6
        FW_DVRR_TOOLKIT_BUG_FIX v5 v6"
    if [[ "$TARGET_LCD_CONFIG_HFR_MODE" == "1" ]]; then
        PATCHES+="
        FW_VRR_SWITCHABLE v6 v5
        FW_VRR_SEAMLESS v3 v6
        FW_VRR_SEAMLESS_OPTOUT_PASSIVE v3 v6
        FW_VRR_HIGH_REFRESH_RATE_BLOCK_LIST v2 v6
        FW_VRR_HRR_CHINA_DELTA v7 v6
        FW_VRR_NAVIGATION_LOW_REFRESH_RATE v6 v5"
    fi

    while read -r FIELD SOURCE_REG TARGET_REG; do
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "smali_classes5/com/samsung/android/rune/CoreRune.smali" "replace" \
            "<clinit>()V" \
            "sput-boolean $SOURCE_REG, $RUNE->$FIELD:Z" \
            "sput-boolean $TARGET_REG, $RUNE->$FIELD:Z" || return 1
    done <<< "$PATCHES"
    unset SOURCE_REG TARGET_REG

    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes3/android/inputmethodservice/SemImsRune.smali" "replaceall" \
        "supportPreferredMinDisplayRefreshRate:Z = false" \
        "supportPreferredMinDisplayRefreshRate:Z = true" || return 1

    # v2 is false
    SMALI_PATCH "system" "system/framework/services.jar" \
        "$PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR/com/android/server/power/PowerManagerUtil.smali" "replace" \
        "<clinit>()V" \
        "sput-boolean v3, $PMU->SEC_FEATURE_LCD_SUPPORT_ARR:Z" \
        "sput-boolean v2, $PMU->SEC_FEATURE_LCD_SUPPORT_ARR:Z" || return 1
    if [[ "$TARGET_LCD_CONFIG_HFR_MODE" != "1" ]]; then
        # BRIGHTNESS_ANIMATION_MIN_LIMIT_HZ
        SMALI_PATCH "system" "system/framework/services.jar" \
            "$PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR/com/android/server/power/PowerManagerUtil.smali" "replace" \
            "<clinit>()V" \
            "const/16 v8, 0x78" \
            "const/16 v8, 0x3c" || return 1
    fi
}
# ]

PRODUCT_DISPLAY_SMALI_DIR="smali_classes4"
PRODUCT_TELEPHONY_SMALI_DIR="smali_classes4"
PRODUCT_SYSTEMUI_BASIC_RUNE_SMALI_DIR="smali"
PRODUCT_SYSTEMUI_LS_RUNE_SMALI_DIR="smali"
PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR="smali_classes2"
PRODUCT_REFRESH_DUMP_METHOD="dump(Ljava/io/PrintWriter;Ljava/lang/String;Z)V"
if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    PRODUCT_DISPLAY_SMALI_DIR="smali_classes3"
    PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR="smali"
    PRODUCT_SYSTEMUI_BASIC_RUNE_SMALI_DIR="smali_classes3"
    PRODUCT_SYSTEMUI_LS_RUNE_SMALI_DIR="smali_classes4"
    PRODUCT_TELEPHONY_SMALI_DIR="smali_classes4"
    PRODUCT_REFRESH_DUMP_METHOD="dumpProductFeature(Ljava/io/PrintWriter;Ljava/lang/String;Z)V"
fi

# SEC_PRODUCT_FEATURE_BUILD_MAINLINE_API_LEVEL
if [[ "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" != "$TARGET_PRODUCT_SHIPPING_API_LEVEL" ]]; then
    if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
        if [ ! -f "$WORK_DIR/vendor/bin/hw/android.hardware.secure_element@1.2-service" ]; then
            ABORT "Target lacks the HIDL 1.2 eSE service required by One UI 9 EsecommAdapter"
            return 1
        fi
        ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" \
            "system/lib64/libucm_tlc_hidl_api.so" 0 0 644 "u:object_r:system_lib_file:s0"
        ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" \
            "system/lib64/vendor.samsung.hardware.tlc.ucm@2.0.so" 0 0 644 "u:object_r:system_lib_file:s0"
        APPLY_PATCH "system" "system/framework/esecomm.jar" \
            "$MODPATH/esecomm/esecomm.jar/0001-Select-HIDL-on-Exynos-2100.patch"
    else
        SMALI_PATCH "system" "system/framework/esecomm.jar" \
            "smali/com/sec/esecomm/EsecommAdapter.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
        # SDK 37 uses feature/service-presence checks and reads first_api_level
        # dynamically; the SDK 36 shipping-level rewrites no longer apply.
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/SystemServer.smali" "replace" \
            "startOtherServices(Lcom/android/server/utils/TimingsTraceAndSlog;)V" \
            "MAINLINE_API_LEVEL: $SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "MAINLINE_API_LEVEL: $TARGET_PRODUCT_SHIPPING_API_LEVEL"
    else
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/enterprise/hdm/HdmSakManager.smali" "replace" \
            "isSupported(Landroid/content/Context;)Z" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/enterprise/hdm/HdmVendorController.smali" "replace" \
            "<init>()V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/knox/dar/ddar/ta/TAProxy.smali" "replace" \
            "updateServiceHolder(Z)V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/SystemServer.smali" "replace" \
            "startOtherServices(Lcom/android/server/utils/TimingsTraceAndSlog;)V" \
            "MAINLINE_API_LEVEL: $SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "MAINLINE_API_LEVEL: $TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali/com/android/server/SystemServer.smali" "replace" \
            "startOtherServices(Lcom/android/server/utils/TimingsTraceAndSlog;)V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "$PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR/com/android/server/power/PowerManagerUtil.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
        SMALI_PATCH "system" "system/framework/services.jar" \
            "smali_classes2/com/android/server/sepunion/EngmodeService\$EngmodeTimeThread.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_PRODUCT_SHIPPING_API_LEVEL" \
            "$TARGET_PRODUCT_SHIPPING_API_LEVEL"
    fi
fi

# SEC_PRODUCT_FEATURE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION
if [[ "$SOURCE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" != "$TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" ]]; then
    if [[ "$SOURCE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" != "none" ]]; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/recordalive/framework.jar/0001-Limit-multi-mic-modes.patch"
            # Audio zoom (mode 0) requires version 08001 or later
            if [[ "$TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" == "07"* ]]; then
                SMALI_PATCH "system" "system/framework/framework.jar" \
                    "smali_classes3/com/samsung/android/camera/mic/SemMultiMicManager.smali" "replace" \
                    "isSupported(I)Z" \
                    "const/4 p0, 0x1" \
                    "    if-nez p0, :cond_1\n\n    const/4 p0, 0x0\n\n    return p0\n\n    :cond_1\n    const/4 p0, 0x1"
            fi
        else
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "smali_classes6/com/samsung/android/camera/mic/SemMultiMicManager.smali" "replace" \
                "isSupported()Z" \
                "$SOURCE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" \
                "${TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION//none/}"
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "smali_classes6/com/samsung/android/camera/mic/SemMultiMicManager.smali" "replace" \
                "isSupported(I)Z" \
                "$SOURCE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" \
                "${TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION//none/}"
        fi
    else
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION" "TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION"
    fi
fi

# SEC_PRODUCT_FEATURE_AUDIO_SUPPORT_ACH_RINGTONE
if $SOURCE_AUDIO_SUPPORT_ACH_RINGTONE; then
    if ! $TARGET_AUDIO_SUPPORT_ACH_RINGTONE; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/audio/ach/framework.jar/0002-Disable-ACH-ringtone-support-sdk37.patch"
        else
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/audio/ach/framework.jar/0001-Disable-ACH-ringtone-support.patch"
        fi
    fi
else
    if $TARGET_AUDIO_SUPPORT_ACH_RINGTONE; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_AUDIO_SUPPORT_ACH_RINGTONE" "TARGET_AUDIO_SUPPORT_ACH_RINGTONE"
    fi
fi

# SEC_PRODUCT_FEATURE_AUDIO_SUPPORT_DUAL_SPEAKER
if $SOURCE_AUDIO_SUPPORT_DUAL_SPEAKER; then
    if ! $TARGET_AUDIO_SUPPORT_DUAL_SPEAKER; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_DUAL_SPEAKER" --delete

        APPLY_PATCH "system" "system/framework/framework.jar" \
            "$MODPATH/audio/dual_speaker/framework.jar/0001-Disable-dual-speaker-support.patch"
        APPLY_PATCH "system" "system/framework/services.jar" \
            "$MODPATH/audio/dual_speaker/services.jar/0001-Disable-dual-speaker-support.patch"
    fi
else
    if $TARGET_AUDIO_SUPPORT_DUAL_SPEAKER; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_AUDIO_SUPPORT_DUAL_SPEAKER" "TARGET_AUDIO_SUPPORT_DUAL_SPEAKER"
    fi
fi

# SEC_PRODUCT_FEATURE_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND
if $SOURCE_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND; then
    if ! $TARGET_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/audio/virtual_vib/framework.jar/0002-Disable-virtual-vibration-support-sdk37.patch"
            APPLY_PATCH "system" "system/framework/services.jar" \
                "$MODPATH/audio/virtual_vib/services.jar/0002-Disable-virtual-vibration-support-sdk37.patch"
        else
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/audio/virtual_vib/framework.jar/0001-Disable-virtual-vibration-support.patch"
            APPLY_PATCH "system" "system/framework/services.jar" \
                "$MODPATH/audio/virtual_vib/services.jar/0001-Disable-virtual-vibration-support.patch"
            if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
                SMALI_PATCH "system" "system/framework/services.jar" \
                    "smali/com/android/server/audio/BtHelper\$\$ExternalSyntheticLambda0.smali" "remove"
                EVAL "sed -i \"/.source/q\" \"$APKTOOL_DIR/system/framework/services.jar/smali_classes2/com/android/server/vibrator/VibratorManagerInternal.smali\""
                SMALI_PATCH "system" "system/framework/services.jar" \
                    "smali_classes2/com/android/server/vibrator/VibratorManagerService\$SamsungBroadcastReceiver\$\$ExternalSyntheticLambda1.smali" "remove"
                SMALI_PATCH "system" "system/framework/services.jar" \
                    "smali_classes2/com/android/server/vibrator/VirtualVibSoundHelper.smali" "remove"
            fi
        fi
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/audio/virtual_vib/SecSettings.apk/0002-Disable-virtual-vibration-support-sdk37.patch"
            APPLY_PATCH "system" "system/priv-app/SettingsProvider/SettingsProvider.apk" \
                "$MODPATH/audio/virtual_vib/SettingsProvider.apk/0002-Disable-virtual-vibration-support-sdk37.patch"
        else
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/audio/virtual_vib/SecSettings.apk/0001-Disable-virtual-vibration-support.patch"
            APPLY_PATCH "system" "system/priv-app/SettingsProvider/SettingsProvider.apk" \
                "$MODPATH/audio/virtual_vib/SettingsProvider.apk/0001-Disable-virtual-vibration-support.patch"
        fi
    fi
else
    if $TARGET_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND" "TARGET_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND"
    fi
fi

# SEC_PRODUCT_FEATURE_COMMON_CONFIG_MDNIE_MODE
if [[ "$SOURCE_COMMON_CONFIG_MDNIE_MODE" != "$TARGET_COMMON_CONFIG_MDNIE_MODE" ]]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_CONFIG_MDNIE_MODE" "$TARGET_COMMON_CONFIG_MDNIE_MODE"
    if ! [[ "$SOURCE_COMMON_CONFIG_MDNIE_MODE" =~ ^[0-9]+$ && "$TARGET_COMMON_CONFIG_MDNIE_MODE" =~ ^[0-9]+$ ]]; then
        ABORT "Unexpected nonnumeric SEC_FLOATING_FEATURE_COMMON_CONFIG_MDNIE_MODE"
        return 1
    fi
    SOURCE_MDNIE_MODE_HEX="$(printf '0x%x' "$SOURCE_COMMON_CONFIG_MDNIE_MODE")" || return 1
    TARGET_MDNIE_MODE_HEX="$(printf '0x%x' "$TARGET_COMMON_CONFIG_MDNIE_MODE")" || return 1

    SERVICES_MDNIE_SMALI_ROOT="$APKTOOL_DIR/system/framework/services.jar"
    if [ -f "$SERVICES_MDNIE_SMALI_ROOT/smali_classes2/com/samsung/android/hardware/display/SemMdnieManagerService.smali" ]; then
        SERVICES_MDNIE_SMALI="smali_classes2/com/samsung/android/hardware/display/SemMdnieManagerService.smali"
    elif [ -f "$SERVICES_MDNIE_SMALI_ROOT/smali/com/samsung/android/hardware/display/SemMdnieManagerService.smali" ]; then
        SERVICES_MDNIE_SMALI="smali/com/samsung/android/hardware/display/SemMdnieManagerService.smali"
    else
        ABORT "SemMdnieManagerService smali is missing from services.jar"
        return 1
    fi
    SMALI_PATCH "system" "system/framework/services.jar" \
        "$SERVICES_MDNIE_SMALI" "replace" \
        "<init>(Landroid/content/Context;)V" \
        "const v4, $SOURCE_MDNIE_MODE_HEX" \
        "const v4, $TARGET_MDNIE_MODE_HEX"
    unset SOURCE_MDNIE_MODE_HEX TARGET_MDNIE_MODE_HEX SERVICES_MDNIE_SMALI SERVICES_MDNIE_SMALI_ROOT
fi

# SEC_PRODUCT_FEATURE_COMMON_CONFIG_DYN_RESOLUTION_CONTROL
if ! $SOURCE_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL; then
    if $TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL; then
        if [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$TARGET_FINGERPRINT_CONFIG_SENSOR")" == "optical" ]]; then
            ABORT "TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL is not supported on targets with an optical fingerprint sensor"
        fi

        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_CONFIG_DYN_RESOLUTION_CONTROL" "WQHD,FHD,HD"

        ADD_TO_WORK_DIR "$([[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "qssi" ]] && echo "b0qxxx" || echo "b0sxxx")" \
            "system" "system/bin/bootanimation" 0 2000 755 "u:object_r:bootanim_exec:s0"
        ADD_TO_WORK_DIR "$([[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "qssi" ]] && echo "b0qxxx" || echo "b0sxxx")" \
            "system" "system/bin/surfaceflinger" 0 2000 755 "u:object_r:surfaceflinger_exec:s0"
        # Ensure IQtiComposer support (pre-API 36)
        # Check unica/patches/legacy/customize.sh for more info.
        if [ "$TARGET_PLATFORM_SDK_VERSION" -lt "36" ]; then
            if [[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "qssi" ]] && \
                    ! grep -q -r "IQtiComposer" "$WORK_DIR/vendor/etc/vintf"; then
                # [b.lt #0x72b2b0] -> [nop]
                HEX_PATCH "$WORK_DIR/system/system/bin/surfaceflinger" "9f8a00712b03005400068052" "9f8a00711f2003d500068052"
            fi
        fi
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_error.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_low.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_protection.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_temperature_error.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_temperature_limit.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/battery_water_usb.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/incomplete_connect.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/lcd_density.txt" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_0_100.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_1_100.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_2_100.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_0_1.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_0_2.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_0_3.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_0_4.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_1_1.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_1_2.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_1_3.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_1_4.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_2_1.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_2_2.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_2_3.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/new_vi_level_2_4.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/slow_charging_usb.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/temperature_limit_usb.spi" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "b0qxxx" "system" "system/media/water_protection_usb.spi" 0 0 644 "u:object_r:system_file:s0"

        if [ "$TARGET_PLATFORM_SDK_VERSION" -ge "36" ]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/resolution/framework.jar/0001-Enable-FW_SUPPORT_MULTI_RESOLUTION.patch"
        else
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/resolution/framework.jar/0001-Enable-FW_DYNAMIC_RESOLUTION_CONTROL.patch"
        fi
        APPLY_PATCH "system" "system/framework/gamemanager.jar" \
            "$MODPATH/resolution/gamemanager.jar/0001-Enable-dynamic-resolution-control.patch"
        APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$MODPATH/resolution/SecSettings.apk/0001-Enable-dynamic-resolution-control.patch"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes2/com/android/settings/Utils\$\$ExternalSyntheticLambda2.smali" "remove"
        EVAL "sed -i \"s/^\.implements.*/.implements Landroidx\/core\/view\/OnApplyWindowInsetsListener;/g\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/smali_classes2/com/android/settings/Utils\\\$\\\$ExternalSyntheticLambda3.smali\""
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes2/com/android/settings/applications/manageapplications/ManageApplications\$ApplicationsAdapter\$\$ExternalSyntheticLambda3.smali" "remove"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes2/com/android/settings/applications/manageapplications/ManageApplications\$ApplicationsAdapter\$\$ExternalSyntheticLambda7.smali" "remove"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes2/com/android/settings/applications/manageapplications/ManageApplications\$ApplicationsAdapter\$\$ExternalSyntheticLambda9.smali" "remove"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes2/com/android/settings/applications/manageapplications/ManageApplications\$ApplicationsAdapter\$\$ExternalSyntheticOutline0.smali" "remove"
        if [ "$TARGET_PLATFORM_SDK_VERSION" -lt "36" ]; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/resolution/SecSettings.apk/0002-Backport-legacy-DYN_RESOLUTION_CONTROL-code.patch"
            EVAL "sed -i \"/static fields/,+3d\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/ScreenResolutionFragment.smali\""
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/controller/ScreenResolutionPreferenceController\$2.smali" "remove"
        fi
        APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
            "$MODPATH/resolution/SystemUI.apk/0001-Enable-dynamic-resolution-control.patch"
    fi
else
    if ! $TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
            # The target does not expose resolution switching; let the donor UI
            # follow the target floating-feature configuration.
            SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_CONFIG_DYN_RESOLUTION_CONTROL" --delete
            if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
                # v5 is true and v6 is false
                for RUNE in "FW_SUPPORT_MULTI_RESOLUTION" "FW_MULTI_RESOLUTION_POLICY" \
                        "FW_DENSITY_MAPPING" "FW_RESOLUTION_VOTE_FOR_BLOCK_APP"; do
                    SMALI_PATCH "system" "system/framework/framework.jar" \
                        "smali_classes5/com/samsung/android/rune/CoreRune.smali" "replace" \
                        "<clinit>()V" \
                        "sput-boolean v5, Lcom/samsung/android/rune/CoreRune;->$RUNE:Z" \
                        "sput-boolean v6, Lcom/samsung/android/rune/CoreRune;->$RUNE:Z"
                done
                unset RUNE
            fi
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL" "TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_COMMON_SUPPORT_EMBEDDED_SIM
if $SOURCE_COMMON_SUPPORT_EMBEDDED_SIM; then
    if ! $TARGET_COMMON_SUPPORT_EMBEDDED_SIM; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_CONFIG_EMBEDDED_SIM_SLOTSWITCH" --delete
    fi
else
    if $TARGET_COMMON_SUPPORT_EMBEDDED_SIM; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_COMMON_SUPPORT_EMBEDDED_SIM" "TARGET_COMMON_SUPPORT_EMBEDDED_SIM"
    fi
fi

# SEC_PRODUCT_FEATURE_COMMON_SUPPORT_HDR_EFFECT
if $SOURCE_COMMON_SUPPORT_HDR_EFFECT; then
    if ! $TARGET_COMMON_SUPPORT_HDR_EFFECT; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_SUPPORT_HDR_EFFECT" --delete

        # These patches were authored against the pre-One UI 9 Settings APKs.
        # One UI 9 no longer initializes hdr_effect in SettingsProvider, and
        # its SecSettings dex layout and HDR reset flow have changed. The
        # floating feature gate above is sufficient for those releases.
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/mdnie/hdr/SecSettings.apk/0001-Disable-HDR-Settings.patch"
            APPLY_PATCH "system" "system/priv-app/SettingsProvider/SettingsProvider.apk" \
                "$MODPATH/mdnie/hdr/SettingsProvider.apk/0001-Disable-HDR-Settings.patch"
        fi
    else
        if [ ! "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_SUPPORT_HDR_EFFECT")" ]; then
            SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_SUPPORT_HDR_EFFECT" "TRUE"
        fi
    fi
else
    if $TARGET_COMMON_SUPPORT_HDR_EFFECT; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_COMMON_SUPPORT_HDR_EFFECT" "TARGET_COMMON_SUPPORT_HDR_EFFECT"
    fi
fi

# SEC_PRODUCT_FEATURE_FINGERPRINT_CONFIG_SENSOR
if [[ "$SOURCE_FINGERPRINT_CONFIG_SENSOR" != "$TARGET_FINGERPRINT_CONFIG_SENSOR" ]]; then
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes6/com/samsung/android/bio/fingerprint/SemFingerprintManager.smali" "replace" \
        "getMaxTemplateNumberFromSPF()I" \
        "$SOURCE_FINGERPRINT_CONFIG_SENSOR" \
        "$TARGET_FINGERPRINT_CONFIG_SENSOR"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes6/com/samsung/android/bio/fingerprint/SemFingerprintManager.smali" "replace" \
        "getProductFeatureValue(Landroid/content/Context;)Ljava/lang/String;" \
        "$SOURCE_FINGERPRINT_CONFIG_SENSOR" \
        "$TARGET_FINGERPRINT_CONFIG_SENSOR"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes6/com/samsung/android/bio/fingerprint/SemFingerprintManager\$Characteristics.smali" "replaceall" \
        "$SOURCE_FINGERPRINT_CONFIG_SENSOR" \
        "$TARGET_FINGERPRINT_CONFIG_SENSOR"
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/biometrics/fingerprint/FingerprintSettingsUtils.smali" "replaceall" \
        "$SOURCE_FINGERPRINT_CONFIG_SENSOR" \
        "$TARGET_FINGERPRINT_CONFIG_SENSOR"

    if [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$SOURCE_FINGERPRINT_CONFIG_SENSOR")" != "$(GET_FINGERPRINT_SENSOR_TYPE "$TARGET_FINGERPRINT_CONFIG_SENSOR")" ]]; then
        if [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$SOURCE_FINGERPRINT_CONFIG_SENSOR")" == "ultrasonic" ]]; then
            if [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$TARGET_FINGERPRINT_CONFIG_SENSOR")" == "optical" ]]; then
                SOURCE_FINGERPRINT_CONFIG_SENSOR="google_touch_display_optical,settings=3"

                SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_BIOAUTH_CONFIG_FINGERPRINT_FEATURES" "optical_display_phone"

                if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
                    # The prebuilt SurfaceFlinger, libgui and libui are from SDK 36. The SDK 37
                    # system libraries do not link against them, which stops the device from booting.
                    LOG "- Keeping the donor SurfaceFlinger, libgui and libui"
                elif [[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "qssi" ]]; then
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/bin/surfaceflinger" 0 2000 755 "u:object_r:surfaceflinger_exec:s0"
                    # Ensure IQtiComposer support (pre-API 36)
                    # Check unica/patches/legacy/customize.sh for more info.
                    if [ "$TARGET_PLATFORM_SDK_VERSION" -lt "36" ]; then
                        if ! grep -q -r "IQtiComposer" "$WORK_DIR/vendor/etc/vintf"; then
                            # [b.lt #0x72914c] -> [nop]
                            HEX_PATCH "$WORK_DIR/system/system/bin/surfaceflinger" "9f8a00712b03005400068052" "9f8a00711f2003d500068052"
                        fi
                    fi
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/lib/libgui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/lib/libui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/lib64/libgui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/lib64/libui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                elif [[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "essi" ]]; then
                    ADD_TO_WORK_DIR "r9sxxx" "system" "system/bin/surfaceflinger" 0 2000 755 "u:object_r:surfaceflinger_exec:s0"
                    ADD_TO_WORK_DIR "r9sxxx" "system" "system/lib/libgui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9sxxx" "system" "system/lib/libui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9sxxx" "system" "system/lib64/libgui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                    ADD_TO_WORK_DIR "r9sxxx" "system" "system/lib64/libui.so" 0 0 644 "u:object_r:system_lib_file:s0"
                else
                    ABORT "Unknown SSI: $TARGET_OS_SINGLE_SYSTEM_IMAGE"
                fi

                if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
                    # The SDK 37 app handles optical sensors too and reads the type from the
                    # floating feature above, only the ultrasonic flag is folded into a constant.
                    # The SDK 36 app does not implement the SDK 37 ISemBiometricSysUiService.
                    SMALI_PATCH "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" \
                        "smali/com/samsung/android/biometrics/app/setting/Utils\$Config.smali" "replace" \
                        "<clinit>()V" \
                        "sput-boolean v3, Lcom/samsung/android/biometrics/app/setting/Utils\$Config;->FP_FEATURE_SENSOR_IS_ULTRASONIC:Z" \
                        "sput-boolean v2, Lcom/samsung/android/biometrics/app/setting/Utils\$Config;->FP_FEATURE_SENSOR_IS_ULTRASONIC:Z"
                    SMALI_PATCH "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" \
                        "smali/com/samsung/android/biometrics/app/setting/DisplayStateManager.smali" "replaceall" \
                        "google_touch_display_ultrasonic" \
                        "$TARGET_FINGERPRINT_CONFIG_SENSOR"
                else
                    ADD_TO_WORK_DIR "r9qxxx" "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" 0 0 644 "u:object_r:system_file:s0"
                fi

                APPLY_PATCH "system" "system/framework/framework.jar" \
                    "$MODPATH/fingerprint/optical_fod/framework.jar/0001-Add-optical-FOD-support.patch"
                APPLY_PATCH "system" "system/framework/services.jar" \
                    "$MODPATH/fingerprint/optical_fod/services.jar/0001-Add-optical-FOD-support.patch"
                # The SecSettings rewrite targets the pre-One UI 9 smali
                # layout. One UI 9 enrolls fingerprints in the BiometricSetting app,
                # which adds the optical mask by itself.
                if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
                    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                        "$MODPATH/fingerprint/optical_fod/SecSettings.apk/0001-Add-optical-FOD-support.patch"
                fi
                # The One UI 9 SystemUI has a different UDFPS implementation
                # and dex layout; keep its native in-display sensor handling.
                if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
                    APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                        "$MODPATH/fingerprint/optical_fod/SystemUI.apk/0001-Add-optical-FOD-support.patch"
                fi

                if [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"no_delay_in_screen_off"* ]]; then
                    APPLY_PATCH "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" \
                        "$MODPATH/fingerprint/optical_fod/BiometricSetting.apk/0001-Enable-FP_FEATURE_NO_DELAY_IN_SCREEN_OFF.patch"
                fi

                if [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"transition_effect_on"* ]]; then
                    SMALI_PATCH "system" "system/framework/framework.jar" \
                        "smali_classes2/android/hardware/fingerprint/FingerprintManager.smali" "return" \
                        "semGetTransitionEffectValue()I" \
                        "1"
                elif [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"transition_effect_off"* ]]; then
                    SMALI_PATCH "system" "system/framework/framework.jar" \
                        "smali_classes2/android/hardware/fingerprint/FingerprintManager.smali" "return" \
                        "semGetTransitionEffectValue()I" \
                        "0"
                fi
            elif [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$TARGET_FINGERPRINT_CONFIG_SENSOR")" == "side" ]]; then
                SOURCE_FINGERPRINT_CONFIG_SENSOR="google_touch_side,navi=1"

                ADD_TO_WORK_DIR "b4qxxx" "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" 0 0 644 "u:object_r:system_file:s0"
                APPLY_PATCH "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" \
                    "$MODPATH/fingerprint/side_fp/BiometricSetting.apk/0001-Add-FEATURE_FINGERPRINT_JDM_HAL-support.patch"

                APPLY_PATCH "system" "system/framework/framework.jar" \
                    "$MODPATH/fingerprint/side_fp/framework.jar/0001-Add-side-fingerprint-sensor-support.patch"
                APPLY_PATCH "system" "system/framework/services.jar" \
                    "$MODPATH/fingerprint/side_fp/services.jar/0001-Add-side-fingerprint-sensor-support.patch"
                EVAL "sed -i \"/implements/i .implements Lcom\/android\/server\/biometrics\/sensors\/fingerprint\/SemFpHalLifecycleListener;\" \"$APKTOOL_DIR/system/framework/services.jar/smali/com/android/server/biometrics/sensors/fingerprint/SemFingerprintServiceExtImpl.smali\""
                APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$MODPATH/fingerprint/side_fp/SecSettings.apk/0001-Add-side-fingerprint-sensor-support.patch"
                EVAL "sed -i \"s/^\.implements.*/.implements Landroid\/widget\/CompoundButton\$OnCheckedChangeListener;/g\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/biometrics/fingerprint/SuwFingerprintUsefulFeature\\\$\\\$ExternalSyntheticLambda1.smali\""
                SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/biometrics/fingerprint/SuwFingerprintUsefulFeature\$\$ExternalSyntheticLambda4.smali" "remove"
                SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/biometrics/fingerprint/SuwFingerprintUsefulFeature\$\$ExternalSyntheticLambda9.smali" "remove"
                SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/biometrics/fingerprint/SuwFingerprintUsefulFeature\$1.smali" "remove"
                APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "$MODPATH/fingerprint/side_fp/SystemUI.apk/0001-Add-side-fingerprint-sensor-support.patch"
                EVAL "sed -i \"s/^\.implements.*/.implements Ljava\/util\/function\/Consumer;/g\" \"$APKTOOL_DIR/system_ext/priv-app/SystemUI/SystemUI.apk/smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\\\$\\\$ExternalSyntheticLambda28.smali\""
                SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\$\$ExternalSyntheticLambda24.smali" "remove"
                SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\$\$ExternalSyntheticLambda29.smali" "remove"
                SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\$\$ExternalSyntheticLambda33.smali" "remove"
                SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\$\$ExternalSyntheticLambda40.smali" "remove"
                SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "smali/com/android/keyguard/KeyguardSecUpdateMonitorImpl\$\$ExternalSyntheticLambda42.smali" "remove"

                if [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"navi=1"* ]]; then
                    LOG "- Enabling FP_FEATURE_GESTURE_MODE:Z in /system/system/framework/services.jar/smali/com/android/server/biometrics/SemBiometricFeature.smali"
                    SMALI_PATCH "system" "system/framework/services.jar" \
                        "smali/com/android/server/biometrics/SemBiometricFeature.smali" "replace" \
                        "<clinit>()V" \
                        "sput-boolean v3, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_GESTURE_MODE:Z" \
                        "sput-boolean v2, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_GESTURE_MODE:Z" \
                        > /dev/null
                fi
                if [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"swipe_enroll"* ]]; then
                    LOG "- Enabling FP_FEATURE_SWIPE_ENROLL:Z in /system/system/framework/services.jar/smali/com/android/server/biometrics/SemBiometricFeature.smali"
                    SMALI_PATCH "system" "system/framework/services.jar" \
                        "smali/com/android/server/biometrics/SemBiometricFeature.smali" "replace" \
                        "<clinit>()V" \
                        "sput-boolean v3, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_SWIPE_ENROLL:Z" \
                        "sput-boolean v2, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_SWIPE_ENROLL:Z" \
                        > /dev/null
                fi
                if [[ "$TARGET_FINGERPRINT_CONFIG_SENSOR" == *"wof_off"* ]]; then
                    LOG "- Enabling FP_FEATURE_WOF_OPTION_DEFAULT_OFF:Z in /system/system/framework/services.jar/smali/com/android/server/biometrics/SemBiometricFeature.smali"
                    SMALI_PATCH "system" "system/framework/services.jar" \
                        "smali/com/android/server/biometrics/SemBiometricFeature.smali" "replace" \
                        "<clinit>()V" \
                        "sput-boolean v3, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_WOF_OPTION_DEFAULT_OFF:Z" \
                        "sput-boolean v2, Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_WOF_OPTION_DEFAULT_OFF:Z" \
                        > /dev/null
                fi
            elif [[ "$(GET_FINGERPRINT_SENSOR_TYPE "$TARGET_FINGERPRINT_CONFIG_SENSOR")" != "ultrasonic" ]]; then
                # TODO handle this condition
                LOG_MISSING_PATCHES "SOURCE_FINGERPRINT_CONFIG_SENSOR" "TARGET_FINGERPRINT_CONFIG_SENSOR"
            fi
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_FINGERPRINT_CONFIG_SENSOR" "TARGET_FINGERPRINT_CONFIG_SENSOR"
        fi
    fi

    if [[ "$SOURCE_FINGERPRINT_CONFIG_SENSOR" != "$TARGET_FINGERPRINT_CONFIG_SENSOR" ]]; then
        SMALI_PATCH "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" \
            "smali/com/samsung/android/biometrics/app/setting/DisplayStateManager.smali" "replace" \
            "<init>(Lcom/samsung/android/biometrics/app/setting/BiometricsUIService;)V" \
            "$SOURCE_FINGERPRINT_CONFIG_SENSOR" \
            "$TARGET_FINGERPRINT_CONFIG_SENSOR"
    fi
fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS
if [[ "$SOURCE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" != "$TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" ]]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" "$TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS"

    SMALI_PATCH "system" "system/framework/services.jar" \
        "$PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR/com/android/server/power/PowerManagerUtil.smali" "replace" \
        "<clinit>()V" \
        "$SOURCE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" \
        "$TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS"
    SMALI_PATCH "system" "system/framework/ssrm.jar" \
        "smali/com/android/server/ssrm/PreMonitor.smali" "replace" \
        "getBrightness()Ljava/lang/String;" \
        "$SOURCE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" \
        "$TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS"
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/Rune.smali" "replace" \
        "<clinit>()V" \
        "$SOURCE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" \
        "$TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS"
fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_SEAMLESS_BRT
# SEC_PRODUCT_FEATURE_LCD_CONFIG_SEAMLESS_LUX
#
# Apply before SEC_PRODUCT_FEATURE_LCD_CONFIG_HFR_* to avoid conflicts
if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
    PRODUCT_REFRESH_CONFIG_SMALI_DIR="smali_classes5"
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/hfr/framework.jar/0002-Allow-custom-refresh-rate-thresholds-sdk37.patch"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replaceall" \
        "CONFIG_SEAMLESS_BRT" "${TARGET_LCD_CONFIG_SEAMLESS_BRT//none/}"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replaceall" \
        "CONFIG_SEAMLESS_LUX" "${TARGET_LCD_CONFIG_SEAMLESS_LUX//none/}"
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replaceall" \
        "CONFIG_HFR_NS" "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS//none/}"
else
    PRODUCT_REFRESH_CONFIG_SMALI_DIR="smali_classes6"
    if [[ "$SOURCE_LCD_CONFIG_SEAMLESS_BRT" != "$TARGET_LCD_CONFIG_SEAMLESS_BRT" ]] || \
            [[ "$SOURCE_LCD_CONFIG_SEAMLESS_LUX" != "$TARGET_LCD_CONFIG_SEAMLESS_LUX" ]]; then
        if [[ "$SOURCE_LCD_CONFIG_SEAMLESS_BRT" != "none" ]] && [[ "$SOURCE_LCD_CONFIG_SEAMLESS_LUX" != "none" ]] && \
                [[ "$TARGET_LCD_CONFIG_SEAMLESS_BRT" == "none" ]] && [[ "$TARGET_LCD_CONFIG_SEAMLESS_LUX" == "none" ]]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/hfr/framework.jar/0001-Remove-brightness-threshold-values.patch"
        elif [[ "$SOURCE_LCD_CONFIG_SEAMLESS_BRT" != "none" ]] && [[ "$SOURCE_LCD_CONFIG_SEAMLESS_LUX" != "none" ]] && \
                [[ "$TARGET_LCD_CONFIG_SEAMLESS_BRT" != "none" ]] && [[ "$TARGET_LCD_CONFIG_SEAMLESS_LUX" != "none" ]]; then
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "dump(Ljava/io/PrintWriter;Ljava/lang/String;Z)V" \
                "SEAMLESS_BRT: $SOURCE_LCD_CONFIG_SEAMLESS_BRT" \
                "SEAMLESS_BRT: $TARGET_LCD_CONFIG_SEAMLESS_BRT"
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "dump(Ljava/io/PrintWriter;Ljava/lang/String;Z)V" \
                "SEAMLESS_LUX: $SOURCE_LCD_CONFIG_SEAMLESS_LUX" \
                "SEAMLESS_LUX: $TARGET_LCD_CONFIG_SEAMLESS_LUX"
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "getMainInstance()Lcom/samsung/android/hardware/display/RefreshRateConfig;" \
                "$SOURCE_LCD_CONFIG_SEAMLESS_BRT" \
                "$TARGET_LCD_CONFIG_SEAMLESS_BRT"
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "getMainInstance()Lcom/samsung/android/hardware/display/RefreshRateConfig;" \
                "$SOURCE_LCD_CONFIG_SEAMLESS_LUX" \
                "$TARGET_LCD_CONFIG_SEAMLESS_LUX"
        else
            # TODO handle these conditions
            LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_SEAMLESS_BRT" "TARGET_LCD_CONFIG_SEAMLESS_BRT" || true
            LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_SEAMLESS_LUX" "TARGET_LCD_CONFIG_SEAMLESS_LUX"
        fi
    fi

fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE
if [[ "$SOURCE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" != "$TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" ]]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" "$TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE"

    SMALI_PATCH "system" "system/framework/framework.jar" \
        "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
        "$PRODUCT_REFRESH_DUMP_METHOD" \
        "HFR_DEFAULT_REFRESH_RATE: $SOURCE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" \
        "HFR_DEFAULT_REFRESH_RATE: $TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE"
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
        "getHighRefreshRateDefaultValue(Landroid/content/Context;I)I" \
        "$SOURCE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" \
        "$TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE"
    SMALI_PATCH "system" "system/priv-app/SettingsProvider/SettingsProvider.apk" \
        "smali/com/android/providers/settings/DatabaseHelper.smali" "replace" \
        "loadRefreshRateMode(Landroid/database/sqlite/SQLiteStatement;Ljava/lang/String;)V" \
        "$SOURCE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" \
        "$TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE"
fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_HFR_MODE
if [[ "$SOURCE_LCD_CONFIG_HFR_MODE" != "$TARGET_LCD_CONFIG_HFR_MODE" ]]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_MODE" "$TARGET_LCD_CONFIG_HFR_MODE"

    if [ "$SOURCE_PLATFORM_SDK_VERSION" != "37" ]; then
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "smali_classes2/android/inputmethodservice/SemImsRune.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
            "$PRODUCT_REFRESH_DUMP_METHOD" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" "${TARGET_LCD_CONFIG_HFR_MODE//none/}"
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
            "getMainInstance()Lcom/samsung/android/hardware/display/RefreshRateConfig;" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" "${TARGET_LCD_CONFIG_HFR_MODE//none/}"
    else
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
            "$PRODUCT_REFRESH_DUMP_METHOD" \
            "HFR_MODE: $SOURCE_LCD_CONFIG_HFR_MODE" \
            "HFR_MODE: $TARGET_LCD_CONFIG_HFR_MODE"
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
        SDK37_PATCH_HFR_MODE_RUNES
    else
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/rune/CoreRune.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
        SMALI_PATCH "system" "system/framework/gamemanager.jar" \
            "smali/com/samsung/android/game/VrrManager.smali" "replace" \
            "<init>(Landroid/hardware/display/DisplayManager;Lcom/samsung/android/game/ActionLogger;Ljava/util/Map;Ljava/util/List;)V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    else
        SMALI_PATCH "system" "system/framework/gamemanager.jar" \
            "smali/com/samsung/android/game/GameManagerService.smali" "replace" \
            "isVariableRefreshRateSupported()Ljava/lang/String;" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
    SMALI_PATCH "system" "system/framework/secinputdev-service.jar" \
        "smali/com/samsung/android/hardware/secinputdev/utils/SemInputFeatures.smali" "replaceall" \
        "\\\"$SOURCE_LCD_CONFIG_HFR_MODE\\\"" \
        "\\\"$TARGET_LCD_CONFIG_HFR_MODE\\\""
    SMALI_PATCH "system" "system/framework/secinputdev-service.jar" \
        "smali/com/samsung/android/hardware/secinputdev/utils/SemInputFeaturesExtra.smali" "replaceall" \
        "\\\"$SOURCE_LCD_CONFIG_HFR_MODE\\\"" \
        "\\\"$TARGET_LCD_CONFIG_HFR_MODE\\\""
    if [ "$SOURCE_PLATFORM_SDK_VERSION" != "37" ]; then
        SMALI_PATCH "system" "system/framework/services.jar" \
            "$PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR/com/android/server/power/PowerManagerUtil.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
            "getHighRefreshRateSeamlessType(I)I" \
            "const/4 p0, 0x$SOURCE_LCD_CONFIG_HFR_MODE" \
            "const/4 p0, 0x$TARGET_LCD_CONFIG_HFR_MODE"
    else
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
            "getHighRefreshRateSeamlessType(I)I" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
            "isSupportMaxHS60RefreshRate(I)Z" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
    SMALI_PATCH "system" "system/priv-app/SettingsProvider/SettingsProvider.apk" \
        "smali/com/android/providers/settings/DatabaseHelper.smali" "replace" \
        "loadRefreshRateMode(Landroid/database/sqlite/SQLiteStatement;Ljava/lang/String;)V" \
        "$SOURCE_LCD_CONFIG_HFR_MODE" \
        "$TARGET_LCD_CONFIG_HFR_MODE"
    if [ "$SOURCE_PLATFORM_SDK_VERSION" != "37" ]; then
        SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
            "$PRODUCT_SYSTEMUI_BASIC_RUNE_SMALI_DIR/com/android/systemui/BasicRune.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
        SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
            "$PRODUCT_SYSTEMUI_LS_RUNE_SMALI_DIR/com/android/systemui/LsRune.smali" "replace" \
            "<clinit>()V" \
            "$SOURCE_LCD_CONFIG_HFR_MODE" \
            "$TARGET_LCD_CONFIG_HFR_MODE"
    fi
fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE
if [[ "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" != "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" ]]; then
    if [[ "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" != "none" ]]; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE"
    else
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "0"
    fi

    if [[ "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" != "none" ]]; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "$PRODUCT_REFRESH_DUMP_METHOD" \
                "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
        else
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "$PRODUCT_REFRESH_DUMP_METHOD" \
                "HFR_SUPPORTED_REFRESH_RATE: $SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" \
                "HFR_SUPPORTED_REFRESH_RATE: ${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
        fi
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
            "getMainInstance()Lcom/samsung/android/hardware/display/RefreshRateConfig;" \
            "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" \
            "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
            "getHighRefreshRateSupportedValues(I)[Ljava/lang/String;" \
            "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" \
            "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
        if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/display/SecDisplayUtils.smali" "replace" \
                "isSupportMaxHS60RefreshRate(I)Z" \
                "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" \
                "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
        fi
        SMALI_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
            "smali_classes2/com/android/systemui/keyguard/KeyguardViewMediatorHelperImpl\$\$ExternalSyntheticLambda0.smali" "replace" \
            "invoke()Ljava/lang/Object;" \
            "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" \
            "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE//none/}"
    else
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE"
    fi
fi

# SEC_PRODUCT_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS
if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
    if [[ "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" != "none" ]]; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS"
    else
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" --delete
    fi
else
    if [[ "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" != "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" ]]; then
        if [[ "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" != "none" ]]; then
            if [[ "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" != "none" ]]; then
                SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" "$TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS"
            else
                SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" --delete
            fi

            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "$PRODUCT_REFRESH_DUMP_METHOD" \
                "HFR_SUPPORTED_REFRESH_RATE_NS: $SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" \
                "HFR_SUPPORTED_REFRESH_RATE_NS: ${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS//none/}"
            SMALI_PATCH "system" "system/framework/framework.jar" \
                "$PRODUCT_REFRESH_CONFIG_SMALI_DIR/com/samsung/android/hardware/display/RefreshRateConfig.smali" "replace" \
                "getMainInstance()Lcom/samsung/android/hardware/display/RefreshRateConfig;" \
                "$SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" \
                "${TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS//none/}"
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS" "TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS"
        fi
    fi

fi

# SEC_PRODUCT_FEATURE_LCD_SUPPORT_MDNIE_HW
# SEC_PRODUCT_FEATURE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION
if $SOURCE_LCD_SUPPORT_MDNIE_HW && [[ "$SOURCE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" != "0" ]]; then
    if ! $TARGET_LCD_SUPPORT_MDNIE_HW; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_LCD_SUPPORT_MDNIE_HW" --delete

        if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/mdnie/hw/framework.jar/0001-Disable-HW-mDNIe.patch"
            if [[ "$TARGET_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" == "0" ]]; then
                APPLY_PATCH "system" "system/framework/framework.jar" \
                    "$MODPATH/mdnie/hw/framework.jar/0002-Disable-A11Y_COLOR_BOOL_SUPPORT_DMC_COLORWEAKNESS.patch"
            fi
            APPLY_PATCH "system" "system/framework/services.jar" \
                "$MODPATH/mdnie/hw/services.jar/0001-Disable-HW-mDNIe.patch"
        else
            APPLY_PATCH "system" "system/framework/framework.jar" \
                "$MODPATH/mdnie/hw/framework.jar/0003-Disable-HW-mDNIe-One-UI-9.patch"
        fi
    fi
elif $SOURCE_LCD_SUPPORT_MDNIE_HW && [[ "$SOURCE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" == "0" ]]; then
    # TODO handle these conditions
    LOG_MISSING_PATCHES "SOURCE_LCD_SUPPORT_MDNIE_HW" "TARGET_LCD_SUPPORT_MDNIE_HW" || true
    LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" "TARGET_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION"
else
    if $TARGET_LCD_SUPPORT_MDNIE_HW || \
            [[ "$SOURCE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" != "$TARGET_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" ]]; then
        # TODO handle these conditions
        LOG_MISSING_PATCHES "SOURCE_LCD_SUPPORT_MDNIE_HW" "TARGET_LCD_SUPPORT_MDNIE_HW" || true
        LOG_MISSING_PATCHES "SOURCE_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION" "TARGET_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION"
    fi
fi

# SEC_PRODUCT_FEATURE_RIL_FEATURES
if [[ "$SOURCE_RIL_FEATURES" != "$TARGET_RIL_FEATURES" ]]; then
    if [[ "$SOURCE_RIL_FEATURES" != "none" ]]; then
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_TELEPHONY_SMALI_DIR/com/android/internal/telephony/TelephonyFeatures.smali" "replaceall" \
            "$SOURCE_RIL_FEATURES" \
            "${TARGET_RIL_FEATURES//none/}"
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            # R8 folded the feature string into the dump message.
            SMALI_PATCH "system" "system/framework/telephony-common.jar" \
                "smali/com/android/internal/telephony/TelephonyLogger.smali" "replaceall" \
                "$SOURCE_RIL_FEATURES" \
                "${TARGET_RIL_FEATURES//none/}"
        else
            SMALI_PATCH "system" "system/framework/telephony-common.jar" \
                "smali/com/android/internal/telephony/TelephonyLogger.smali" "replace" \
                "dump(Ljava/io/FileDescriptor;Ljava/io/PrintWriter;[Ljava/lang/String;)V" \
                "$SOURCE_RIL_FEATURES" \
                "${TARGET_RIL_FEATURES//none/}"
            SMALI_PATCH "system" "system/priv-app/TeleService/TeleService.apk" \
                "smali/com/samsung/telephony/model/feature/tag/SamsungProductFeatureTag.smali" "replaceall" \
                "$SOURCE_RIL_FEATURES" \
                "${TARGET_RIL_FEATURES//none/}"
        fi
        SMALI_PATCH "system" "system/priv-app/TeleService/TeleService.apk" \
            "smali/com/samsung/telephony/model/feature/SamsungFeatureSatellite.smali" "replaceall" \
            "$SOURCE_RIL_FEATURES" \
            "${TARGET_RIL_FEATURES//none/}"
    else
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_RIL_FEATURES" "TARGET_RIL_FEATURES"
    fi
fi

# SEC_PRODUCT_FEATURE_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT
if [[ "$SOURCE_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" != "$TARGET_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" ]]; then
    if [[ "$SOURCE_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" == "1" ]] && \
            [[ "$TARGET_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" != "1" ]]; then
        SMALI_PATCH "system" "system/framework/framework.jar" \
            "$PRODUCT_TELEPHONY_SMALI_DIR/com/android/internal/telephony/TelephonyFeatures.smali" "return" \
            "isOneTray()Z" \
            "false"
    elif [[ "$SOURCE_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" != "1" ]] && \
            [[ "$TARGET_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" == "1" ]]; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT" "TARGET_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT"
    fi
fi

# SEC_PRODUCT_FEATURE_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG
if $SOURCE_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG; then
    if ! $TARGET_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG; then
        APPLY_PATCH "system" "system/framework/telephony-common.jar" \
            "$MODPATH/ril/telephony-common.jar/0001-Disable-RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG.patch"
    fi
else
    if $TARGET_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG" "TARGET_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG"
    fi
fi

# SEC_PRODUCT_FEATURE_SECURITY_SUPPORT_STRONGBOX
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"

if [ ! -f "$FW_DIR/$TARGET_FIRMWARE_PATH/vendor/etc/permissions/android.hardware.strongbox_keystore.xml" ]; then
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes6/com/samsung/android/service/DeviceIDProvisionService/DeviceIDProvisionManager\$DeviceIDProvisionWorker.smali" "return" \
        "isSupportStrongboxDeviceID()Z" \
        "false"
fi

# SEC_PRODUCT_FEATURE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD
# SEC_PRODUCT_FEATURE_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD
# SEC_PRODUCT_FEATURE_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD
if [[ "$SOURCE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" != "$TARGET_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" ]] || \
        [[ "$SOURCE_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" != "$TARGET_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" ]] || \
        [[ "$SOURCE_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD" != "$TARGET_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD" ]]; then
    if { [[ "$SOURCE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" == "100" ]] || \
            { [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]] && [[ "$SOURCE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" == "0" ]]; }; } && \
            [[ "$SOURCE_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" == "0" ]] && \
            [[ "$SOURCE_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD" == "0" ]]; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/thresholds/semwifi-service.jar/0002-Allow-custom-booster-thresholds-values-sdk37.patch"
        else
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/thresholds/semwifi-service.jar/0001-Allow-custom-booster-thresholds-values.patch"
        fi
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "replace" \
            "getBoosterThresholds()[I" \
            "CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" \
            "$TARGET_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" | \
            sed "s/CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD/$SOURCE_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD/g"
        [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "replace" \
            "getBoosterThresholds()[I" \
            "CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" \
            "$TARGET_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" | \
            sed "s/CONFIG_CPU_CSTATE_DISABLE_THRESHOLD/$SOURCE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD/g"
        [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "replace" \
            "getBoosterThresholds()[I" \
            "CONFIG_L1SS_DISABLE_THRESHOLD" \
            "$TARGET_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD" | \
            sed "s/CONFIG_L1SS_DISABLE_THRESHOLD/$SOURCE_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD/g"
        [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
    else
        # TODO handle these conditions
        LOG_MISSING_PATCHES "SOURCE_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" "TARGET_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD" || true
        LOG_MISSING_PATCHES "SOURCE_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" "TARGET_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD" || true
        LOG_MISSING_PATCHES "SOURCE_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD" "TARGET_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_CONFIG_CUSTOM_BACKOFF
if [[ "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" != "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF" ]]; then
    if [[ "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" != "none" ]] && [[ "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF" != "none" ]]; then
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/SemWifiCoexManager.smali" "replaceall" \
            "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" \
            "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF"
    elif [[ "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" == "none" ]] && [[ "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF" != "none" ]]; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/custom_backoff/semwifi-service.jar/0001-Allow-custom-CUSTOM_BACKOFF-value.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/SemWifiCoexManager.smali" "replaceall" \
            "CONFIG_CUSTOM_BACKOFF" \
            "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF" | \
            sed "s/CONFIG_CUSTOM_BACKOFF/$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF/g"
        [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
    elif [[ "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" != "none" ]] && [[ "$TARGET_WLAN_CONFIG_CUSTOM_BACKOFF" == "none" ]]; then
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]]; then
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiCoexManager.smali" "replaceall" \
                "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" ""
        else
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiCoexManager.smali" "replaceall" \
                "$SOURCE_WLAN_CONFIG_CUSTOM_BACKOFF" \
                "CONFIG_CUSTOM_BACKOFF" > /dev/null
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/custom_backoff/semwifi-service.jar/0001-Remove-CUSTOM_BACKOFF-value.patch"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_CONFIG_SEPARATE_ANT_BACKOFF
if [[ "$SOURCE_WLAN_CONFIG_SEPARATE_ANT_BACKOFF" != "$TARGET_WLAN_CONFIG_SEPARATE_ANT_BACKOFF" ]]; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/backoff/BackOffFeatureUtil.smali" "return" \
        "getSeparateAntennaType()Ljava/lang/String;" \
        "${TARGET_WLAN_CONFIG_SEPARATE_ANT_BACKOFF//none/}"
fi

# SEC_PRODUCT_FEATURE_WLAN_CONFIG_SINGLE_ANT_BACKOFF
if [[ "$SOURCE_WLAN_CONFIG_SINGLE_ANT_BACKOFF" != "$TARGET_WLAN_CONFIG_SINGLE_ANT_BACKOFF" ]]; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/backoff/BackOffFeatureUtil.smali" "return" \
        "getSingleAntennaType()Ljava/lang/String;" \
        "${TARGET_WLAN_CONFIG_SINGLE_ANT_BACKOFF//none/}"
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_80211AX
# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_80211AX_6GHZ
if $SOURCE_WLAN_SUPPORT_80211AX; then
    if $TARGET_WLAN_SUPPORT_80211AX; then
        if ! $SOURCE_WLAN_SUPPORT_80211AX_6GHZ; then
            if $TARGET_WLAN_SUPPORT_80211AX_6GHZ; then
                APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                    "$MODPATH/wifi/80211ax_6ghz/semwifi-service.jar/0001-Enable-80211AX_6GHZ-support.patch"
                APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$MODPATH/wifi/80211ax_6ghz/SecSettings.apk/0001-Enable-80211AX_6GHZ-support.patch"
                APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                    "$MODPATH/wifi/80211ax_6ghz/SystemUI.apk/0001-Enable-80211AX_6GHZ-support.patch"
            fi
        else
            if ! $TARGET_WLAN_SUPPORT_80211AX_6GHZ; then
                if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]]; then
                    APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                        "$MODPATH/wifi/80211ax_6ghz/semwifi-service.jar/0001-Disable-80211AX_6GHZ-support.patch"
                    if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
                        APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                            "$MODPATH/wifi/80211ax_6ghz/SecSettings.apk/0002-Disable-80211AX_6GHZ-support-sdk37.patch"
                    else
                        APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                            "$MODPATH/wifi/80211ax_6ghz/SecSettings.apk/0001-Disable-80211AX_6GHZ-support.patch"
                    fi
                    if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
                        APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                            "$MODPATH/wifi/80211ax_6ghz/SystemUI.apk/0002-Disable-80211AX_6GHZ-support-sdk37.patch"
                    else
                        APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                            "$MODPATH/wifi/80211ax_6ghz/SystemUI.apk/0001-Disable-80211AX_6GHZ-support.patch"
                    fi
                    if [ -f "$WORK_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk" ]; then
                        DECODE_APK "product" "overlay/SoftapOverlay/SoftapOverlay.apk"
                        EVAL "sed -i '/name=\"config_wifi6ghzSupport\"/s/>true</>false</' \"$APKTOOL_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk/res/values/bools.xml\""
                    fi
                else
                    # TODO handle this condition
                    LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_80211AX_6GHZ" "TARGET_WLAN_SUPPORT_80211AX_6GHZ"
                fi
            fi
        fi
    else
        if $TARGET_WLAN_SUPPORT_80211AX_6GHZ; then
            ABORT "TARGET_WLAN_SUPPORT_80211AX is required by TARGET_WLAN_SUPPORT_80211AX_6GHZ"
        fi
        if ! $SOURCE_WLAN_SUPPORT_80211AX_6GHZ; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/80211ax/SecSettings.apk/0001-Disable-80211AX-support.patch"
            APPLY_PATCH "system_ext" "priv-app/SystemUI/SystemUI.apk" \
                "$MODPATH/wifi/80211ax/SystemUI.apk/0001-Disable-80211AX-support.patch"
        else
            # TODO handle these conditions
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_80211AX" "TARGET_WLAN_SUPPORT_80211AX" || true
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_80211AX_6GHZ" "TARGET_WLAN_SUPPORT_80211AX_6GHZ"
        fi
    fi
else
    if $SOURCE_WLAN_SUPPORT_80211AX_6GHZ; then
        ABORT "SOURCE_WLAN_SUPPORT_80211AX is required by SOURCE_WLAN_SUPPORT_80211AX_6GHZ"
    fi
    if $TARGET_WLAN_SUPPORT_80211AX; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_80211AX" "TARGET_WLAN_SUPPORT_80211AX"
    fi
    if $TARGET_WLAN_SUPPORT_80211AX_6GHZ; then
        ABORT "TARGET_WLAN_SUPPORT_80211AX is required by TARGET_WLAN_SUPPORT_80211AX_6GHZ"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_APE_SERVICE
# SEC_PRODUCT_FEATURE_WLAN_CONFIG_CONNECTION_PERSONALIZATION
# SEC_PRODUCT_FEATURE_WLAN_CONFIG_DYNAMIC_SWITCH
if [[ "$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION" != "$TARGET_WLAN_CONFIG_CONNECTION_PERSONALIZATION" ]] || \
        [[ "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" != "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH" ]] || \
        [[ "$SOURCE_WLAN_SUPPORT_APE_SERVICE" != "$TARGET_WLAN_SUPPORT_APE_SERVICE" ]]; then
    if { [[ "$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION" == "1" ]] || \
            { [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]] && [[ "$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION" == "3" ]]; }; } && $SOURCE_WLAN_SUPPORT_APE_SERVICE; then
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -lt "37" ]] && [[ "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" != "0" ]]; then
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiInjector.smali" "replace" \
                "<init>(Landroid/content/Context;)V" \
                "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" \
                "0" > /dev/null
        fi
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/connection_personalization/semwifi-service.jar/0002-Allow-custom-CONNECTION_PERSONALIZATION-value-sdk37.patch"
        else
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/connection_personalization/semwifi-service.jar/0001-Allow-custom-CONNECTION_PERSONALIZATION-value.patch"
        fi
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -lt "37" ]] && [[ "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" != "0" ]]; then
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiInjector.smali" "replace" \
                "<init>(Landroid/content/Context;)V" \
                "0" \
                "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" > /dev/null
        fi
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiInjector.smali" "replace" \
                "<init>(Landroid/content/Context;)V" \
                "CONFIG_CONNECTION_PERSONALIZATION" \
                "$TARGET_WLAN_CONFIG_CONNECTION_PERSONALIZATION" | \
                sed "s/CONFIG_CONNECTION_PERSONALIZATION/$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION/g"
            [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
        fi
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            # SDK 37 BtmController already reports the t2s availability value.
            :
        elif [[ "$SOURCE_PLATFORM_SDK_VERSION" -gt "37" ]]; then
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$PRODUCT_DISPLAY_SMALI_DIR/com/samsung/android/settings/wifi/develop/compatibility/btm/BtmController.smali" "replace" \
                "getAvailabilityStatus()I" \
                "$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION" \
                "$TARGET_WLAN_CONFIG_CONNECTION_PERSONALIZATION"
        else
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/connection_personalization/SecSettings.apk/0001-Allow-custom-CONNECTION_PERSONALIZATION-value.patch"
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "smali_classes3/com/samsung/android/settings/wifi/develop/btm/BtmController.smali" "replace" \
                "getAvailabilityStatus()I" \
                "CONFIG_CONNECTION_PERSONALIZATION" \
                "$TARGET_WLAN_CONFIG_CONNECTION_PERSONALIZATION" | \
                sed "s/CONFIG_CONNECTION_PERSONALIZATION/$SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION/g"
            [ "${PIPESTATUS[0]}" -eq 0 ] || return 1
        fi

        if [[ "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" != "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH" ]]; then
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiInjector.smali" "replace" \
                "<init>(Landroid/content/Context;)V" \
                "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" \
                "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH"
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/SemWifiResourceManager.smali" "replace" \
                "<init>(Landroid/content/Context;Lcom/samsung/android/server/wifi/halclient/SemWifiNative;Lcom/samsung/android/server/wifi/SemWifiInjector;)V" \
                "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" \
                "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH"
            if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]]; then
                SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "smali_classes3/com/samsung/android/settings/development/SecDevelopmentSettingsDashboardFragment.smali" "replace" \
                    "buildPreferenceControllers\$1(Landroid/content/Context;Lcom/android/settingslib/core/lifecycle/Lifecycle;)Ljava/util/List;" \
                    "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" \
                    "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH"
            else
                SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "smali_classes2/com/android/settings/development/WifiSafePreferenceController.smali" "replace" \
                    "<init>(Landroid/content/Context;)V" \
                    "$SOURCE_WLAN_CONFIG_DYNAMIC_SWITCH" \
                    "$TARGET_WLAN_CONFIG_DYNAMIC_SWITCH"
            fi
        fi

        if ! $TARGET_WLAN_SUPPORT_APE_SERVICE; then
            if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
                APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                    "$MODPATH/wifi/ape_service/semwifi-service.jar/0002-Disable-APE_SERVICE-support-sdk37.patch"
            else
                APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                    "$MODPATH/wifi/ape_service/semwifi-service.jar/0001-Disable-APE_SERVICE-support.patch"
            fi
            if [[ "$SOURCE_PLATFORM_SDK_VERSION" -lt "37" ]]; then
                SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                    "smali/com/samsung/android/server/wifi/SemQboxController\$1.smali" "remove"
            fi
            if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
                APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$MODPATH/wifi/ape_service/SecSettings.apk/0002-Disable-APE_SERVICE-support-sdk37.patch"
            else
                APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                    "$MODPATH/wifi/ape_service/SecSettings.apk/0001-Disable-APE_SERVICE-support.patch"
            fi
        fi
    else
        # TODO handle these conditions
        LOG_MISSING_PATCHES "SOURCE_WLAN_CONFIG_CONNECTION_PERSONALIZATION" "TARGET_WLAN_CONFIG_CONNECTION_PERSONALIZATION" || true
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_APE_SERVICE" "TARGET_WLAN_SUPPORT_APE_SERVICE"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MBO
if ! $SOURCE_WLAN_SUPPORT_MBO && $TARGET_WLAN_SUPPORT_MBO; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isMBOSupported()Z" \
        "true"
elif $SOURCE_WLAN_SUPPORT_MBO && ! $TARGET_WLAN_SUPPORT_MBO; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isMBOSupported()Z" \
        "false"
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MIMO
if ! $SOURCE_WLAN_SUPPORT_MIMO && $TARGET_WLAN_SUPPORT_MIMO; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemWifiServiceImpl.smali" "return" \
        "getNumOfWifiAnt()I" \
        "2"
elif $SOURCE_WLAN_SUPPORT_MIMO && ! $TARGET_WLAN_SUPPORT_MIMO; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemWifiServiceImpl.smali" "return" \
        "getNumOfWifiAnt()I" \
        "1"
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_11AX
if $SOURCE_WLAN_SUPPORT_MOBILEAP_11AX; then
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_11AX; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/80211ax/semwifi-service.jar/0001-Disable-MOBILEAP_11AX-support.patch"
    fi
else
    if $TARGET_WLAN_SUPPORT_MOBILEAP_11AX; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_11AX" "TARGET_WLAN_SUPPORT_MOBILEAP_11AX"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY; then
    if $TARGET_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/5g_basedon_country/semwifi-service.jar/0001-Enable-MOBILEAP_5G_BASEDON_COUNTRY-support.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_5G_BASEDON_COUNTRY=false" \
            "SPF_5G_BASEDON_COUNTRY=true"
    fi
else
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY; then
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]]; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/5g_basedon_country/semwifi-service.jar/0001-Disable-unsupported-capabilities.patch"
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
                "SPF_5G_BASEDON_COUNTRY=true" \
                "SPF_5G_BASEDON_COUNTRY=false"
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY" "TARGET_WLAN_SUPPORT_MOBILEAP_5G_BASEDON_COUNTRY"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_6G
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_6G && $TARGET_WLAN_SUPPORT_MOBILEAP_6G; then
    ADD_TO_WORK_DIR "b0qxxx" "product" "overlay/SoftapOverlay6GHz/SoftapOverlay6GHz.apk" 0 0 644 "u:object_r:system_file:s0"

    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
        "SPF_6G=false" \
        "SPF_6G=true"
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isSupportMobileAp6G()Z" \
        "true"
elif $SOURCE_WLAN_SUPPORT_MOBILEAP_6G && ! $TARGET_WLAN_SUPPORT_MOBILEAP_6G; then
    if [ -f "$WORK_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk" ]; then
        DECODE_APK "product" "overlay/SoftapOverlay/SoftapOverlay.apk"
        EVAL "sed -i '/name=\"config_wifiSoftap6ghzSupported\"/s/>true</>false</' \"$APKTOOL_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk/res/values/bools.xml\""
        EVAL "sed -i '/name=\"config_wifiLocalOnlyHotspot6ghz\"/s/>true</>false</' \"$APKTOOL_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk/res/values/bools.xml\""
    fi
    if [ -d "$WORK_DIR/product/overlay/SoftapOverlay6GHz" ]; then
        DELETE_FROM_WORK_DIR "product" "overlay/SoftapOverlay6GHz"
    fi

    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
        "SPF_6G=true" \
        "SPF_6G=false"
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isSupportMobileAp6G()Z" \
        "false"
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_DUALAP
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_DUALAP; then
    if $TARGET_WLAN_SUPPORT_MOBILEAP_DUALAP; then
        ADD_TO_WORK_DIR "dm1qxxx" "product" "overlay/SoftapOverlayDualAp/SoftapOverlayDualAp.apk" 0 0 644 "u:object_r:system_file:s0"

        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/dualap/semwifi-service.jar/0001-Enable-MOBILEAP_DUALAP-support.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_DualAp=false" \
            "SPF_DualAp=true"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration\$6.smali" "remove"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration\$12.smali" "remove"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration\$16.smali" "remove"
        if $TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/dualap_resolution/SecSettings.apk/0001-Enable-MOBILEAP_DUALAP-support.patch"
        else
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/dualap/SecSettings.apk/0001-Enable-MOBILEAP_DUALAP-support.patch"
        fi
        SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "smali_classes3/com/samsung/android/settings/wifi/mobileap/WifiApSmartSwitchBackupRestore\$5.smali" "remove"
    fi
else
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_DUALAP; then
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]]; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/dualap/semwifi-service.jar/0001-Disable-unsupported-capabilities.patch"
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/dualap/SecSettings.apk/0001-Disable-unsupported-capabilities.patch"
            if [ -f "$WORK_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk" ]; then
                DECODE_APK "product" "overlay/SoftapOverlay/SoftapOverlay.apk"
                EVAL "sed -i '/name=\"config_wifiBridgedSoftApSupported\"/s/>true</>false</' \"$APKTOOL_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk/res/values/bools.xml\""
            fi
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
                "SPF_DualAp=true" \
                "SPF_DualAp=false"
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_DUALAP" "TARGET_WLAN_SUPPORT_MOBILEAP_DUALAP"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_OWE
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_OWE; then
    if $TARGET_WLAN_SUPPORT_MOBILEAP_OWE; then
        ADD_TO_WORK_DIR "dm1qxxx" "product" "overlay/SoftapOverlayOWE/SoftapOverlayOWE.apk" 0 0 644 "u:object_r:system_file:s0"

        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/owe/semwifi-service.jar/0001-Enable-MOBILEAP_OWE-support.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_OWE=false" \
            "SPF_OWE=true"
        APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$MODPATH/wifi/owe/SecSettings.apk/0001-Enable-MOBILEAP_OWE-support.patch"
    fi
else
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_OWE; then
        if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]]; then
            APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "$MODPATH/wifi/owe/SecSettings.apk/0001-Disable-unsupported-capabilities.patch"
            if [ -f "$WORK_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk" ]; then
                DECODE_APK "product" "overlay/SoftapOverlay/SoftapOverlay.apk"
                EVAL "sed -i '/name=\"config_wifiSoftapOweSupported\"/s/>true</>false</' \"$APKTOOL_DIR/product/overlay/SoftapOverlay/SoftapOverlay.apk/res/values/bools.xml\""
            fi
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
                "SPF_OWE=true" \
                "SPF_OWE=false"
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_OWE" "TARGET_WLAN_SUPPORT_MOBILEAP_OWE"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE
if $SOURCE_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE; then
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/power_savemode/semwifi-service.jar/0001-Disable-MOBILEAP_POWER_SAVEMODE-support.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_POWER_SAVEMODE=true" \
            "SPF_POWER_SAVEMODE=false"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemWifiApPowerSaveImpl\$\$ExternalSyntheticLambda0.smali" "remove"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemWifiApPowerSaveImpl\$\$ExternalSyntheticLambda1.smali" "remove"
    fi
else
    if $TARGET_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE" "TARGET_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC
if $SOURCE_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC; then
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC; then
        DELETE_FROM_WORK_DIR "system" "system/app/MhsAiService"
        DELETE_FROM_WORK_DIR "system" "system/etc/xgb_mhs_l1.model"

        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/prioritize_traffic/semwifi-service.jar/0001-Disable-MOBILEAP_PRIORITIZE_TRAFFIC-support.patch"
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_Prio_Traffic=true" \
            "SPF_Prio_Traffic=false"
        APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
            "$MODPATH/wifi/prioritize_traffic/SecSettings.apk/0001-Disable-MOBILEAP_PRIORITIZE_TRAFFIC-support.patch"
    fi
else
    if $TARGET_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC" "TARGET_WLAN_SUPPORT_MOBILEAP_PRIORITIZE_TRAFFIC"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SEC_SUPPORT_MOBILEAP_WIFI_CONCURRENCY
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_WIFI_CONCURRENCY; then
    if $TARGET_WLAN_SUPPORT_MOBILEAP_WIFI_CONCURRENCY; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
            # One UI 9.5 already sets mSupportWifiSharing and SPF_Concurrency to true.
            :
        else
            # Check for target flag instead as we've already took care of this SPF above
            if ! $TARGET_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE; then
                APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                    "$MODPATH/wifi/power_savemode/semwifi-service.jar/0002-Enable-MOBILEAP_WIFI_CONCURRENCY-support.patch"
            else
                APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                    "$MODPATH/wifi/wifisharing/semwifi-service.jar/0001-Enable-MOBILEAP_WIFI_CONCURRENCY-support.patch"
            fi
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
                "SPF_Concurrency=false" \
                "SPF_Concurrency=true"
        fi
    fi
else
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_WIFI_CONCURRENCY; then
        if [ "$SOURCE_PLATFORM_SDK_VERSION" = "37" ]; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/wifisharing/semwifi-service.jar/0001-Disable-MOBILEAP_WIFI_CONCURRENCY-support.patch"
            SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
                "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
                "SPF_Concurrency=true" \
                "SPF_Concurrency=false"
        else
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_WIFI_CONCURRENCY" "TARGET_WLAN_SUPPORT_MOBILEAP_WIFI_CONCURRENCY"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE
if ! $SOURCE_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE; then
    if $TARGET_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE; then
        # Check for target flag instead as we've already took care of this SPF above
        if ! $TARGET_WLAN_SUPPORT_MOBILEAP_POWER_SAVEMODE; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/power_savemode/semwifi-service.jar/0003-Enable-MOBILEAP_WIFISHARING_LITE-support.patch"
        else
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/wifisharing/semwifi-service.jar/0002-Enable-MOBILEAP_WIFISHARING_LITE-support.patch"
        fi
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/ap/SemSoftApConfiguration.smali" "replaceall" \
            "SPF_WS_Lite=false" \
            "SPF_WS_Lite=true"
    fi
else
    if ! $TARGET_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE" "TARGET_WLAN_SUPPORT_MOBILEAP_WIFISHARING_LITE"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_TWT_CONTROL
# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_LOWLATENCY
if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    if $SOURCE_WLAN_SUPPORT_TWT_CONTROL && ! $TARGET_WLAN_SUPPORT_TWT_CONTROL; then
        # One UI 9 obtains TWT feature bits from the vendor, not the old default
        # map. Treat TWT and LOWLATENCY as independent target capabilities.
        SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
            "smali/com/samsung/android/server/wifi/driver/WifiDriverFeatureProvider.smali" "return" \
            "isTwtSupported()Z" "false"
    elif ! $SOURCE_WLAN_SUPPORT_TWT_CONTROL && $TARGET_WLAN_SUPPORT_TWT_CONTROL; then
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_TWT_CONTROL" "TARGET_WLAN_SUPPORT_TWT_CONTROL"
    fi
    if ! $SOURCE_WLAN_SUPPORT_LOWLATENCY && $TARGET_WLAN_SUPPORT_LOWLATENCY; then
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_LOWLATENCY" "TARGET_WLAN_SUPPORT_LOWLATENCY"
    fi
elif $SOURCE_WLAN_SUPPORT_TWT_CONTROL && $SOURCE_WLAN_SUPPORT_LOWLATENCY; then
    if ! $TARGET_WLAN_SUPPORT_TWT_CONTROL; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/twt_control/semwifi-service.jar/0001-Disable-TWT_CONTROL-support.patch"

        if ! $TARGET_WLAN_SUPPORT_LOWLATENCY; then
            APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
                "$MODPATH/wifi/twt_control/semwifi-service.jar/0002-Disable-LOWLATENCY-support.patch"
        fi
    elif ! $TARGET_WLAN_SUPPORT_LOWLATENCY; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/lowlatency/semwifi-service.jar/0001-Disable-LOWLATENCY-support.patch"
    fi
else
    if ! $SOURCE_WLAN_SUPPORT_TWT_CONTROL && $TARGET_WLAN_SUPPORT_TWT_CONTROL; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_TWT_CONTROL" "TARGET_WLAN_SUPPORT_TWT_CONTROL"
    elif ! $SOURCE_WLAN_SUPPORT_LOWLATENCY && $TARGET_WLAN_SUPPORT_LOWLATENCY; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_LOWLATENCY" "TARGET_WLAN_SUPPORT_LOWLATENCY"
    fi
fi

if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ] && \
        $SOURCE_WLAN_SUPPORT_LOWLATENCY && ! $TARGET_WLAN_SUPPORT_LOWLATENCY; then
    # One UI 9 reads the vendor optimizer bitmask instead of an API36 default
    # map. Clear bit 0 only: dynamic/enhanced scan capability bits are distinct.
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/driver/WifiDriverFeatureProvider.smali" "replace" \
        "getOptimizerFeature()I" "return p0" \
        $'    and-int/lit8 p0, p0, -0x2\n\n    return p0'
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS
if $SOURCE_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS; then
    if ! $TARGET_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS; then
        APPLY_PATCH "system" "system/framework/semwifi-service.jar" \
            "$MODPATH/wifi/individual_apps/semwifi-service.jar/0001-Disable-SWITCH_FOR_INDIVIDUAL_APPS-support.patch"
    fi
else
    if $TARGET_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS" "TARGET_WLAN_SUPPORT_SWITCH_FOR_INDIVIDUAL_APPS"
    fi
fi

# SEC_PRODUCT_FEATURE_WLAN_SUPPORT_WIFI_TO_CELLULAR
if ! $SOURCE_WLAN_SUPPORT_WIFI_TO_CELLULAR && $TARGET_WLAN_SUPPORT_WIFI_TO_CELLULAR; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isWifiToCellularSupported()Z" \
        "true"
elif $SOURCE_WLAN_SUPPORT_WIFI_TO_CELLULAR && ! $TARGET_WLAN_SUPPORT_WIFI_TO_CELLULAR; then
    SMALI_PATCH "system" "system/framework/semwifi-service.jar" \
        "smali/com/samsung/android/server/wifi/SemFrameworkFacade.smali" "return" \
        "isWifiToCellularSupported()Z" \
        "false"
fi

unset TARGET_FIRMWARE_PATH
unset PRODUCT_DISPLAY_SMALI_DIR PRODUCT_TELEPHONY_SMALI_DIR PRODUCT_REFRESH_DUMP_METHOD PRODUCT_POWER_MANAGER_UTIL_SMALI_DIR \
    PRODUCT_SYSTEMUI_BASIC_RUNE_SMALI_DIR PRODUCT_SYSTEMUI_LS_RUNE_SMALI_DIR \
    PRODUCT_RESOLUTION_PROFILE PRODUCT_OPTICAL_PROFILE
unset -f GET_FINGERPRINT_SENSOR_TYPE LOG_MISSING_PATCHES
