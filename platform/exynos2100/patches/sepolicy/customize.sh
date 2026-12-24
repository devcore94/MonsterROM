if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

for FILE in 30.0.cil 30.0.compat.cil; do
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/selinux/mapping/$FILE"
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/system_ext/etc/selinux/mapping/$FILE"
done
unset FILE

# The S26 platform omits the ION device label used by the Exynos 2100 graphics HALs.
LOG "- Restoring the stock /dev/ion label"
sed -i -e '$a/dev/ion\t\tu:object_r:ion_device:s0' \
    -e '\|^[[:blank:]]*/dev/ion[[:blank:]]|d' \
    "$WORK_DIR/vendor/etc/selinux/vendor_file_contexts"

# Android 17 reads the AT&T IQI label from the signer, as in the S26 vendor policy.
sed -i 's|<package name="com\.att\.iqi"><seinfo value="attiqi"/></package>|<seinfo value="attiqi"/>|' \
    "$WORK_DIR/vendor/etc/selinux/vendor_mac_permissions.xml"

# The S26 kgclient seapp rule selects Samsung's reserved vendor_kg identity.
for FILE in passwd group; do
    ENTRY="$(grep '^vendor_kg::5959:' "$FW_DIR/SM-S942B_EUX/vendor/etc/$FILE")" || ABORT "Missing vendor_kg in the S26 $FILE"
    DEST="$WORK_DIR/vendor/etc/$FILE"
    if ! grep -Fxq "$ENTRY" "$DEST"; then
        if grep -Eq '^(vendor_kg:|[^:]*:[^:]*:5959:)' "$DEST"; then
            ABORT "Conflicting vendor_kg account in /vendor/etc/$FILE"
        fi
        LOG "- Adding vendor_kg to /vendor/etc/$FILE"
        printf '%s\n' "$ENTRY" >> "$DEST"
    fi
done
unset FILE ENTRY DEST

# Allow priv_app (e.g. SingleTakeService) to access the vendor SNAP AIDL service.
if ! grep -q "(allow priv_app_30_0 hal_snap_service" "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"; then
    LOG "- Allowing priv_app to access hal_snap_service"
    cat << 'EOF' >> "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"
(allow priv_app_30_0 hal_snap_service (service_manager (find)))
(allow priv_app_30_0 snap_hidl (binder (call transfer)))
(allow snap_hidl priv_app_30_0 (binder (transfer)))
(allow priv_app_30_0 snap_hidl (fd (use)))
EOF
fi

# SingleTakeService runs in platform_app_36 (mapped to platform_app_30_0).
if ! grep -q "(allow platform_app_30_0 hal_snap_service" "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"; then
    LOG "- Allowing platform_app to access hal_snap_service"
    cat << 'EOF' >> "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"
(allow platform_app_30_0 hal_snap_service (service_manager (find)))
(allow platform_app_30_0 snap_hidl (binder (call transfer)))
(allow snap_hidl platform_app_30_0 (binder (transfer)))
(allow platform_app_30_0 snap_hidl (fd (use)))
EOF
fi

APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/services.jar/0001-Disable-KnoxGuard30-service.patch"
APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/services.jar/0002-Disable-Hermes-AIDL-service-lookups.patch"
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/framework.jar/0001-Disable-Engmode-AIDL-status-query.patch"
