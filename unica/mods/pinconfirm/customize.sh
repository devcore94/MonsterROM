if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    # Android 17 moved both four-digit auto-confirm thresholds into SyntheticPasswordManager.
    SMALI_PATCH "system" "system/framework/services.jar" \
        "smali_classes2/com/android/server/locksettings/SyntheticPasswordManager.smali" "replace" \
        'refreshPinLengthOnDisk(Landroid/app/admin/PasswordMetrics;JI)Z' \
        'const/4 p1, 0x6' \
        'const/4 p1, 0x4'
    # shellcheck disable=SC2016
    SMALI_PATCH "system" "system/framework/services.jar" \
        "smali_classes2/com/android/server/locksettings/SyntheticPasswordManager.smali" "replace" \
        'createLskfBasedProtector(Landroid/service/gatekeeper/IGateKeeperService;Lcom/android/internal/widget/LockscreenCredential;JLcom/android/internal/widget/LockscreenCredential;Lcom/android/server/locksettings/SyntheticPassword;I)Lcom/android/server/locksettings/SyntheticPasswordManager$CreatedLskfBasedProtectorIds;' \
        'const/4 v12, 0x6' \
        'const/4 v12, 0x4'
    SETTINGS_SMALI_DIR="smali_classes2"
else
    SMALI_PATCH "system" "system/framework/services.jar" \
        "smali/com/android/server/locksettings/LockSettingsService.smali" "replace" \
        'refreshStoredPinLength(I)Z' \
        'const/4 v0, 0x6' \
        'const/4 v0, 0x4'
    # shellcheck disable=SC2016
    SMALI_PATCH "system" "system/framework/services.jar" \
        "smali/com/android/server/locksettings/SyntheticPasswordManager.smali" "replace" \
        'createLskfBasedProtector(Landroid/service/gatekeeper/IGateKeeperService;Lcom/android/internal/widget/LockscreenCredential;JLcom/android/internal/widget/LockscreenCredential;Lcom/android/server/locksettings/SyntheticPassword;I)J' \
        'const/4 v12, 0x6' \
        'const/4 v12, 0x4'
    SETTINGS_SMALI_DIR="smali"
fi

# Settings checks the chosen PIN length again before saving the checkbox.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/sdk37/SecSettings.apk/0001-Save-four-digit-PIN-auto-confirm.patch"
    APPLY_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$MODPATH/sdk37/SecSettings.apk/0002-Show-auto-confirm-for-four-digit-PINs.patch"
else
    # shellcheck disable=SC2016
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "$SETTINGS_SMALI_DIR/com/android/settings/password/ChooseLockPassword\$ChooseLockPasswordFragment.smali" "replace" \
        'handleNext$2()V' \
        'const/4 v4, 0x6' \
        'const/4 v4, 0x4'
fi
SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "$SETTINGS_SMALI_DIR/com/android/settings/password/ChooseLockPassword\$ChooseLockPasswordFragment.smali" "replace" \
    'setAutoPinConfirmOption(IZ)V' \
    'const/4 p2, 0x6' \
    'const/4 p2, 0x4'
