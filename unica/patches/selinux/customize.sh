# UN1CA SELinux entries removal list
# - Append new type entries to the ENTRIES list
# - Add the EXACT type entry, DO NOT just add a common pattern (eg. "fabriccrypto", "fabriccrypto_exec" and NOT just "fabriccrypto")
# - DO NOT add the API version at the end of the entry (eg. "fabriccrypto" and NOT "fabriccrypto_30_0")
# - DO NOT add any parenthesis or statements (eg. "fabriccrypto" and NOT "expanttypeattribute ... (fabriccrypto)")
# - DO NOT add unnecessary types or remove the existing ones unless they aren't necessary anymore for all devices

# One UI 8.0 additions
ENTRIES+="
heatmap_default
heatmap_default_exec
"

DUPLICATES+="
init.svc.vendor.wvkprov_server_hal
"

# One UI 7.0 additions
ENTRIES+="
attiqi_app
attiqi_app_data_file
ker_app
kpp_app
kpp_data_file
"

# One UI 6.1.1 additions
ENTRIES+="
hal_dsms_default
hal_dsms_default_exec
proc_compaction_proactiveness
sbauth
sbauth_exec
"

# One UI 5.1.1 additions
ENTRIES+="
audiomirroring
audiomirroring_exec
audiomirroring_service
fabriccrypto
fabriccrypto_exec
fabriccrypto_data_file
hal_dsms_service
uwb_regulation_skip_prop
"

# [
GET_SYSTEM_EXT()
{
    if $TARGET_OS_BUILD_SYSTEM_EXT_PARTITION; then
        echo "system_ext"
    else
        echo "system/system/system_ext"
    fi
}

APPLY_POLICY_PATCH()
{
    local POLICY_DIR="$1"
    local POLICY_PATCH="$2"
    local PATCH_SUBJECT

    if [ ! -f "$POLICY_PATCH" ]; then
        ABORT "Missing SELinux policy patch: ${POLICY_PATCH//$SRC_DIR\//}"
        return 1
    fi

    PATCH_SUBJECT="$(sed -n 's/^Subject: \[PATCH\] //p' "$POLICY_PATCH")"
    [ -n "$PATCH_SUBJECT" ] || PATCH_SUBJECT="$(basename "$POLICY_PATCH")"
    LOG "- Applying SELinux patch: $PATCH_SUBJECT"

    if ! LC_ALL=C git apply --unidiff-zero --check --directory="$POLICY_DIR" --unsafe-paths "$POLICY_PATCH"; then
        ABORT "SELinux policy patch does not apply: ${POLICY_PATCH//$SRC_DIR\//}"
        return 1
    fi
    LC_ALL=C git apply --unidiff-zero --verbose --directory="$POLICY_DIR" --unsafe-paths "$POLICY_PATCH" || return 1
}
CIL_NAME="$(head -n 1 "$WORK_DIR/vendor/etc/selinux/plat_sepolicy_vers.txt")"

# SDK 37 system images no longer ship the API 30 compatibility maps that
# legacy API 30 vendor policy still needs. Restore them from the target firmware.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ] && [ "$CIL_NAME" = "30.0" ]; then
    for FILE in 30.0.cil 30.0.compat.cil; do
        if [ ! -s "$WORK_DIR/system/system/etc/selinux/mapping/$FILE" ]; then
            LOG "- Restoring target API 30 system SELinux mapping: $FILE"
            ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" \
                "system/etc/selinux/mapping/$FILE" || return 1
        fi
        if [ ! -s "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$FILE" ]; then
            LOG "- Restoring target API 30 system_ext SELinux mapping: $FILE"
            ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system_ext" \
                "etc/selinux/mapping/$FILE" || return 1
        fi
    done
    unset FILE
fi
PATCHED=false
VENDOR_API_LIST="$(find "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping" -type f -printf "%f\n" | \
                    sed '/.compat./d' | sed 's/.cil//' | sed 's/\./_/' | sort)"
# ]

