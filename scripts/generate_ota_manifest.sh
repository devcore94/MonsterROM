#!/usr/bin/env bash
# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

shopt -s nullglob

# [
source "$SRC_DIR/scripts/utils/build_utils.sh" || exit 1

FEED_DIR="$SRC_DIR/unica/mods/choidujour"
MANIFEST_FILE="$FEED_DIR/manifest.json"
OTA_CERT="$SRC_DIR/security/unica_ota.x509.pem"

# GitHub release assets must be smaller than 2 GiB
SPLIT_SIZE=2000000000

BASE_URL=""
PARTS_DIR=""
ZIP_DIR=""

GET_INFO()
{
    grep "^$1=" <<< "$BUILD_INFO" | cut -d "=" -f 2 -s
}

# The updater rejects zips which aren't signed with the key in otacerts.zip
IS_SIGNED_WITH_OTA_KEY()
{
    local EXPECTED
    local ACTUAL

    EXPECTED="$(openssl x509 -in "$OTA_CERT" -outform DER 2> /dev/null | sha256sum)"
    ACTUAL="$(unzip -p "$1" "META-INF/com/android/otacert" 2> /dev/null | openssl x509 -outform DER 2> /dev/null | sha256sum)"

    [[ "$EXPECTED" == "$ACTUAL" ]]
}

GENERATE_OTA_INFO()
{
    local FILE="$1"
    local NAME
    local BUILD_INFO
    local ENTRY
    local FILES=()
    local URLS

    NAME="$(basename "$FILE")"
    BUILD_INFO="$(unzip -p "$FILE" "build_info.txt")" || return 1

    if [ "$PARTS_DIR" ] && [ "$(stat -c "%s" "$FILE")" -gt "$SPLIT_SIZE" ]; then
        LOG "- Splitting $NAME"
        rm -f "$PARTS_DIR/$NAME."[0-9][0-9][0-9]
        EVAL "split -b $SPLIT_SIZE -d -a 3 \"$FILE\" \"$PARTS_DIR/$NAME.\"" || return 1
        FILES=("$PARTS_DIR/$NAME."[0-9][0-9][0-9])
    else
        FILES=("$FILE")
    fi

    # The updater joins all the files listed in "urls" in order
    URLS="$(printf '%s\n' "${FILES[@]##*/}" | jq -R --arg u "${BASE_URL%/}/" '$u + @uri' | jq -s -c ".")" || return 1

    ENTRY="$(jq -n \
        --arg datetime "$(GET_INFO "timestamp")" \
        --arg device "$(GET_INFO "device")" \
        --arg filename "$NAME" \
        --arg id "$(sha256sum "$FILE" | cut -d " " -f 1 -s)" \
        --arg patch "$(GET_INFO "security_patch_version")" \
        --arg size "$(stat -c "%s" "$FILE")" \
        --argjson urls "$URLS" \
        --arg version "$(GET_INFO "version")" \
        --arg incremental "$(GET_INFO "incremental")" \
        '{datetime: ($datetime | tonumber), $device, $filename, $id, $patch, size: ($size | tonumber),
            $urls, $version, incremental: ($incremental | tonumber)}
            | if .device == "" or .version == "" then error("Incomplete build_info.txt") else . end')" || return 1

    # Replace the previous build for the same device, keep all the other ones
    MANIFEST="$(jq --argjson e "$ENTRY" \
        '.response |= (map(select(.device != $e.device or .incremental != $e.incremental)) + [$e] | sort_by(.device, .incremental))' \
        <<< "$MANIFEST")" || return 1

    if [ ! -f "$FEED_DIR/updates/$(GET_INFO "version").txt" ]; then
        LOGW "No changelog found, please add one in ${FEED_DIR//$SRC_DIR\//}/updates/$(GET_INFO "version").txt"
    fi
}

PRINT_USAGE()
{
    echo "Usage: generate_ota_manifest --url <url> [options] <path to zips>" >&2
    echo " -u, --url : URL of the folder the files will be uploaded to" >&2
    echo " -s, --split : Split zips bigger than 2 GB (eg. for GitHub releases) and save the parts in the given folder" >&2
}
# ]

while [ "$#" != 0 ]; do
    case "$1" in
        "-u" | "--url")
            shift
            BASE_URL="$1"
            ;;
        "-s" | "--split")
            shift
            PARTS_DIR="$1"
            if [ ! "$PARTS_DIR" ]; then
                PRINT_USAGE
                exit 1
            fi
            ;;
        "-"*)
            PRINT_USAGE
            exit 1
            ;;
        *)
            ZIP_DIR="$1"
            ;;
    esac
    shift
done

if [ ! "$ZIP_DIR" ] || [[ "$BASE_URL" != "https://"* ]]; then
    PRINT_USAGE
    exit 1
fi

if [ ! -d "$ZIP_DIR" ]; then
    LOGE "Folder not found: $ZIP_DIR"
    exit 1
fi

LOG_STEP_IN "- Generating OTA manifest"

if [ "$PARTS_DIR" ]; then
    mkdir -p "$PARTS_DIR" || exit 1
fi

MANIFEST='{"response": []}'
[ -f "$MANIFEST_FILE" ] && MANIFEST="$(cat "$MANIFEST_FILE")"

FOUND=false
SEEN=" "
# Newest first, so that older builds of the same device can be skipped
while IFS= read -r f; do
    NAME="$(basename "$f")"

    # Skip target-files zips
    unzip -l "$f" "META-INF/com/google/android/update-binary" &> /dev/null || continue
    unzip -l "$f" "build_info.txt" &> /dev/null || continue

    KEY="$(unzip -p "$f" "build_info.txt" | grep -E "^(device|incremental)=" | tr "\n" ",")"
    if [[ "$SEEN" == *" $KEY "* ]]; then
        LOGW "Skipping $NAME, a newer build is available"
        continue
    fi

    if ! IS_SIGNED_WITH_OTA_KEY "$f"; then
        LOGW "Skipping $NAME, not signed with the MonsterROM OTA key"
        continue
    fi

    LOG "- $NAME"
    GENERATE_OTA_INFO "$f" || exit 1
    SEEN+="$KEY "
    FOUND=true
done < <(
    for f in "$ZIP_DIR/"*.zip; do
        echo "$(unzip -p "$f" "build_info.txt" 2> /dev/null | grep "^timestamp=" | cut -d "=" -f 2)|$f"
    done | sort -t "|" -k 1,1nr | cut -d "|" -f 2-
)

if ! $FOUND; then
    LOGE "No update files found in $ZIP_DIR"
    exit 1
fi

echo "$MANIFEST" > "$MANIFEST_FILE" || exit 1

LOG_STEP_OUT
LOG "\nManifest saved in ${MANIFEST_FILE//$SRC_DIR\//}"

exit 0
