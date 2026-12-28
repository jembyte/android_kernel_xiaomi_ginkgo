#!/usr/bin/env bash
#
# Copyright (C) 2023 Edwiin Kusuma Jaya (ryuzenn)
#
# Simple Local Kernel Build Script
#
# Configured for Redmi Note 8 / ginkgo custom kernel source
#
# Setup build env with akhilnarang/scripts repo
#
# Use this script on root of kernel directory

set -euo pipefail

SECONDS=0 # builtin bash timer

LOCAL_DIR="$HOME"
TC_DIR="${LOCAL_DIR}/toolchain"
CLANG_DIR="${TC_DIR}/clang-rastamod"
GCC_64_DIR="${TC_DIR}/aarch64-linux-android-4.9"
GCC_32_DIR="${TC_DIR}/arm-linux-androideabi-4.9"
AK3_DIR="${LOCAL_DIR}/AnyKernel3"
DEFCONFIG="vendor/ginkgo-perf_defconfig"
DEFCONFIG_PATH="arch/arm64/configs/${DEFCONFIG}"

IS_KSU=false
IS_A11=false

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Options:
  -k, --ksu    Enable KernelSU-Next support
  -a, --a11    Build for Android 11 (A11)
  -h, --help   Show this help message and exit

Examples:
  $(basename "$0")             # Standard AOSP build
  $(basename "$0") -k          # AOSP build with KernelSU-Next
  $(basename "$0") -a          # AOSP A11 build
  $(basename "$0") -k -a       # AOSP A11 build with KernelSU-Next
EOF
}

# Parse command-line arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -k|--ksu)
            IS_KSU=true
            shift
            ;;
        -a|--a11)
            IS_A11=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown option '$1'"
            echo
            usage
            exit 1
            ;;
    esac
done

# Build output zip filename
DATE="$(TZ=Asia/Jakarta date +"%Y%m%d-%H%M")"
ZIP_BASE="RyzenKernel-AOSP"
[[ "${IS_A11}" == true ]] && ZIP_BASE+="-A11"
ZIP_BASE+="-Ginkgo"
[[ "${IS_KSU}" == true ]] && ZIP_BASE+="-KSU"
ZIPNAME="${ZIP_BASE}-${DATE}.zip"

export PATH="${CLANG_DIR}/bin:${PATH}"
export LD_LIBRARY_PATH="${CLANG_DIR}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export KBUILD_BUILD_USER="EdwiinKJ"
export KBUILD_BUILD_HOST="RastaMod69"
export KBUILD_BUILD_VERSION="1"
export LOCALVERSION="${LOCALVERSION:-}"

MAKE_ARGS=(
    ARCH=arm64
    CC=clang
    LD=ld.lld
    AR=llvm-ar
    AS=llvm-as
    NM=llvm-nm
    OBJCOPY=llvm-objcopy
    OBJDUMP=llvm-objdump
    STRIP=llvm-strip
    CROSS_COMPILE=aarch64-linux-android-
    CROSS_COMPILE_COMPAT=arm-linux-gnueabi-
    CLANG_TRIPLE=aarch64-linux-gnu-
)

clone_if_missing() {
    local dir="$1"
    local branch="$2"
    local repo="$3"
    local name="$4"

    if [[ ! -d "${dir}" ]]; then
        echo "${name} not found! Cloning to ${dir}..."
        if ! git clone --depth=1 -b "${branch}" "${repo}" "${dir}"; then
            echo "Cloning ${name} failed! Aborting..."
            exit 1
        fi
    fi
}

cleanup_defconfig() {
    if [[ -f "${DEFCONFIG_PATH}" ]]; then
        git restore "${DEFCONFIG_PATH}" 2>/dev/null || true
    fi
}

# Ensure defconfig is restored on exit (including errors)
trap cleanup_defconfig EXIT

# Check and clone toolchains if missing
clone_if_missing "${CLANG_DIR}" "clang-21.0" "https://gitlab.com/kutemeikito/rastamod69-clang.git" "Clang"
clone_if_missing "${GCC_64_DIR}" "lineage-19.1" "https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_aarch64_aarch64-linux-android-4.9.git" "GCC 64-bit"
clone_if_missing "${GCC_32_DIR}" "lineage-19.1" "https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_arm_arm-linux-androideabi-4.9.git" "GCC 32-bit"

