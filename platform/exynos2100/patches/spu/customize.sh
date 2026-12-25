# init.exynos2100.rc mounts the SPU partition on /spu. The system root is
# read-only, so the mount point has to exist in the image.
LOG "- Adding /spu mount point"
EVAL "mkdir -p \"$WORK_DIR/system/spu\"" || return 1
SET_METADATA "system" "spu" 0 0 755 "u:object_r:spu_file:s0"
