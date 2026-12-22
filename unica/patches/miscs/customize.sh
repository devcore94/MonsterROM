CORE_RUNE_DEX="smali_classes6"
if [[ "$TARGET_CODENAME" == "t2s" || "$TARGET_CODENAME" == "o1s" ]]; then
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

if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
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
