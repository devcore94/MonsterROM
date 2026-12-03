#!/usr/bin/env bash
# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# [
# Smoke staging only copies files and edits properties. Do not initialize
# the signing/tool-building stack in either entry point.
if [[ "${MONSTERROM_ULTRA:-false}" == true && "${MONSTERROM_ULTRA_SMOKE:-false}" == true ]]; then
    source "$SRC_DIR/scripts/utils/common_utils.sh" || exit 1
else
    source "$SRC_DIR/scripts/utils/build_utils.sh" || exit 1
fi

FORCE=false
BUILD_ROM=false
BUILD_TARGET_FILES=true
BUILD_FLASHABLE_ZIP=false
SMOKE_PATCHES=false

START_TIME="$(date +%s)"

SOURCE_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"

BUILD_APKS()
{
    local MAX_JOBS
    MAX_JOBS="$(nproc)"
    [ "$MAX_JOBS" -gt "8" ] && MAX_JOBS="8"

    if [ -d "$APKTOOL_DIR" ]; then
        LOG_STEP_IN true "Building APKs/JARs"

        # shellcheck disable=SC2016
        find "$APKTOOL_DIR" -type d \( -name "*.apk" -o -name "*.jar" \) -print0 | xargs -0 -I "{}" -P "$MAX_JOBS" \
            bash -c '
                FILE="${1/$APKTOOL_DIR\//}"
                PARTITION="$(cut -d "/" -f 1 -s <<< "$FILE")"
                [[ "$PARTITION" != "system" ]] && FILE="$(cut -d "/" -f 2- -s <<< "$FILE")"
                "$SRC_DIR/scripts/apktool.sh" b -j "$2" "$PARTITION" "$FILE"
            ' "bash" "{}" "$MAX_JOBS" || exit 1

        LOG_STEP_OUT
    fi
}

GET_WORK_DIR_HASH()
{
    if [ "${TARGET_PLATFORM//none/}" ] && [ -d "$SRC_DIR/platform/$TARGET_PLATFORM" ]; then
        find "$SRC_DIR/unica" "$SRC_DIR/platform/$TARGET_PLATFORM" "$SRC_DIR/target/$TARGET_CODENAME" -type f -print0 | \
            sort -z | xargs -0 sha1sum | sha1sum | cut -d " " -f 1
    else
        find "$SRC_DIR/unica" "$SRC_DIR/target/$TARGET_CODENAME" -type f -print0 | \
            sort -z | xargs -0 sha1sum | sha1sum | cut -d " " -f 1
    fi
}

PREPARE_SCRIPT()
{
    while [[ "$#" != 0 ]]; do
        if [[ "$1" == "--force" ]] || [[ "$1" == "-f" ]]; then
            FORCE=true
        elif [[ "$1" == "--no-target-files" ]] || [[ "$1" == "-x" ]]; then
            BUILD_TARGET_FILES=false
            BUILD_FLASHABLE_ZIP=false
        elif [[ "$1" == "--smoke-patches" ]]; then
            SMOKE_PATCHES=true
        elif [[ "$1" == "--build-rom-zip" ]] || [[ "$1" == "-z" ]]; then
            BUILD_TARGET_FILES=true
            BUILD_FLASHABLE_ZIP=true
        else
            if [[ "$1" == "-"* ]]; then
                LOGE "Unknown option: $1"
            fi
            PRINT_USAGE
            exit 1
        fi

        shift
    done
}

# shellcheck disable=SC2317,SC2329
PRINT_BUILD_OUTCOME()
{
    local EXIT_CODE="$?"
    local END_TIME
    local ESTIMATED

    END_TIME="$(date +%s)"
    ESTIMATED="$((END_TIME - START_TIME))"

    if [[ "$EXIT_CODE" != "0" ]]; then
        echo -n -e '\n\033[1;31m'"Build failed "
    else
        echo -n -e '\n\033[1;32m'"Build completed "
    fi
    echo -e "in $((ESTIMATED / 3600))hrs $(((ESTIMATED / 60) % 60))min $((ESTIMATED % 60))sec."'\033[0m\n'
}

