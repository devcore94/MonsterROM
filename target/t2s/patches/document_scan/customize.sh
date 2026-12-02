SKIPUNZIP=1

# ZZKU matched the two pinned inputs on the S25 import. Fail closed if
# a newer Ultra donor or an earlier module changes either library.
if [[ "${MONSTERROM_ULTRA:-false}" == true ]]; then
    python3 "$MODPATH/source/patch_release_stores.py" --verify-only \
        "$WORK_DIR/system/system/lib64" || ABORT "Unexpected Ultra document-scan inputs"
fi

for DOCSCAN_LIB in libSmartScan.camera.samsung.so libDocRectifyWrapper.camera.samsung.so; do
    ADD_TO_WORK_DIR "$MODPATH" "system" "system/lib64/$DOCSCAN_LIB" 0 0 644 "u:object_r:system_lib_file:s0" || ABORT "Failed to stage $DOCSCAN_LIB"
done

unset DOCSCAN_LIB
