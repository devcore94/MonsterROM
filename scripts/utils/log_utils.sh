# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# [
_GET_CALLER_INFO()
{
    if [[ "${FUNCNAME[2]}" != "main" ]]; then
        echo -n "("
        if [ "${BASH_SOURCE[3]}" ]; then
            echo -n "${BASH_SOURCE[3]//$SRC_DIR\//}:"
        fi
        if [ "${BASH_LINENO[2]}" ]; then
            echo -n "${BASH_LINENO[2]}:"
        fi
        echo -n "${FUNCNAME[2]}) "
    else
        echo -n "("
        if [ "${BASH_SOURCE[2]}" ]; then
            echo -n "${BASH_SOURCE[2]//$SRC_DIR\//}:"
        fi
        if [ "${BASH_LINENO[1]}" ]; then
            echo -n "${BASH_LINENO[1]}"
        fi
        echo -n ") "
    fi
}
# ]

# LOG <message>
# Prints a log message in the build output.
LOG()
{
    local INDENT="${INDENT_LEVEL:=0}"

    echo -e "$(printf "%*s%s" "$INDENT" "" "$1")"
}

# LOGE <message>
# Prints an error log message in the build output.
LOGE()
{
    local RED="\033[0;31m"
    local RESET="\033[0m"

    echo -e "${RED}$(_GET_CALLER_INFO)${1}${RESET}" >&2
}

# LOGW <message>
# Prints a warning log message in the build output.
LOGW()
{
    local YELLOW="\033[0;33m"
    local RESET="\033[0m"

    echo -e "${YELLOW}$(_GET_CALLER_INFO)${1}${RESET}" >&2
}

# LOG_STEP_IN <bold> <message>
# Increments the output indentation, additionally prints a log message if supplied.
LOG_STEP_IN()
{
    local BOLD
    local RESET="\033[0m"

    if [[ "$1" == "true" ]]; then
        BOLD="\033[1;37m"
        shift
    fi

    if [ "$1" ]; then
        LOG "${BOLD}${1}${RESET}"
    fi

    local INDENT="${INDENT_LEVEL:=0}"
    export INDENT_LEVEL="$((INDENT + 2))"
}

# LOG_STEP_OUT
# Reduces the output indentation.
LOG_STEP_OUT()
{
    local INDENT="${INDENT_LEVEL:=0}"
    if [ "$INDENT_LEVEL" -gt 0 ]; then
        export INDENT_LEVEL=$((INDENT - 2))
    fi
}

# _PRINT_PROGRESS <label> <percentage>
# Updates an in-place percentage progress line when stdout is a TTY.
_PRINT_PROGRESS()
{
    local LABEL="$1"
    local PCT="$2"
    local INDENT="${INDENT_LEVEL:=0}"

    if [ -t 1 ]; then
        printf "\r%*s%s (%d%%)\033[K" "$INDENT" "" "$LABEL" "$PCT"
    fi
}

# _FINISH_PROGRESS <label>
# Completes an in-place percentage progress line at 100%.
_FINISH_PROGRESS()
{
    local LABEL="$1"
    local INDENT="${INDENT_LEVEL:=0}"

    if [ -t 1 ]; then
        printf "\r%*s%s (100%%)\033[K\n" "$INDENT" "" "$LABEL"
    fi
}

# RUN_7Z_WITH_PROGRESS <label> <start_pct> <end_pct> <7z args...>
# Runs 7z and maps its percentage output onto the [start_pct, end_pct] range.
RUN_7Z_WITH_PROGRESS()
{
    local LABEL="$1"
    local START_PCT="$2"
    local END_PCT="$3"
    shift 3

    local ERR_LOG
    ERR_LOG="$(mktemp)"
    local LAST_PCT="-1"
    local RAW_PCT PCT

    if [ -t 1 ]; then
        _PRINT_PROGRESS "$LABEL" "$START_PCT"
        LAST_PCT="$START_PCT"
    elif [ "$START_PCT" -eq 0 ]; then
        LOG "$LABEL"
    fi

    stdbuf -o0 7z "$@" -bso0 -bsp1 2> "$ERR_LOG" | LC_ALL=C stdbuf -o0 tr '\r\b' '\n\n' | while IFS= read -r line; do
        if [[ "$line" =~ ([0-9]+)% ]]; then
            RAW_PCT="${BASH_REMATCH[1]}"
            PCT=$((START_PCT + (RAW_PCT * (END_PCT - START_PCT)) / 100))
            if [ "$PCT" -ne "$LAST_PCT" ]; then
                _PRINT_PROGRESS "$LABEL" "$PCT"
                LAST_PCT="$PCT"
            fi
        fi
    done

    local RC="${PIPESTATUS[0]}"
    if [ "$RC" -ne 0 ]; then
        [ -t 1 ] && echo ""
        LOGE "Command returned a non-zero exit code\n"
        echo -e '\033[0;33m'"$(cat "$ERR_LOG")"'\033[0m' >&2
        rm -f "$ERR_LOG"
        return "$RC"
    fi

    rm -f "$ERR_LOG"
    return 0
}

# RUN_IMG2SDAT_WITH_PROGRESS <label> <img2sdat args...>
# Runs img2sdat and updates percentage progress based on its stage output.
RUN_IMG2SDAT_WITH_PROGRESS()
{
    local LABEL="$1"
    shift

    local OUT_LOG
    OUT_LOG="$(mktemp)"
    local PCT=0
    local LAST_PCT=0

    if [ -t 1 ]; then
        _PRINT_PROGRESS "$LABEL" 0
    else
        LOG "$LABEL"
    fi

    PYTHONUNBUFFERED=1 img2sdat "$@" 2>&1 | stdbuf -oL tee "$OUT_LOG" | while IFS= read -r line; do
        case "$line" in
            *"Finding transfers..."*) PCT=5 ;;
            *"Generating digraph..."*) PCT=20 ;;
            *"Finding vertex sequence..."*) PCT=30 ;;
            *"Reversing backward edges..."*) PCT=40 ;;
            *"Improving vertex order..."*) PCT=50 ;;
            *"Reticulating splines..."*) PCT=60 ;;
            *"Revising stash size..."*) PCT=65 ;;
            *"Computing patches"*) PCT=70 ;;
            *"Selecting diff commands"*) PCT=85 ;;
            *"Converting "*" to new"*)
                if [ "$PCT" -lt 98 ]; then
                    PCT=$((PCT + 1))
                fi
                ;;
            *"Done!"*) PCT=100 ;;
        esac

        if [ "$PCT" -gt "$LAST_PCT" ]; then
            _PRINT_PROGRESS "$LABEL" "$PCT"
            LAST_PCT="$PCT"
        fi
    done

    local RC="${PIPESTATUS[0]}"
    if [ "$RC" -ne 0 ]; then
        [ -t 1 ] && echo ""
        LOGE "Command returned a non-zero exit code\n"
        echo -e '\033[0;33m'"$(cat "$OUT_LOG")"'\033[0m' >&2
        rm -f "$OUT_LOG"
        return "$RC"
    fi

    rm -f "$OUT_LOG"
    _FINISH_PROGRESS "$LABEL"
    return 0
}
