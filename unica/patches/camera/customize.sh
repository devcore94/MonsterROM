# [
_LOG() { if $DEBUG; then LOGW "$1"; else ABORT "$1"; fi }

LOG_MISSING_PATCHES()
{
    local MESSAGE="Missing SPF patches for condition ($1: [${!1}], $2: [${!2}])"

    if $DEBUG; then
        LOGW "$MESSAGE"
    else
        ABORT "${MESSAGE}. Aborting"
    fi
}
# ]

SOURCE_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$SOURCE_FIRMWARE")"
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"

DELETE_FROM_WORK_DIR "system" "system/cameradata/portrait_data"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/cameradata/portrait_data" 0 0 755 "u:object_r:system_file:s0"
if [ -f "$SRC_DIR/target/$TARGET_CODENAME/camera/singletake/service-feature.xml" ]; then
    LOG "- Adding /system/system/cameradata/singletake/service-feature.xml"
    EVAL "cp -a \"$SRC_DIR/target/$TARGET_CODENAME/camera/singletake/service-feature.xml\" \"$WORK_DIR/system/system/cameradata/singletake/service-feature.xml\""
else
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" \
        "system" "system/cameradata/singletake/service-feature.xml" 0 0 644 "u:object_r:system_file:s0"
fi
if [ -f "$SRC_DIR/target/$TARGET_CODENAME/camera/aremoji-feature.xml" ]; then
    LOG "- Adding /system/system/cameradata/aremoji-feature.xml"
    EVAL "cp -a \"$SRC_DIR/target/$TARGET_CODENAME/camera/aremoji-feature.xml\" \"$WORK_DIR/system/system/cameradata/aremoji-feature.xml\""
else
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" \
        "system" "system/cameradata/aremoji-feature.xml" 0 0 644 "u:object_r:system_file:s0"
fi
if [ -f "$SRC_DIR/target/$TARGET_CODENAME/camera/camera-feature.xml" ]; then
    LOG "- Adding /system/system/cameradata/camera-feature.xml"
    EVAL "cp -a \"$SRC_DIR/target/$TARGET_CODENAME/camera/camera-feature.xml\" \"$WORK_DIR/system/system/cameradata/camera-feature.xml\""
elif [[ "$SOURCE_PLATFORM_SDK_VERSION" == "$TARGET_PLATFORM_SDK_VERSION" ]]; then
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" \
        "system" "system/cameradata/camera-feature.xml" 0 0 644 "u:object_r:system_file:s0"
else
    _LOG "File not found: $SRC_DIR/target/$TARGET_CODENAME/camera/camera-feature.xml"
fi

LOG_STEP_IN
if grep -q "DURING_SMARTVIEW" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
    LOG "- Removing Smart View limitations flags"
    EVAL "sed -i \"/DURING_SMARTVIEW/d\" \"$WORK_DIR/system/system/cameradata/camera-feature.xml\""
fi
if [ "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_GRAPHICS_SUPPORT_3D_SURFACE_TRANSITION_FLAG")" ]; then
    if grep -q "SUPPORT_LIVE_BLUR" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
        LOG "- Removing native blur disable flag"
        EVAL "sed -i \"/SUPPORT_LIVE_BLUR/d\" \"$WORK_DIR/system/system/cameradata/camera-feature.xml\""
    fi
fi
LOG_STEP_OUT

# Samsung Camera "hal3_mass-phone-release" app flavor
if ! $SOURCE_CAMERA_SUPPORT_MASS_APP_FLAVOR; then
    if $TARGET_CAMERA_SUPPORT_MASS_APP_FLAVOR; then
        ADD_TO_WORK_DIR "r9qxxx" "system" "system/priv-app/SamsungCamera/SamsungCamera.apk" 0 0 644 "u:object_r:system_file:s0"
        ADD_TO_WORK_DIR "r9qxxx" "system" "system/priv-app/SamsungCamera/SamsungCamera.apk.prof" 0 0 644 "u:object_r:system_file:s0"
    fi
else
    if ! $TARGET_CAMERA_SUPPORT_MASS_APP_FLAVOR; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_CAMERA_SUPPORT_MASS_APP_FLAVOR" "TARGET_CAMERA_SUPPORT_MASS_APP_FLAVOR"
    fi
fi

# Add/delete Snapchat CameraKit Plugin if SHOOTING_MODE_FUN is (not) available
if [ -f "$WORK_DIR/system/system/app/FunModeSDK/FunModeSDK.apk" ]; then
    if ! grep -q "SHOOTING_MODE_FUN" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
        DELETE_FROM_WORK_DIR "system" "system/app/FunModeSDK"
    fi
else
    if grep -q "SHOOTING_MODE_FUN" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
        ADD_TO_WORK_DIR "a73xqxx" "system" "system/app/FunModeSDK" 0 0 755 "u:object_r:system_file:s0"
    fi
fi

# Single take "stp1-release" app flavor
if grep -q "SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS.*true" "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/cameradata/camera-feature.xml" 2> /dev/null && \
        ! grep -q "SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS.*true" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
    ADD_TO_WORK_DIR "a73xqxx" "system" "system/priv-app/SingleTakeService/SingleTakeService.apk" 0 0 644 "u:object_r:system_file:s0"
elif ! grep -q "SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS.*true" "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/cameradata/camera-feature.xml" 2> /dev/null && \
        grep -q "SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS.*true" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
    # TODO handle this condition
    # shellcheck disable=SC2034
    SOURCE_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS=false
    # shellcheck disable=SC2034
    TARGET_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS=true
    LOG_MISSING_PATCHES "SOURCE_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS" "TARGET_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS"
    unset SOURCE_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS TARGET_SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS
fi

# SEC_PRODUCT_FEATURE_CAMERA_SINGLETAKE_SOLUTIONS
if ! grep -q "ENABLE_SINGLE_TAKE_LITE.*true" "$WORK_DIR/system/system/cameradata/singletake/service-feature.xml" 2>/dev/null && \
        ! grep -q "SUPPORT_SMART_CROP.*false" "$WORK_DIR/system/system/cameradata/singletake/service-feature.xml" 2>/dev/null; then
    if [ -d "$FW_DIR/$SOURCE_FIRMWARE_PATH/vendor/etc/singletake/SmartCrop" ]; then
        if [ ! -d "$WORK_DIR/vendor/etc/singletake/SmartCrop" ] || \
                [ "$TARGET_PLATFORM_SDK_VERSION" -lt "$SOURCE_PLATFORM_SDK_VERSION" ]; then
            ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "vendor" \
                "etc/singletake/SmartCrop/SmartCrop.tflite" 0 0 644 "u:object_r:vendor_configs_file:s0"
        fi
    elif [[ "$TARGET_CODENAME" == "t2s" || "$TARGET_CODENAME" == "o1s" ]] && [ -f "$WORK_DIR/vendor/etc/singletake/SmartCrop/SmartCrop.tflite" ]; then
        DECODE_APK "system" "system/priv-app/SingleTakeService/SingleTakeService.apk"
        SMART_CROP_READER="$APKTOOL_DIR/system/priv-app/SingleTakeService/SingleTakeService.apk/lib/arm64-v8a/libfixsal.so"
        # SaliencySnapOps::openSnapSession stores the model type before opening SNAP.
        # Type 2 selects the S21+ TFLite file and its GPU options.
        HEX_PATCH "$SMART_CROP_READER" "891b0094600a00b98b1b0094680a40b9" "40008052600a00b98b1b0094680a40b9"
        unset SMART_CROP_READER
        SMART_CROP_SMALI="$APKTOOL_DIR/system/priv-app/SingleTakeService/SingleTakeService.apk/smali/com/samsung/android/singletake/service/stc/engines/EngineSalientSmartCrop.smali"
        if [ -f "$SMART_CROP_SMALI" ]; then
            python3 - "$SMART_CROP_SMALI" << 'PYEOF'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
old = """.method public final k()V
    .locals 1

    sget-boolean v0, Lp0/c;->d:Z"""
new = """.method public final k()V
    .locals 1

    iget-boolean v0, p0, Lcom/samsung/android/singletake/service/stc/engines/EngineSalientSmartCrop;->b:Z

    if-eqz v0, :cond_0

    sget-boolean v0, Lp0/c;->d:Z"""
if old in s:
    p.write_text(s.replace(old, new, 1))
PYEOF
        fi
        unset SMART_CROP_SMALI
        # Exynos 2100 camera HAL does not provide UNIHAL_RM_SUPPORTED scores,
        # so ensure FrameInfo.rmScores is non-null and -1.0f clarity does not
        # reject frames in Z0.a.
        SINGLETAKE_SMALI_DIR="$APKTOOL_DIR/system/priv-app/SingleTakeService/SingleTakeService.apk/smali"
        if [ -d "$SINGLETAKE_SMALI_DIR" ]; then
            python3 - "$SINGLETAKE_SMALI_DIR" << 'PYEOF'
import sys
from pathlib import Path

base = Path(sys.argv[1])

