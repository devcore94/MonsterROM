# This module replaces libril_sem.so after the platform's HIDL 1.5 cell
# information fix has run, so repeat that fix on the replacement.
# Check platform/exynos2100/patches/radio_cellinfo for more info.
HEX_PATCH "$WORK_DIR/vendor/lib64/libril_sem.so" \
    "bfff3ea9140600b4f60500b4e83294d2" "bfff3ea9360700b4f40500b4e83294d2"
