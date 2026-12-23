CORE_RUNE_DEX="smali_classes6"
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge "37" ]; then
    CORE_RUNE_DEX="smali_classes5"
else
    SET_PROP_IF_DIFF "vendor" "ro.oem_unlock_supported" "0"
fi

# Better device/model detection in CoreRune
SMALI_PATCH "system" "system/framework/framework.jar" \
    "$CORE_RUNE_DEX/com/samsung/android/rune/CoreRune.smali" "replace" \
    '<clinit>()V' \
    'ro.product.model' \
    'ro.product.vendor.model'
SMALI_PATCH "system" "system/framework/framework.jar" \
    "$CORE_RUNE_DEX/com/samsung/android/rune/CoreRune.smali" "replace" \
    '<clinit>()V' \
    'ro.product.device' \
    'ro.product.vendor.device'

# Better model detection in FreecessController
SMALI_PATCH "system" "system/framework/services.jar" \
    "smali/com/android/server/am/FreecessController.smali" "replace" \
    '<clinit>()V' \
    'ro.product.model' \
    'ro.product.vendor.model'

# Ignore invalid vibrator amplitude (e.g. -1.0f) in DefaultHalVibrator
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/vibrator/services.jar/0001-Ignore-invalid-vibrator-amplitude.patch"

unset CORE_RUNE_DEX

if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt "37" ]; then
    # shellcheck disable=SC2016
    # Disable RescueParty
    SMALI_PATCH "system" "system/framework/services.jar" \
        "smali/com/android/server/RescueParty.smali" "return" \
        '-$$Nest$smisDisabled()Z' \
        'true'
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/vendor_warning/services.jar/0001-Disable-vendor-mismatch-warning.patch"
fi

# Allow third-party lockscreen widgets (e.g. TWidget) on user builds in AODService_v80
if [ -f "$WORK_DIR/system/system/priv-app/AODService_v80/AODService_v80.apk" ]; then
    DECODE_APK "system" "system/priv-app/AODService_v80/AODService_v80.apk"
    AOD_SIGN_SMALI="$(grep -rl "b(Landroid/content/Context;Ljava/lang/String;)Z" "$APKTOOL_DIR/system/priv-app/AODService_v80/AODService_v80.apk"/smali*/aod/ | xargs -r grep -l "signingInfo" | head -n 1)"
    AOD_TILE_SMALI="$(grep -rl "isAllowedTile : " "$APKTOOL_DIR/system/priv-app/AODService_v80/AODService_v80.apk"/smali*/aod/ | xargs -r grep -l "AppWidgetPolicy" | head -n 1)"
    [ -n "$AOD_SIGN_SMALI" ] || ABORT "AODService_v80 signature check smali not found"
    [ -n "$AOD_TILE_SMALI" ] || ABORT "AODService_v80 AppWidgetPolicy smali not found"
    AOD_SIGN_SMALI="${AOD_SIGN_SMALI#$APKTOOL_DIR/system/priv-app/AODService_v80/AODService_v80.apk/}"
    AOD_TILE_SMALI="${AOD_TILE_SMALI#$APKTOOL_DIR/system/priv-app/AODService_v80/AODService_v80.apk/}"
    SMALI_PATCH "system" "system/priv-app/AODService_v80/AODService_v80.apk" \
        "$AOD_SIGN_SMALI" "return" \
        'b(Landroid/content/Context;Ljava/lang/String;)Z' \
        'true'
    SMALI_PATCH "system" "system/priv-app/AODService_v80/AODService_v80.apk" \
        "$AOD_TILE_SMALI" "return" \
        'a(Ljava/lang/String;)Z' \
        'true'
    unset AOD_SIGN_SMALI AOD_TILE_SMALI
fi

# Align system/product/system_ext product identity with target vendor/odm (adaptive per model/variant)
TARGET_MODEL_VAL="$(GET_PROP "vendor" "ro.product.vendor.model")"
[ -z "$TARGET_MODEL_VAL" ] && TARGET_MODEL_VAL="$(GET_PROP "odm" "ro.product.odm.model")"
TARGET_DEVICE_VAL="$(GET_PROP "odm" "ro.product.odm.device")"
[ -z "$TARGET_DEVICE_VAL" ] && TARGET_DEVICE_VAL="$(GET_PROP "vendor" "ro.product.vendor.device")"
TARGET_NAME_VAL="$(GET_PROP "vendor" "ro.product.vendor.name")"
[ -z "$TARGET_NAME_VAL" ] && TARGET_NAME_VAL="$(GET_PROP "odm" "ro.product.odm.name")"

if [ -n "$TARGET_MODEL_VAL" ] && [ -n "$TARGET_DEVICE_VAL" ]; then
    for PART in system product system_ext; do
        if [ -f "$WORK_DIR/$PART/etc/build.prop" ] || [ -f "$WORK_DIR/$PART/$PART/build.prop" ]; then
            SET_PROP "$PART" "ro.product.$PART.model" "$TARGET_MODEL_VAL"
            SET_PROP "$PART" "ro.product.$PART.device" "$TARGET_DEVICE_VAL"
            [ -n "$TARGET_NAME_VAL" ] && SET_PROP "$PART" "ro.product.$PART.name" "$TARGET_NAME_VAL"
        fi
    done
    SET_PROP "system" "ro.product.model" "$TARGET_MODEL_VAL"
    SET_PROP "system" "ro.product.device" "$TARGET_DEVICE_VAL"
    [ -n "$TARGET_NAME_VAL" ] && SET_PROP "system" "ro.product.name" "$TARGET_NAME_VAL"
    SET_PROP "system" "ro.build.product" "$TARGET_DEVICE_VAL"
fi
unset TARGET_MODEL_VAL TARGET_DEVICE_VAL TARGET_NAME_VAL PART
