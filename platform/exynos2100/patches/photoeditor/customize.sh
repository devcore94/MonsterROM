PE_DIR="$WORK_DIR/system/system/priv-app/PhotoEditor_AIFull"
PE_APK="$PE_DIR/PhotoEditor_AIFull.apk"

if [ -f "$PE_APK" ]; then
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
fi
unset PE_DIR PE_APK