PRINT_USAGE()
{
    echo "Usage: make_rom [options]" >&2
    echo " -f, --force : Force ROM build" >&2
    echo " -x, --no-target-files : Do not build target-files zip" >&2
    echo " --smoke-patches : Apply only SELinux and document-scan in the Ultra smoke tree" >&2
    echo " -z, --build-rom-zip : Build flashable zip" >&2
}
# ]

PREPARE_SCRIPT "$@"

if $SMOKE_PATCHES && [[ "${MONSTERROM_ULTRA:-false}" != true ||
                       "${MONSTERROM_ULTRA_SMOKE:-false}" != true ]]; then
    LOGE "--smoke-patches requires source buildenv.sh --ultra-smoke t2s"
    exit 1
fi

if [[ "${MONSTERROM_ULTRA:-false}" == true ]]; then
    if [[ "$TARGET_CODENAME" != t2s || "$SOURCE_FIRMWARE_PATH" != SM-S948B_EUX ||
          "$TARGET_FIRMWARE_PATH" != SM-G996B_AUT || "$OUT_DIR" != "$SRC_DIR/out/ultra" ]]; then
        LOGE "Invalid Ultra test profile. Run source buildenv.sh --ultra t2s."
        exit 1
    fi
    if $BUILD_TARGET_FILES || $BUILD_FLASHABLE_ZIP; then
        LOGE "Ultra is a work-tree test only. Use make_rom -x; packaging is not enabled."
        exit 1
    fi
    python3 "$SRC_DIR/prebuilts/samsung/m3qxxx/audit-donor.py" \
        --check-view "$FW_DIR/SM-S948B_EUX" || exit 1
    INPUTS=(SM-G996B_AUT)
    if [[ "${MONSTERROM_ULTRA_SMOKE:-false}" != true ]]; then
        INPUTS+=(SM-G990E_THL)
    fi
    for INPUT in "${INPUTS[@]}"; do
        LOCAL_INPUT="$SRC_DIR/out/fw/$INPUT"
        if [[ "$INPUT" == SM-G990E_THL &&
              "$FW_DIR/$INPUT" -ef "${LOCAL_INPUT}_arm32" &&
              "$(cat "${LOCAL_INPUT}_arm32/.native32-subset" 2>/dev/null)" == system-native32-v1 ]]; then
            LOCAL_INPUT+="_arm32"
        fi
        if [[ ! "$FW_DIR/$INPUT" -ef "$LOCAL_INPUT" || ! -s "$FW_DIR/$INPUT/.extracted" ]]; then
            LOGE "Ultra test requires the prepared local $INPUT firmware; no automatic download."
            exit 1
        fi
    done
    if [[ "${MONSTERROM_ULTRA_SMOKE:-false}" == true ]]; then
        if [[ "$WORK_DIR" != "$OUT_DIR/smoke/t2s/work_dir" || -L "$WORK_DIR" ||
              "$(realpath -m -- "$WORK_DIR")" != "$WORK_DIR" ]]; then
            LOGE "Invalid or redirected Ultra smoke work tree."
            exit 1
        fi
        if ! rsync --help | grep -q -- --mkpath; then
            LOGE "Ultra smoke test requires rsync with --mkpath support."
            exit 1
        fi
        "$SRC_DIR/scripts/internal/create_work_dir.sh" || exit 1
        if $SMOKE_PATCHES; then
            bash "$SRC_DIR/scripts/internal/apply_ultra_smoke_patches.sh" || exit 1
            LOG "ULTRA_SMOKE_PATCHES_OK: $WORK_DIR (not flashable)"
            exit 0
        fi
        LOG "Ultra smoke work tree ready: $WORK_DIR (no ROM patches or flashable ZIP)"
        exit 0
    fi
    FORCE=true
fi

if $FORCE; then
    BUILD_ROM=true
else
    if [ -f "$WORK_DIR/.completed" ]; then
        if [[ "$(cat "$WORK_DIR/.completed")" == "$(GET_WORK_DIR_HASH)" ]]; then
            LOGW "No changes have been detected in the build environment"
            BUILD_ROM=false
        else
            LOGW "Changes detected in the build environment"
            BUILD_ROM=true
        fi
    else
        BUILD_ROM=true
    fi
