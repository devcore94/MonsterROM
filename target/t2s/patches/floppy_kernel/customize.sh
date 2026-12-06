# Use the tested t2s boot pair for the S948B One UI 9.5 port.
if [ "$TARGET_CODENAME" != "t2s" ] ||
        [ "$TARGET_PLATFORM" != "exynos2100" ] ||
        [ "$SOURCE_PLATFORM_SDK_VERSION" -ne 37 ] ||
        [[ "$SOURCE_FIRMWARE" != SM-S948B/EUX/* ]]; then
    ABORT "The t2s One UI 9.5 kernel requires the S948B EUX donor"
    return 1
fi

BOOT_SHA256="cf07d6b099660c416018a8e52bcc76cbe6a9928ac6963b9174eaea1c4fcaa4eb"
VENDOR_BOOT_SHA256="78202adaa061a548e188f851627d5bc80d80da8a7b422097da9bfb3d4116179c"

for IMAGE in boot vendor_boot; do
    case "$IMAGE" in
        boot) EXPECTED_SHA256="$BOOT_SHA256" ;;
        vendor_boot) EXPECTED_SHA256="$VENDOR_BOOT_SHA256" ;;
    esac
    if [ ! -f "$MODPATH/$IMAGE.img" ] ||
            ! printf '%s  %s\n' "$EXPECTED_SHA256" "$MODPATH/$IMAGE.img" | sha256sum --check --status; then
        ABORT "Missing or altered t2s $IMAGE.img"
        return 1
    fi
    LOG "- Replacing $IMAGE.img with the t2s One UI 9.5 kernel image"
    EVAL "cp -a \"$MODPATH/$IMAGE.img\" \"$WORK_DIR/kernel/$IMAGE.img\"" || return 1
done

# vendor_boot.img contains all data through the last nonzero 4 KiB block.
# The image packer adds its AVB footer to fit the 64 MiB partition.
unset IMAGE EXPECTED_SHA256 BOOT_SHA256 VENDOR_BOOT_SHA256
