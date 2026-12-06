if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
    # Smart Suggestions and HoneyBoard both implement the version 3 path.
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_CONFIG_AI_VERSION" "20273" || return 1
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_FRAMEWORK_CONFIG_NOW_NUDGE_VERSION" "3" || return 1

    # Preserve the signed S948B clients, embedded search models and stock model stubs.
    # Galaxy Store can update the stubs independently. Never replace an existing APK.
    if [[ "$SOURCE_FIRMWARE" == SM-S948B/* ]]; then
        while IFS= read -r AI_FILE || [ -n "$AI_FILE" ]; do
            [ -s "$WORK_DIR/system/$AI_FILE" ] && continue
            ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system" "$AI_FILE" 0 0 644 "u:object_r:system_file:s0" || return 1
            if [[ "$AI_FILE" == *.apk ]]; then
                SET_METADATA "system" "${AI_FILE%/*}" 0 0 755 "u:object_r:system_file:s0" || return 1
            fi
        done < "$MODPATH/donor_files.txt" || return 1
        unset AI_FILE
    fi
fi
