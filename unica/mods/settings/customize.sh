DECODE_APK "system" "system/priv-app/SecSettings/SecSettings.apk"

LOG_STEP_IN "- Adding MonsterROM Settings"

# Dynamically patch SecSettings
# - Add missing/non-xml files in place
# - Patch existing files
#   - Use the first line of the file to tell sed how to apply the rest of the content
#   - Exception made for files under *res/values* where the "resources" tag gets nuked
while IFS= read -r f; do
    f="${f//$MODPATH\/SecSettings.apk\//}"

    if [ ! -f "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f" ] || \
            [[ "$f" != *".xml" ]]; then
        LOG "- Adding \"$f\" to /system/system/priv-app/SecSettings.apk"
        EVAL "mkdir -p \"$(dirname "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f")\""
        EVAL "cp -a \"$MODPATH/SecSettings.apk/${f//\$/\\$}\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/${f//\$/\\$}\""
    else
        LOG "- Patching \"$f\" in /system/system/priv-app/SecSettings.apk"
        if [[ "$f" == *"res/values"* ]]; then
            PATCH_INST="/<\/resources>/i"
            CONTENT="$(sed -e "/?xml/d" -e "/resources>/d" "$MODPATH/SecSettings.apk/$f")"
        else
            PATCH_INST="$(head -n 1 "$MODPATH/SecSettings.apk/$f")"
            CONTENT="$(tail -n +2 "$MODPATH/SecSettings.apk/$f")"
        fi
        CONTENT="$(sed -e "s/\"/\\\\\"/g" -e "s/\\$/\\\\$/g" -e "s/ /\\\ /g" -e 's/\\n/\\\\n/g' <<< "$CONTENT")"
        CONTENT="$(sed -E ':a;N;$!ba;s/\r{0,1}\n/\\n/g' <<< "$CONTENT")"
        EVAL "sed -i \"$PATCH_INST $CONTENT\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f\""
    fi
done < <(find "$MODPATH/SecSettings.apk" -type f)

# Force battery health & cycle count info available in Settings regardless of IC auth / floating feature
python3 - "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk" << 'BSOH_EOF'
import re, sys
from pathlib import Path

sec_dir = Path(sys.argv[1])
matches = list(sec_dir.glob("smali*/com/samsung/android/settings/deviceinfo/batteryinfo/BatteryInfoUtils.smali"))
assert len(matches) == 1, f"expected one BatteryInfoUtils.smali, found {matches}"
src = matches[0].read_text()
pat = re.compile(
    r'(\.method public static getBatteryRegulatoryStatus\(Landroid/content/Context;\)Lcom/samsung/android/settings/deviceinfo/batteryinfo/BatteryInfoUtils\$RegulatoryStatus;\n)(.*?)(\.end method)',
    re.S,
)
rep = (
    r'\1    .locals 0\n\n'
    r'    sget-object p0, Lcom/samsung/android/settings/deviceinfo/batteryinfo/BatteryInfoUtils$RegulatoryStatus;->AVAILABLE:Lcom/samsung/android/settings/deviceinfo/batteryinfo/BatteryInfoUtils$RegulatoryStatus;\n\n'
    r'    return-object p0\n'
    r'\3'
)
assert pat.search(src), "getBatteryRegulatoryStatus method not found in BatteryInfoUtils.smali"
matches[0].write_text(pat.sub(rep, src, count=1))
print(f"Patched {matches[0].name} getBatteryRegulatoryStatus in settings/customize.sh")