for e in $ENTRIES; do
    if grep -q -F "($e)" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil" || \
         grep -q -F "${e}_${CIL_NAME//./_}" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil"; then
        # the problematic entry is currently present in system_ext, check if we need to remove it
        if ! grep -q -F "(type $e)" "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil"; then
            PATCHED=true
            # the problematic entry is not supported by the target device
            LOG "- \"$e\" SELinux entry not supported. Removing"
            sed -i "/($e)/d" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil"
            for a in $VENDOR_API_LIST; do
                sed -i "/${e}_${a}/d" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil"
            done
            if grep -q "genfscon.*$e" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil"; then
                sed -i "/genfscon.*$e/d" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil"
            fi
            if grep -q "genfscon.*$e" "$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil"; then
                sed -i "/genfscon.*$e/d" "$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil"
            fi
        fi
    fi
done

for e in $DUPLICATES; do
    PROPERTY_PATTERN="^[[:blank:]]*${e//./[.]}[[:blank:]]"
    if grep -Eq "$PROPERTY_PATTERN" "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_property_contexts"; then
        # the problematic entry is currently present in system_ext, check if we need to remove it
        if grep -Eq "$PROPERTY_PATTERN" "$WORK_DIR/vendor/etc/selinux/vendor_property_contexts"; then
            PATCHED=true
            # the problematic entry is found in target vendor
            LOG "- \"$e\" SELinux duplicate entry found. Removing"
            sed -i -E "/$PROPERTY_PATTERN/s/^/#SEC_DUPLICATE: /" \
                "$WORK_DIR/vendor/etc/selinux/vendor_property_contexts" || return 1
        fi
    fi
done

if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ] && [ "$CIL_NAME" = "30.0" ] && [ "$TARGET_PLATFORM" = "exynos2100" ]; then
    SYSTEM_SELINUX_DIR="$WORK_DIR/system/system/etc/selinux"
    SYSTEM_EXT_SELINUX_DIR="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux"
    for SELINUX_DIR in "$SYSTEM_SELINUX_DIR" "$SYSTEM_EXT_SELINUX_DIR"; do
        for SELINUX_FILE in 30.0.cil 30.0.compat.cil; do
            if [ ! -s "$SELINUX_DIR/mapping/$SELINUX_FILE" ]; then
                ABORT "Missing target API30 mapping: $SELINUX_DIR/mapping/$SELINUX_FILE"
                return 1
            fi
        done
    done

    if [ "$TARGET_CODENAME" = "r9s" ]; then
        APPLY_POLICY_PATCH "$SYSTEM_SELINUX_DIR" "$MODPATH/policy_patches_r9s/system/0001-Backport-missing-API30-public-type-splits.patch" || return 1
    else
        APPLY_POLICY_PATCH "$SYSTEM_SELINUX_DIR" "$MODPATH/policy_patches/system/0001-Backport-public-type-splits-to-API30.patch" || return 1
    fi
    APPLY_POLICY_PATCH "$SYSTEM_SELINUX_DIR" "$MODPATH/policy_patches/system/0002-Remove-obsolete-cross-user-application-exemption.patch" || return 1
    APPLY_POLICY_PATCH "$SYSTEM_SELINUX_DIR" "$MODPATH/policy_patches/system/0003-Constrain-API30-debugfs-compatibility.patch" || return 1
    APPLY_POLICY_PATCH "$SYSTEM_EXT_SELINUX_DIR" "$MODPATH/policy_patches/system_ext/0001-Restore-api30-vendor-radio-properties.patch" || return 1
    if [ "$TARGET_CODENAME" = "r9s" ]; then
        APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches_r9s/vendor/0001-Preserve-current-vendor-policy-compatibility.patch" || return 1
    else
        APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0001-Retain-current-filesystem-and-property-ownership.patch" || return 1
    fi
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0002-Align-legacy-storage-assertions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0003-Allow-observed-boot-accesses.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0004-Align-runtime-neverallow-exceptions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0005-Align-legacy-type-assertions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0006-Align-legacy-runtime-assertions.patch" || return 1

    # Only remove IORap grants for S948B when no IORap executable is staged.
    if { [ "$TARGET_CODENAME" = "t2s" ] || [ "$TARGET_CODENAME" = "p3s" ]; } &&
            [[ "$SOURCE_FIRMWARE" == SM-S948B/EUX/* ]]; then
        IORAP_PRESENT=false
        for IORAP_PARTITION in system/system "$(GET_SYSTEM_EXT)" vendor odm; do
            for IORAP_BINARY in iorapd iorap.prefetcherd iorap.inode2filename; do
                if [ -e "$WORK_DIR/$IORAP_PARTITION/bin/$IORAP_BINARY" ] || [ -L "$WORK_DIR/$IORAP_PARTITION/bin/$IORAP_BINARY" ]; then
                    IORAP_PRESENT=true
                fi
            done
        done
        if ! $IORAP_PRESENT; then
            APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0007-Remove-unused-iorap-access.patch" || return 1
        else
            LOG "- IORap executable found; retaining legacy IORap permissions"
        fi
        unset IORAP_PRESENT IORAP_PARTITION IORAP_BINARY
    fi
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0008-Align-legacy-property-assertions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0009-Scope-legacy-property-readers.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0010-Scope-legacy-vm-signal-checks.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0011-Align-userdata-root-assertion.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0012-Scope-legacy-app-data-assertions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0013-Scope-legacy-iorap-cleanup.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0014-Align-legacy-capability-assertions.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0015-Align-init-sysfs-assertion.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0016-Scope-iorap-service-check.patch" || return 1

    # These pinned vendor builds have no healthd process; leave its grant
    # untouched for any other firmware or if a healthd executable is present.
    HEALTHD_TARGET_PROP=""
    HEALTHD_TARGET_INCREMENTAL=""
    case "$TARGET_CODENAME:$TARGET_FIRMWARE" in
        t2s:SM-G996B/AUT/*)
            HEALTHD_TARGET_PROP="$FW_DIR/SM-G996B_AUT/vendor/build.prop"
            HEALTHD_TARGET_INCREMENTAL="G996BXXSJHZC2"
            ;;
        p3s:SM-G998B/AUT/*)
            HEALTHD_TARGET_PROP="$FW_DIR/SM-G998B_AUT/vendor/build.prop"
            HEALTHD_TARGET_INCREMENTAL="G998BXXSJHZC2"
            ;;
    esac
    if [ -n "$HEALTHD_TARGET_PROP" ] && [[ "$SOURCE_FIRMWARE" == SM-S948B/EUX/* ]] &&
            grep -Fqx "ro.vendor.build.version.incremental=$HEALTHD_TARGET_INCREMENTAL" "$HEALTHD_TARGET_PROP"; then
        HEALTHD_PRESENT=false
        for HEALTHD_PARTITION in system/system "$(GET_SYSTEM_EXT)" product vendor odm; do
            for HEALTHD_BINARY in bin/healthd bin/hw/healthd; do
                if [ -e "$WORK_DIR/$HEALTHD_PARTITION/$HEALTHD_BINARY" ] || [ -L "$WORK_DIR/$HEALTHD_PARTITION/$HEALTHD_BINARY" ]; then
                    HEALTHD_PRESENT=true
                fi
            done
        done
        if ! $HEALTHD_PRESENT; then
            APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0017-Remove-unreachable-vold-healthd-call.patch" || return 1
        else
            LOG "- healthd executable found; retaining legacy vold permission"
        fi
        unset HEALTHD_PRESENT HEALTHD_PARTITION HEALTHD_BINARY
    fi
    unset HEALTHD_TARGET_PROP HEALTHD_TARGET_INCREMENTAL
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0018-Align-config-property-readers.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0019-Align-artd-shell-data-check.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0020-Align-debugfs-link-check.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0021-Align-hal-execution-check.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0022-Align-legacy-app-service-visibility.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0023-Align-legacy-system-file-visibility.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0024-Align-legacy-vendor-file-visibility.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0025-Align-legacy-aidl-registration.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0026-Align-legacy-dsms-service-check.patch" || return 1
    APPLY_POLICY_PATCH "$WORK_DIR/vendor/etc/selinux" "$MODPATH/policy_patches/vendor/0027-Align-legacy-system-execution-check.patch" || return 1
    PATCHED=true

    unset SYSTEM_SELINUX_DIR SYSTEM_EXT_SELINUX_DIR SELINUX_DIR SELINUX_FILE
fi

if ! $PATCHED; then
    LOG "\033[0;33m! Nothing to do\033[0m"
fi

unset ENTRIES DUPLICATES CIL_NAME PATCHED VENDOR_API_LIST PROPERTY_PATTERN
unset -f GET_SYSTEM_EXT APPLY_POLICY_PATCH
