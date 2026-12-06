# Keep the donor Android 17 storage stack intact. Its installd and vold are
# coupled to the target device's credential-storage and DualDAR providers.
for APP in app/BlockchainBasicKit priv-app/HdmApk priv-app/KnoxFrameBufferProvider \
        priv-app/KnoxMposAgent priv-app/KnoxNeuralNetworkRuntime priv-app/KnoxPushManager \
        priv-app/KnoxSandbox priv-app/KnoxZtFramework priv-app/knoxanalyticsagent; do
    DELETE_FROM_WORK_DIR "system" "system/$APP" || return 1
done

# Drop package metadata for the removed apps, including the uploader's power
# and data usage exemptions. Keep the framework's local Knox Analytics service.
for PACKAGE in com.samsung.android.coldwalletservice com.samsung.android.hdmapp \
        com.samsung.android.knox.analytics.uploader com.samsung.android.knox.kfbp \
        com.samsung.android.knox.mpos com.samsung.android.knox.knnr \
        com.samsung.android.knox.pushmanager com.samsung.android.knox.sandbox com.samsung.android.knox.zt.framework; do
    for FILE in "etc/permissions/privapp-permissions-$PACKAGE.xml" "etc/sysconfig/preinstalled-packages-$PACKAGE.xml"; do
        if [ -f "$WORK_DIR/system/system/$FILE" ]; then
            DELETE_FROM_WORK_DIR "system" "system/$FILE" || return 1
        fi
    done

    # One UI 9 also declares these packages in shared XML files.
    PACKAGE_PATTERN="${PACKAGE//./[.]}"
    sed -i "\@^[[:space:]]*<install-in-user-type package=\"$PACKAGE_PATTERN\">@,\@^[[:space:]]*</install-in-user-type>@d" \
        "$WORK_DIR/system/system/etc/sysconfig/preinstalled-packages-merged-system.xml" || return 1
    sed -i -E "\@^[[:space:]]*<(allowed-system-preload|reviewed-in-power-save|allow-in-power-save(-except-idle)?|allow-in-data-usage-save) package=\"$PACKAGE_PATTERN\"[[:space:]]*/>@d" \
        "$WORK_DIR/system/system/etc/sysconfig/allowed-system-preload-apps.xml" \
        "$WORK_DIR/system/system/etc/deviceidle/reviewed_allowlist.xml" \
        "$WORK_DIR/system/system/etc/permissions/platform.xml" || return 1
    sed -i "\@^[[:space:]]*<package name=\"$PACKAGE_PATTERN\"[[:space:]]*/>@d" \
        "$WORK_DIR/system/system/etc/broadcast_allowlist.xml" || return 1
done

# Reject new DualDAR profiles before provisioning can write user state.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/ddar/services.jar/0002-Reject-new-DualDAR-provisioning-sdk37.patch" || return 1

SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_BLOCKCHAIN_SERVICE" --delete || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/blockchain/framework.jar/0001-Remove-the-BlockchainBasicKit-feature-flag.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/blockchain/services.jar/0002-Nuke-BlockchainTZService-sdk37.patch" || return 1

unset APP PACKAGE PACKAGE_PATTERN FILE
