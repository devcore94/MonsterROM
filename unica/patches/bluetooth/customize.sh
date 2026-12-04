# shellcheck shell=bash
BLUETOOTH_RUNTIME()
{
    TOOLS_DIR="${BLUETOOTH_TOOLS:-$TOOLS_DIR}" perl "$MODPATH/runtime.pl" "$@"
}
# Keep helper functions, environment overrides and traps out of the module runner.
(
set -o pipefail

BLUETOOTH_FAIL()
{
    ABORT "$1"
    return 1
}

# Invoked only by the private subshell's EXIT trap, including all failure paths.
# shellcheck disable=SC2329
BLUETOOTH_CLEANUP()
{
    [ ! "$BLUETOOTH_CANDIDATE" ] || rm -f -- "$BLUETOOTH_CANDIDATE"
    [ ! "$BLUETOOTH_STAGE" ] || rm -rf -- "$BLUETOOTH_STAGE"
}

BLUETOOTH_SIGNATURE()
{
    java -cp "$BLUETOOTH_TOOLS/bin/signapk.jar" "$MODPATH/BluetoothSignature.java" \
        "$1" "$BLUETOOTH_CERT" "$SOURCE_PLATFORM_SDK_VERSION" || return 1
}

BLUETOOTH_PATCH()
{
    local MEMBER="$1" PATCH="$2" FILE CACHE
    case "$MEMBER" in
        javalib/*) FILE="system/framework/$(basename "$MEMBER")" ;;
        app/*) FILE="system/$MEMBER" ;;
        *) BLUETOOTH_FAIL "Unsupported Bluetooth APEX member: $MEMBER"; return 1 ;;
    esac
    CACHE="$APKTOOL_DIR/system/${FILE//system\//}"
    if [ ! "${BLUETOOTH_MEMBERS[$MEMBER]:-}" ]; then
        mkdir -p "$(dirname "$WORK_DIR/system/$FILE")" || return 1
        cp --reflink=auto "$BLUETOOTH_PAYLOAD/$MEMBER" "$WORK_DIR/system/$FILE" || return 1
        DECODE_APK system "$FILE" || return 1
        BLUETOOTH_MEMBERS["$MEMBER"]="$FILE"
    fi
    [ -d "$CACHE" ] || return 1
    APPLY_PATCH system "$FILE" "$PATCH" || return 1
}

BLUETOOTH_MAIN()
{
    perl -MXML::Parser -MJSON::PP -MDigest::SHA -e 1 || {
        BLUETOOTH_FAIL "Bluetooth helper requires Perl XML::Parser, JSON::PP and Digest::SHA"
        return 1
    }
    local SOURCE_FIRMWARE_PATH TARGET_FIRMWARE_PATH SOURCE_APEX SOURCE_HASH WORK_HASH CERT_PREFIX=aosp
    local REAL_WORK_DIR="$WORK_DIR" REAL_APKTOOL_DIR="$APKTOOL_DIR"
    # UN1CA's caller-provided scratch root is distinct from POSIX TMPDIR below.
    local TMP_DIR="${TMP_DIR:?The build runner must provide TMP_DIR}"
    local MEMBER FILE SALT APP APKS
    local -A BLUETOOTH_MEMBERS=()
    local A2DP_SINK_RETAINED=false A2DP_CHECK

    # Configuration strings must not be executed as arbitrary shell commands.
    for FILE in SOURCE_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE TARGET_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE \
            SOURCE_BLUETOOTH_SUPPORT_A2DP_SBM TARGET_BLUETOOTH_SUPPORT_A2DP_SBM \
            SOURCE_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF TARGET_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF \
            SOURCE_BLUETOOTH_SUPPORT_XLNA_CONTROL TARGET_BLUETOOTH_SUPPORT_XLNA_CONTROL ROM_IS_OFFICIAL; do
        if [[ "${!FILE}" != true && "${!FILE}" != false ]]; then
            BLUETOOTH_FAIL "Invalid Bluetooth boolean $FILE: ${!FILE}"
            return 1
        fi
        export "${FILE?}"
    done
    if ! [[ "$SOURCE_PLATFORM_SDK_VERSION" =~ ^[0-9]+$ ]]; then
        BLUETOOTH_FAIL "Invalid Bluetooth source SDK"
        return 1
    fi
    export SOURCE_PLATFORM_SDK_VERSION
    SOURCE_FIRMWARE_PATH="${SOURCE_FIRMWARE%%/*}_${SOURCE_FIRMWARE#*/}"
    SOURCE_FIRMWARE_PATH="${SOURCE_FIRMWARE_PATH%%/*}"
    TARGET_FIRMWARE_PATH="${TARGET_FIRMWARE%%/*}_${TARGET_FIRMWARE#*/}"
    TARGET_FIRMWARE_PATH="${TARGET_FIRMWARE_PATH%%/*}"
    SOURCE_APEX="$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/apex/com.android.bt.apex"
    BLUETOOTH_DEST="$REAL_WORK_DIR/system/system/apex/com.android.bt.apex"
    BLUETOOTH_TOOLS="$TOOLS_DIR"
    $ROM_IS_OFFICIAL && CERT_PREFIX=unica
    BLUETOOTH_CERT="$SRC_DIR/security/${CERT_PREFIX}_platform.x509.pem"
    SOURCE_HASH="$(sha256sum "$SOURCE_APEX")" || return 1
    SOURCE_HASH="${SOURCE_HASH%% *}"
    WORK_HASH="$(sha256sum "$BLUETOOTH_DEST")" || return 1
    WORK_HASH="${WORK_HASH%% *}"
    if [[ "$SOURCE_HASH" != "$WORK_HASH" ]]; then
        if BLUETOOTH_RUNTIME state check "$REAL_APKTOOL_DIR/.bluetooth" "$BLUETOOTH_DEST" \
                "$SOURCE_APEX" "$MODPATH" "$BLUETOOTH_CERT"; then
            LOG "- Bluetooth APEX already built and verified for these exact inputs"
            return 0
        fi
        BLUETOOTH_FAIL "Modified Bluetooth APEX has no matching verified receipt; restore the source APEX before rebuilding"
        return 1
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ] &&
            ! $SOURCE_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE &&
            $TARGET_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE; then
        if [[ "$SOURCE_HASH" != "013a0fc4d2e958f864c5d2b6ac725871121e4c7045fc8628ffc4e171f8424cd1" ]]; then
            BLUETOOTH_FAIL "Unreviewed One UI 9.5 A2DP sink source APEX"
            return 1
        fi
        A2DP_SINK_RETAINED=true
    fi

    # These legacy patches do not describe the Android 17 ABI. Keep the guards;
    # the current t2s path needs only the reviewed SBM-enable/XLNA-disable pair.
    if [ "$SOURCE_PLATFORM_SDK_VERSION" -gt 37 ]; then
        BLUETOOTH_FAIL "Bluetooth APEX port is not reviewed above One UI 9"
        return 1
    elif [ "$SOURCE_PLATFORM_SDK_VERSION" -eq 37 ]; then
        if { [[ "$SOURCE_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE" != "$TARGET_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE" ]] && ! $A2DP_SINK_RETAINED; } || \
                [[ "$SOURCE_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF" != "$TARGET_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF" ]] || \
                { ! $SOURCE_BLUETOOTH_SUPPORT_XLNA_CONTROL && $TARGET_BLUETOOTH_SUPPORT_XLNA_CONTROL; }; then
            BLUETOOTH_FAIL "One UI 9 Bluetooth A2DP sink/HEAD SAR/XLNA enable transitions require reviewed One UI 9 patches"
            return 1
        fi
    fi
    if { ! $SOURCE_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE && $TARGET_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE && ! $A2DP_SINK_RETAINED; } || \
            { $SOURCE_BLUETOOTH_SUPPORT_A2DP_SBM && ! $TARGET_BLUETOOTH_SUPPORT_A2DP_SBM; } || \
            { $SOURCE_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF && ! $TARGET_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF; }; then
        BLUETOOTH_FAIL "Missing Bluetooth capability transition patches"
        return 1
    fi

    command -v debugfs > /dev/null || { BLUETOOTH_FAIL "Rootless Bluetooth APEX extraction requires debugfs (e2fsprogs)"; return 1; }
    mkdir -p "$TMP_DIR" || return 1
    BLUETOOTH_STAGE="$(mktemp -d "$TMP_DIR/bluetooth.XXXXXXXX")" || return 1
    trap 'BLUETOOTH_CLEANUP' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    export WORK_DIR="$BLUETOOTH_STAGE/work" APKTOOL_DIR="$BLUETOOTH_STAGE/apktool"
    export TOOLS_DIR="$BLUETOOTH_STAGE/tools" TMPDIR="$BLUETOOTH_STAGE"
    mkdir -p "$WORK_DIR/system/system/framework" "$TOOLS_DIR/apktool/framework" || return 1
    # Use the donor resource cohort and a private framework cache, not any of the
    # user's standalone Bluetooth/framework files or partially patched decodes.
    cp --reflink=auto "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/framework/framework-res.apk" \
        "$WORK_DIR/system/system/framework/framework-res.apk" || return 1
    cp "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/build.prop" "$WORK_DIR/system/system/build.prop" || return 1

    LOG "- Decoding Bluetooth APEX (private rootless staging)"
    apktool d -j 1 -s -r -p "$TOOLS_DIR/apktool/framework" -o "$BLUETOOTH_STAGE/apex" "$SOURCE_APEX" || return 1
    BLUETOOTH_PAYLOAD="$BLUETOOTH_STAGE/apex/unknown/apex_payload"
    local IMAGE="$BLUETOOTH_STAGE/apex/unknown/apex_payload.img"
    local FS_CONFIG="$BLUETOOTH_STAGE/fs_config" CONTEXTS="$BLUETOOTH_STAGE/file_contexts"
    BLUETOOTH_RUNTIME payload extract "$IMAGE" "$BLUETOOTH_PAYLOAD" "$FS_CONFIG" "$CONTEXTS" || return 1
    rm -f "$IMAGE" || return 1
    APKS="$(find "$BLUETOOTH_PAYLOAD/app" -mindepth 2 -maxdepth 2 -type f -name Bluetooth.apk)" || return 1
    mapfile -t APKS <<< "$APKS"
    if [ "${#APKS[@]}" -ne 1 ] || [ ! -f "${APKS[0]}" ]; then
        BLUETOOTH_FAIL "Expected exactly one Bluetooth APK in the source APEX"
        return 1
    fi
    APP="app/$(basename "$(dirname "${APKS[0]}")")/Bluetooth.apk"
    if $A2DP_SINK_RETAINED; then
        A2DP_CHECK="$BLUETOOTH_STAGE/a2dp-sink-check"
        apktool d -j 1 -r -p "$TOOLS_DIR/apktool/framework" -o "$A2DP_CHECK" "${APKS[0]}" || return 1
        if [ ! -s "$A2DP_CHECK/smali/com/android/bluetooth/a2dpsink/A2dpSinkService.smali" ] ||
                [ ! -s "$A2DP_CHECK/smali/com/samsung/bt/a2dp/InstantProfile.smali" ]; then
            BLUETOOTH_FAIL "The pinned One UI 9.5 Bluetooth APEX lacks the target A2DP sink implementation"
            return 1
        fi
        rm -rf -- "$A2DP_CHECK" || return 1
        LOG "- Preserving the pinned One UI 9.5 A2dpSinkService and InstantProfile implementation"
    fi
    if $SOURCE_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE && ! $TARGET_BLUETOOTH_SUPPORT_A2DPSINK_PROFILE; then
        BLUETOOTH_PATCH "$APP" "$MODPATH/a2dp_sink/Bluetooth.apk/0001-Disable-SUPPORT_A2DPSINK_PROFILE-support.patch" || return 1
        BLUETOOTH_PATCH javalib/framework-bluetooth.jar "$MODPATH/a2dp_sink/framework-bluetooth.jar/0001-Disable-SUPPORT_A2DPSINK_PROFILE-support.patch" || return 1
    fi
    if ! $SOURCE_BLUETOOTH_SUPPORT_A2DP_SBM && $TARGET_BLUETOOTH_SUPPORT_A2DP_SBM; then
        BLUETOOTH_PATCH "$APP" "$MODPATH/sbm/Bluetooth.apk/0001-Enable-SUPPORT_A2DP_SBM-support.patch" || return 1
    fi
    if ! $SOURCE_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF && $TARGET_BLUETOOTH_SUPPORT_HEAD_SAR_BACKOFF; then
        BLUETOOTH_PATCH "$APP" "$MODPATH/head_sar/Bluetooth.apk/0001-Enable-SUPPORT_HEAD_SAR_BACKOFF-support.patch" || return 1
    fi
    if [[ "$SOURCE_BLUETOOTH_SUPPORT_XLNA_CONTROL" != "$TARGET_BLUETOOTH_SUPPORT_XLNA_CONTROL" ]]; then
        local ACTION=Disable
        $TARGET_BLUETOOTH_SUPPORT_XLNA_CONTROL && ACTION=Enable
        BLUETOOTH_PATCH "$APP" "$MODPATH/xlna/Bluetooth.apk/0001-$ACTION-SUPPORT_XLNA_CONTROL-support.patch" || return 1
    fi
    if [ "$SOURCE_PLATFORM_SDK_VERSION" -lt 37 ]; then
        HEX_PATCH "$BLUETOOTH_PAYLOAD/lib64/libbluetooth_jni.so" 28f7773948050037 28f777392a000014 || return 1
    else
        LOG "- Selecting the genuine target VaultKeeper backend (One UI 9 JNI unchanged)"
        BLUETOOTH_RUNTIME vaultkeeper "$FW_DIR/$SOURCE_FIRMWARE_PATH" "$FW_DIR/$TARGET_FIRMWARE_PATH" \
            "$BLUETOOTH_PAYLOAD" "$FS_CONFIG" "$CONTEXTS" "$BLUETOOTH_STAGE/vaultkeeper-contract.json" || return 1
    fi
    for MEMBER in "${!BLUETOOTH_MEMBERS[@]}"; do
        FILE="${BLUETOOTH_MEMBERS[$MEMBER]}"
        "$SRC_DIR/scripts/apktool.sh" b system "$FILE" || return 1
        if [[ "$MEMBER" == *.apk ]]; then
            BLUETOOTH_SIGNATURE "$WORK_DIR/system/$FILE" || return 1
        fi
        cp "$WORK_DIR/system/$FILE" "$BLUETOOTH_PAYLOAD/$MEMBER" || return 1
    done

    LOG "- Rebuilding and verifying Bluetooth APEX payload"
    "$SRC_DIR/scripts/build_fs_image.sh" ext4 --no-avb -o "$IMAGE" -p system \
        "$BLUETOOTH_PAYLOAD" "$CONTEXTS" "$FS_CONFIG" || return 1
    SALT="$(sha256sum "$BLUETOOTH_STAGE/apex/unknown/apex_manifest.pb")" || return 1
    SALT="${SALT%% *}"
    avbtool add_hashtree_footer --do_not_generate_fec --algorithm SHA256_RSA4096 --hash_algorithm sha256 \
        --key "$SRC_DIR/security/avb/testkey_rsa4096.pem" --prop apex.key:com.android.bt --salt "$SALT" --image "$IMAGE" || return 1
    avbtool extract_public_key --key "$SRC_DIR/security/avb/testkey_rsa4096.pem" \
        --output "$BLUETOOTH_STAGE/apex/unknown/apex_pubkey" || return 1
    avbtool verify_image --image "$IMAGE" --key "$SRC_DIR/security/avb/testkey_rsa4096.pem" || return 1
    BLUETOOTH_RUNTIME payload verify "$IMAGE" "$BLUETOOTH_PAYLOAD" "$FS_CONFIG" "$CONTEXTS" || return 1
    # The extracted tree is not an outer ZIP member.
    rm -rf -- "$BLUETOOTH_PAYLOAD" || return 1
    mkdir -p "$BLUETOOTH_STAGE/apex/build/apk" || return 1
    cp -a "$BLUETOOTH_STAGE/apex/original/META-INF" "$BLUETOOTH_STAGE/apex/build/apk/META-INF" || return 1
    apktool b -j 1 -p "$TOOLS_DIR/apktool/framework" "$BLUETOOTH_STAGE/apex" || return 1
    local UNSIGNED="$BLUETOOTH_STAGE/apex/dist/com.android.bt.apex"
    local SIGNED="$BLUETOOTH_STAGE/com.android.bt.apex"
    signapk -a 4096 --align-file-size "$BLUETOOTH_CERT" "$SRC_DIR/security/${CERT_PREFIX}_platform.pk8" "$UNSIGNED" "$SIGNED" || return 1
    BLUETOOTH_SIGNATURE "$SIGNED" || return 1
    zipalign -c 4096 "$SIGNED" || return 1
    # Refuse a lost update, then publish only fully signed/verified bytes using
    # a same-filesystem rename. A failed decode/patch/build/sign leaves work intact.
    local CURRENT_HASH
    CURRENT_HASH="$(sha256sum "$BLUETOOTH_DEST")" || return 1
    if [[ "${CURRENT_HASH%% *}" != "$WORK_HASH" ]]; then
        BLUETOOTH_FAIL "Bluetooth APEX changed concurrently; refusing to overwrite it"
        return 1
    fi
    BLUETOOTH_CANDIDATE="$(mktemp "$BLUETOOTH_DEST.bluetooth.XXXXXXXX")" || return 1
    cp "$SIGNED" "$BLUETOOTH_CANDIDATE" || return 1
    chmod --reference="$BLUETOOTH_DEST" "$BLUETOOTH_CANDIDATE" || return 1
    BLUETOOTH_RUNTIME state record "$REAL_APKTOOL_DIR/.bluetooth" "$BLUETOOTH_CANDIDATE" \
        "$SOURCE_APEX" "$MODPATH" "$BLUETOOTH_CERT" || return 1
    mv -fT "$BLUETOOTH_CANDIDATE" "$BLUETOOTH_DEST" || return 1
    BLUETOOTH_CANDIDATE=""
    LOG "- Bluetooth APEX built, signed and verified"
}

BLUETOOTH_STAGE="" BLUETOOTH_CANDIDATE=""
BLUETOOTH_MAIN
)
