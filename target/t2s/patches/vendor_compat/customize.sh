if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

LOG "- Disabling encryption"
# Keep the t2s vendor's late /data mount, but stop requesting file encryption.
TARGET_DATA_FSTAB="$WORK_DIR/vendor/etc/fstab.exynos2100"
LINE="$(sed -n '/^\/dev\/block\/by-name\/userdata/=' "$TARGET_DATA_FSTAB")"
if [[ ! "$LINE" =~ ^[0-9]+$ ]] ||
        ! sed -n "${LINE}p" "$TARGET_DATA_FSTAB" | \
            grep -Fq ',fileencryption=aes-256-xts:aes-256-cts:v2'; then
    ABORT "Expected one encrypted t2s userdata fstab entry"
    return 1
fi
sed -i "${LINE}s/,fileencryption=aes-256-xts:aes-256-cts:v2//g" \
    "$TARGET_DATA_FSTAB" || return 1
unset LINE TARGET_DATA_FSTAB

VENDOR_SELINUX_DIR="$WORK_DIR/vendor/etc/selinux"
if [ "$(head -n 1 "$VENDOR_SELINUX_DIR/plat_sepolicy_vers.txt")" != "30.0" ]; then
    ABORT "Expected API 30 vendor SELinux policy for t2s"
    return 1
fi

# Restore the API 30 compatibility maps required by the target G996B vendor.
for FILE in 30.0.cil 30.0.compat.cil; do
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/selinux/mapping/$FILE" || return 1
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system_ext" "etc/selinux/mapping/$FILE" || return 1
done
unset FILE

# The S26 donor policy omits the /dev/ion label used by the t2s graphics HALs.
sed -i '\|^[[:blank:]]*/dev/ion[[:blank:]]|d' "$VENDOR_SELINUX_DIR/vendor_file_contexts" || return 1
printf '/dev/ion\t\tu:object_r:ion_device:s0\n' >> "$VENDOR_SELINUX_DIR/vendor_file_contexts" || return 1

# Keep the IQI signer rule in the same form as the donor vendor policy.
sed -i 's|<package name="com\.att\.iqi"><seinfo value="attiqi"/></package>|<seinfo value="attiqi"/>|' \
    "$VENDOR_SELINUX_DIR/vendor_mac_permissions.xml" || return 1

# The t2s seapp rule selects the reserved vendor_kg identity.
DONOR_FW="$FW_DIR/$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
for FILE in passwd group; do
    if ! ENTRY="$(grep '^vendor_kg::5959:' "$DONOR_FW/vendor/etc/$FILE")"; then
        ABORT "Missing vendor_kg in donor $FILE"
        return 1
    fi
    DEST="$WORK_DIR/vendor/etc/$FILE"
    if ! grep -Fxq "$ENTRY" "$DEST"; then
        if grep -Eq '^(vendor_kg:|[^:]*:[^:]*:5959:)' "$DEST"; then
            ABORT "Conflicting vendor_kg account in /vendor/etc/$FILE"
            return 1
        fi
        LOG "- Adding vendor_kg to /vendor/etc/$FILE"
        printf '%s\n' "$ENTRY" >> "$DEST" || return 1
    fi
done
unset FILE ENTRY DEST DONOR_FW

TARGET_VENDOR_SELINUX_PATCH="$MODPATH/selinux/0001-Restore-firmware-and-UFS-wakeup-labels.patch"
LOG "- Applying t2s firmware and UFS wakeup SELinux contracts"
if ! LC_ALL=C git apply --check --directory="$VENDOR_SELINUX_DIR" --unsafe-paths "$TARGET_VENDOR_SELINUX_PATCH"; then
    ABORT "t2s SELinux patch does not apply"
    return 1
fi
LC_ALL=C git apply --verbose --directory="$VENDOR_SELINUX_DIR" --unsafe-paths "$TARGET_VENDOR_SELINUX_PATCH" || return 1
# The target vendor already owns the radio data label and wins over the
# donor's duplicate platform entry in Android's file-context lookup order.
if ! grep -Eq '^/data/misc/radio\(/\.\*\)\?[[:blank:]]+u:object_r:radio_data_file:s0([[:blank:]]|$)' \
        "$VENDOR_SELINUX_DIR/vendor_file_contexts"; then
    ABORT "Missing t2s radio data file context"
    return 1
fi
TARGET_RADIO_CONTEXT_PATCH="$MODPATH/selinux/0002-Preserve-t2s-radio-data-label.patch"
SYSTEM_SELINUX_DIR="$WORK_DIR/system/system/etc/selinux"
LOG "- Preserving the t2s radio data file label"
if ! LC_ALL=C git apply --check --directory="$SYSTEM_SELINUX_DIR" --unsafe-paths "$TARGET_RADIO_CONTEXT_PATCH"; then
    ABORT "t2s radio file-context patch does not apply"
    return 1
fi
LC_ALL=C git apply --verbose --directory="$SYSTEM_SELINUX_DIR" --unsafe-paths "$TARGET_RADIO_CONTEXT_PATCH" || return 1
unset TARGET_RADIO_CONTEXT_PATCH SYSTEM_SELINUX_DIR

TARGET_SPU_CONTEXT_PATCH="$MODPATH/selinux/0003-Restore-SPU-block-device-access.patch"
LOG "- Restoring the t2s SPU block-device label and access"
if ! LC_ALL=C git apply --check --directory="$VENDOR_SELINUX_DIR" --unsafe-paths "$TARGET_SPU_CONTEXT_PATCH"; then
    ABORT "t2s SPU SELinux patch does not apply"
    return 1
fi
LC_ALL=C git apply --verbose --directory="$VENDOR_SELINUX_DIR" --unsafe-paths "$TARGET_SPU_CONTEXT_PATCH" || return 1
unset TARGET_SPU_CONTEXT_PATCH

unset VENDOR_SELINUX_DIR TARGET_VENDOR_SELINUX_PATCH