# Configure KernelSU-Next
if [[ "${IS_KSU}" == true ]]; then
    #echo -e "\nCleanup KernelSU first on local build...\n"
    #rm -rf KernelSU drivers/kernelsu

    echo -e "\nKSU Support enabled, setting up KernelSU-Next...\n"
    #curl -kLSs "https://raw.githubusercontent.com/jembyte/KernelSU-Next/next/kernel/setup.sh" | bash -s next
    sed -i 's/CONFIG_KSU=n/CONFIG_KSU=y/g' "${DEFCONFIG_PATH}"
    sed -i 's/CONFIG_LOCALVERSION="-RyzenKernel"/CONFIG_LOCALVERSION="-RyzenKernel-KSU"/g' "${DEFCONFIG_PATH}"
else
    echo -e "\nKernelSU disabled, skipping setup.\n"
fi

# Configure Android 11 (A11) adjustments
if [[ "${IS_A11}" == true ]]; then
    echo -e "\nAndroid 11 (A11) mode enabled, disabling CONFIG_MSM_CAMERA_BOOTCLOCK_TIMESTAMP...\n"
    sed -i 's/CONFIG_MSM_CAMERA_BOOTCLOCK_TIMESTAMP=y/# CONFIG_MSM_CAMERA_BOOTCLOCK_TIMESTAMP is not set/g' "${DEFCONFIG_PATH}"
fi

# Compile kernel
mkdir -p out
make O=out ARCH=arm64 "${DEFCONFIG}"

echo -e "\nStarting compilation...\n"
make -j"$(nproc --all)" O=out "${MAKE_ARGS[@]}" \
    Image.gz-dtb \
    dtbo.img

# Package AnyKernel3 zip if build succeeded
if [[ -f "out/arch/arm64/boot/Image.gz-dtb" && -f "out/arch/arm64/boot/dtbo.img" ]]; then
    echo -e "\nKernel compiled successfully! Zipping up...\n"
    cleanup_defconfig

    if [[ -d "${AK3_DIR}" ]]; then
        cp -r "${AK3_DIR}" AnyKernel3
    elif ! git clone -q https://github.com/jembyte/AnyKernel3.git AnyKernel3; then
        echo -e "\nAnyKernel3 repo not found locally and cloning failed! Aborting..."
        exit 1
    fi

    cp out/arch/arm64/boot/Image.gz-dtb AnyKernel3/
    cp out/arch/arm64/boot/dtbo.img AnyKernel3/
    rm -f "${ZIPNAME}"

    (
        cd AnyKernel3
        git checkout main &>/dev/null || true
        zip -r9 "../${ZIPNAME}" ./* -x '*.git*' README.md '*placeholder'
    )

    rm -rf AnyKernel3 out/arch/arm64/boot

    echo -e "======================================="
    echo -e "░█▀▀█ █──█ ▀▀█ █▀▀ █▀▀▄ "
    echo -e "░█▄▄▀ █▄▄█ ▄▀─ █▀▀ █──█ "
    echo -e "░█─░█ ▄▄▄█ ▀▀▀ ▀▀▀ ▀──▀ "
    echo -e " "
    echo -e "░█─▄▀ █▀▀ █▀▀█ █▀▀▄ █▀▀ █── "
    echo -e "░█▀▄─ █▀▀ █▄▄▀ █──█ █▀▀ █── "
    echo -e "░█─░█ ▀▀▀ ▀─▀▀ ▀──▀ ▀▀▀ ▀▀▀ "
    echo -e "======================================="
    echo -e "Completed in $((SECONDS / 60)) minute(s) and $((SECONDS % 60)) second(s)!"
    echo -e "Zip: ${ZIPNAME}"

    echo "Moving zip into home directory..."
    mv -f "${ZIPNAME}" "${LOCAL_DIR}/"
    echo -e "======================================="
else
    echo -e "\nCompilation failed!"
    exit 1
fi
