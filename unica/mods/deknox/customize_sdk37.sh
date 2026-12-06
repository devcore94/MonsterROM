# Mirror the original UN1CA DeKnox property change on the Android 17 branch.
# The 64-bit donor still links its native storage stack to several Knox
# libraries. Preserve their interfaces while disabling the MDF entry points.
SET_PROP_IF_DIFF "vendor" "ro.security.fips.ux" "Disabled" || return 1

# This binary patch checks the exact S948B ZZKU preimage through git apply.
LOG "- Applying native MDF patch to /system/system/lib64/libmdf.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libmdf.so/0001-Neutralize-MDF-sdk37.patch" || return 1
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libmdf.so/0002-Disable-MDF-flags-sdk37.patch" || return 1

# Keep the S948B storage ABI and policy queries while rejecting new DualDAR
# policy writes. The binary patch checks the exact S948B ZZKU preimage.
LOG "- Disabling native DualDAR policy writes in /system/system/lib64/libepm.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libepm.so/0001-Disable-DualDAR-policy-writes-sdk37.patch" || return 1

# Preserve the linked DualDAR manager and its read-side APIs, but reject
# direct attempts to write a DualDAR policy through it.
LOG "- Disabling native DualDAR policy writes in /system/system/lib64/libdualdar.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libdualdar.so/0001-Disable-DualDAR-policy-writes-sdk37.patch" || return 1
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libdualdar.so/0002-Disable-DualDAR-native-operations-sdk37.patch" || return 1

# Keep the JNI-linked client ABI while reporting DualDAR trusted-app
# communication as unavailable.
LOG "- Disabling /system/system/lib64/aidl_comm_ddar_client.so entry points"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/aidl_comm_ddar_client.so/0001-Disable-DualDAR-client-sdk37.patch" || return 1

# Keep system-server JNI registration intact while making the native Knox
# Zero Trust tracing entry points report their existing unavailable result.
LOG "- Disabling Knox Zero Trust tracing in /system/system/lib64/libandroid_servers.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libandroid_servers.so/0001-Disable-ZT-tracing-sdk37.patch" || return 1

# Preserve the HDM JNI method table while returning its unavailable results.
LOG "- Disabling legacy HDM JNI in /system/system/lib64/libandroid_servers.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libandroid_servers.so/0002-Disable-HDM-native-sdk37.patch" || return 1

# Reject Knox policy parameter access without changing the shared secBlock ABI.
LOG "- Disabling Knox policy parameter JNI in /system/system/lib64/libandroid_servers.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libandroid_servers.so/0003-Disable-Knox-parameter-native-sdk37.patch" || return 1

# Disable blockchain-only JNI calls while keeping shared credential libraries.
LOG "- Disabling blockchain JNI in /system/system/lib64/libandroid_servers.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libandroid_servers.so/0004-Disable-blockchain-native-sdk37.patch" || return 1

# Retain the MPOS client ABI, but do not create a trusted-app context.
LOG "- Disabling MPOS context creation in /system/system/lib64/libhidl_comm_mpos_tui_client.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libhidl_comm_mpos_tui_client.so/0001-Disable-MPOS-client-sdk37.patch" || return 1
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libhidl_comm_mpos_tui_client.so/0002-Disable-MPOS-transport-sdk37.patch" || return 1

# Retain the blockchain keystore client ABI while rejecting its TA context.
LOG "- Disabling blockchain context creation in /system/system/lib64/libtlc_blockchain_keystore.so"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libtlc_blockchain_keystore.so/0001-Disable-blockchain-client-sdk37.patch" || return 1

# Preserve the blockchain client ABIs while reporting the native service and
# communication context factories as unavailable.
LOG "- Disabling blockchain transport in /system/system/lib64"
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/blockchain_aidl_comm_client.so/0001-Disable-blockchain-AIDL-sdk37.patch" || return 1
git apply --unsafe-paths --directory="$WORK_DIR/system/system/lib64" \
    "$MODPATH/blobs/libtlc_blockchain_comm.so/0001-Disable-blockchain-contexts-sdk37.patch" || return 1

# Disable the DualDAR/SDP and Knox Zero Trust daemons. Keep the native
# libraries: installd, vold and system server link them at load time.
for FILE in system/bin/dualdard system/bin/sdp_cryptod system/bin/ztd \
        system/etc/init/dualdard.rc \
        system/etc/init/kpp.init.rc system/etc/init/kss.init.rc \
        system/etc/init/sdp_cryptod.rc system/etc/init/ztd.rc; do
    DELETE_FROM_WORK_DIR "system" "$FILE" || return 1
done

