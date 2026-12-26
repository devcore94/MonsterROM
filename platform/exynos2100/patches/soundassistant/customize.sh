SA_DIR="$WORK_DIR/system/system/priv-app/SoundAssistant"
SA_APK="$SA_DIR/SoundAssistant.apk"
SA_CACHE="$OUT_DIR/prebuilts/SoundAssistant.apk"
SA_SHA256="709fb4b50580e023a61183a94753c13f5041abeceecb27210f7066805be55695"
SA_URL="https://github.com/aaronthetechie1/MonsterROM/releases/download/prebuilts/SoundAssistant.apk"

mkdir -p "$OUT_DIR/prebuilts" "$SA_DIR"
if [ ! -f "$SA_CACHE" ] || [[ "$(sha256sum "$SA_CACHE" | cut -d' ' -f1)" != "$SA_SHA256" ]]; then
    LOG "- Downloading SoundAssistant.apk"
    SA_TMP="$(mktemp "$OUT_DIR/prebuilts/.SoundAssistant.XXXXXX")" || ABORT
    curl -fsSL "$SA_URL" -o "$SA_TMP" || { rm -f "$SA_TMP"; ABORT "Failed to download SoundAssistant.apk"; }
    if [[ "$(sha256sum "$SA_TMP" | cut -d' ' -f1)" != "$SA_SHA256" ]]; then
        rm -f "$SA_TMP"
        ABORT "SoundAssistant.apk SHA256 mismatch"
    fi
    mv -f "$SA_TMP" "$SA_CACHE"
    unset SA_TMP
fi

cp -f "$SA_CACHE" "$SA_APK" || ABORT
SET_METADATA "system" "system/priv-app/SoundAssistant" 0 0 755 "u:object_r:system_file:s0"
SET_METADATA "system" "system/priv-app/SoundAssistant/SoundAssistant.apk" 0 0 644 "u:object_r:system_file:s0"
unset SA_DIR SA_APK SA_CACHE SA_SHA256 SA_URL
