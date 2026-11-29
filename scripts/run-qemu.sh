#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"

set +euo pipefail
# shellcheck disable=SC1091
source "${PROJECT_DIR}/layers/poky/oe-init-build-env" "${BUILD_DIR}" > /dev/null
set -euo pipefail

# Ensure parted/mtools from qemu-helper-native sysroot are in PATH if needed
for sysroot in "${BUILD_DIR}"/tmp/work/x86_64-linux/qemu-helper-native/*/recipe-sysroot-native; do
    if [ -d "${sysroot}" ]; then
        export PATH="${PATH}:${sysroot}/usr/sbin:${sysroot}/usr/bin"
        break
    fi
done

IMAGE="${1:-zcu106-hsm-image-dev}"
echo "Starting Zynq UltraScale+ MPSoC ZCU106 Multi-Arch QEMU (${IMAGE})..."
echo "  - Cortex-A53 APU : Linux (serial console on stdio)"
echo "  - Cortex-R5F0 RPU: FreeRTOS OpenAMP firmware (/lib/firmware/image_echo_test)"
echo "  - MicroBlaze PMU : PMU Firmware"
echo "  - SSH forwarded  : container:2222 (host:22222) -> guest:22 (user: root, no password)"
echo "  - GDB / TCF ports: container:2345/1534 (host:22345/21534)"
echo "  - Inside Linux   : run 'r5-freertos-demo'"
echo "  - Exit QEMU      : Ctrl+A then X"
echo ""

exec runqemu "${IMAGE}" nographic slirp