# Keep the donor Android 17 storage stack and its native interfaces intact.
# Its installd and vold depend on the target's credential-storage providers.
# Do not replay the original 64/32-bit ADD_TO_WORK_DIR blob swaps here: the
# S948B source has no ARM32 system/lib cohort, and its 64-bit binaries are
# linked against this donor's exact Knox/payment/blockchain dependency set.
# In the original UN1CA branch those swaps were libandroid_servers.so,
# libmdf.so, libsqlite.so, and 64-bit libepm.so (plus qssi apexd/gsid and
# service.incremental). SDK 37 already copies these same S948B blobs as the
# source system; re-copying a 64/32 donor or deleting their linked libraries
# would create unresolved NEEDED entries in installd, vold, and libepm. The
# native patches above retain their S948B exports and dependencies; the other
# linked storage libraries remain in place.
for APP in app/BlockchainBasicKit priv-app/HdmApk priv-app/KnoxFrameBufferProvider \
        priv-app/KnoxGuard priv-app/KnoxMposAgent priv-app/KnoxNeuralNetworkRuntime \
        priv-app/KnoxPushManager priv-app/KnoxSandbox priv-app/KnoxZtFramework \
        priv-app/knoxanalyticsagent; do
    DELETE_FROM_WORK_DIR "system" "system/$APP" || return 1
    # These inventories record APKs and compiled dex files by directory path.
    for FILE in "etc/apks_count_list.txt" "etc/irremovable_list.txt"; do
        if [ -f "$WORK_DIR/system/system/$FILE" ]; then
            sed -i "\@^[[:space:]]*/system/$APP/@d" \
                "$WORK_DIR/system/system/$FILE" || return 1
        fi
    done
done

# Drop package metadata for the removed apps, including the uploader's power
# and data usage exemptions. Keep the framework's local Knox Analytics service.
for PACKAGE in com.samsung.android.coldwalletservice com.samsung.android.hdmapp \
        com.samsung.android.kgclient com.samsung.android.knox.analytics.testapp \
        com.samsung.android.knox.analytics.uploader \
        com.samsung.android.knox.kfbp \
        com.samsung.android.knox.mpos com.samsung.android.knox.knnr \
        com.samsung.android.knox.pushmanager com.samsung.android.knox.sandbox com.samsung.android.knox.zt.framework; do
    for FILE in "etc/permissions/privapp-permissions-$PACKAGE.xml" \
            "etc/permissions/signature-permissions-$PACKAGE.xml" \
            "etc/sysconfig/preinstalled-packages-$PACKAGE.xml"; do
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

# Remove shared permission grants for the disabled KnoxGuard and DualDAR
# providers. Keep the surrounding XML files for the remaining Knox services.
for FILE in \
        "etc/permissions/privapp-permissions-com.android.settings.xml" \
        "etc/permissions/privapp-permissions-com.samsung.android.sia.xml" \
        "etc/permissions/signature-permissions-com.samsung.android.sia.xml" \
        "etc/permissions/signature-permissions-com.sec.enterprise.knox.cloudmdm.smdms.xml" \
        "etc/permissions/signature-permissions-downloadable.xml"; do
    if [ -f "$WORK_DIR/system/system/$FILE" ]; then
        sed -i -E '/<permission name="com[.]samsung[.]android[.]knoxguard[.]STATUS"[[:space:]]*\/?[[:space:]]*>/d; /<permission name="com[.]samsung[.]android[.]knox[.]permission[.]KNOX_DUAL_DAR(_INTERNAL)?"[[:space:]]*\/?[[:space:]]*>/d' \
            "$WORK_DIR/system/system/$FILE" || return 1
    fi
done

# Remove the init-time DualDAR and Zero Trust paths from bookkeeping.
if [ -f "$WORK_DIR/system/system/etc/irremovable_list.txt" ]; then
    sed -i -E '\@/system/(bin/(dualdard|ztd)|etc/init/(dualdard|kpp[.]init|kss[.]init|sdp_cryptod|ztd)[.]rc)$@d' \
        "$WORK_DIR/system/system/etc/irremovable_list.txt" || return 1
fi

# Reject new DualDAR profiles before provisioning can write user state.
# The legacy UN1CA SDP patch is intentionally not replayed: SDK 37 has no
# SQLiteSdpHelper/SUPPORT_KNOX_SDP_SQLITE surface, its SdpManagerImpl is
# already an ABI-only stub, and DarManagerService's SDP queries already
# return false. Only the remaining SDP-or-DualDAR gate is patched below.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/ddar/services.jar/0002-Reject-new-DualDAR-provisioning-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/ddar/framework.jar/0003-Disable-DualDAR-feature-flags-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/ddar/framework.jar/0004-Disable-DualDAR-owner-state-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/ddar/framework.jar/0005-Restore-credential-routing-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/ddar/framework.jar/0003-Neutralize-MDF-feature-gates-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/ddar/services.jar/0003-Disable-DualDAR-service-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/ddar/services.jar/0004-Disable-deferred-DualDAR-registration-sdk37.patch" || return 1

