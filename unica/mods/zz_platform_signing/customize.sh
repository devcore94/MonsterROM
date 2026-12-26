if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt "37" ]; then
    return 0
fi

source "$MODPATH/fsverity/customize.sh"
