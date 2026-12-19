# The G998B HIDL 1.5 response already has an empty vector and the modem's
# status. With zero bytes dispatch that response as-is. A nonzero byte count
# still needs a payload and a whole number of RIL_CellInfo_v16 records.
RIL_CELLINFO_LIB="$WORK_DIR/vendor/lib64/libril_sem.so"

LOG "- Accepting zero records in the p3s HIDL 1.5 cell-info response"
if ! HEX_PATCH "$RIL_CELLINFO_LIB" \
        "bfff3ea9140600b4f60500b4e83294d2" \
        "bfff3ea9360700b4f40500b4e83294d2"; then
    LOG "\033[0;33m! No matching p3s radio sequence; skipping\033[0m"
fi

unset RIL_CELLINFO_LIB
