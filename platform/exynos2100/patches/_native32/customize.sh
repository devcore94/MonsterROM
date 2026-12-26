if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

NATIVE32_FW="$FW_DIR/SM-G990E_THL"
NATIVE32_INC="$(GET_PROP "$NATIVE32_FW/system/system/build.prop" "ro.build.version.incremental")"
if [[ "$NATIVE32_INC" != "G990EXXSOHZH4" && "$NATIVE32_INC" != "G990EXXSPHZK2" ]]; then
    ABORT "Expected G990EXXSOHZH4 or G990EXXSPHZK2 for the ARM32 vendor runtime (found ${NATIVE32_INC:-<missing>})"
fi
unset NATIVE32_INC

# Apply the base libraries before the platform's audio, camera and WFD replacements.
# The donor's module symlink belongs to its kernel partition layout.
for ENTRY in "$NATIVE32_FW/system/system/lib/"*; do
    FILE="system/lib/${ENTRY##*/}"
    [[ "$FILE" == "system/lib/modules" ]] && continue
    if [ -e "$WORK_DIR/system/$FILE" ] || [ -L "$WORK_DIR/system/$FILE" ]; then
        ABORT "Unexpected S26+ provider at /$FILE"
    fi
    ADD_TO_WORK_DIR "$NATIVE32_FW" "system" "$FILE" || ABORT "Failed to stage /$FILE"
done

for FILE in system/bin/bootstrap/linker system/bin/linker system/bin/boringssl_self_test32; do
    ADD_TO_WORK_DIR "$NATIVE32_FW" "system" "$FILE" || ABORT "Failed to stage /$FILE"
done

unset ENTRY FILE NATIVE32_FW

# These Android 17 APEXs retain the S26 ARM64 providers and add the G990E ARM32 providers.
mkdir -p "$OUT_DIR/prebuilts"
for ENTRY in \
    "com.android.runtime.apex:d17ba0cd57ce4b83c4e8b539be5f821bf036a04f2b4b2b66bd79460b02bdb0bc" \
    "com.android.i18n.apex:3f4fdac12027ebe886b89388051166346f1997eb8f9e4338b82477adf5b3184c"
do
    APEX="${ENTRY%%:*}"
    APEX_SHA256="${ENTRY#*:}"
    APEX_CACHE="$OUT_DIR/prebuilts/$APEX"
    APEX_URL="https://github.com/aaronthetechie1/MonsterROM/releases/download/prebuilts/$APEX"
    if [ ! -f "$APEX_CACHE" ] || [[ "$(sha256sum "$APEX_CACHE" | cut -d' ' -f1)" != "$APEX_SHA256" ]]; then
        LOG "- Downloading $APEX"
        APEX_TMP="$(mktemp "$OUT_DIR/prebuilts/.$APEX.XXXXXX")" || ABORT
        curl -fsSL "$APEX_URL" -o "$APEX_TMP" || { rm -f "$APEX_TMP"; ABORT "Failed to download $APEX"; }
        if [[ "$(sha256sum "$APEX_TMP" | cut -d' ' -f1)" != "$APEX_SHA256" ]]; then
            rm -f "$APEX_TMP"
            ABORT "$APEX SHA256 mismatch"
        fi
        mv -f "$APEX_TMP" "$APEX_CACHE"
        unset APEX_TMP
    fi
    cp -f "$APEX_CACHE" "$WORK_DIR/system/system/apex/$APEX" || ABORT
    SET_METADATA "system" "system/apex/$APEX" 0 0 644 "u:object_r:system_file:s0"
done
unset ENTRY APEX APEX_SHA256 APEX_CACHE APEX_URL
