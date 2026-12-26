# Keep the Android 17 storage stack together. The Android 17 installd links to libdualdar
# and its vold talks to the Exynos 2100 credential-storage provider.
for APP in app/BlockchainBasicKit priv-app/HdmApk priv-app/KnoxFrameBufferProvider \
        priv-app/KnoxMposAgent priv-app/KnoxNeuralNetworkRuntime priv-app/KnoxPushManager \
        priv-app/KnoxSandbox priv-app/KnoxZtFramework; do
    DELETE_FROM_WORK_DIR "system" "system/$APP"
done

for PACKAGE in com.samsung.android.coldwalletservice com.samsung.android.hdmapp \
        com.samsung.android.knox.kfbp com.samsung.android.knox.mpos com.samsung.android.knox.knnr \
        com.samsung.android.knox.pushmanager com.samsung.android.knox.sandbox com.samsung.android.knox.zt.framework; do
    for FILE in "etc/permissions/privapp-permissions-$PACKAGE.xml" "etc/sysconfig/preinstalled-packages-$PACKAGE.xml"; do
        if [ -f "$WORK_DIR/system/system/$FILE" ]; then
            DELETE_FROM_WORK_DIR "system" "system/$FILE"
        fi
    done

    if [[ "$TARGET_CODENAME" == "t2s" || "$TARGET_CODENAME" == "o1s" ]]; then
        # Android 17 also merges per-package declarations into shared system XML files.
        PACKAGE_PATTERN="${PACKAGE//./[.]}"
        sed -i "\@<install-in-user-type package=\"$PACKAGE_PATTERN\">@,\@</install-in-user-type>@d" \
            "$WORK_DIR/system/system/etc/sysconfig/preinstalled-packages-merged-system.xml"
        sed -i -E "\@<(allowed-system-preload|reviewed-in-power-save|allow-in-power-save-except-idle) package=\"$PACKAGE_PATTERN\"[[:space:]]*/>@d" \
            "$WORK_DIR/system/system/etc/sysconfig/allowed-system-preload-apps.xml" \
            "$WORK_DIR/system/system/etc/deviceidle/reviewed_allowlist.xml" \
            "$WORK_DIR/system/system/etc/permissions/platform.xml"
        sed -i "\@<package name=\"$PACKAGE_PATTERN\"[[:space:]]*/>@d" \
            "$WORK_DIR/system/system/etc/broadcast_allowlist.xml"
    fi
done

if [[ "$TARGET_CODENAME" == "t2s" || "$TARGET_CODENAME" == "o1s" ]]; then
    SET_PROP_IF_DIFF "vendor" "ro.security.fips.ux" "Disabled"

    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_BLOCKCHAIN_SERVICE" --delete
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/blockchain/framework.jar/0001-Remove-the-BlockchainBasicKit-feature-flag.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/blockchain/services.jar/0001-Nuke-BlockchainTZService.patch"

    # SDK 37 Java/Smali DeKnox patches (no native .so binary patches)
    # KnoxGuard30 startup is already disabled in platform/exynos2100/patches/sepolicy.
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/ddar/framework.jar/0003-Disable-DualDAR-feature-flags-sdk37.patch"
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/ddar/framework.jar/0004-Disable-DualDAR-owner-state-sdk37.patch"
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/ddar/framework.jar/0005-Restore-credential-routing-sdk37.patch"
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/ddar/framework.jar/0003-Neutralize-MDF-feature-gates-sdk37.patch"
    APPLY_PATCH "system" "system/framework/framework.jar" \
        "$MODPATH/kmxai/framework.jar/0002-Nuke-Knox-Matrix-AI-Privacy-sdk37.patch"

    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/ddar/services.jar/0002-Reject-new-DualDAR-provisioning-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/ddar/services.jar/0003-Disable-DualDAR-service-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/ddar/services.jar/0004-Disable-deferred-DualDAR-registration-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/knoxzt/services.jar/0001-Disable-ZT-monitoring-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/knoxcustom/services.jar/0001-Handle-disabled-parameters-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/knoxguard/services.jar/0002-Disable-KnoxGuard-service-entrypoint-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/hdm/services.jar/0002-Disable-HDM-service-entrypoint-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/hdm/services.jar/0003-Disable-HDM-AIDL-sdk37.patch"
    APPLY_PATCH "system" "system/framework/services.jar" \
        "$MODPATH/mpos/services.jar/0002-Disable-MPOS-service-entrypoint-sdk37.patch"

    APPLY_PATCH "system" "system/priv-app/KnoxCore/KnoxCore.apk" \
        "$MODPATH/ddar/KnoxCore.apk/0002-Disable-DualDAR-startup-sdk37.patch"

    APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
        "$MODPATH/ddar/Traceur.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
        "$MODPATH/ddar/knoxsdk.jar/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
        "$MODPATH/ddar/DeviceDiagnostics.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
        "$MODPATH/ddar/ManagedProvisioning.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/ddar/SecSettings.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
        "$MODPATH/ddar/SecSettingsIntelligence.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"
    APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
        "$MODPATH/ddar/StorageManager.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch"

    APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
        "$MODPATH/hdm/Traceur.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
        "$MODPATH/hdm/Traceur.apk/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
        "$MODPATH/hdm/knoxsdk.jar/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
        "$MODPATH/hdm/knoxsdk.jar/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
        "$MODPATH/hdm/DeviceDiagnostics.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
        "$MODPATH/hdm/DeviceDiagnostics.apk/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
        "$MODPATH/hdm/ManagedProvisioning.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
        "$MODPATH/hdm/ManagedProvisioning.apk/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/hdm/SecSettings.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/hdm/SecSettings.apk/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
        "$MODPATH/hdm/SecSettingsIntelligence.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
        "$MODPATH/hdm/SecSettingsIntelligence.apk/0003-Disable-HDM-service-lookup-sdk37.patch"
    APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
        "$MODPATH/hdm/StorageManager.apk/0002-Disable-HDM-client-version-sdk37.patch"
    APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
        "$MODPATH/hdm/StorageManager.apk/0003-Disable-HDM-service-lookup-sdk37.patch"

    for SPEC in \
            "system|system/app/Traceur/Traceur.apk|smali/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system|system/framework/knoxsdk.jar|smali/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system|system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk|smali/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system|system/priv-app/ManagedProvisioning/ManagedProvisioning.apk|smali/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system|system/priv-app/SecSettings/SecSettings.apk|smali_classes3/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system|system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk|smali_classes2/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system_ext|priv-app/StorageManager/StorageManager.apk|smali/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali" \
            "system_ext|priv-app/SystemUI/SystemUI.apk|smali_classes5/com/samsung/android/knox/integrity/EnhancedAttestationPolicy.smali"; do
        IFS='|' read -r PARTITION FILE SMALI <<< "$SPEC"
        SMALI_PATCH "$PARTITION" "$FILE" "$SMALI" "return" \
            'isBldpEventSupported()Z' 'false'
        SMALI_PATCH "$PARTITION" "$FILE" "$SMALI" "return" \
            'isMposSupported()Z' 'false'
    done
    unset SPEC PARTITION FILE SMALI
fi

unset APP PACKAGE PACKAGE_PATTERN FILE
