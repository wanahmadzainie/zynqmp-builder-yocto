#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${PROJECT_DIR}/scripts/lib/oe-env.sh"

QUICK=0
if [ "${1:-}" = "--quick" ]; then
    QUICK=1
elif [ "$#" -gt 0 ]; then
    echo "Usage: $0 [--quick]" >&2
    exit 2
fi

zcu106_init_oe_env "${PROJECT_DIR}"

echo "Checking shell/Python script syntax..."
bash -n "${PROJECT_DIR}/scripts/"*.sh "${PROJECT_DIR}/scripts/lib/"*.sh
python3 -m py_compile "${PROJECT_DIR}/scripts/"*.py

if [ "${QUICK}" -eq 1 ]; then
    echo "Running quick BitBake parse check..."
    bitbake -p
else
    # Run yocto-check-layer in an isolated temporary build dir under build/
    # so shared sstate/downloads are reused without mutating build/conf/.
    CHK_BUILD="$(mktemp -d "${BUILD_DIR}/.check-layer-XXXXXX")"
    cleanup() {
        rm -rf "${CHK_BUILD}"
    }
    trap cleanup EXIT

    set +euo pipefail
    # shellcheck disable=SC1091
    source "${PROJECT_DIR}/layers/poky/oe-init-build-env" "${CHK_BUILD}" > /dev/null
    set -euo pipefail

    cat << EOF_CONF >> "${CHK_BUILD}/conf/local.conf"
MACHINE = "qemux86-64"
DISTRO = "poky"
DL_DIR = "${PROJECT_DIR}/downloads"
SSTATE_DIR = "${PROJECT_DIR}/sstate-cache"
LICENSE_FLAGS_ACCEPTED += "xilinx"
SKIP_META_VIRT_SANITY_CHECK = "1"
# Mask upstream rel-v2026.1 multimedia/libmetal world recipes with missing providers
BBMASK += "meta-xilinx-multimedia/recipes-multimedia/gstreamer/gstreamer1\.0-plugins-bad_1\.22\.%"
BBMASK += "meta-xilinx-multimedia/recipes-multimedia/gstreamer/gst-perf"
BBMASK += "meta-xilinx.*/recipes-core/packagegroups/packagegroup-xilinx-gstreamer"
BBMASK += "meta-xilinx-core/dynamic-layers/openamp-layer/recipes-openamp/libmetal/libmetal-demo-remote\.bb"
EOF_CONF

    DEPS=(
        "${PROJECT_DIR}/layers/meta-openembedded/meta-oe"
        "${PROJECT_DIR}/layers/meta-openembedded/meta-python"
        "${PROJECT_DIR}/layers/meta-openembedded/meta-networking"
        "${PROJECT_DIR}/layers/meta-openembedded/meta-filesystems"
        "${PROJECT_DIR}/layers/meta-virtualization"
        "${PROJECT_DIR}/layers/meta-arm/meta-arm-toolchain"
        "${PROJECT_DIR}/layers/meta-arm/meta-arm"
        "${PROJECT_DIR}/layers/meta-openamp"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-microblaze"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-core"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-standalone"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-standalone-sdt"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-bsp"
        "${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-multimedia"
        "${PROJECT_DIR}/layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-core"
        "${PROJECT_DIR}/layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-bsp"
    )

    echo "Running yocto-check-layer on meta-zcu106-hsm-bsp..."
    yocto-check-layer --no-auto-dependency --dependency "${DEPS[@]}" -- \
        "${PROJECT_DIR}/layers/meta-zcu106-hsm-bsp"

    echo "Running yocto-check-layer on meta-zcu106-hsm..."
    yocto-check-layer --no-auto-dependency \
        --dependency "${DEPS[@]}" "${PROJECT_DIR}/layers/meta-zcu106-hsm-bsp" -- \
        "${PROJECT_DIR}/layers/meta-zcu106-hsm"
fi

DEPLOY_DIR="${BUILD_DIR}/tmp/deploy/images/zynqmp-zcu106-hsm-multidomain"
BOOTBIN="${DEPLOY_DIR}/boot.bin"
BOOTGEN="$(find "${BUILD_DIR}/tmp/work" -name bootgen \( -type f -o -type l \) 2>/dev/null | head -n 1 || true)"
if [ -f "${BOOTBIN}" ] && [ -x "${BOOTGEN}" ]; then
    echo "Verifying signed BOOT.bin via bootgen..."
    "${BOOTGEN}" -arch zynqmp -verify "${BOOTBIN}"
fi

FIT_CHECK="$(find "${BUILD_DIR}/tmp/work" -name fit_check_sign \( -type f -o -type l \) 2>/dev/null | head -n 1 || true)"
UBOOT_DTB="${DEPLOY_DIR}/u-boot.dtb"
if [ -f "${UBOOT_DTB}" ] && [ -x "${FIT_CHECK}" ]; then
    for fit in "${DEPLOY_DIR}"/zcu106-hsm-image*.image.ub; do
        [ -f "${fit}" ] || continue
        echo "Verifying FIT signature on $(basename "${fit}")..."
        "${FIT_CHECK}" -f "${fit}" -k "${UBOOT_DTB}"
    done
fi

echo "ALL LAYER AND SYNTAX CHECKS PASSED."