fi = base / "com/samsung/android/singletake/service/json/FrameInfo.smali"
if fi.exists():
    s = fi.read_text()
    old_fi = """    iput-object v0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->mFileName:Ljava/lang/String;

    return-void"""
    new_fi = """    iput-object v0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->mFileName:Ljava/lang/String;

    new-instance v0, Lcom/samsung/android/singletake/service/json/RMScores;

    invoke-direct {v0}, Lcom/samsung/android/singletake/service/json/RMScores;-><init>()V

    iput-object v0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    return-void"""
    if old_fi in s:
        fi.write_text(s.replace(old_fi, new_fi, 1))

jc = base / "j0/c.smali"
if jc.exists():
    s = jc.read_text()
    old_jc = "    iput-object v6, v2, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;"
    new_jc = """    if-eqz v6, :cond_skip_rm

    iput-object v6, v2, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    :cond_skip_rm"""
    if ":cond_skip_rm" not in s and old_jc in s:
        jc.write_text(s.replace(old_jc, new_jc, 1))

za = base / "Z0/a.smali"
if za.exists():
    s = za.read_text()
    old_b = """    iget-object v4, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    iget v4, v4, Lcom/samsung/android/singletake/service/json/RMScores;->clarityScore:F"""
    new_b = """    iget-object v4, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    if-nez v4, :cond_has_rm_b

    const/4 p0, 0x0

    return p0

    :cond_has_rm_b
    iget v4, v4, Lcom/samsung/android/singletake/service/json/RMScores;->clarityScore:F"""
    if ":cond_has_rm_b" not in s and old_b in s:
        s = s.replace(old_b, new_b, 1)

    old_b2 = """    cmpl-float v1, v0, v1

    if-eqz v1, :cond_2"""
    new_b2 = """    cmpl-float v1, v0, v1

    if-nez v1, :cond_not_neg1_b

    const/4 p0, 0x0

    return p0

    :cond_not_neg1_b"""
    if ":cond_not_neg1_b" not in s and old_b2 in s:
        s = s.replace(old_b2, new_b2, 1)

    old_c = """    iget-object p0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    iget p0, p0, Lcom/samsung/android/singletake/service/json/RMScores;->exposureScore:F"""
    new_c = """    iget-object p0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    if-eqz p0, :cond_no_rm_c

    iget v0, p0, Lcom/samsung/android/singletake/service/json/RMScores;->clarityScore:F

    const/high16 v1, -0x40800000    # -1.0f

    cmpl-float v0, v0, v1

    if-eqz v0, :cond_no_rm_c

    iget p0, p0, Lcom/samsung/android/singletake/service/json/RMScores;->exposureScore:F

    goto :goto_check_exp_c

    :cond_no_rm_c
    const/4 p0, 0x0

    return p0

    :goto_check_exp_c
    const/4 v1, 0x0"""
    if ":cond_no_rm_c" not in s and old_c in s:
        s = s.replace(old_c, new_c, 1)

    old_d = """    iget-object p0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    iget p0, p0, Lcom/samsung/android/singletake/service/json/RMScores;->clarityScore:F"""
    new_d = """    iget-object p0, p0, Lcom/samsung/android/singletake/service/json/FrameInfo;->rmScores:Lcom/samsung/android/singletake/service/json/RMScores;

    if-eqz p0, :cond_no_rm_d

    iget p0, p0, Lcom/samsung/android/singletake/service/json/RMScores;->clarityScore:F

    const/high16 v0, -0x40800000    # -1.0f

    cmpl-float v0, p0, v0

    if-nez v0, :cond_check_clarity_d

    :cond_no_rm_d
    const/4 p0, 0x0

    return p0

    :cond_check_clarity_d"""
    if ":cond_no_rm_d" not in s and old_d in s:
        s = s.replace(old_d, new_d, 1)

    za.write_text(s)
PYEOF
        fi
        unset SINGLETAKE_SMALI_DIR
    else
        # TODO handle this condition
        # shellcheck disable=SC2034
        SOURCE_SUPPORT_SMART_CROP=false
        # shellcheck disable=SC2034
        TARGET_SUPPORT_SMART_CROP=true
        LOG_MISSING_PATCHES "SOURCE_SUPPORT_SMART_CROP" "TARGET_SUPPORT_SMART_CROP"
        unset SOURCE_SUPPORT_SMART_CROP TARGET_SUPPORT_SMART_CROP
    fi
else
    if [ -d "$WORK_DIR/vendor/etc/singletake/SmartCrop" ]; then
        DELETE_FROM_WORK_DIR "vendor" "etc/singletake/SmartCrop"
    fi
fi

# SEC_PRODUCT_FEATURE_CAMERA_CONFIG_ACTION_CLASSIFIER
SOURCE_CAMERA_CONFIG_ACTION_CLASSIFIER="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_ACTION_CLASSIFIER")"
TARGET_CAMERA_CONFIG_ACTION_CLASSIFIER="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_ACTION_CLASSIFIER")"
if [ "$SOURCE_CAMERA_CONFIG_ACTION_CLASSIFIER" ]; then
    if [ "$TARGET_CAMERA_CONFIG_ACTION_CLASSIFIER" ]; then
        if [ -d "$WORK_DIR/vendor/etc/singletake/dynamic_viewing" ]; then
            DELETE_FROM_WORK_DIR "vendor" "etc/singletake/dynamic_viewing"
        fi
        ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "vendor" "etc/singletake/dynamic_viewing" 0 2000 755 "u:object_r:vendor_configs_file:s0"
    else
        DELETE_FROM_WORK_DIR "system" "system/lib64/libVideoClassifier.camera.samsung.so"
        DELETE_FROM_WORK_DIR "system" "system/lib64/libtensorflowLite2_11_0_dynamic_camera.so"
    fi
else
    if [ "$TARGET_CAMERA_CONFIG_ACTION_CLASSIFIER" ]; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_CAMERA_CONFIG_ACTION_CLASSIFIER" "TARGET_CAMERA_CONFIG_ACTION_CLASSIFIER"
    fi
fi

