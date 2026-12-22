PE_DIR="$WORK_DIR/system/system/priv-app/PhotoEditor_AIFull"
PE_APK="$PE_DIR/PhotoEditor_AIFull.apk"
PE_CACHE="$OUT_DIR/prebuilts/PhotoEditor_AIFull.apk"
PE_SHA256="0fcf05f0f79c1cea1ca5871d6b22a0b3966c458529e22b37584153f026c39486"
PE_URL="https://github.com/aaronthetechie1/MonsterROM/releases/download/prebuilts/PhotoEditor_AIFull.apk"

mkdir -p "$OUT_DIR/prebuilts" "$PE_DIR"
if [ ! -f "$PE_CACHE" ] || [[ "$(sha256sum "$PE_CACHE" | cut -d' ' -f1)" != "$PE_SHA256" ]]; then
    LOG "- Downloading PhotoEditor_AIFull.apk"
    PE_TMP="$(mktemp "$OUT_DIR/prebuilts/.PhotoEditor_AIFull.XXXXXX")" || ABORT
    curl -fsSL "$PE_URL" -o "$PE_TMP" || { rm -f "$PE_TMP"; ABORT "Failed to download PhotoEditor_AIFull.apk"; }
    if [[ "$(sha256sum "$PE_TMP" | cut -d' ' -f1)" != "$PE_SHA256" ]]; then
        rm -f "$PE_TMP"
        ABORT "PhotoEditor_AIFull.apk SHA256 mismatch"
    fi
    mv -f "$PE_TMP" "$PE_CACHE"
    unset PE_TMP
fi

cp -f "$PE_CACHE" "$PE_APK" || ABORT
SET_METADATA "system" "system/priv-app/PhotoEditor_AIFull" 0 0 755 "u:object_r:system_file:s0"
SET_METADATA "system" "system/priv-app/PhotoEditor_AIFull/PhotoEditor_AIFull.apk" 0 0 644 "u:object_r:system_file:s0"

LOG "- Extracting native libraries for PhotoEditor_AIFull"
mkdir -p "$PE_DIR/lib/arm64"
SET_METADATA "system" "system/priv-app/PhotoEditor_AIFull/lib" 0 0 755 "u:object_r:system_file:s0"
SET_METADATA "system" "system/priv-app/PhotoEditor_AIFull/lib/arm64" 0 0 755 "u:object_r:system_file:s0"
python3 - "$PE_APK" "$PE_DIR/lib/arm64" << 'EOF'
import os, sys, zipfile

apk_path, out_dir = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(apk_path) as zf:
    for info in zf.infolist():
        if info.filename.startswith("lib/arm64-v8a/") and info.filename.endswith(".so"):
            name = os.path.basename(info.filename)
            with open(os.path.join(out_dir, name), "wb") as f:
                f.write(zf.read(info.filename))
EOF
for f in "$PE_DIR/lib/arm64"/*.so; do
    [ -f "$f" ] || continue
    SET_METADATA "system" "system/priv-app/PhotoEditor_AIFull/lib/arm64/$(basename "$f")" 0 0 644 "u:object_r:system_file:s0"
done
unset PE_DIR PE_APK PE_CACHE PE_SHA256 PE_URL