# Deny new Zero Trust monitoring sessions without changing the Binder ABI.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/knoxzt/services.jar/0001-Disable-ZT-monitoring-sdk37.patch" || return 1

# Return failure from Knox Custom writes before accessing disabled parameters.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/knoxcustom/services.jar/0001-Handle-disabled-parameters-sdk37.patch" || return 1

# KnoxCore still exposes the DualDAR started-service provider on SDK 37.
# Reject its prerequisite check before it starts any internal DualDAR service.
APPLY_PATCH "system" "system/priv-app/KnoxCore/KnoxCore.apk" \
    "$MODPATH/ddar/KnoxCore.apk/0002-Disable-DualDAR-startup-sdk37.patch" || return 1

# One UI 9.5 starts the Android 17 KnoxGuard30 service from SystemServer.
# Remove that startup block so no KnoxGuard service is registered, then remove
# the client and its package-manager metadata above.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/knoxguard30/services.jar/0001-Disable-KnoxGuard30-sdk37.patch" || return 1

# Also neutralize the legacy KnoxGuard service class shipped in services.jar.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/knoxguard/services.jar/0002-Disable-KnoxGuard-service-entrypoint-sdk37.patch" || return 1

SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_BLOCKCHAIN_SERVICE" --delete || return 1
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/blockchain/framework.jar/0001-Remove-the-BlockchainBasicKit-feature-flag.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/blockchain/services.jar/0002-Nuke-BlockchainTZService-sdk37.patch" || return 1

# Keep AppOpsService's Matrix AI controller ABI, but make its data path inert.
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/kmxai/framework.jar/0002-Nuke-Knox-Matrix-AI-Privacy-sdk37.patch" || return 1

unset APP PACKAGE PACKAGE_PATTERN FILE

# Disable the remaining HDM/MPOS service entry points. Their native blobs stay
# in place because libandroid_servers and the MPOS client libraries reference
# them on this 64-bit donor.
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/hdm/services.jar/0002-Disable-HDM-service-entrypoint-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/hdm/services.jar/0003-Disable-HDM-AIDL-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/mpos/services.jar/0002-Disable-MPOS-service-entrypoint-sdk37.patch" || return 1

# Keep the public DualDAR and HDM client APIs ABI-compatible, but make their
# provider/version entrypoints agree with the disabled platform services.
APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
    "$MODPATH/ddar/Traceur.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
    "$MODPATH/ddar/knoxsdk.jar/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
    "$MODPATH/ddar/DeviceDiagnostics.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
    "$MODPATH/ddar/ManagedProvisioning.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$MODPATH/ddar/SecSettings.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
    "$MODPATH/ddar/SecSettingsIntelligence.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1
APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
    "$MODPATH/ddar/StorageManager.apk/0002-Disable-DualDAR-client-entrypoints-sdk37.patch" || return 1

APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
    "$MODPATH/hdm/Traceur.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/app/Traceur/Traceur.apk" \
    "$MODPATH/hdm/Traceur.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
    "$MODPATH/hdm/knoxsdk.jar/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/framework/knoxsdk.jar" \
    "$MODPATH/hdm/knoxsdk.jar/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
    "$MODPATH/hdm/DeviceDiagnostics.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/DeviceDiagnostics/DeviceDiagnostics.apk" \
    "$MODPATH/hdm/DeviceDiagnostics.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
    "$MODPATH/hdm/ManagedProvisioning.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/ManagedProvisioning/ManagedProvisioning.apk" \
    "$MODPATH/hdm/ManagedProvisioning.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$MODPATH/hdm/SecSettings.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$MODPATH/hdm/SecSettings.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
    "$MODPATH/hdm/SecSettingsIntelligence.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system" "system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk" \
    "$MODPATH/hdm/SecSettingsIntelligence.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1
APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
    "$MODPATH/hdm/StorageManager.apk/0002-Disable-HDM-client-version-sdk37.patch" || return 1
APPLY_PATCH "system_ext" "priv-app/StorageManager/StorageManager.apk" \
    "$MODPATH/hdm/StorageManager.apk/0003-Disable-HDM-service-lookup-sdk37.patch" || return 1

# The attestation clients are still shipped in the donor framework/APKs, but
# report BLDP/MPOS as unsupported after their services are removed.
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
        'isBldpEventSupported()Z' 'false' || return 1
    SMALI_PATCH "$PARTITION" "$FILE" "$SMALI" "return" \
        'isMposSupported()Z' 'false' || return 1
done
unset SPEC PARTITION FILE SMALI
