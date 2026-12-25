#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${PROJECT_DIR}/scripts/lib/oe-env.sh"

QUICK=0
REQUIRE_ARTIFACTS=0
for arg in "$@"; do
    case "${arg}" in
        --quick) QUICK=1 ;;
        --require-artifacts) REQUIRE_ARTIFACTS=1 ;;
        *)
            echo "Usage: $0 [--quick] [--require-artifacts]" >&2
            exit 2
            ;;
    esac
done

zcu106_init_oe_env "${PROJECT_DIR}"

echo "Checking shell/Python script syntax..."
bash -n "${PROJECT_DIR}/entrypoint.sh" "${PROJECT_DIR}/scripts/"*.sh "${PROJECT_DIR}/scripts/lib/"*.sh
sh -n "${PROJECT_DIR}/layers/meta-zcu106-hsm/recipes-core/r5-demo-scripts/files/r5-freertos-demo.sh" \
      "${PROJECT_DIR}/layers/meta-zcu106-hsm/recipes-core/meta/files/r5-freertos.sh"
if command -v shellcheck >/dev/null 2>&1; then
    echo "Running shellcheck..."
    shellcheck -x "${PROJECT_DIR}/entrypoint.sh" "${PROJECT_DIR}/scripts/"*.sh \
        "${PROJECT_DIR}/layers/meta-zcu106-hsm/recipes-core/r5-demo-scripts/files/r5-freertos-demo.sh"
    shellcheck -s bash "${PROJECT_DIR}/scripts/lib/oe-env.sh"
    shellcheck -s sh "${PROJECT_DIR}/layers/meta-zcu106-hsm/recipes-core/meta/files/r5-freertos.sh"
fi
python3 -m py_compile \
    "${PROJECT_DIR}/scripts/"*.py \
    "${PROJECT_DIR}/layers/meta-zcu106-hsm/scripts/lib/wic/plugins/source/rawcopy_verity.py"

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
SYSROOT_COMP="${BUILD_DIR}/tmp/sysroots-components/x86_64"
BOOTGEN="${SYSROOT_COMP}/bootgen-native/usr/bin/bootgen"
if [ ! -x "${BOOTGEN}" ]; then
    BOOTGEN="$(find "${BUILD_DIR}/tmp/work" -name bootgen \( -type f -o -type l \) 2>/dev/null | head -n 1 || true)"
fi
if [ -f "${BOOTBIN}" ] && [ -x "${BOOTGEN}" ]; then
    echo "Verifying signed BOOT.bin via bootgen..."
    "${BOOTGEN}" -arch zynqmp -verify "${BOOTBIN}"
elif [ "${REQUIRE_ARTIFACTS}" -eq 1 ]; then
    echo "Error: missing boot.bin or bootgen for --require-artifacts." >&2
    exit 1
else
    echo "SKIP: bootgen -verify (missing boot.bin or bootgen in ${BUILD_DIR})."
fi

FIT_CHECK="${SYSROOT_COMP}/u-boot-tools-xlnx-native/usr/bin/fit_check_sign"
if [ ! -x "${FIT_CHECK}" ]; then
    FIT_CHECK="$(find "${BUILD_DIR}/tmp/work" -name fit_check_sign \( -type f -o -type l \) 2>/dev/null | head -n 1 || true)"
fi
UBOOT_DTB="${DEPLOY_DIR}/u-boot.dtb"
FIT_VERIFIED=0
if [ -f "${UBOOT_DTB}" ] && [ -x "${FIT_CHECK}" ]; then
    FIT_FILES=()
    for fit in "${DEPLOY_DIR}"/zcu106-hsm-image*.rootfs.image.ub; do
        [ -f "${fit}" ] && FIT_FILES+=("${fit}")
    done
    if [ "${#FIT_FILES[@]}" -eq 0 ]; then
        for fit in "${DEPLOY_DIR}"/zcu106-hsm-image*.image.ub; do
            [ -f "${fit}" ] && FIT_FILES+=("${fit}")
        done
    fi
    for fit in "${FIT_FILES[@]}"; do
        echo "Verifying FIT signature on $(basename "${fit}")..."
        "${FIT_CHECK}" -f "${fit}" -k "${UBOOT_DTB}"
        FIT_VERIFIED=$((FIT_VERIFIED + 1))
    done
fi
if [ "${FIT_VERIFIED}" -eq 0 ]; then
    if [ "${REQUIRE_ARTIFACTS}" -eq 1 ]; then
        echo "Error: missing u-boot.dtb, fit_check_sign, or image.ub for --require-artifacts." >&2
        exit 1
    fi
    echo "SKIP: fit_check_sign (missing u-boot.dtb, fit_check_sign, or image.ub in ${BUILD_DIR})."
fi

PROD_MANIFEST="${DEPLOY_DIR}/zcu106-hsm-image-zynqmp-zcu106-hsm-multidomain.rootfs.manifest"
if [ -f "${PROD_MANIFEST}" ]; then
    if grep -Eq '^(openssl-ossl-module-legacy|busybox-udhcpc) ' "${PROD_MANIFEST}"; then
        echo "Error: forbidden package found in production manifest (${PROD_MANIFEST})." >&2
        exit 1
    fi
    echo "Verified production manifest excludes legacy OpenSSL and udhcpc."
fi

echo "ALL LAYER AND SYNTAX CHECKS PASSED."
