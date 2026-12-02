# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# [
# shellcheck disable=SC1007,SC2164
# https://android.googlesource.com/platform/build/+/refs/tags/android-15.0.0_r1/envsetup.sh#18
_GET_SRC_DIR()
{
    local TOPFILE="unica/configs/version.sh"
    if [ -n "$SRC_DIR" ] && [ -f "$SRC_DIR/$TOPFILE" ]; then
        # The following circumlocution ensures we remove symlinks from SRC_DIR.
        (cd "$SRC_DIR"; PWD= /bin/pwd)
    else
        if [ -f "$TOPFILE" ]; then
            # The following circumlocution (repeated below as well) ensures
            # that we record the true directory name and not one that is
            # faked up with symlink names.
            PWD= /bin/pwd
        else
            local HERE="$PWD"
            local T=
            while [ \( ! \( -f "$TOPFILE" \) \) ] && [ \( "$PWD" != "/" \) ]; do
                \cd ..
                T="$(PWD= /bin/pwd -P)"
            done
            \cd "$HERE"
            if [ -f "$T/$TOPFILE" ]; then
                echo "$T"
            fi
        fi
    fi
}

_PRINT_USAGE()
{
    echo "Usage: source buildenv.sh [--debug] [--ultra | --ultra-smoke] <target>" >&2
    echo "Available devices:" >&2
    printf '%s\n' "${TARGETS[@]}" >&2
}

# https://android.googlesource.com/platform/build/+/refs/tags/android-15.0.0_r1/envsetup.sh#806
croot()
{
    if [ -d "$SRC_DIR" ]; then
        if [ "$1" ]; then
            cd "$SRC_DIR/$1"
        else
            cd "$SRC_DIR"
        fi
    else
        echo "Couldn't locate the top of the tree. Try setting SRC_DIR."
        return 1
    fi
}

run_cmd()
{
    local CMD="$1"

    if [ -x "$SRC_DIR/scripts/$CMD.sh" ]; then
        shift
        mkdir -p "$(dirname "$WORK_DIR")"
        (set -o pipefail; "$SRC_DIR/scripts/$CMD.sh" "$@" |& tee \
            >(sed -r -e "s/\x1B\[([0-9]{1,3}(;[0-9]{1,2};?)?)?[mGK]//g" -e "/#/d" > "$(dirname "$WORK_DIR")/$CMD-$(date +%Y%m%d_%H%M%S).log"))
        return $?
    else
        local CMDS=()
        while IFS= read -r f; do
            CMDS+=("$f")
        done < <(find "$SRC_DIR/scripts" -maxdepth 1 ! -type d -printf '%f\n' | sort | sed "s/\.sh//")

        if [ "$CMD" ]; then
            if [[ "$CMD" == "--help" ]] || [[ "$CMD" == "-h" ]]; then
                echo "Available cmds:" >&2
                for c in "${CMDS[@]}"; do
                    echo -e '\n\033[1;37m'"$c:"'\033[0m'
                    "$SRC_DIR/scripts/$c.sh" --help
                done
                return 0
            else
                echo -e '\033[0;31m'"\"$CMD\" is not a valid cmd."'\033[0m' >&2
            fi
        fi

        echo "Available cmds:" >&2
        printf '%s\n' "${CMDS[@]}" >&2
        return 1
    fi
}

alias unica=run_cmd
# ]

SRC_DIR="$(_GET_SRC_DIR)"
if [ ! "$SRC_DIR" ]; then
    echo "Couldn't locate the top of the tree. Always source buildenv.sh from the root of the tree." >&2
    return 1
fi

unset -f _GET_SRC_DIR

export DEBUG=false
export MONSTERROM_ULTRA=false
export MONSTERROM_ULTRA_SMOKE=false
export SRC_DIR
export OUT_DIR="$SRC_DIR/out"
export ODIN_DIR="$OUT_DIR/odin"
export FW_DIR="$OUT_DIR/fw"
export TOOLS_DIR="$OUT_DIR/tools"
if [[ ":$PATH:" != *":$TOOLS_DIR/bin:"* ]]; then
    export PATH="$TOOLS_DIR/bin:$PATH"
fi

TARGETS=()
while IFS= read -r t; do
    TARGETS+=("$t")
done < <(find "$SRC_DIR/target" -mindepth 1 -maxdepth 1 -type d -printf "%f\n" | sort)

