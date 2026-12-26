# Samsung Internet Browser
# https://play.google.com/store/apps/details?id=com.sec.android.app.sbrowser
LOG "- Downloading Samsung Internet app"
DOWNLOAD_FILE "$(GET_GALAXY_STORE_DOWNLOAD_URL "com.sec.android.app.sbrowser")" \
    "$WORK_DIR/system/system/preload/SBrowser/SBrowser.apk"


# Latest non-spoofed Manager APK from the official KernelSU Next dev branch.
# https://github.com/KernelSU-Next/KernelSU-Next
KSUNEXT_REPO="KernelSU-Next/KernelSU-Next"
KSUNEXT_CACHE="$SRC_DIR/out/kernelsu-next"
KSUNEXT_APK="$KSUNEXT_CACHE/KernelSU_Next.apk"

if ! command -v gh >/dev/null 2>&1; then
    ABORT "gh is required to download the KernelSU Next Manager"
fi

LOG "- Resolving the latest KernelSU Next Manager build on dev"
KSUNEXT_META="$(gh run list \
    --repo "$KSUNEXT_REPO" \
    --branch dev \
    --workflow build-manager-ci.yml \
    --status success \
    --limit 20 \
    --json databaseId,event,headSha \
    --jq 'first(.[] | select(.event == "push") | "\(.databaseId) \(.headSha)")')" || ABORT "Failed to query KernelSU Next CI runs"
KSUNEXT_RUN="${KSUNEXT_META%% *}"
KSUNEXT_SHA="${KSUNEXT_META#* }"
if [ -z "$KSUNEXT_RUN" ] || [ -z "$KSUNEXT_SHA" ] || [ "$KSUNEXT_RUN" = "$KSUNEXT_SHA" ]; then
    ABORT "No successful KernelSU Next Manager build found on dev"
fi

if [ ! -f "$KSUNEXT_CACHE/run_id" ] || [ "$(cat "$KSUNEXT_CACHE/run_id")" != "$KSUNEXT_RUN" ] || [ ! -f "$KSUNEXT_APK" ]; then
    LOG "- Downloading KernelSU Next Manager from CI run $KSUNEXT_RUN (${KSUNEXT_SHA:0:7})"
    rm -rf "$KSUNEXT_CACHE"
    mkdir -p "$KSUNEXT_CACHE/artifact"
    gh run download "$KSUNEXT_RUN" \
        --repo "$KSUNEXT_REPO" \
        --name manager \
        --dir "$KSUNEXT_CACHE/artifact" || ABORT "Failed to download the KernelSU Next Manager artifact"
    KSUNEXT_FOUND="$(find "$KSUNEXT_CACHE/artifact" -type f -name '*.apk' ! -name '*spoof*' | head -n 1)"
    if [ -z "$KSUNEXT_FOUND" ]; then
        ABORT "KernelSU Next Manager artifact did not contain an APK"
    fi
    cp -a "$KSUNEXT_FOUND" "$KSUNEXT_APK"
    basename "$KSUNEXT_FOUND" > "$KSUNEXT_CACHE/name"
    echo "$KSUNEXT_RUN" > "$KSUNEXT_CACHE/run_id"
    rm -rf "$KSUNEXT_CACHE/artifact"
fi
echo "$KSUNEXT_SHA" > "$KSUNEXT_CACHE/commit"
LOG "- KernelSU Next Manager APK: $(cat "$KSUNEXT_CACHE/name")"
LOG "- KernelSU Next Manager commit: ${KSUNEXT_SHA:0:7}"
LOG "- KernelSU Next Manager CI run: $KSUNEXT_RUN"

mkdir -p "$WORK_DIR/system/system/preload/KernelSU_Next"
EVAL "cp -a \"$KSUNEXT_APK\" \"$WORK_DIR/system/system/preload/KernelSU_Next/KernelSU_Next.apk\""
ALLOWED_PRELOAD="$WORK_DIR/system/system/etc/sysconfig/allowed-system-preload-apps.xml"
if [ -f "$ALLOWED_PRELOAD" ] && ! grep -q "com.rifsxd.ksunext" "$ALLOWED_PRELOAD"; then
    EVAL "sed -i '/<\/config>/i \    <allowed-system-preload package=\"com.rifsxd.ksunext\"/>' \"$ALLOWED_PRELOAD\""
fi
unset ALLOWED_PRELOAD KSUNEXT_REPO KSUNEXT_CACHE KSUNEXT_APK KSUNEXT_META KSUNEXT_RUN KSUNEXT_SHA KSUNEXT_FOUND

while IFS= read -r i; do
    i="${i//$WORK_DIR\/system\//}"

    if [ -d "$WORK_DIR/system/$i" ]; then
        SET_METADATA "system" "$i" 0 0 755 "u:object_r:system_file:s0"
    else
        SET_METADATA "system" "$i" 0 0 644 "u:object_r:system_file:s0"
    fi

    if [[ "$i" == *".apk" ]] && \
            ! grep -q "$i" "$WORK_DIR/system/system/etc/vpl_apks_count_list.txt"; then
        LOG "- Adding \"$i\" to /system/system/etc/vpl_apks_count_list.txt"
        EVAL "echo \"$i\" >> \"$WORK_DIR/system/system/etc/vpl_apks_count_list.txt\""
    fi
done <<< "$(find "$WORK_DIR/system/system/preload")"
