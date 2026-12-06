# Keep one exact build_prop context for each ROM identity property.
SET_UNICA_BUILD_PROP()
{
    local KEY="$1"
    local VALUE="$2"
    local CONTEXTS="$WORK_DIR/system/system/etc/selinux/plat_property_contexts"
    local EXPECTED="u:object_r:build_prop:s0 exact string"
    local EXISTING

    EXISTING="$(awk -v key="$KEY" '$1 == key && $3 == "exact" { print $2, $3, $4 }' "$CONTEXTS")" || return 1
    if [ -z "$EXISTING" ]; then
        printf '%s %s\n' "$KEY" "$EXPECTED" >> "$CONTEXTS" || return 1
    elif [ "$EXISTING" != "$EXPECTED" ]; then
        ABORT "Conflicting SELinux property context for $KEY"
        return 1
    fi

    SET_PROP "system" "$KEY" "$VALUE"
}

SET_UNICA_BUILD_PROP "ro.unica.version" "$ROM_VERSION" || return 1
SET_UNICA_BUILD_PROP "ro.unica.timestamp" "$ROM_BUILD_TIMESTAMP" || return 1
SET_UNICA_BUILD_PROP "ro.unica.device" "$TARGET_CODENAME" || return 1

# Property identifying the UN1CA build as a whole
# This bundles the properties which aren't already part of Android OS
# unica/<ro.unica.device>:<MAJOR.MINOR.PATCH from ro.unica.version>/<8-digit commit hash from ro.unica.version><.dirty>/<ro.unica.timestamp>:<user/userdebug>/<release/test>-keys

# unica header + the target codename
FINGERPRINT="unica/${TARGET_CODENAME}:"

# version value is UN1CA version
FINGERPRINT+="$(grep -o "^[0-9]\+\.[0-9]\+\.[0-9]\+" <<< "$ROM_VERSION")/"

# build ID value is the UN1CA commit
FINGERPRINT+="$(cut -d "-" -f 2 <<< "$ROM_VERSION")"
# append .dirty if dirty
if grep -q -- "-dirty" <<< "$ROM_VERSION"; then
    FINGERPRINT+=".dirty/"
else
    FINGERPRINT+="/"
fi

# incremental value matching the UN1CA build timestamp
FINGERPRINT+="${ROM_BUILD_TIMESTAMP}:"

# user/userdebug reflecting $DEBUG
if $DEBUG; then
    FINGERPRINT+="userdebug/"
else
    FINGERPRINT+="user/"
fi

# test-keys/release-keys for $ROM_IS_OFFICIAL
if $ROM_IS_OFFICIAL; then
    FINGERPRINT+="release-keys"
else
    FINGERPRINT+="test-keys"
fi

SET_UNICA_BUILD_PROP "ro.unica.fingerprint" "$FINGERPRINT" || return 1

unset FINGERPRINT
unset -f SET_UNICA_BUILD_PROP