while [[ "$1" == "-"* ]]; do
    if [[ "$1" == "--debug" ]]; then
        export DEBUG=true
    elif [[ "$1" == "--ultra" ]]; then
        export MONSTERROM_ULTRA=true
    elif [[ "$1" == "--ultra-smoke" ]]; then
        export MONSTERROM_ULTRA=true
        export MONSTERROM_ULTRA_SMOKE=true
    elif [[ "$1" == "--help" ]] || [[ "$1" == "-h" ]]; then
        _PRINT_USAGE
        return 0
    else
        echo "Unknown option: $1" >&2
        _PRINT_USAGE
        return 1
    fi
    shift
done

if [ "$#" -ne 1 ]; then
    echo "No target specified. Please choose from the available devices below:"

    select SELECTED_TARGET in "${TARGETS[@]}"; do
        if [ -n "$SELECTED_TARGET" ]; then
            break
        else
            echo "Invalid selection. Please try again."
        fi
    done
else
    SELECTED_TARGET="$1"
fi

if [ ! -d "$SRC_DIR/target/$SELECTED_TARGET" ]; then
    echo "\"$SELECTED_TARGET\" is not a valid device." >&2
    _PRINT_USAGE
    return 1
fi

unset -f _PRINT_USAGE

if [[ "$MONSTERROM_ULTRA" == true ]]; then
    if [[ "$SELECTED_TARGET" != t2s ]]; then
        echo "--ultra is only available for the SM-G996B (t2s) test build." >&2
        return 1
    fi
    export OUT_DIR="$SRC_DIR/out/ultra"
    export ODIN_DIR="$OUT_DIR/odin"
    export FW_DIR="$OUT_DIR/fw"
    python3 "$SRC_DIR/prebuilts/samsung/m3qxxx/audit-donor.py" \
        --check-view "$FW_DIR/SM-S948B_EUX" || return 1
    ULTRA_INPUTS=(SM-G996B_AUT)
    if [[ "$MONSTERROM_ULTRA_SMOKE" != true ]]; then
        ULTRA_INPUTS+=(SM-G990E_THL)
    fi
    for ULTRA_TARGET_FW in "${ULTRA_INPUTS[@]}"; do
        ULTRA_INPUT="$SRC_DIR/out/fw/$ULTRA_TARGET_FW"
        if [[ "$ULTRA_TARGET_FW" == SM-G990E_THL &&
              "$(cat "${ULTRA_INPUT}_arm32/.native32-subset" 2>/dev/null)" == system-native32-v1 &&
              ( ! -s "$ULTRA_INPUT/.extracted" ||
                "$FW_DIR/$ULTRA_TARGET_FW" -ef "${ULTRA_INPUT}_arm32" ) ]]; then
            ULTRA_INPUT+="_arm32"
        fi
        if [[ ! -s "$ULTRA_INPUT/.extracted" ]]; then
            echo "Missing prepared local $ULTRA_TARGET_FW firmware at $ULTRA_INPUT" >&2
            return 1
        fi
        if [[ ! -e "$FW_DIR/$ULTRA_TARGET_FW" && ! -L "$FW_DIR/$ULTRA_TARGET_FW" ]]; then
            ln -sT -- "$ULTRA_INPUT" "$FW_DIR/$ULTRA_TARGET_FW" || return 1
        fi
        if [[ ! "$FW_DIR/$ULTRA_TARGET_FW" -ef "$ULTRA_INPUT" ]]; then
            echo "Unexpected Ultra build view for $ULTRA_TARGET_FW; refusing to overwrite." >&2
            return 1
        fi
    done
    unset ULTRA_TARGET_FW ULTRA_INPUT ULTRA_INPUTS
fi

export APKTOOL_DIR="$OUT_DIR/target/$SELECTED_TARGET/apktool"
export WORK_DIR="$OUT_DIR/target/$SELECTED_TARGET/work_dir"
export TMP_DIR="$OUT_DIR/target/$SELECTED_TARGET/tmp"

if [[ "$MONSTERROM_ULTRA_SMOKE" == true ]]; then
    export WORK_DIR="$OUT_DIR/smoke/$SELECTED_TARGET/work_dir"
    mkdir -p "$(dirname "$WORK_DIR")"
else
    mkdir -p "$OUT_DIR/target/$SELECTED_TARGET"
fi
# shellcheck disable=SC2046
[ -f "$OUT_DIR/config.sh" ] && unset $(sed "/Automatically/d" "$OUT_DIR/config.sh" | cut -d "=" -f 1)
"$SRC_DIR/scripts/internal/gen_config_file.sh" "$SELECTED_TARGET" || return 1
set -o allexport; source "$OUT_DIR/config.sh"; set +o allexport

unset TARGETS SELECTED_TARGET

echo "=============================="
sed "/Automatically/d" "$OUT_DIR/config.sh"
echo "=============================="

return 0
