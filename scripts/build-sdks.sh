#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"

set +u
# shellcheck disable=SC1091
source "${PROJECT_DIR}/layers/poky/oe-init-build-env" "${BUILD_DIR}" > /dev/null
set -u

LINUX_IMAGE="${1:-zcu106-hsm-image}"
echo "Building A53 Linux SDK (${LINUX_IMAGE}) and R5F0 FreeRTOS SDK..."
bitbake "${LINUX_IMAGE}" -c populate_sdk
bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:zcu106-hsm-r5-freertos-sdk