# Mask IMEI and Serial Number in About Phone when toggled off in Extra Settings
utils_matches = list(sec_dir.glob("smali*/com/samsung/android/settings/deviceinfo/SecDeviceInfoUtils.smali"))
assert len(utils_matches) == 1, f"expected one SecDeviceInfoUtils.smali, found {utils_matches}"
u_src = utils_matches[0].read_text()
for identity, method_pat in (
    ("imei", r"(\.method public static getImei\(Landroid/content/Context;I[^\n]*\n\s*\.locals )(\d+)"),
    ("serial", r"(\.method public static getSerialNumber\(Landroid/content/Context;\)Ljava/lang/String;\n\s*\.locals )(\d+)"),
):
    if f":onerom_show_{identity}" in u_src:
        continue
    def _inject(m, ident=identity):
        return m.group(1) + str(max(3, int(m.group(2)))) + (
            f"\n\n    if-eqz p0, :onerom_show_{ident}\n"
            f"    invoke-virtual {{p0}}, Landroid/content/Context;->getContentResolver()Landroid/content/ContentResolver;\n"
            f"    move-result-object v0\n"
            f"    const-string v1, \"onerom_show_{ident}\"\n"
            f"    const/4 v2, 0x1\n"
            f"    invoke-static {{v0, v1, v2}}, Landroid/provider/Settings$System;->getInt(Landroid/content/ContentResolver;Ljava/lang/String;I)I\n"
            f"    move-result v0\n"
            f"    if-nez v0, :onerom_show_{ident}\n"
            f"    const-string v0, \"********\"\n"
            f"    return-object v0\n"
            f"    :onerom_show_{ident}"
        )
    u_src, cnt = re.subn(method_pat, _inject, u_src, count=1)
    assert cnt == 1, f"method for {identity} not found in SecDeviceInfoUtils.smali"
utils_matches[0].write_text(u_src)
print(f"Patched {utils_matches[0].name} IMEI/Serial masking in settings/customize.sh")

# Mask Phone Number in About Phone header when toggled off in Extra Settings
hdr_matches = list(sec_dir.glob("smali*/com/samsung/android/settings/deviceinfo/aboutphone/DeviceInfoHeaderDefault.smali"))
assert len(hdr_matches) == 1, f"expected one DeviceInfoHeaderDefault.smali, found {hdr_matches}"
h_src = hdr_matches[0].read_text()
if ":onerom_show_phone_number" not in h_src:
    anchor = "    :goto_23\n    iget-object v4, v3, Lcom/samsung/android/settings/deviceinfo/aboutphone/SimInfoProvider;->mContext:Landroid/content/Context;"
    assert anchor in h_src, "anchor :goto_23 not found in DeviceInfoHeaderDefault.smali"
    inject_phone = (
        "    :goto_23\n"
        "    iget-object v4, v3, Lcom/samsung/android/settings/deviceinfo/aboutphone/SimInfoProvider;->mContext:Landroid/content/Context;\n\n"
        "    invoke-virtual {v4}, Landroid/content/Context;->getContentResolver()Landroid/content/ContentResolver;\n\n"
        "    move-result-object v4\n\n"
        "    const-string v9, \"onerom_show_phone_number\"\n\n"
        "    const/4 v10, 0x1\n\n"
        "    invoke-static {v4, v9, v10}, Landroid/provider/Settings$System;->getInt(Landroid/content/ContentResolver;Ljava/lang/String;I)I\n\n"
        "    move-result v4\n\n"
        "    if-nez v4, :onerom_show_phone_number\n\n"
        "    const-string v0, \"********\"\n\n"
        "    :onerom_show_phone_number\n"
        "    iget-object v4, v3, Lcom/samsung/android/settings/deviceinfo/aboutphone/SimInfoProvider;->mContext:Landroid/content/Context;"
    )
    h_src = h_src.replace(anchor, inject_phone, 1)
    hdr_matches[0].write_text(h_src)
    print(f"Patched {hdr_matches[0].name} Phone Number masking in settings/customize.sh")
BSOH_EOF

# Expose the renderer toggle on devices that do not default to Vulkan.
if [[ "$(GET_PROP "ro.hwui.use_vulkan")" != "true" ]]; then
    SET_PROP "system" "persist.sys.unica.vulkan" "false"
fi

unset PATCH_INST CONTENT

LOG_STEP_OUT