fi

trap 'PRINT_BUILD_OUTCOME' EXIT
trap 'echo' INT

if $BUILD_ROM; then
    [ -d "$APKTOOL_DIR" ] && rm -rf "$APKTOOL_DIR"
    [ -f "$WORK_DIR/.completed" ] && rm -f "$WORK_DIR/.completed"

    if [ ! -f "$FW_DIR/$SOURCE_FIRMWARE_PATH/.extracted" ] || [ ! -f "$FW_DIR/$TARGET_FIRMWARE_PATH/.extracted" ]; then
        if [ ! -f "$ODIN_DIR/$SOURCE_FIRMWARE_PATH/.downloaded" ] || [ ! -f "$ODIN_DIR/$TARGET_FIRMWARE_PATH/.downloaded" ]; then
            LOG_STEP_IN true "Downloading required firmwares"
            "$SRC_DIR/scripts/download_fw.sh" || exit 1
            LOG_STEP_OUT
        fi
        LOG_STEP_IN true "Extracting required firmwares"
        "$SRC_DIR/scripts/extract_fw.sh" || exit 1
        LOG_STEP_OUT
    fi

    LOG_STEP_IN true "Creating work dir"
    "$SRC_DIR/scripts/internal/create_work_dir.sh" || exit 1
    LOG_STEP_OUT

    if [ -d "$SRC_DIR/platform/$TARGET_PLATFORM/patches" ]; then
        LOG_STEP_IN true "Applying platform patches"
        "$SRC_DIR/scripts/internal/apply_modules.sh" "$SRC_DIR/platform/$TARGET_PLATFORM/patches" || exit 1
        LOG_STEP_OUT
    fi
    if [ -d "$SRC_DIR/target/$TARGET_CODENAME/patches" ]; then
        LOG_STEP_IN true "Applying device patches"
        "$SRC_DIR/scripts/internal/apply_modules.sh" "$SRC_DIR/target/$TARGET_CODENAME/patches" || exit 1
        LOG_STEP_OUT
    fi
    if [ -d "$SRC_DIR/unica/patches" ]; then
        LOG_STEP_IN true "Applying ROM patches"
        "$SRC_DIR/scripts/internal/apply_modules.sh" "$SRC_DIR/unica/patches" || exit 1
        LOG_STEP_OUT
    fi

    if [ -d "$SRC_DIR/unica/mods" ]; then
        LOG_STEP_IN true "Applying ROM mods"
        "$SRC_DIR/scripts/internal/apply_modules.sh" "$SRC_DIR/unica/mods" || exit 1
        LOG_STEP_OUT
    fi

    BUILD_APKS

    echo -n "$(GET_WORK_DIR_HASH)" > "$WORK_DIR/.completed"
fi

if $BUILD_TARGET_FILES || $BUILD_FLASHABLE_ZIP; then
    ZIP_FILE_NAME="${TARGET_CODENAME}_"
    if [ "$(GET_PROP "system" "ro.unica.version")" ]; then
        ZIP_FILE_NAME+="$(GET_PROP "system" "ro.unica.version")"
    else
        ZIP_FILE_NAME+="$ROM_VERSION"
    fi
    ZIP_FILE_NAME+="-target_files.zip"

    if [ ! -f "$OUT_DIR/$ZIP_FILE_NAME" ]; then
        LOG_STEP_IN true "Creating target-files zip"
        "$SRC_DIR/scripts/internal/create_target_files_zip.sh" "$OUT_DIR/$ZIP_FILE_NAME" || exit 1
        LOG_STEP_OUT
    else
        LOGW "File already exists: ${OUT_DIR//$SRC_DIR\//}/$ZIP_FILE_NAME"
    fi

    if $BUILD_FLASHABLE_ZIP; then
        LOG_STEP_IN true "Creating flashable zip"
        "$SRC_DIR/scripts/build_flashable_zip.sh" "$OUT_DIR/$ZIP_FILE_NAME" || exit 1
        LOG_STEP_OUT
    fi
fi

exit 0