# SEC_PRODUCT_FEATURE_CAMERA_CONFIG_GPPM_SOLUTIONS
SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_GPPM_SOLUTIONS")"
TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_GPPM_SOLUTIONS")"
if [[ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" != "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" ]]; then
    if [ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" ]; then
        if [ ! "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" ] && \
                [ ! -f "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/priv-app/GlobalPostProcMgr/GlobalPostProcMgr.apk" ]; then
            DELETE_FROM_WORK_DIR "system" "system/etc/default-permissions/default-permissions-com.samsung.android.globalpostprocmgr.xml"
            DELETE_FROM_WORK_DIR "system" "system/etc/permissions/privapp-permissions-com.samsung.android.globalpostprocmgr.xml"
            DELETE_FROM_WORK_DIR "system" "system/priv-app/GlobalPostProcMgr"
        fi
        if [[ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" == *"startrail"* ]] && \
                [[ "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" != *"startrail"* ]]; then
            DELETE_FROM_WORK_DIR "system" "system/lib64/libstartrail.camera.samsung.so"
        elif [[ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" != *"startrail"* ]] && \
                [[ "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" == *"startrail"* ]]; then
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" "TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS"
        fi
        if [[ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" == *"motionclipper"* ]] && \
                [[ "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" != *"motionclipper"* ]]; then
            DELETE_FROM_WORK_DIR "system" "system/lib64/libdvs.camera.samsung.so"
        elif [[ "$SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" != *"motionclipper"* ]] && \
                [[ "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" == *"motionclipper"* ]]; then
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" "TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS"
        fi
    else
        if [ "$TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS" ]; then
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS" "TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS"
        fi
    fi
fi

# SEC_PRODUCT_FEATURE_CAMERA_SUPPORT_SDK_SERVICE
if $SOURCE_CAMERA_SUPPORT_SDK_SERVICE; then
    if ! $TARGET_CAMERA_SUPPORT_SDK_SERVICE; then
        DELETE_FROM_WORK_DIR "system" "system/etc/permissions/cameraservice.xml"
        DELETE_FROM_WORK_DIR "system" "system/framework/scamera_sep.jar"
        DELETE_FROM_WORK_DIR "system" "system/priv-app/SCameraSDKService"
    fi
else
    if $TARGET_CAMERA_SUPPORT_SDK_SERVICE; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_CAMERA_SUPPORT_SDK_SERVICE" "TARGET_CAMERA_SUPPORT_SDK_SERVICE"
    fi
fi

# SEC_PRODUCT_FEATURE_CAMERA_SUPPORT_CAMERAX_EXTENSION
if $SOURCE_CAMERA_SUPPORT_CAMERAX_EXTENSION; then
    if ! $TARGET_CAMERA_SUPPORT_CAMERAX_EXTENSION; then
        DELETE_FROM_WORK_DIR "system" "system/etc/permissions/sec_camerax_impl.xml"
        DELETE_FROM_WORK_DIR "system" "system/etc/permissions/sec_camerax_service.xml"
        DELETE_FROM_WORK_DIR "system" "system/framework/sec_camerax_impl.jar"
        DELETE_FROM_WORK_DIR "system" "system/lib/libsec_camerax_util_jni.camera.samsung.so"
        DELETE_FROM_WORK_DIR "system" "system/lib64/libsec_camerax_util_jni.camera.samsung.so"
        DELETE_FROM_WORK_DIR "system" "system/priv-app/sec_camerax_service"
        SET_PROP "system" "ro.camerax.extensions.enabled" --delete
    fi
else
    if $TARGET_CAMERA_SUPPORT_CAMERAX_EXTENSION; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_CAMERA_SUPPORT_CAMERAX_EXTENSION" "TARGET_CAMERA_SUPPORT_CAMERAX_EXTENSION"
    fi
fi

# SEC_PRODUCT_FEATURE_GALLERY_CONFIG_PET_CLUSTER_VERSION
SOURCE_GALLERY_CONFIG_PET_CLUSTER_VERSION="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_GALLERY_CONFIG_PET_CLUSTER_VERSION")"
TARGET_GALLERY_CONFIG_PET_CLUSTER_VERSION="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_GALLERY_CONFIG_PET_CLUSTER_VERSION")"
if [[ "$SOURCE_GALLERY_CONFIG_PET_CLUSTER_VERSION" != "None" ]]; then
    if [[ "$TARGET_GALLERY_CONFIG_PET_CLUSTER_VERSION" == "None" ]]; then
        DELETE_FROM_WORK_DIR "system" "system/etc/default-permissions/default-permissions-com.samsung.petservice.xml"
        DELETE_FROM_WORK_DIR "system" "system/etc/permissions/privapp-permissions-com.samsung.petservice.xml"
        DELETE_FROM_WORK_DIR "system" "system/lib64/libPetClustering.camera.samsung.so"
        DELETE_FROM_WORK_DIR "system" "system/priv-app/PetService"
    fi
else
    if [[ "$TARGET_GALLERY_CONFIG_PET_CLUSTER_VERSION" != "None" ]]; then
        # TODO handle this condition
        LOG_MISSING_PATCHES "SOURCE_GALLERY_CONFIG_PET_CLUSTER_VERSION" "TARGET_GALLERY_CONFIG_PET_CLUSTER_VERSION"
    fi
fi

# SEC_PRODUCT_FEATURE_SAIV_CONFIG_ARDOODLE_LIB
SOURCE_SAIV_CONFIG_ARDOODLE_LIB="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_SAIV_CONFIG_ARDOODLE_LIB")"
TARGET_SAIV_CONFIG_ARDOODLE_LIB="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_SAIV_CONFIG_ARDOODLE_LIB")"
if [[ "$SOURCE_SAIV_CONFIG_ARDOODLE_LIB" != "$TARGET_SAIV_CONFIG_ARDOODLE_LIB" ]]; then
    if [ "$SOURCE_SAIV_CONFIG_ARDOODLE_LIB" ]; then
        if [[ "$SOURCE_SAIV_CONFIG_ARDOODLE_LIB" == *"IMG_PICKING"* ]] && \
                [[ "$TARGET_SAIV_CONFIG_ARDOODLE_LIB" != *"IMG_PICKING"* ]]; then
            DELETE_FROM_WORK_DIR "system" "system/etc/ardoodle"
        elif [[ "$SOURCE_SAIV_CONFIG_ARDOODLE_LIB" != *"IMG_PICKING"* ]] && \
                [[ "$TARGET_SAIV_CONFIG_ARDOODLE_LIB" == *"IMG_PICKING"* ]]; then
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_SAIV_CONFIG_ARDOODLE_LIB" "TARGET_SAIV_CONFIG_ARDOODLE_LIB"
        fi
    else
        if [ "$TARGET_SAIV_CONFIG_ARDOODLE_LIB" ]; then
            # TODO handle this condition
            LOG_MISSING_PATCHES "SOURCE_SAIV_CONFIG_ARDOODLE_LIB" "TARGET_SAIV_CONFIG_ARDOODLE_LIB"
        fi
    fi
fi

# Camera libs debloat
if ! grep -q "\"system\"" "$WORK_DIR/system/system/cameradata/portrait_data/single_bokeh_feature.json" 2> /dev/null; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libRelighting_API.camera.samsung.so"
fi
if ! grep -q "SUPPORT_PET_DETECTION.*true" "$WORK_DIR/system/system/cameradata/singletake/service-feature.xml" 2> /dev/null && \
        [[ "$TARGET_SAIV_CONFIG_ARDOODLE_LIB" != *"PET_DETECTION"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/lib_pet_detection.arcsoft.so"
fi
if ! grep -q "SUPPORT_SINGLE_TAKE_BURST_CAPTURE.*true" "$WORK_DIR/system/system/cameradata/camera-feature.xml" 2> /dev/null; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libBestPhoto.camera.samsung.so"
fi
SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_VENDOR_LIB_INFO")"
TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_VENDOR_LIB_INFO")"

# Samsung Camera on the S947B beta uses the v2 image codec node.
if [[ "$TARGET_CODENAME" == "t2s" && "$SOURCE_PLATFORM_SDK_VERSION" == "37" ]]; then
    UPDATED_CAMERA_CONFIG_VENDOR_LIB_INFO="$(sed -E \
        's/(^|,)([[:space:]]*)image_codec\.samsung\.v1([[:space:]]*)(,|$)/\1\2image_codec.samsung.v2\3\4/' \
        <<< "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO")"
    if [[ "$UPDATED_CAMERA_CONFIG_VENDOR_LIB_INFO" != "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" ]]; then
        SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_VENDOR_LIB_INFO" "$UPDATED_CAMERA_CONFIG_VENDOR_LIB_INFO"
        TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO="$UPDATED_CAMERA_CONFIG_VENDOR_LIB_INFO"
    fi
    unset UPDATED_CAMERA_CONFIG_VENDOR_LIB_INFO
fi

if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"aebhdr.arcsoft.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"aebhdr.arcsoft.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libAEBHDR_wrapper.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libae_bracket_hdr.arcsoft.so"
fi
if [ -f "$WORK_DIR/vendor/lib64/libDualCamBokehCapture.camera.samsung.so" ] || {
    [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"dual_bokeh.samsung"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"dual_bokeh.samsung"* ]]
}; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libDualCamBokehCapture.camera.samsung.so"
    if [ ! -f "$WORK_DIR/system/system/lib64/libRelighting_API.camera.samsung.so" ]; then
        DELETE_FROM_WORK_DIR "system" "system/lib64/libarcsoft_dualcam_portraitlighting.so"
    fi
    if ! grep -q "GlassSegSDK" "$WORK_DIR/system/system/cameradata/portrait_data/single_bokeh_feature.json" 2> /dev/null; then
        DELETE_FROM_WORK_DIR "system" "system/lib64/libarcsoft_single_cam_glasses_seg.so"
    fi
    DELETE_FROM_WORK_DIR "system" "system/lib64/libarcsoft_superresolution_bokeh.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libdualcam_refocus_image.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libhigh_dynamic_range_bokeh.so"
fi
if {
    [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"fusion_high_res.arcsoft.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"fusion_high_res.arcsoft.v1"* ]]
} || {
    [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"high_res.arcsoft.v2"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"high_res.arcsoft.v2"* ]]
}; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libHREnhancementAPI.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libhighres_enhancement.arcsoft.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"fr_tracking.arcsoft.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"fr_tracking.arcsoft.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libFaceRecognition.arcsoft.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libfrtracking_engine.arcsoft.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"hybridhdr.arcsoft.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"hybridhdr.arcsoft.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libhybridHDR_wrapper.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libhybrid_high_dynamic_range.arcsoft.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"image_enhance.arcsoft.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"image_enhance.arcsoft.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libimage_enhancement.arcsoft.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"pro_single_rgb.mpi.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"pro_single_rgb.mpi.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libAIQSolution_MPISingleRGB40.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libMPISingleRGB40.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libMPISingleRGB40Tuning.camera.samsung.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"scene_detection.samsung.v1"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"scene_detection.samsung.v1"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libSceneDetector_v1.camera.samsung.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"smart_scan.samsung"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"smart_scan.samsung"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libSmartScan.camera.samsung.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"super_night.mpi.v2"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"super_night.mpi.v2"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libAIQSolution_MPI.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libLocalTM_pcc.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libMultiFrameProcessing30.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libMultiFrameProcessing30.snapwrapper.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libMultiFrameProcessing30Tuning.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libObjectDetector_v1.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libSwIsp_core.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libSwIsp_wrapper_v1.camera.samsung.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"super_resolution_raw.arcsoft"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" != *"super_resolution_raw.arcsoft"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libsuperresolutionraw_wrapper_v2.camera.samsung.so"
    DELETE_FROM_WORK_DIR "system" "system/lib64/libsuperresolution_raw.arcsoft.so"
fi
if [[ "$SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"image_codec.samsung.v2"* ]] && \
        [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"image_codec.samsung.v1"* ]]; then
    TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO="${TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO/image_codec.samsung.v1/image_codec.samsung.v2}"
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_VENDOR_LIB_INFO" "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO"
fi
if [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"high_res.arcsoft.v1"* ]] && \
        [ ! -f "$WORK_DIR/system/system/lib64/libhigh_res.arcsoft.so" ] && \
        [ -f "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/lib64/libhigh_res.arcsoft.so" ]; then
    LOG "- Adding target libhigh_res.arcsoft.so for high_res.arcsoft.v1"
    EVAL "cp -a "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/lib64/libhigh_res.arcsoft.so" "$WORK_DIR/system/system/lib64/libhigh_res.arcsoft.so""
    SET_METADATA "system" "system/lib64/libhigh_res.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
fi
if [[ "$TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO" == *"super_night.mpi.v2"* ]]; then
    for lib in \
        libAIQSolution_MPI.camera.samsung.so \
        libLocalTM_pcc.camera.samsung.so \
        libMultiFrameProcessing30.camera.samsung.so \
        libMultiFrameProcessing30.snapwrapper.camera.samsung.so \
        libMultiFrameProcessing30Tuning.camera.samsung.so \
        libObjectDetector_v1.camera.samsung.so \
        libSwIsp_core.camera.samsung.so \
        libSwIsp_wrapper_v1.camera.samsung.so; do
        if [ ! -f "$WORK_DIR/system/system/lib64/$lib" ] && \
                [ -f "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/lib64/$lib" ]; then
            LOG "- Adding target $lib for super_night.mpi.v2"
            EVAL "cp -a \"$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/lib64/$lib\" \"$WORK_DIR/system/system/lib64/$lib\""
            SET_METADATA "system" "system/lib64/$lib" 0 0 644 "u:object_r:system_lib_file:s0"
        fi
    done
fi

# Replace ARMv8.4 FEAT_LRCPC2 stlur* instructions with ARMv8.0 stur* for ARMv8.2 targets
python3 - "$WORK_DIR/system/system/lib64" << 'EOF'
import os, struct, sys

lib_dir = sys.argv[1]
targets = [
    "libSmartScan.camera.samsung.so",
    "libDocRectifyWrapper.camera.samsung.so",
    "libaifrc.aidl.quram.so",
    "libimagecodec.quram.so",
]
for name in targets:
    path = os.path.join(lib_dir, name)
    if not os.path.isfile(path):
        continue
    data = bytearray(open(path, "rb").read())
    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    shstr_off = struct.unpack_from("<Q", data, e_shoff + e_shstrndx * e_shentsize + 24)[0]
    shstr_sz = struct.unpack_from("<Q", data, e_shoff + e_shstrndx * e_shentsize + 32)[0]
    shstr = data[shstr_off:shstr_off + shstr_sz]
    patched = 0
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        sh_name, sh_type, sh_flags, _, sh_offset, sh_size = struct.unpack_from("<IIQQQQ", data, off)
        sname = shstr[sh_name:shstr.find(0, sh_name)].decode(errors="ignore")
        if sname == ".text" and (sh_flags & 4):
            for pos in range(sh_offset, sh_offset + sh_size, 4):
                insn = struct.unpack_from("<I", data, pos)[0]
                # Integer STLURB/STLURH/STLUR (size 00/01/10/11, bits 29:21 = 011001000, bits 11:10 = 00)
                if (insn & 0x3fe00c00) == 0x19000000:
                    new_insn = insn ^ 0x21000000  # -> STURB/STURH/STUR
                    struct.pack_into("<I", data, pos, new_insn)
                    patched += 1
                # SIMD/FP STLUR (bits 29:21 = 011101000, bits 11:10 = 10)
                elif (insn & 0x3fe00c00) == 0x1d000800:
                    new_insn = insn ^ 0x21000800  # -> STUR (SIMD/FP)
                    struct.pack_into("<I", data, pos, new_insn)
                    patched += 1
    if patched:
        open(path, "wb").write(data)
        print(f"Patched {patched} FEAT_LRCPC2 instructions in {name}")
EOF
SOURCE_CAMERA_DOCUMENTSCAN_SOLUTIONS="$(GET_FLOATING_FEATURE_CONFIG "$FW_DIR/$SOURCE_FIRMWARE_PATH/system/system/etc/floating_feature.xml" "SEC_FLOATING_FEATURE_CAMERA_DOCUMENTSCAN_SOLUTIONS")"
TARGET_CAMERA_DOCUMENTSCAN_SOLUTIONS="$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_DOCUMENTSCAN_SOLUTIONS")"
if [[ "$SOURCE_CAMERA_DOCUMENTSCAN_SOLUTIONS" == *"AI_DEWARPING"* ]] && \
        [[ "$TARGET_CAMERA_DOCUMENTSCAN_SOLUTIONS" != *"AI_DEWARPING"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libDeepDocRectify.camera.samsung.so"
fi
if [[ "$SOURCE_CAMERA_DOCUMENTSCAN_SOLUTIONS" == *"SHADOW_REMOVAL"* ]] && \
        [[ "$TARGET_CAMERA_DOCUMENTSCAN_SOLUTIONS" != *"SHADOW_REMOVAL"* ]]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libDocShadowRemoval.arcsoft.so"
fi
if [ -f "$WORK_DIR/system/system/lib64/libImageSegmenter_v1.camera.samsung.so" ] && \
        [ ! -d "$WORK_DIR/vendor/etc/portrait_data/LF_segmenter" ]; then
    DELETE_FROM_WORK_DIR "system" "system/lib64/libImageSegmenter_v1.camera.samsung.so"
fi


# Clear unsupported secondPicCbImgSizeConfig (e.g. 4032x3024 on S21 64MP CameraDevice-50)
if [ -f "$WORK_DIR/system/system/priv-app/SamsungCamera/SamsungCamera.apk" ]; then
    DECODE_APK "system" "system/priv-app/SamsungCamera/SamsungCamera.apk"
    python3 - "$APKTOOL_DIR/system/priv-app/SamsungCamera/SamsungCamera.apk" << 'EOF'
import re, sys
from pathlib import Path

cam_dir = Path(sys.argv[1])
maker_base = next(cam_dir.glob("smali*/com/samsung/android/camera/core2/maker/MakerBase.smali"))
src = maker_base.read_text()
pattern = re.compile(
    r"(    iget-object p0, p2, Lcom/samsung/android/camera/core2/container/DeviceConfiguration;->n:Lcom/samsung/android/camera/core2/container/PicCbImgSizeConfig;\n(?:\s*\.line \d+\n)*\s*invoke-static \{p0\}, Ljava/util/Optional;->ofNullable\(Ljava/lang/Object;\)Ljava/util/Optional;)"
)
if "cond_clear_second_done" not in src:
    assert pattern.search(src), "MakerBase secondPicCbImgSizeConfig block not found"
    replacement = """    iget-object p0, p2, Lcom/samsung/android/camera/core2/container/DeviceConfiguration;->n:Lcom/samsung/android/camera/core2/container/PicCbImgSizeConfig;

    if-eqz p0, :cond_clear_second_done

    invoke-virtual {p1, v0}, Lcom/samsung/android/camera/core2/CamCapability;->E(Ljava/lang/Integer;)Ljava/util/List;

    move-result-object v1

    iget-object v2, p0, Lcom/samsung/android/camera/core2/container/PicCbImgSizeConfig;->a:Landroid/util/Size;

    invoke-interface {v1, v2}, Ljava/util/List;->contains(Ljava/lang/Object;)Z

    move-result v1

    if-nez v1, :cond_clear_second_done

    const/4 p0, 0x0

    iput-object p0, p2, Lcom/samsung/android/camera/core2/container/DeviceConfiguration;->n:Lcom/samsung/android/camera/core2/container/PicCbImgSizeConfig;

    :cond_clear_second_done
    invoke-static {p0}, Ljava/util/Optional;->ofNullable(Ljava/lang/Object;)Ljava/util/Optional;"""
    maker_base.write_text(pattern.sub(replacement, src, count=1))
    print("Patched MakerBase.smali in camera/customize.sh")

# Ensure PreviewAnimationLayerView.onPreviewSnapShotError invokes pending callback (e.g. 64MP resolution switch)
palv = next(cam_dir.glob("smali*/com/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView.smali"))
psrc = palv.read_text()
m_runnable = re.search(
    r'const-string v0, "onPreviewSnapShotError : ignored, preview animation was cancelled".*?'
    r'new-instance v0, (L[^;]+;)\s+const/4 v1, 0x1\s+invoke-direct \{v0, p0, v1\}, \1-><init>\(Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;I\)V.*?'
    r'(:cond_1\s+const/4 v0, 0x1\s+iput-boolean v0, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->e:Z.*?\.end method)',
    psrc,
    re.S,
)
assert m_runnable, "PreviewAnimationLayerView onPreviewSnapShotError block not found"
runnable_desc = m_runnable.group(1)
runnable_path = next(cam_dir.glob(f"smali*/{runnable_desc[1:-1]}.smali"))
m_cb_field = re.search(
    r'iget-object v\d+, v\d+, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->([a-zA-Z0-9_]+:(L[^;]+;))\s+if-eqz v\d+, :cond_\w+\s+invoke-interface \{v\d+\}, \2->c\(\)V',
    psrc,
)
assert m_cb_field, "PreviewAnimationLayerView callback field not found"
cb_field, cb_cls = m_cb_field.group(1), m_cb_field.group(2)

m_pres = re.search(
    r'iget-object p0, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->([a-zA-Z0-9_]+:L[^;]+;)\s+check-cast p0, (L[^;]+;)',
    psrc,
)
assert m_pres, "PreviewAnimationLayerView presenter field not found"
pres_field, pres_cls = m_pres.group(1), m_pres.group(2)
m_handler = re.search(
    rf'check-cast v\d+, {re.escape(pres_cls)}\s+iget-object [^,]+, v\d+, {re.escape(pres_cls)}->([a-zA-Z0-9_]+:Landroid/os/Handler;)',
    psrc,
)
assert m_handler, "PreviewAnimationLayerPresenter Handler field not found"
handler_field = m_handler.group(1)

if handler_field not in m_runnable.group(2):
    old_cond1 = m_runnable.group(2).removesuffix("\n.end method")
    new_cond1 = (
        ":cond_1\n"
        "    const/4 v0, 0x1\n\n"
        "    iput-boolean v0, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->e:Z\n\n"
        f"    new-instance v0, {runnable_desc}\n\n"
        "    const/4 v1, 0x2\n\n"
        f"    invoke-direct {{v0, p0, v1}}, {runnable_desc}-><init>(Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;I)V\n\n"
        f"    iget-object v1, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->{pres_field}\n\n"
        f"    check-cast v1, {pres_cls}\n\n"
        f"    iget-object v1, v1, {pres_cls}->{handler_field}\n\n"
        "    invoke-virtual {v1, v0}, Landroid/os/Handler;->post(Ljava/lang/Runnable;)Z\n\n"
        "    return-void"
    )
    palv.write_text(psrc.replace(old_cond1, new_cond1, 1))
    print("Patched PreviewAnimationLayerView.smali in camera/customize.sh")

rsrc = runnable_path.read_text()
if ":cond_snap_err_done" not in rsrc:
    r_anchor = f"    iget v0, p0, {runnable_desc}->a:I\n\n    packed-switch v0, :pswitch_data_0"
    assert r_anchor in rsrc, "run() dispatch not found in PreviewAnimationLayerView runnable"
    r_repl = (
        f"    iget v0, p0, {runnable_desc}->a:I\n\n"
        "    const/4 v1, 0x2\n\n"
        "    if-ne v0, v1, :cond_not_snap_err\n\n"
        f"    iget-object p0, p0, {runnable_desc}->b:Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;\n\n"
        f"    iget-object v0, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->{cb_field}\n\n"
        "    if-eqz v0, :cond_snap_err_done\n\n"
        f"    invoke-interface {{v0}}, {cb_cls}->c()V\n\n"
        "    const/4 v0, 0x0\n\n"
        f"    iput-object v0, p0, Lcom/sec/android/app/camera/layer/previewanimation/PreviewAnimationLayerView;->{cb_field}\n\n"
        "    :cond_snap_err_done\n"
        "    return-void\n\n"
        "    :cond_not_snap_err\n"
        "    packed-switch v0, :pswitch_data_0"
    )
    runnable_path.write_text(rsrc.replace(r_anchor, r_repl, 1))
    print(f"Patched {runnable_path.name} in camera/customize.sh")

# Use Surface instead of SurfaceView for PixelCopy preview snapshots (fixes error 3 on S21 HAL)
for smali in cam_dir.glob("smali*/*/*.smali"):
    usrc = smali.read_text()
    if "Landroid/view/PixelCopy;->request(Landroid/view/SurfaceView;" not in usrc:
        continue
    old_pc = (
        "    invoke-virtual {p1}, Landroid/view/Surface;->isValid()Z\n\n"
        "    move-result p1\n\n"
        "    if-nez p1, :cond_3\n\n"
        "    goto :goto_0\n\n"
        "    :cond_3\n"
        "    if-nez p2, :cond_4\n\n"
        "    invoke-static {p0, p3, p4, p5}, Landroid/view/PixelCopy;->request(Landroid/view/SurfaceView;Landroid/graphics/Bitmap;Landroid/view/PixelCopy$OnPixelCopyFinishedListener;Landroid/os/Handler;)V\n\n"
        "    return-void\n\n"
        "    :cond_4\n"
        "    invoke-static {p0, p2, p3, p4, p5}, Landroid/view/PixelCopy;->request(Landroid/view/SurfaceView;Landroid/graphics/Rect;Landroid/graphics/Bitmap;Landroid/view/PixelCopy$OnPixelCopyFinishedListener;Landroid/os/Handler;)V"
    )
    new_pc = (
        "    invoke-virtual {p1}, Landroid/view/Surface;->isValid()Z\n\n"
        "    move-result v0\n\n"
        "    if-nez v0, :cond_3\n\n"
        "    goto :goto_0\n\n"
        "    :cond_3\n"
        "    if-nez p2, :cond_4\n\n"
        "    invoke-static {p1, p3, p4, p5}, Landroid/view/PixelCopy;->request(Landroid/view/Surface;Landroid/graphics/Bitmap;Landroid/view/PixelCopy$OnPixelCopyFinishedListener;Landroid/os/Handler;)V\n\n"
        "    return-void\n\n"
        "    :cond_4\n"
        "    invoke-static {p1, p2, p3, p4, p5}, Landroid/view/PixelCopy;->request(Landroid/view/Surface;Landroid/graphics/Rect;Landroid/graphics/Bitmap;Landroid/view/PixelCopy$OnPixelCopyFinishedListener;Landroid/os/Handler;)V"
    )
    assert old_pc in usrc, f"PixelCopy SurfaceView block not found in {smali.name}"
    smali.write_text(usrc.replace(old_pc, new_pc, 1))
    print(f"Patched {smali.name} PixelCopy Surface fallback in camera/customize.sh")

# Compute 35mm equivalent focal length fallback when HAL omits originalFocalLengthIn35mmFilm*
scc = next(cam_dir.glob("smali*/com/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics.smali"))
ssrc = scc.read_text()
if "fallbackFocal35mm" not in ssrc:
    ssrc = scc.read_text()

    m_k = re.search(
        r'const-string v\d+, "samsung\.android\.lens\.info\.originalFocalLengthIn35mmFilm"\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'\s*invoke-direct \{[^}]+\}, Landroid/hardware/camera2/CameraCharacteristics\$Key;-><init>\(Ljava/lang/String;Ljava/lang/Class;\)V\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'\s*sput-object v\d+, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->([A-Za-z0-9_]+):Landroid/hardware/camera2/CameraCharacteristics\$Key;',
        ssrc,
    )
    m_l = re.search(
        r'const-string v\d+, "samsung\.android\.lens\.info\.originalFocalLengthIn35mmFilmFloat"\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'\s*const-class v\d+, Ljava/lang/Float;\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'\s*invoke-direct \{[^}]+\}, Landroid/hardware/camera2/CameraCharacteristics\$Key;-><init>\(Ljava/lang/String;Ljava/lang/Class;\)V\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'\s*sput-object v\d+, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->([A-Za-z0-9_]+):Landroid/hardware/camera2/CameraCharacteristics\$Key;',
        ssrc,
    )
    assert m_k and m_l, 'originalFocalLengthIn35mmFilm keys not found'
    k_field, l_field = m_k.group(1), m_l.group(1)

    pat_try = re.compile(
        r'    :try_start_0\n'
        r'    invoke-virtual \{p0, p1\}, Landroid/hardware/camera2/CameraCharacteristics;->get\(Landroid/hardware/camera2/CameraCharacteristics\$Key;\)Ljava/lang/Object;\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'    move-result-object p0\n'
        r'    :try_end_0\n'
        r'    \.catch Ljava/lang/Exception; \{:try_start_0 \.\. :try_end_0\} :catch_0\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'    return-object p0\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'    :catch_0\n'
        r'    move-exception p0\n'
        r'(?:\s*\.line \d+\n|\s*\n)*'
        r'    new-instance v2, Ljava/lang/StringBuilder;'
    )
    assert pat_try.search(ssrc), 'try/catch block in SemCameraCharacteristics.a not found'
    new_try = (
        '    :try_start_0\n'
        '    invoke-virtual {p0, p1}, Landroid/hardware/camera2/CameraCharacteristics;->get(Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;\n\n'
        '    move-result-object v2\n'
        '    :try_end_0\n'
        '    .catch Ljava/lang/Exception; {:try_start_0 .. :try_end_0} :catch_0\n\n'
        '    if-nez v2, :cond_focal_ret\n\n'
        '    invoke-static {p0, p1}, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->fallbackFocal35mm(Landroid/hardware/camera2/CameraCharacteristics;Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;\n\n'
        '    move-result-object v2\n\n'
        '    :cond_focal_ret\n'
        '    return-object v2\n\n'
        '    :catch_0\n'
        '    move-exception v3\n\n'
        '    invoke-static {p0, p1}, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->fallbackFocal35mm(Landroid/hardware/camera2/CameraCharacteristics;Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;\n\n'
        '    move-result-object v2\n\n'
        '    if-eqz v2, :cond_focal_err\n\n'
        '    return-object v2\n\n'
        '    :cond_focal_err\n'
        '    move-object p0, v3\n\n'
        '    new-instance v2, Ljava/lang/StringBuilder;'
    )
    ssrc = pat_try.sub(new_try, ssrc, count=1)

    helper = f'''
    .method private static fallbackFocal35mm(Landroid/hardware/camera2/CameraCharacteristics;Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;
        .locals 8

        const/4 v0, 0x0

        sget-object v1, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->{k_field}:Landroid/hardware/camera2/CameraCharacteristics$Key;

        if-eq p1, v1, :cond_is_focal

        sget-object v2, Lcom/samsung/android/camera/core2/local/vendorkey/SemCameraCharacteristics;->{l_field}:Landroid/hardware/camera2/CameraCharacteristics$Key;

        if-eq p1, v2, :cond_is_focal

        return-object v0

        :cond_is_focal
        sget-object v2, Landroid/hardware/camera2/CameraCharacteristics;->LENS_INFO_AVAILABLE_FOCAL_LENGTHS:Landroid/hardware/camera2/CameraCharacteristics$Key;

        invoke-virtual {{p0, v2}}, Landroid/hardware/camera2/CameraCharacteristics;->get(Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;

        move-result-object v2

        check-cast v2, [F

        if-eqz v2, :cond_ret_null

        array-length v3, v2

        if-lez v3, :cond_ret_null

        const/4 v3, 0x0

        aget v2, v2, v3

        sget-object v3, Landroid/hardware/camera2/CameraCharacteristics;->SENSOR_INFO_PHYSICAL_SIZE:Landroid/hardware/camera2/CameraCharacteristics$Key;

        invoke-virtual {{p0, v3}}, Landroid/hardware/camera2/CameraCharacteristics;->get(Landroid/hardware/camera2/CameraCharacteristics$Key;)Ljava/lang/Object;

        move-result-object v3

        check-cast v3, Landroid/util/SizeF;

        if-eqz v3, :cond_ret_null

        invoke-virtual {{v3}}, Landroid/util/SizeF;->getWidth()F

        move-result v4

        invoke-virtual {{v3}}, Landroid/util/SizeF;->getHeight()F

        move-result v3

        float-to-double v4, v4

        float-to-double v6, v3

        invoke-static {{v4, v5, v6, v7}}, Ljava/lang/Math;->hypot(DD)D

        move-result-wide v4

        double-to-float v3, v4

        const/4 v4, 0x0

        cmpl-float v4, v3, v4

        if-lez v4, :cond_ret_null

        const v4, 0x422d1104

        mul-float/2addr v2, v4

        div-float/2addr v2, v3

        if-ne p1, v1, :cond_ret_float

        invoke-static {{v2}}, Ljava/lang/Math;->round(F)I

        move-result v2

        invoke-static {{v2}}, Ljava/lang/Integer;->valueOf(I)Ljava/lang/Integer;

        move-result-object v0

        return-object v0

        :cond_ret_float
        invoke-static {{v2}}, Ljava/lang/Float;->valueOf(F)Ljava/lang/Float;

        move-result-object v0

        :cond_ret_null
        return-object v0
    .end method
    '''
    ssrc = ssrc + helper
    scc.write_text(ssrc)
    print("Patched SemCameraCharacteristics.smali 35mm focal length fallback in camera/customize.sh")
EOF
fi

# S26 document scan runs AI dewarp (task 0) and shadow removal (task 1) through
# midas_enhancedocumentscan. Targets without that model tree fail the whole
# task list, then SamsungCamera calls Bitmap.copy on the null result.
if [ -f "$WORK_DIR/system/system/priv-app/SamsungCamera/SamsungCamera.apk" ] && \
        [ ! -f "$WORK_DIR/vendor/etc/midas_enhancedocumentscan/configs/enhanced_doc_scan_config.json" ]; then
    DECODE_APK "system" "system/priv-app/SamsungCamera/SamsungCamera.apk"
    python3 - "$APKTOOL_DIR/system/priv-app/SamsungCamera/SamsungCamera.apk" << 'DOCSCAN_EOF'
import re, sys
from pathlib import Path

cam_dir = Path(sys.argv[1])

task_anchor = """    invoke-virtual {p0, v1}, Ljava/util/ArrayList;->forEach(Ljava/util/function/Consumer;)V

    new-instance p0, Ljava/lang/StringBuilder;

    const-string v1, "getSolutionIndexList : taskList = "
"""
drop_loops = "".join(
    f"""    const/16 v1, {hex(idx)}

    invoke-static {{v1}}, Ljava/lang/Integer;->valueOf(I)Ljava/lang/Integer;

    move-result-object v1

    :goto_monsterrom_drop_{idx}
    invoke-virtual {{v0, v1}}, Ljava/util/ArrayList;->remove(Ljava/lang/Object;)Z

    move-result v2

    if-nez v2, :goto_monsterrom_drop_{idx}

"""
    for idx in (1, 2, 20, 30, 32, 34, 35, 36, 37)
)
task_insert = f"""    invoke-virtual {{p0, v1}}, Ljava/util/ArrayList;->forEach(Ljava/util/function/Consumer;)V

{drop_loops}    const/4 v1, 0x0

    invoke-static {{v1}}, Ljava/lang/Integer;->valueOf(I)Ljava/lang/Integer;

    move-result-object v2

    invoke-virtual {{v0, v2}}, Ljava/util/ArrayList;->indexOf(Ljava/lang/Object;)I

    move-result v3

    if-ltz v3, :cond_monsterrom_dewarp

    const/16 v1, 0x10

    invoke-static {{v1}}, Ljava/lang/Integer;->valueOf(I)Ljava/lang/Integer;

    move-result-object v1

    invoke-virtual {{v0, v3, v1}}, Ljava/util/ArrayList;->set(ILjava/lang/Object;)Ljava/lang/Object;

    :cond_monsterrom_dewarp
    new-instance p0, Ljava/lang/StringBuilder;

    const-string v1, "getSolutionIndexList : taskList = "
"""
task_files = [p for p in cam_dir.glob("smali*/*/d.smali") if "getSolutionIndexList : taskList = " in p.read_text()]
assert len(task_files) == 1, f"expected one document-scan task list, found {task_files}"
task_src = task_files[0].read_text()
if ":goto_monsterrom_drop_35" not in task_src:
    assert task_src.count(task_anchor) == 1, "document-scan task-list anchor not unique"
    task_files[0].write_text(task_src.replace(task_anchor, task_insert, 1))
    print(f"Patched {task_files[0].name} document-scan task list in camera/customize.sh")

rectify_enum_file = cam_dir / "smali/com/sec/android/app/camera/scanner/multi/interfaces/f.smali"
assert rectify_enum_file.exists(), f"missing {rectify_enum_file}"
rectify_enum_src = rectify_enum_file.read_text()
rectify_enum_anchor = """    const/4 v8, 0x0

    filled-new-array {v9}, [I

    move-result-object v9

    const-string v4, "RECTIFY"
"""
rectify_enum_insert = """    const/4 v8, 0x0

    const/16 v9, 0x10

    filled-new-array {v9}, [I

    move-result-object v9

    const-string v4, "RECTIFY"
"""
if rectify_enum_insert not in rectify_enum_src:
    assert rectify_enum_src.count(rectify_enum_anchor) == 1, "RECTIFY enum anchor not unique"
    rectify_enum_file.write_text(rectify_enum_src.replace(rectify_enum_anchor, rectify_enum_insert, 1))
    print(f"Patched {rectify_enum_file.name} RECTIFY task index (0 -> 0x10) in camera/customize.sh")

filter_none_anchor = """    iget-object v7, v1, Lmg/h;->e:Landroid/graphics/Bitmap;

    iget-object v8, v1, Lmg/h;->d:Ljava/lang/String;

    invoke-static {v3, v7, v2, v8}, Log/c;->k(Landroid/content/Context;Landroid/graphics/Bitmap;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;
"""
filter_none_insert = """    iget-object v7, v1, Lmg/h;->e:Landroid/graphics/Bitmap;

    iget-object v8, v1, Lmg/h;->d:Ljava/lang/String;

    if-eqz v7, :cond_monsterrom_fallback_filter_none

    if-nez v8, :cond_monsterrom_save_filter_none

    :cond_monsterrom_fallback_filter_none
    iget-object v9, v1, Lmg/h;->g:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    invoke-virtual {v4, v9}, Lgg/c;->g(Lcom/sec/android/app/camera/scanner/multi/interfaces/a;)Lfg/k;

    move-result-object v9

    if-eqz v9, :cond_monsterrom_try_cropped

    iget-object v10, v9, Lfg/k;->b:Ljava/lang/String;

    if-nez v10, :cond_monsterrom_load_fallback

    :cond_monsterrom_try_cropped
    sget-object v9, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->ORIGINAL_CROPPED:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    iget-object v10, v1, Lmg/h;->g:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    invoke-virtual {v10}, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->b()Z

    move-result v10

    if-eqz v10, :cond_monsterrom_get_cropped

    sget-object v9, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->DRAFT_VIEW_ORIGINAL:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    :cond_monsterrom_get_cropped
    invoke-virtual {v4, v9}, Lgg/c;->g(Lcom/sec/android/app/camera/scanner/multi/interfaces/a;)Lfg/k;

    move-result-object v9

    if-eqz v9, :cond_monsterrom_skip_filter_none

    iget-object v10, v9, Lfg/k;->b:Ljava/lang/String;

    if-eqz v10, :cond_monsterrom_skip_filter_none

    :cond_monsterrom_load_fallback
    move-object v8, v10

    if-nez v7, :cond_monsterrom_save_filter_none

    const/4 v9, 0x0

    const/high16 v10, 0x3f800000    # 1.0f

    invoke-static {v9, v8, v10}, Log/a;->c(ILjava/lang/String;F)Landroid/graphics/Bitmap;

    move-result-object v7

    if-nez v7, :cond_monsterrom_save_filter_none

    :cond_monsterrom_skip_filter_none
    goto :goto_b

    :cond_monsterrom_save_filter_none
    invoke-static {v3, v7, v2, v8}, Log/c;->k(Landroid/content/Context;Landroid/graphics/Bitmap;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;
"""
filter_none_files = [p for p in cam_dir.glob("smali*/*/h.smali") if "handleScanResultWithoutFilter check size: " in p.read_text()]
assert len(filter_none_files) == 1, f"expected one scan-result handler, found {filter_none_files}"
filter_none_src = filter_none_files[0].read_text()
if ":cond_monsterrom_fallback_filter_none" not in filter_none_src:
    assert filter_none_src.count(filter_none_anchor) == 1, "filter-none fallback anchor not unique"
    filter_none_files[0].write_text(filter_none_src.replace(filter_none_anchor, filter_none_insert, 1))
    print(f"Patched {filter_none_files[0].name} filter-none fallback in camera/customize.sh")

scan_task_anchor = """    invoke-virtual {v3, v1}, Lgg/c;->g(Lcom/sec/android/app/camera/scanner/multi/interfaces/a;)Lfg/k;

    move-result-object v1

    invoke-static {v1}, Ljava/util/Objects;->requireNonNull(Ljava/lang/Object;)Ljava/lang/Object;

    iget-object v1, v1, Lfg/k;->b:Ljava/lang/String;

    goto :goto_0
"""
scan_task_insert = """    invoke-virtual {v3, v1}, Lgg/c;->g(Lcom/sec/android/app/camera/scanner/multi/interfaces/a;)Lfg/k;

    move-result-object v1

    if-eqz v1, :cond_monsterrom_fallback_src

    iget-object v1, v1, Lfg/k;->b:Ljava/lang/String;

    if-nez v1, :cond_monsterrom_have_src

    :cond_monsterrom_fallback_src
    iget-object v1, v0, Lmg/i;->d:Ljava/lang/String;

    :cond_monsterrom_have_src
    goto :goto_0
"""
scan_task_files = [p for p in cam_dir.glob("smali*/*/i.smali") if "processScanImage : originalBitmap is null, return." in p.read_text()]
assert len(scan_task_files) == 1, f"expected one ScanTask, found {scan_task_files}"
scan_task_src = scan_task_files[0].read_text()
if ":cond_monsterrom_fallback_src" not in scan_task_src:
    assert scan_task_src.count(scan_task_anchor) == 1, "ScanTask filter-none anchor not unique"
    scan_task_src = scan_task_src.replace(scan_task_anchor, scan_task_insert, 1)
    scan_task_files[0].write_text(scan_task_src)
    print(f"Patched {scan_task_files[0].name} ScanTask filter-none fallback in camera/customize.sh")

filter_null_anchor = """    if-nez v9, :cond_1a

    const-string v0, "processScanImage : modifiedBitmap is null, return."
"""
filter_null_insert = """    if-nez v9, :cond_1a

    iget-object v0, v2, Lmg/i;->f:Lcom/sec/android/app/camera/scanner/multi/interfaces/e;

    invoke-interface {v0}, Lcom/sec/android/app/camera/scanner/multi/interfaces/e;->a()Lcom/sec/android/app/camera/scanner/multi/interfaces/f;

    move-result-object v0

    invoke-virtual {v0}, Lcom/sec/android/app/camera/scanner/multi/interfaces/f;->e()Z

    move-result v0

    if-eqz v0, :cond_monsterrom_null_bitmap

    goto :cond_monsterrom_reload_bitmap

    :cond_monsterrom_reload_bitmap
    sget-object v0, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->ORIGINAL_FILTER_NONE:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    iget-object v3, v2, Lmg/i;->g:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    invoke-virtual {v3}, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->b()Z

    move-result v3

    if-eqz v3, :cond_monsterrom_get_filter_none

    sget-object v0, Lcom/sec/android/app/camera/scanner/multi/interfaces/a;->DRAFT_FILTER_NONE:Lcom/sec/android/app/camera/scanner/multi/interfaces/a;

    :cond_monsterrom_get_filter_none
    iget-object v3, v2, Lmg/i;->m:Lgg/c;

    invoke-virtual {v3, v0}, Lgg/c;->g(Lcom/sec/android/app/camera/scanner/multi/interfaces/a;)Lfg/k;

    move-result-object v0

    if-eqz v0, :cond_monsterrom_use_d

    iget-object v0, v0, Lfg/k;->b:Ljava/lang/String;

    if-nez v0, :cond_monsterrom_decode_bitmap

    :cond_monsterrom_use_d
    iget-object v0, v2, Lmg/i;->d:Ljava/lang/String;

    :cond_monsterrom_decode_bitmap
    if-eqz v0, :cond_monsterrom_null_bitmap

    iget v3, v2, Lmg/i;->e:I

    const/high16 v4, 0x3f800000    # 1.0f

    invoke-static {v3, v0, v4}, Log/a;->c(ILjava/lang/String;F)Landroid/graphics/Bitmap;

    move-result-object v9

    if-eqz v9, :cond_monsterrom_null_bitmap

    goto :cond_1a

    :cond_monsterrom_null_bitmap
    const-string v0, "processScanImage : modifiedBitmap is null, return."
"""
if ":cond_monsterrom_null_bitmap" not in scan_task_src:
    assert scan_task_src.count(filter_null_anchor) == 1, "ScanTask filter-null anchor not unique"
    scan_task_files[0].write_text(scan_task_src.replace(filter_null_anchor, filter_null_insert, 1))
    print(f"Patched {scan_task_files[0].name} filter-null fallback in camera/customize.sh")

copy_files = [p for p in cam_dir.rglob("*.smali") if "requestSingleScan SingleRectifyProcessor is null" in p.read_text()]
assert len(copy_files) == 1, f"expected one requestSingleScan runnable, found {copy_files}"
copy_src = copy_files[0].read_text()
if "requestSingleScan result bitmap is null" not in copy_src:
    copy_pat = re.compile(
        r'    monitor-exit p0\n'
        r'    :try_end_2\n'
        r'    \.catchall \{:try_start_2 \.\. :try_end_2\} :catchall_1\n\n'
        r'    invoke-virtual \{v1\}, Landroid/graphics/Bitmap;->isRecycled\(\)Z\n\n'
        r'    move-result p0\n\n'
        r'    if-nez p0, :(cond_\w+)\n\n'
        r'    invoke-virtual \{v1\}, Landroid/graphics/Bitmap;->recycle\(\)V\n\n'
        r'    :\1\n'
        r'    iget-object p0, v0, L[^;]+;->a:Landroid/graphics/Bitmap;\n\n'
        r'    sget-object v1, Landroid/graphics/Bitmap\$Config;->ARGB_8888:Landroid/graphics/Bitmap\$Config;\n\n'
        r'    invoke-virtual \{p0, v1, v6\}, Landroid/graphics/Bitmap;->copy\(Landroid/graphics/Bitmap\$Config;Z\)Landroid/graphics/Bitmap;\n\n'
        r'    move-result-object p0'
    )
    m_copy = copy_pat.search(copy_src)
    assert m_copy, "requestSingleScan Bitmap.copy anchor not found"
    cond_lbl = m_copy.group(1)
    copy_insert = (
        '    monitor-exit p0\n'
        '    :try_end_2\n'
        '    .catchall {:try_start_2 .. :try_end_2} :catchall_1\n\n'
        '    if-nez v2, :cond_monsterrom_scan\n\n'
        '    const-string p0, "ScanManager"\n\n'
        '    const-string v2, "requestSingleScan result bitmap is null"\n\n'
        '    invoke-static {p0, v2}, Landroid/util/Log;->e(Ljava/lang/String;Ljava/lang/String;)I\n\n'
        '    move-object v2, v1\n\n'
        '    :cond_monsterrom_scan\n'
        f'    if-eq v2, v1, :{cond_lbl}\n\n'
        '    invoke-virtual {v1}, Landroid/graphics/Bitmap;->isRecycled()Z\n\n'
        '    move-result p0\n\n'
        f'    if-nez p0, :{cond_lbl}\n\n'
        '    invoke-virtual {v1}, Landroid/graphics/Bitmap;->recycle()V\n\n'
        f'    :{cond_lbl}\n'
        '    sget-object v1, Landroid/graphics/Bitmap$Config;->ARGB_8888:Landroid/graphics/Bitmap$Config;\n\n'
        '    invoke-virtual {v2, v1, v6}, Landroid/graphics/Bitmap;->copy(Landroid/graphics/Bitmap$Config;Z)Landroid/graphics/Bitmap;\n\n'
        '    move-result-object p0'
    )
    copy_files[0].write_text(copy_src[:m_copy.start()] + copy_insert + copy_src[m_copy.end():])
    print(f"Patched {copy_files[0].name} requestSingleScan null bitmap in camera/customize.sh")

g_files = [p for p in cam_dir.glob("smali*/gg/g.smali") if "Lcom/sec/android/app/camera/scanner/multi/interfaces/f;" in p.read_text()]
assert len(g_files) == 1, f"expected one gg/g.smali, found {g_files}"
g_src = g_files[0].read_text()
g_anchor = (
    "    invoke-virtual {p0, v0}, Lgg/g;->k(Ljava/lang/String;)Lgg/c;\n\n"
    "    move-result-object v4\n\n"
    "    if-eqz v4, :cond_3\n\n"
    "    iget-object v4, v4, Lgg/c;->m:Ljava/util/EnumMap;"
)
g_insert = (
    "    invoke-virtual {p0, v0}, Lgg/g;->k(Ljava/lang/String;)Lgg/c;\n\n"
    "    move-result-object v4\n\n"
    "    if-eqz v4, :cond_3\n\n"
    "    if-eqz v3, :cond_3\n\n"
    "    iget-object v4, v4, Lgg/c;->m:Ljava/util/EnumMap;"
)
if "    if-eqz v3, :cond_3" not in g_src:
    assert g_src.count(g_anchor) == 1, "gg/g.smali null-guard anchor not unique"
    g_files[0].write_text(g_src.replace(g_anchor, g_insert, 1))
    print("Patched gg/g.smali null-guard in camera/customize.sh")

r_files = [p for p in cam_dir.glob("smali*/com/samsung/vcore/sum/core/channel/r.smali") if "updateSingleScanResult E : " in p.read_text()]
assert len(r_files) == 1, f"expected one channel/r.smali, found {r_files}"
r_src = r_files[0].read_text()
r_anchor = (
    "    if-nez v12, :cond_0\n\n"
    "    goto :goto_1\n\n"
    "    :cond_0\n"
    "    invoke-virtual {v10}, Lcom/sec/android/app/camera/scanner/multi/interfaces/f;->g()Z"
)
r_insert = (
    "    if-nez v12, :cond_0\n\n"
    "    goto :goto_1\n\n"
    "    :cond_0\n"
    "    if-eqz v10, :cond_3\n\n"
    "    invoke-virtual {v10}, Lcom/sec/android/app/camera/scanner/multi/interfaces/f;->g()Z"
)
if "    if-eqz v10, :cond_3" not in r_src:
    assert r_src.count(r_anchor) == 1, "channel/r.smali null-guard anchor not unique"
    r_files[0].write_text(r_src.replace(r_anchor, r_insert, 1))
    print("Patched channel/r.smali null-guard in camera/customize.sh")
DOCSCAN_EOF
fi

# Fix device model number in photo/video metadata
while IFS= read -r f; do
    HEX_PATCH "$f" "726f2e70726f647563742e6d6f64656c00" "726f2e626f6f742e656d2e6d6f64656c00"
done < <(grep -r -w -l "ro.product.model" "$WORK_DIR/vendor" | grep "camera")
HEX_PATCH "$WORK_DIR/system/system/lib/libstagefright.so" \
    "726f2e70726f647563742e6d6f64656c00" "726f2e626f6f742e656d2e6d6f64656c00"
HEX_PATCH "$WORK_DIR/system/system/lib64/libstagefright.so" \
    "726f2e70726f647563742e6d6f64656c00" "726f2e626f6f742e656d2e6d6f64656c00"

# Fix object capture
if [[ "$TARGET_OS_SINGLE_SYSTEM_IMAGE" == "essi" ]]; then
    if {
        [[ "$(GET_PROP "system" "ro.product.device")" =~ r0|g0|b0 ]] && \
            ! [[ "$(GET_PROP "vendor" "ro.product.vendor.device")" =~ r0|g0|b0 ]]
    } || {
        [[ "$(GET_PROP "system" "ro.product.device")" == "a56"* ]] && \
            [[ "$(GET_PROP "vendor" "ro.product.vendor.device")" != "a56"* ]]
    }; then
        HEX_PATCH "$WORK_DIR/system/system/lib64/libobjectcapture_jni.arcsoft.so" \
            "e503162a47020094e022009121008052e203162a" "8500805247020094e02200912100805282008052"
    elif ! [[ "$(GET_PROP "system" "ro.product.device")" =~ r0|g0|b0 ]] && \
            [[ "$(GET_PROP "vendor" "ro.product.vendor.device")" =~ r0|g0|b0 ]]; then
        HEX_PATCH "$WORK_DIR/system/system/lib64/libobjectcapture_jni.arcsoft.so" \
            "e503162a47020094e022009121008052e203162a" "4500805247020094e02200912100805242008052"
    elif [[ "$(GET_PROP "system" "ro.product.device")" != "a56"* ]] && \
            [[ "$(GET_PROP "vendor" "ro.product.vendor.device")" == "a56"* ]]; then
        HEX_PATCH "$WORK_DIR/system/system/lib64/libobjectcapture_jni.arcsoft.so" \
            "e503162a47020094e022009121008052e203162a" "c500805247020094e022009121008052c2008052"
    fi
fi

# Fix portrait mode
if [ -f "$WORK_DIR/vendor/lib64/libDualCamBokehCapture.camera.samsung.so" ]; then
    if grep -q "ro.build.flavor" "$WORK_DIR/vendor/lib64/libDualCamBokehCapture.camera.samsung.so" 2> /dev/null; then
        SET_PROP "system" "ro.build.flavor" "$(GET_PROP "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/build.prop" "ro.build.flavor")"
    elif grep -q "ro.product.name" "$WORK_DIR/vendor/lib64/libDualCamBokehCapture.camera.samsung.so" 2> /dev/null; then
        HEX_PATCH "$WORK_DIR/vendor/lib/libDualCamBokehCapture.camera.samsung.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        HEX_PATCH "$WORK_DIR/vendor/lib/liblivefocus_capture_engine.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        HEX_PATCH "$WORK_DIR/vendor/lib/liblivefocus_preview_engine.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        HEX_PATCH "$WORK_DIR/vendor/lib64/libDualCamBokehCapture.camera.samsung.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        HEX_PATCH "$WORK_DIR/vendor/lib64/liblivefocus_capture_engine.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        HEX_PATCH "$WORK_DIR/vendor/lib64/liblivefocus_preview_engine.so" \
            "726f2e70726f647563742e6e616d6500" "726f2e756e6963612e63616d65726100"
        LOG "- Patching /system/system/etc/selinux/plat_property_contexts"
        EVAL "echo \"ro.unica.camera u:object_r:build_prop:s0 exact string\" >> \"$WORK_DIR/system/system/etc/selinux/plat_property_contexts\""
        SET_PROP "system" "ro.unica.camera" "$(GET_PROP "$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/build.prop" "ro.product.system.name")"
    fi
fi

# Enable camera cutout protection
# Skip patch if SystemUI RRO exists
if [ ! "$(find "$WORK_DIR/product/overlay" -maxdepth 1 -type f -name "SystemUI*" 2> /dev/null)" ]; then
    if [[ "$SOURCE_CAMERA_SUPPORT_CUTOUT_PROTECTION" != "$TARGET_CAMERA_SUPPORT_CUTOUT_PROTECTION" ]]; then
        DECODE_APK "system_ext" "priv-app/SystemUI/SystemUI.apk"
        if $TARGET_CAMERA_SUPPORT_CUTOUT_PROTECTION; then
            LOG "- Enabling camera cutout protection"
        else
            LOG "- Disabling camera cutout protection"
        fi
        EVAL "sed -i \"s/config_enableDisplayCutoutProtection\\\">$SOURCE_CAMERA_SUPPORT_CUTOUT_PROTECTION/config_enableDisplayCutoutProtection\\\">$TARGET_CAMERA_SUPPORT_CUTOUT_PROTECTION/\" \"$APKTOOL_DIR/system_ext/priv-app/SystemUI/SystemUI.apk/res/values/bools.xml\""
    fi
fi

unset SOURCE_FIRMWARE_PATH TARGET_FIRMWARE_PATH \
    SOURCE_CAMERA_CONFIG_ACTION_CLASSIFIER TARGET_CAMERA_CONFIG_ACTION_CLASSIFIER \
    SOURCE_CAMERA_CONFIG_GPPM_SOLUTIONS TARGET_CAMERA_CONFIG_GPPM_SOLUTIONS \
    SOURCE_GALLERY_CONFIG_PET_CLUSTER_VERSION TARGET_GALLERY_CONFIG_PET_CLUSTER_VERSION \
    SOURCE_SAIV_CONFIG_ARDOODLE_LIB TARGET_SAIV_CONFIG_ARDOODLE_LIB \
    SOURCE_CAMERA_CONFIG_VENDOR_LIB_INFO TARGET_CAMERA_CONFIG_VENDOR_LIB_INFO \
    SOURCE_CAMERA_DOCUMENTSCAN_SOLUTIONS TARGET_CAMERA_DOCUMENTSCAN_SOLUTIONS
unset -f _LOG LOG_MISSING_PATCHES
