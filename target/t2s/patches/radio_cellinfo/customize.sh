# The G996B HIDL 1.5 response already has an empty vector and the modem's
# status. With zero bytes dispatch that response as-is. A nonzero byte count
# still needs a payload and a whole number of RIL_CellInfo_v16 records.
RIL_CELLINFO_LIB="$WORK_DIR/vendor/lib64/libril_sem.so"
RIL_CELLINFO_SHA="$(sha256sum "$RIL_CELLINFO_LIB")" || return 1
if [ "${RIL_CELLINFO_SHA%% *}" != "65b887b7f0997985dee1a99898d05d0de9255fb6b1cbd5a0d3f9cb19b2fbd176" ]; then
    ABORT "Unreviewed t2s HIDL 1.5 radio library"
    return 1
fi

LOG "- Accepting zero records in the t2s HIDL 1.5 cell-info response"
HEX_PATCH "$RIL_CELLINFO_LIB" \
    "bfff3ea9140600b4f60500b4e83294d2" \
    "bfff3ea9360700b4f40500b4e83294d2" || return 1

unset RIL_CELLINFO_LIB RIL_CELLINFO_SHA
