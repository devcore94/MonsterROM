if [[ "$TARGET_CODENAME" != "t2s" && "$TARGET_CODENAME" != "o1s" ]]; then
    return 0
fi

LOG "- Using the local Perfetto sockets"

EVAL "sed -i '/^    start traced\$/i\\    setprop traced.relay_producer_port \"\"' \"$WORK_DIR/system/system/etc/init/perfetto.rc\""
