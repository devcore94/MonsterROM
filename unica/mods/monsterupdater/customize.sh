# shellcheck disable=SC2034
SKIPUNZIP=1

LOG_STEP_IN "- Checking for latest MonsterUpdater APK on updater branch"
MU_APK_PATH="$MODPATH/system/preload/MonsterUpdater/MonsterUpdater.apk"
MU_META_URL="https://raw.githubusercontent.com/aaronthetechie1/MonsterROM/updater/updater.json?t=$(date +%s)"
if command -v curl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    MU_TMP_APK="$(mktemp)"
    if python3 - "$MU_META_URL" "$MU_APK_PATH" "$MU_TMP_APK" <<'PYEOF'
import hashlib, json, subprocess, sys, urllib.request

meta_url, dest_apk, tmp_apk = sys.argv[1:4]
req = urllib.request.Request(meta_url, headers={"Cache-Control": "no-cache"})
with urllib.request.urlopen(req, timeout=15) as r:
    meta = json.loads(r.read().decode("utf-8"))

dl_url = meta.get("downloadUrl", "").strip()
expected_sha = meta.get("sha256", "").strip().lower()
if not dl_url:
    raise RuntimeError("Missing downloadUrl in updater.json")

with urllib.request.urlopen(dl_url, timeout=60) as r, open(tmp_apk, "wb") as f:
    while True:
        chunk = r.read(65536)
        if not chunk:
            break
        f.write(chunk)

if expected_sha:
    h = hashlib.sha256()
    with open(tmp_apk, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    actual = h.hexdigest().lower()
    if actual != expected_sha:
        raise RuntimeError(f"SHA256 mismatch: {actual} != {expected_sha}")

print(f"Downloaded MonsterUpdater {meta.get('versionName', '')} ({meta.get('versionCode', '')})")
PYEOF
    then
        mkdir -p "$(dirname "$MU_APK_PATH")"
        mv -f "$MU_TMP_APK" "$MU_APK_PATH"
        chmod 644 "$MU_APK_PATH"
    else
        rm -f "$MU_TMP_APK"
        if [ -f "$MU_APK_PATH" ]; then
            LOGW "Failed to fetch MonsterUpdater APK from GitHub; using local copy"
        else
            ABORT "Failed to fetch MonsterUpdater APK from updater branch and no local copy found"
        fi
    fi
fi
unset MU_APK_PATH MU_META_URL MU_TMP_APK
LOG_STEP_OUT


ADD_TO_WORK_DIR "$MODPATH" "system" "." 0 0 755 "u:object_r:system_file:s0"
if ! grep -q "system/preload/MonsterUpdater/MonsterUpdater.apk" "$WORK_DIR/system/system/etc/vpl_apks_count_list.txt" 2>/dev/null; then
    LOG "- Adding \"system/preload/MonsterUpdater/MonsterUpdater.apk\" to /system/system/etc/vpl_apks_count_list.txt"
    EVAL "echo \"system/preload/MonsterUpdater/MonsterUpdater.apk\" >> \"$WORK_DIR/system/system/etc/vpl_apks_count_list.txt\""
fi

LOG_STEP_IN "- Patching SecSettings to use MonsterUpdater"
DECODE_APK "system" "system/priv-app/SecSettings/SecSettings.apk"

FTP="
system/priv-app/SecSettings/SecSettings.apk/res/xml/sec_top_level_settings.xml
system/priv-app/SecSettings/SecSettings.apk/smali/com/android/settings/Settings\$FOTASuggestionActivity.smali
system/priv-app/SecSettings/SecSettings.apk/smali_classes3/com/samsung/android/settings/homepage/TopLevelSoftwareUpdatePreferenceController.smali
system/priv-app/SecSettings/SecSettings.apk/smali_classes4/com/android/settings/Settings\$SoftwareUpdateSettingActivity.smali
system/priv-app/SecSettings/SecSettings.apk/smali_classes4/com/samsung/android/settings/softwareupdate/SoftwareUpdateUtils.smali
system/priv-app/SecSettings/SecSettings.apk/smali_classes4/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant.smali
"

for f in $FTP; do
    if [ -f "$APKTOOL_DIR/$f" ]; then
        sed -i "s/com\.idm\.fotaagent\.enabler\.ui\.userinit\.UserInitEntryActivity/com.monsterrom.updater.ui.MainActivity/g" "$APKTOOL_DIR/$f"
        sed -i "s/com\.wssyncmldm\.UserInitEntryActivity/com.monsterrom.updater.SOFTWARE_UPDATE_SETTINGS/g" "$APKTOOL_DIR/$f"
        sed -i "s/com\.wssyncmldm\.LastUpdateActivity/com.monsterrom.updater.ui.MainActivity/g" "$APKTOOL_DIR/$f"
        sed -i "s/com\.wssyncmldm\.SOFTWARE_UPDATE_SETTINGS/com.monsterrom.updater.SOFTWARE_UPDATE_SETTINGS/g" "$APKTOOL_DIR/$f"
        sed -i "s/com\.samsung\.settings\.SOFTWARE_UPDATE_SETTINGS/com.monsterrom.updater.SOFTWARE_UPDATE_SETTINGS/g" "$APKTOOL_DIR/$f"
        sed -i "s/com\.wssyncmldm/com.monsterrom.updater/g" "$APKTOOL_DIR/$f"
    fi
done

if [ -f "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/smali_classes4/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant.smali" ]; then
    sed -i 's/const-string\/jumbo v3, "com\.android\.settings"/const-string\/jumbo v3, "com.monsterrom.updater"/' \
        "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/smali_classes4/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant.smali"
fi

# Rename Software update -> ROM update in SecSettings
python3 - "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/res" <<'PYEOF'
import pathlib, re, sys

res_dir = pathlib.Path(sys.argv[1])
translations = {
    "values": "ROM update",
    "values-de": "ROM-Update",
    "values-fr": "Mise à jour ROM",
    "values-fr-rCA": "Mise à jour ROM",
    "values-es": "Actualización de ROM",
    "values-es-rUS": "Actualización de ROM",
    "values-it": "Aggiornamento ROM",
    "values-pt": "Atualização da ROM",
    "values-pt-rPT": "Atualização da ROM",
    "values-nl": "ROM-update",
    "values-pl": "Aktualizacja ROM",
    "values-ru": "Обновление ROM",
    "values-uk": "Оновлення ROM",
    "values-tr": "ROM güncellemesi",
    "values-cs": "Aktualizace ROM",
    "values-ro": "Actualizare ROM",
    "values-hu": "ROM-frissítés",
    "values-sv": "ROM-uppdatering",
    "values-da": "ROM-opdatering",
    "values-nb": "ROM-oppdatering",
    "values-fi": "ROM-päivitys",
    "values-el": "Ενημέρωση ROM",
    "values-ar": "تحديث ROM",
    "values-ja": "ROMアップデート",
    "values-ko": "ROM 업데이트",
    "values-zh-rCN": "ROM 更新",
    "values-zh-rTW": "ROM 更新",
    "values-zh-rHK": "ROM 更新",
}

for p in res_dir.glob("values*/strings.xml"):
    txt = p.read_text(encoding="utf-8", errors="ignore")
    if 'name="sec_software_update_title"' not in txt:
        continue
    title = translations.get(p.parent.name, "ROM update")
    new_txt = re.sub(
        r'(<string name="sec_software_update_title">)[^<]*(</string>)',
        rf'\g<1>{title}\g<2>',
        txt,
    )
    if new_txt != txt:
        p.write_text(new_txt, encoding="utf-8")
PYEOF

LOG_STEP_OUT
