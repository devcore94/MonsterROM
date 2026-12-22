if [ ! -d "$APKTOOL_DIR/system/framework/framework.jar" ]; then
    "$SRC_DIR/scripts/apktool.sh" d "system" "system/framework/framework.jar" || return 1
fi

if [ -f "$APKTOOL_DIR/system/framework/framework.jar/smali_classes4/com/android/internal/content/om/OverlayConfig.smali" ]; then
    EVAL "mkdir -p \"$APKTOOL_DIR/system/framework/framework.jar/smali_classes7/com/android/internal/content/om\""
    EVAL "mv -f \"$APKTOOL_DIR/system/framework/framework.jar/smali_classes4/com/android/internal/content/om/OverlayConfig.smali\" \"$APKTOOL_DIR/system/framework/framework.jar/smali_classes7/com/android/internal/content/om/OverlayConfig.smali\""
fi
