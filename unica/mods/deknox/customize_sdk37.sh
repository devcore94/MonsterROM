# Keep the donor Android 17 storage stack intact. Its installd and vold are
# coupled to the target device's credential-storage and DualDAR providers.
for APP in app/BlockchainBasicKit priv-app/HdmApk priv-app/KnoxFrameBufferProvider \
        priv-app/KnoxGuard priv-app/KnoxMposAgent priv-app/KnoxNeuralNetworkRuntime \
        priv-app/KnoxPushManager priv-app/KnoxSandbox priv-app/KnoxZtFramework \
        priv-app/knoxanalyticsagent; do
    DELETE_FROM_WORK_DIR "system" "system/$APP" || return 1
done

# Drop package metadata for the removed apps, including the uploader's power
# and data usage exemptions. Keep the framework's local Knox Analytics service.
for PACKAGE in com.samsung.android.coldwalletservice com.samsung.android.hdmapp \
        com.samsung.android.kgclient com.samsung.android.knox.analytics.uploader \
        com.samsung.android.knox.kfbp \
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
    # Remove package-manager metadata for packages that are no longer present.
    # These lists are separate from the preload/allowlist XMLs above on SDK 37.
    for FILE in "etc/sysconfig/system-required-packages.xml" \
            "etc/sysconfig/preinstalled-packages-strict-signature.xml" \
            "etc/sysconfig/preinstalled-packages-merged-system.xml" \
            "etc/sysconfig/safe-mode-allow-list.xml" \
            "etc/package_status_dictionary.xml"; do
        if [ -f "$WORK_DIR/system/system/$FILE" ]; then
            sed -i -E "\@^[[:space:]]*<(prevent-disable|require-strict-signature|package)[^>]*$PACKAGE_PATTERN[^>]*/?>@d" \
                "$WORK_DIR/system/system/$FILE" || return 1
        fi
    done
    for FILE in "etc/apks_count_list.txt" "etc/irremovable_list.txt"; do
        if [ -f "$WORK_DIR/system/system/$FILE" ]; then
            sed -i "\@.*$PACKAGE_PATTERN.*@d;\@.*/KnoxGuard/.*@d" \
                "$WORK_DIR/system/system/$FILE" || return 1
        fi
    done
done

# Reject new DualDAR profiles before provisioning can write user state.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/ddar/services.jar/0002-Reject-new-DualDAR-provisioning-sdk37.patch" || return 1

# One UI 9.5 starts the Android 17 KnoxGuard30 service from SystemServer.
# Abort that service's constructor so SystemServer's existing catch block can
# continue boot, then remove the client and its package-manager metadata above.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/knoxguard30/services.jar/0001-Disable-KnoxGuard30-sdk37.patch" || return 1

SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_BLOCKCHAIN_SERVICE" --delete || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/blockchain/framework.jar/0001-Remove-the-BlockchainBasicKit-feature-flag.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/blockchain/services.jar/0002-Nuke-BlockchainTZService-sdk37.patch" || return 1

unset APP PACKAGE PACKAGE_PATTERN FILE
