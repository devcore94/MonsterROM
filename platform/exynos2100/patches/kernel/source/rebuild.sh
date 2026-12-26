#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: $0 <Android clang-r596125 directory> <output directory>" >&2
    exit 1
fi

TOOLCHAIN="$(realpath -e "$1")"
mkdir -p "$2"
OUT="$(realpath -e "$2")"
export PATH="$TOOLCHAIN/bin:$PATH"

VERSION="$("$TOOLCHAIN/bin/clang" --version)"
if [[ "$VERSION" != *"15682573"*"r596125"*"clang version 22.0.2"* ]]; then
    echo "This kernel uses Android clang-r596125 (build 15682573)." >&2
    exit 1
fi

UPSTREAM="${FLOPPY_SOURCE:-https://github.com/aaronthetechie1/flop_exynos2100_kernel-5.10.git}"
REF="${FLOPPY_REF:-refs/heads/monsterrom-oneui95}"
if [[ -d "$UPSTREAM" ]]; then
    UPSTREAM="$(realpath -e "$UPSTREAM")"
fi

REVISION="${FLOPPY_REV:-$(git ls-remote "$UPSTREAM" "$REF" | cut -f1 | head -n 1)}"
if [[ -z "$REVISION" ]]; then
    echo "Failed to resolve latest revision from $UPSTREAM ($REF)." >&2
    exit 1
fi

BUILD="$(mktemp -d "$OUT/.floppy.XXXXXXXX")"
trap 'rm -rf -- "$BUILD"' EXIT
if ! command -v python >/dev/null 2>&1; then
    mkdir -p "$BUILD/bin"
    ln -sf "$(command -v python3)" "$BUILD/bin/python"
    export PATH="$BUILD/bin:$PATH"
fi
git init -q "$BUILD/src"
cd "$BUILD/src"
git fetch --quiet --no-tags --depth=1 "$UPSTREAM" "$REVISION"
git checkout -q --detach "$REVISION"

export SKIP_FIPS_CRYPTO_INTEGRITY=1
export SKIP_EXYNOS_FMP_INTEGRITY=1
export PLATFORM_VERSION=12
export ANDROID_MAJOR_VERSION=s
export TARGET_SOC=universal2100
export LOCALVERSION= KBUILD_BUILD_USER=MonsterROM KBUILD_BUILD_HOST=exynos2100 KBUILD_BUILD_VERSION=1
KBUILD_BUILD_TIMESTAMP="$(LC_ALL=C date -u -d "@$(git show -s --format=%ct HEAD)" '+%a %b %e %T UTC %Y')"
export KBUILD_BUILD_TIMESTAMP

ARGS=(
    ARCH=arm64
    LLVM=1
    LLVM_IAS=1
    CC=clang
    CROSS_COMPILE=aarch64-linux-gnu-
    CROSS_COMPILE_ARM32=arm-linux-gnueabi-
    O="$BUILD/obj"
)
make "${ARGS[@]}" vendor/exynos2100-perf_defconfig vendor/unified.config ksunext.config oneui95-exynos2100.config
make "${ARGS[@]}" olddefconfig
grep -Fxq 'CONFIG_FAKE_UNAME_5_15=y' "$BUILD/obj/.config"
grep -Fxq 'CONFIG_KSU_NEXT=y' "$BUILD/obj/.config"
grep -Fxq 'CONFIG_MALI_MIDGARD_R54P1=m' "$BUILD/obj/.config"
make "${ARGS[@]}" -j"${JOBS:-$(nproc)}" Image modules dtbs

gzip -9nc "$BUILD/obj/arch/arm64/boot/Image" > "$BUILD/Image.gz"
make "${ARGS[@]}" \
    INSTALL_MOD_STRIP="--strip-debug --keep-section=.ARM.attributes" \
    INSTALL_MOD_PATH="$BUILD/mod_out" \
    modules_install

MOD_VER_DIR="$(find "$BUILD/mod_out/lib/modules" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
bash "$BUILD/src/kernel_build/scripts/gen_modules_load.sh" "$MOD_VER_DIR" "$BUILD/modules.load" "$BUILD/src"
grep -Ev '^(mali_kbase_r38p0|mali_kbase_r38p1|mali_kbase_r49p1)\.ko$' "$BUILD/modules.load" > "$BUILD/modules.load.filtered"
mv -f "$BUILD/modules.load.filtered" "$BUILD/modules.load"

python3 "$BUILD/src/kernel_build/dtb/mkdtboimg.py" create "$BUILD/dtb.img" \
    --custom0=0x00000000 --custom1=0xff000000 --version=0 --page_size=2048 \
    "$BUILD/obj/arch/arm64/boot/dts/exynos/exynos2100.dtb"

DTBO_OUTS=()
for target in o1s t2s p3s r9s; do
    python3 "$BUILD/src/kernel_build/dtb/mkdtboimg.py" cfg_create "$BUILD/dtbo-$target.img" \
        "$BUILD/src/kernel_build/dtconfigs/$target.cfg" \
        -d "$BUILD/obj/arch/arm64/boot/dts/exynos/$target"
    DTBO_OUTS+=("$BUILD/dtbo-$target.img")
done

mkdir -p "$OUT/vendor/lib/modules"
rm -f "$OUT/vendor/lib/modules/"*.ko
find "$BUILD/mod_out" -type f -name '*.ko' -exec install -m 644 {} "$OUT/vendor/lib/modules/" \;
rm -f "$OUT/dtbo.img"
install -m 644 "$BUILD/obj/Module.symvers" "$BUILD/Image.gz" "$BUILD/dtb.img" "${DTBO_OUTS[@]}" "$BUILD/modules.load" "$OUT/"
printf '%s\n' "$REVISION" > "$OUT/.rev"
