# The SDK 37 ACodec::reconfigEncoder4OtherApps path requests 512 bytes through
# __fread_chk into a 255-byte stack buffer, then writes a NUL at bytesRead.
# Read at most 254 bytes so both the data and terminator remain in bounds.
if [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ]; then
    return 0
fi

MEDIA_SOURCE_PATH="$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
MEDIA_SOURCE_BLOB="$FW_DIR/$MEDIA_SOURCE_PATH/system/system/lib64/libstagefright.so"
if [ ! -f "$MEDIA_SOURCE_BLOB" ]; then
    ABORT "Missing SDK 37 libstagefright.so"
    return 1
fi
MEDIA_SOURCE_SHA="$(sha256sum "$MEDIA_SOURCE_BLOB")"
if [ "${MEDIA_SOURCE_SHA%% *}" != "18287c8e9f7e31135afdad9fa7cef584e09e02fce56ff759e7b535a7de5fa85d" ]; then
    ABORT "Unreviewed SDK 37 libstagefright.so"
    return 1
fi

LOG "- Bounding the One UI 9 AVC encoder profile read to 254 bytes"
HEX_PATCH "$WORK_DIR/system/system/lib64/libstagefright.so" \
    "2100805202408052e30316aae41f8052" \
    "21008052c21f8052e30316aae41f8052" || return 1

unset MEDIA_SOURCE_PATH MEDIA_SOURCE_BLOB MEDIA_SOURCE_SHA
