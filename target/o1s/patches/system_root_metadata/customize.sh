# Normalize the donor's system-as-root paths to the staged partition tree.
sed -i -E 's|^system/system/(.+)$|system/\1|' "$WORK_DIR/configs/fs_config-system"
sed -i -E 's|^/system/system/(.+)$|/system/\1|' "$WORK_DIR/configs/file_context-system"

# The merged system_ext metadata also contributes a "/" entry. If kept, its
# system_file label overrides the system-as-root rootfs label in the EROFS image.
SYSTEM_CONTEXTS="$WORK_DIR/configs/file_context-system"
if ! grep -Fxq '/ u:object_r:rootfs:s0' "$SYSTEM_CONTEXTS" ||
        ! grep -Fxq '/ u:object_r:system_file:s0' "$SYSTEM_CONTEXTS"; then
    ABORT "Unexpected system-as-root file contexts"
    return 1
fi
sed -i '/^\/ u:object_r:system_file:s0$/d' "$SYSTEM_CONTEXTS" || return 1
if [ "$(grep -c '^/ ' "$SYSTEM_CONTEXTS")" -ne 1 ]; then
    ABORT "Expected exactly one system root file context"
    return 1
fi
unset SYSTEM_CONTEXTS

# The read-only system root must already contain the SPU mount point.
EVAL "mkdir -p \"$WORK_DIR/system/spu\"" || return 1

# Apply o1s root mount-point metadata to the system-as-root image.
SET_METADATA "system" "apex" "0" "0" "755" "u:object_r:apex_mnt_dir:s0"
SET_METADATA "system" "bin" "0" "0" "644" "u:object_r:rootfs:s0"
SET_METADATA "system" "bootstrap-apex" "0" "0" "755" "u:object_r:apex_mnt_dir:s0"
SET_METADATA "system" "bugreports" "0" "0" "644" "u:object_r:rootfs:s0"
SET_METADATA "system" "cache" "1000" "2001" "770" "u:object_r:cache_file:s0"
SET_METADATA "system" "config" "0" "0" "555" "u:object_r:rootfs:s0"
SET_METADATA "system" "d" "0" "0" "644" "u:object_r:rootfs:s0"
SET_METADATA "system" "data" "1000" "1000" "771" "u:object_r:system_data_root_file:s0"
SET_METADATA "system" "data_mirror" "0" "0" "755" "u:object_r:mirror_data_file:s0"
SET_METADATA "system" "debug_ramdisk" "0" "0" "755" "u:object_r:tmpfs:s0"
SET_METADATA "system" "dev" "0" "0" "755" "u:object_r:device:s0"
SET_METADATA "system" "efs" "0" "0" "755" "u:object_r:efs_file:s0"
SET_METADATA "system" "etc" "0" "0" "644" "u:object_r:rootfs:s0"
SET_METADATA "system" "init" "0" "2000" "750" "u:object_r:init_exec:s0"
SET_METADATA "system" "init.container.rc" "0" "2000" "0750" "u:object_r:rootfs:s0"
SET_METADATA "system" "init.environ.rc" "0" "2000" "0750" "u:object_r:rootfs:s0"
SET_METADATA "system" "linkerconfig" "0" "0" "755" "u:object_r:linkerconfig_file:s0"
SET_METADATA "system" "metadata" "0" "0" "755" "u:object_r:metadata_file:s0"
SET_METADATA "system" "mnt" "0" "1000" "755" "u:object_r:tmpfs:s0"
SET_METADATA "system" "odm" "0" "0" "755" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm_dlkm" "0" "0" "755" "u:object_r:vendor_file:s0"
SET_METADATA "system" "oem" "0" "0" "755" "u:object_r:oemfs:s0"
SET_METADATA "system" "omr" "0" "0" "755" "u:object_r:omr_file:s0"
SET_METADATA "system" "optics" "0" "0" "755" "u:object_r:vendor_file:s0"
SET_METADATA "system" "postinstall" "0" "0" "755" "u:object_r:postinstall_mnt_dir:s0"
SET_METADATA "system" "prism" "0" "0" "755" "u:object_r:system_file:s0"
SET_METADATA "system" "proc" "0" "0" "755" "u:object_r:rootfs:s0"
SET_METADATA "system" "product" "0" "0" "755" "u:object_r:system_file:s0"
SET_METADATA "system" "sdcard" "0" "0" "644" "u:object_r:rootfs:s0"
SET_METADATA "system" "second_stage_resources" "0" "0" "755" "u:object_r:tmpfs:s0"
SET_METADATA "system" "sepolicy_version" "0" "0" "0644" "u:object_r:rootfs:s0"
SET_METADATA "system" "spu" "0" "0" "755" "u:object_r:spu_file:s0"
SET_METADATA "system" "storage" "0" "1028" "751" "u:object_r:storage_file:s0"
SET_METADATA "system" "sys" "0" "0" "755" "u:object_r:sysfs:s0"
SET_METADATA "system" "system_dlkm" "0" "0" "755" "u:object_r:system_dlkm_file:s0"
SET_METADATA "system" "system_ext" "0" "0" "644" "u:object_r:system_file:s0"
SET_METADATA "system" "tmp" "0" "0" "755" "u:object_r:shell_data_file:s0"
SET_METADATA "system" "vendor" "0" "2000" "755" "u:object_r:vendor_file:s0"
SET_METADATA "system" "vendor_dlkm" "0" "0" "755" "u:object_r:vendor_file:s0"
SET_METADATA "system" "adb_keys" "0" "0" "0644" "u:object_r:system_file:s0"
SET_METADATA "system" "system" "0" "0" "0755" "u:object_r:rootfs:s0"
SET_METADATA "system" "odm/apex" "0" "0" "0644" "u:object_r:vendor_apex_file:s0"
SET_METADATA "system" "odm/app" "0" "0" "644" "u:object_r:vendor_app_file:s0"
SET_METADATA "system" "odm/bin" "0" "0" "644" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm/etc" "0" "0" "644" "u:object_r:vendor_configs_file:s0"
SET_METADATA "system" "odm/firmware" "0" "0" "644" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm/framework" "0" "0" "644" "u:object_r:vendor_framework_file:s0"
SET_METADATA "system" "odm/lib" "0" "0" "644" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm/lib64" "0" "0" "644" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm/overlay" "0" "0" "644" "u:object_r:vendor_overlay_file:s0"
SET_METADATA "system" "odm/priv-app" "0" "0" "644" "u:object_r:vendor_app_file:s0"
SET_METADATA "system" "odm/usr" "0" "0" "644" "u:object_r:vendor_file:s0"
SET_METADATA "system" "odm_dlkm/etc" "0" "0" "644" "u:object_r:vendor_configs_file:s0"
SET_METADATA "system" "vendor_dlkm/etc" "0" "0" "644" "u:object_r:vendor_configs_file:s0"
