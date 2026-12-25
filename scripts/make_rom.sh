#!/usr/bin/env bash
# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# [
source "$SRC_DIR/scripts/utils/build_utils.sh" || exit 1

if [ -f "$SRC_DIR/unica/configs/version.sh" ]; then
    # Always refresh ROM_VERSION so stale shell environments do not leak an old version.
    # shellcheck source=/dev/null
    source "$SRC_DIR/unica/configs/version.sh" || exit 1
    export ROM_VERSION
fi

FORCE=false
BUILD_ROM=false
BUILD_TARGET_FILES=true
BUILD_FLASHABLE_ZIP=false

START_TIME="$(date +%s)"

SOURCE_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"

BUILD_APKS()
{
    local MAX_JOBS TOTAL_TARGETS PROGRESS_DIR
    MAX_JOBS="$(nproc)"
    [ "$MAX_JOBS" -gt "8" ] && MAX_JOBS="8"

    if [ -d "$APKTOOL_DIR" ]; then
        TOTAL_TARGETS="$(find "$APKTOOL_DIR" -type d \( -name "*.apk" -o -name "*.jar" \) | wc -l)"
        LOG_STEP_IN true "Building APKs/JARs"

        if [ "$TOTAL_TARGETS" -gt 0 ]; then
            PROGRESS_DIR="$(mktemp -d)"
            echo "0" > "$PROGRESS_DIR/count"
            touch "$PROGRESS_DIR/lock"

            # shellcheck disable=SC2016
            find "$APKTOOL_DIR" -type d \( -name "*.apk" -o -name "*.jar" \) -print0 | xargs -0 -I "{}" -P "$MAX_JOBS" \
                bash -c '
                    FILE="${1/$APKTOOL_DIR\//}"
                    PARTITION="$(cut -d "/" -f 1 -s <<< "$FILE")"
                    [[ "$PARTITION" != "system" ]] && FILE="$(cut -d "/" -f 2- -s <<< "$FILE")"
                    "$SRC_DIR/scripts/apktool.sh" b -j "$2" "$PARTITION" "$FILE" || exit 1
                    {
                        flock 9
                        DONE="$(cat "$3/count")"
                        DONE=$((DONE + 1))
                        echo "$DONE" > "$3/count"
                        PCT=$(((DONE * 100) / $4))
                        echo "  [$PCT%] ($DONE/$4) $FILE"
                    } 9>"$3/lock"
                ' "bash" "{}" "$MAX_JOBS" "$PROGRESS_DIR" "$TOTAL_TARGETS" || {
                    rm -rf "$PROGRESS_DIR"
                    exit 1
                }

            rm -rf "$PROGRESS_DIR"
        fi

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
    echo " -z, --build-rom-zip : Build flashable zip" >&2
}
# ]

PREPARE_SCRIPT "$@"

if [ -z "${ROM_DEVELOPER:-}" ]; then
    DEFAULT_DEV="$(GET_PROP "system" "ro.unica.developer" 2>/dev/null || true)"
    [ -z "$DEFAULT_DEV" ] && DEFAULT_DEV="$(git -C "$SRC_DIR" config user.name 2>/dev/null || true)"
    [ -z "$DEFAULT_DEV" ] && DEFAULT_DEV="Unknown"
    if [ -t 0 ]; then
        read -r -p "Enter developer name [$DEFAULT_DEV]: " INPUT_DEV
        ROM_DEVELOPER="${INPUT_DEV:-$DEFAULT_DEV}"
    else
        ROM_DEVELOPER="$DEFAULT_DEV"
    fi
fi
export ROM_DEVELOPER="${ROM_DEVELOPER:-Unknown}"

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
        FW_FLAGS=()
        [ -f "$FW_DIR/$SOURCE_FIRMWARE_PATH/.extracted" ] && FW_FLAGS+=("--ignore-source")
        [ -f "$FW_DIR/$TARGET_FIRMWARE_PATH/.extracted" ] && FW_FLAGS+=("--ignore-target")
        if { [ ! -f "$FW_DIR/$SOURCE_FIRMWARE_PATH/.extracted" ] && [ ! -f "$ODIN_DIR/$SOURCE_FIRMWARE_PATH/.downloaded" ]; } || \
                { [ ! -f "$FW_DIR/$TARGET_FIRMWARE_PATH/.extracted" ] && [ ! -f "$ODIN_DIR/$TARGET_FIRMWARE_PATH/.downloaded" ]; }; then
            LOG_STEP_IN true "Downloading required firmwares"
            "$SRC_DIR/scripts/download_fw.sh" --skip-extracted "${FW_FLAGS[@]}" || exit 1
            LOG_STEP_OUT
        fi
        LOG_STEP_IN true "Extracting required firmwares"
        "$SRC_DIR/scripts/extract_fw.sh" "${FW_FLAGS[@]}" || exit 1
        LOG_STEP_OUT
        unset FW_FLAGS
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

if [ -f "$WORK_DIR/system/system/build.prop" ] && [[ "$(GET_PROP "system" "ro.unica.developer")" != "$ROM_DEVELOPER" ]]; then
    SET_PROP "system" "ro.unica.developer" "$ROM_DEVELOPER"
    if ! grep -q "^ro\.unica\.developer " "$WORK_DIR/system/system/etc/selinux/plat_property_contexts" 2>/dev/null; then
        echo "ro.unica.developer u:object_r:build_prop:s0 exact string" >> "$WORK_DIR/system/system/etc/selinux/plat_property_contexts"
    fi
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
