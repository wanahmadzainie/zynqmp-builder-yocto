#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"

set +u
# shellcheck disable=SC1091
source "${PROJECT_DIR}/layers/poky/oe-init-build-env" "${BUILD_DIR}" > /dev/null
set -u

cat << 'EOF_BBL' > "${BUILD_DIR}/conf/bblayers.conf"
POKY_BBLAYERS_CONF_VERSION = "2"

BBPATH = "${TOPDIR}"
BBFILES ?= ""

BBLAYERS ?= " \
  ${TOPDIR}/../layers/poky/meta \
  ${TOPDIR}/../layers/poky/meta-poky \
  ${TOPDIR}/../layers/meta-openembedded/meta-oe \
  ${TOPDIR}/../layers/meta-openembedded/meta-python \
  ${TOPDIR}/../layers/meta-openembedded/meta-networking \
  ${TOPDIR}/../layers/meta-openembedded/meta-filesystems \
  ${TOPDIR}/../layers/meta-virtualization \
  ${TOPDIR}/../layers/meta-arm/meta-arm-toolchain \
  ${TOPDIR}/../layers/meta-arm/meta-arm \
  ${TOPDIR}/../layers/meta-openamp \
  ${TOPDIR}/../layers/meta-xilinx/meta-microblaze \
  ${TOPDIR}/../layers/meta-xilinx/meta-xilinx-core \
  ${TOPDIR}/../layers/meta-xilinx/meta-xilinx-standalone \
  ${TOPDIR}/../layers/meta-xilinx/meta-xilinx-standalone-sdt \
  ${TOPDIR}/../layers/meta-xilinx/meta-xilinx-bsp \
  ${TOPDIR}/../layers/meta-xilinx/meta-xilinx-multimedia \
  ${TOPDIR}/../layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-core \
  ${TOPDIR}/../layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-bsp \
  ${TOPDIR}/../layers/meta-zcu106-hsm \
  "
EOF_BBL

if ! grep -q "zynqmp-zcu106-hsm-multidomain" "${BUILD_DIR}/conf/local.conf"; then
    cat << 'EOF_LOCAL' >> "${BUILD_DIR}/conf/local.conf"

# Persistent download and shared-state caches
DL_DIR = "${TOPDIR}/../downloads"
SSTATE_DIR = "${TOPDIR}/../sstate-cache"

# Resource tuning
BB_NUMBER_THREADS ?= "6"
PARALLEL_MAKE ?= "-j 6"

# Required Xilinx license and layer sanity checks
LICENSE_FLAGS_ACCEPTED += "xilinx"
SKIP_META_VIRT_SANITY_CHECK = "1"
SKIP_META_SECURITY_SANITY_CHECK = "1"
SKIP_META_TPM_SANITY_CHECK = "1"

# --- ZCU106 PQC HSM Multidomain (A53 Linux + R5F0 FreeRTOS OpenAMP + QEMU) ---
MACHINE = "zynqmp-zcu106-hsm-multidomain"
DISTRO = "poky"
DISTRO_FEATURES:append = " openamp"
ENABLE_OPENAMP_DTSI = "2"
PREFERRED_PROVIDER_openamp-fw-echo-testd = "openamp-fw-echo-testd-freertos"

# Enable AMD multi-arch QEMU boot (MicroBlaze PMU + AArch64 APU + Cortex-R5 RPU)
XILINX_QEMUBOOT = "1"
QB_SLIRP_OPT:forcevariable = "-netdev user,id=net0,hostfwd=tcp:0.0.0.0:2222-:22,hostfwd=tcp:0.0.0.0:2345-:2345,hostfwd=tcp:0.0.0.0:1534-:1534"
PACKAGECONFIG:remove:pn-qemu-xilinx-system-native = "virglrenderer epoxy"
PACKAGECONFIG:remove:pn-qemu-xilinx-native = "virglrenderer epoxy sdl"
PACKAGECONFIG:remove:pn-qemu-system-native = "virglrenderer epoxy sdl"

# Prototyping & debugging tools
EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login ssh-server-openssh tools-debug"
IMAGE_INSTALL:append = " gdbserver tcf-agent"
EOF_LOCAL
fi

echo "Build environment initialized in ${BUILD_DIR} for MACHINE=zynqmp-zcu106-hsm-multidomain."
