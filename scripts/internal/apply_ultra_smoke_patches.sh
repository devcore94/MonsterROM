#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -eo pipefail

[[ "${MONSTERROM_ULTRA:-}" == true && "${MONSTERROM_ULTRA_SMOKE:-}" == true &&
   "${TARGET_CODENAME:-}" == t2s && "${TARGET_OS_BUILD_SYSTEM_EXT_PARTITION:-}" == false &&
   "${WORK_DIR:-}" == "$SRC_DIR/out/ultra/smoke/t2s/work_dir" &&
   "$(realpath -e -- "$WORK_DIR")" == "$WORK_DIR" ]] ||
    { echo "Refusing to patch anything outside the isolated Ultra smoke tree" >&2; exit 1; }
source "$SRC_DIR/scripts/utils/common_utils.sh" || exit 1
ABORT() { LOGE "$*"; exit 1; }

SELINUX="$SRC_DIR/platform/exynos2100/patches/sepolicy"
SCAN="$SRC_DIR/target/t2s/patches/document_scan"
for MODULE in "$SELINUX" "$SCAN"; do
    [[ -s "$MODULE/customize.sh" && ! -e "$MODULE/disable" ]] || ABORT "Smoke module unavailable: $MODULE"
done
FILES=(libSmartScan.camera.samsung.so libDocRectifyWrapper.camera.samsung.so)
for FILE in "${FILES[@]}"; do
    [[ -s "$SCAN/system/lib64/$FILE" ]] || ABORT "Missing document-scan prebuilt: $FILE"
done
BASE="$FW_DIR/SM-G996B_AUT/system/system"
SYS="$WORK_DIR/system/system"
for DIR in etc/selinux/mapping system_ext/etc/selinux/mapping; do
    for FILE in 30.0.cil 30.0.compat.cil; do
        [[ -s "$BASE/$DIR/$FILE" ]] || ABORT "Missing stock mapping: $DIR/$FILE"
    done
done
# Invoke the same two modules as the full port, without loading the
# generic patch runner (apktool, compiler, signing, packaging).
for MODULE in "$SELINUX" "$SCAN"; do
    MODPATH="$MODULE"
    LOG "- Applying smoke module: ${MODPATH##*/}"
    source "$MODPATH/customize.sh"
done
for DIR in etc/selinux/mapping system_ext/etc/selinux/mapping; do
    for FILE in 30.0.cil 30.0.compat.cil; do
        cmp -s -- "$BASE/$DIR/$FILE" "$SYS/$DIR/$FILE" || ABORT "Mapping verification failed: $DIR/$FILE"
    done
done
for FILE in "${FILES[@]}"; do
    cmp -s -- "$SCAN/system/lib64/$FILE" "$SYS/lib64/$FILE" ||
        ABORT "Document-scan verification failed: $FILE"
done
