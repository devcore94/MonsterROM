if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

"$SRC_DIR/security/monsterrom/prepare-platform-key.sh" || ABORT "Unable to prepare the MonsterROM platform key"

CHECK_FW_PROP()
{
    local VALUE
    VALUE="$(GET_PROP "$1" "$2")"
    if [[ "$VALUE" != "$3" ]]; then
        ABORT "Expected $2=$3 in /$1, found ${VALUE:-<missing>}"
    fi
}

# create_work_dir sets ro.product.device from the source ODM before staging target ODM.
CHECK_FW_PROP "system" "ro.product.device" "m1s"
CHECK_FW_PROP "system" "ro.build.version.oneui" "90500"
CHECK_FW_PROP "system" "ro.build.version.sdk_full" "37.2"
for PARTITION in system system_ext product; do
    CHECK_FW_PROP "$PARTITION" "ro.$PARTITION.build.version.incremental" "S942BXXU7ZZLC"
done

EXPECTED_TARGET_MODEL="SM-G996B"
EXPECTED_TARGET_INC="G996BXXSJHZC2"
if [[ "$TARGET_CODENAME" == "o1s" ]]; then
    EXPECTED_TARGET_MODEL="SM-G991B"
    EXPECTED_TARGET_INC="G991BXXSJHZC2"
fi
for PARTITION in vendor odm; do
    CHECK_FW_PROP "$PARTITION" "ro.product.$PARTITION.model" "$EXPECTED_TARGET_MODEL"
    CHECK_FW_PROP "$PARTITION" "ro.$PARTITION.build.version.incremental" "$EXPECTED_TARGET_INC"
done
unset EXPECTED_TARGET_MODEL EXPECTED_TARGET_INC

# Android keeps an explicit ro.product.device ahead of the partition fallback order.
SET_PROP "system" "ro.product.device" "$(GET_PROP "odm" "ro.product.odm.device")"

# The shared staging step installs the S22 flags when system_ext is folded into system.
ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system_ext" "etc/build_flags.json" 0 0 644 "u:object_r:system_file:s0" || ABORT
ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system_ext" "etc/NOTICE.xml.gz" 0 0 644 "u:object_r:system_file:s0" || ABORT

unset PARTITION
unset -f CHECK_FW_PROP
