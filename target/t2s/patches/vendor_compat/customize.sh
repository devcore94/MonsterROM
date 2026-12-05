if [[ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]]; then
    return 0
fi

# Restore the API 30 compatibility maps required by the target G996B vendor.
for FILE in 30.0.cil 30.0.compat.cil; do
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/selinux/mapping/$FILE" || ABORT
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system_ext" "etc/selinux/mapping/$FILE" || ABORT
done
unset FILE

# The S26 donor policy omits the /dev/ion label used by the t2s graphics HALs.
sed -i -e '$a/dev/ion\t\tu:object_r:ion_device:s0' \
    -e '\|^[[:blank:]]*/dev/ion[[:blank:]]|d' \
    "$WORK_DIR/vendor/etc/selinux/vendor_file_contexts"

# Keep the IQI signer rule in the same form as the donor vendor policy.
sed -i 's|<package name="com\.att\.iqi"><seinfo value="attiqi"/></package>|<seinfo value="attiqi"/>|' \
    "$WORK_DIR/vendor/etc/selinux/vendor_mac_permissions.xml"

# The t2s seapp rule selects the reserved vendor_kg identity.
DONOR_FW="$FW_DIR/SM-S948B_EUX"
for FILE in passwd group; do
    ENTRY="$(grep '^vendor_kg::5959:' "$DONOR_FW/vendor/etc/$FILE")" || ABORT "Missing vendor_kg in donor $FILE"
    DEST="$WORK_DIR/vendor/etc/$FILE"
    if ! grep -Fxq "$ENTRY" "$DEST"; then
        if grep -Eq '^(vendor_kg:|[^:]*:[^:]*:5959:)' "$DEST"; then
            ABORT "Conflicting vendor_kg account in /vendor/etc/$FILE"
        fi
        LOG "- Adding vendor_kg to /vendor/etc/$FILE"
        printf '%s\n' "$ENTRY" >> "$DEST"
    fi
done
unset FILE ENTRY DEST DONOR_FW

if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ] && [ "$TARGET_PLATFORM" = "exynos2100" ] && [ "$(head -n 1 "$WORK_DIR/vendor/etc/selinux/plat_sepolicy_vers.txt")" = "30.0" ]; then
    TARGET_VENDOR_SELINUX_PATCH="$MODPATH/selinux/0001-Restore-firmware-and-UFS-wakeup-labels.patch"
    LOG "- Applying t2s firmware and UFS wakeup SELinux contracts"
    if ! LC_ALL=C git apply --check --directory="$WORK_DIR/vendor/etc/selinux" --unsafe-paths "$TARGET_VENDOR_SELINUX_PATCH"; then
        ABORT "t2s SELinux patch does not apply"
        return 1
    fi
    LC_ALL=C git apply --verbose --directory="$WORK_DIR/vendor/etc/selinux" --unsafe-paths "$TARGET_VENDOR_SELINUX_PATCH" || return 1
    unset TARGET_VENDOR_SELINUX_PATCH
fi
