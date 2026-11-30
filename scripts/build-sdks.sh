#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"

if [[ ! -f "${BUILD_DIR}/conf/auto.conf" || ! -f "${BUILD_DIR}/conf/bblayers.conf" ]]; then
    echo "Error: ${BUILD_DIR}/conf/{auto.conf,bblayers.conf} not found. Run /workdir/scripts/init-build.sh first." >&2
    exit 1
fi

set +u
# shellcheck disable=SC1091
source "${PROJECT_DIR}/layers/poky/oe-init-build-env" "${BUILD_DIR}" > /dev/null
set -u

LINUX_IMAGE="${1:-zcu106-hsm-image}"
echo "Building A53 Linux SDK (${LINUX_IMAGE}) and R5F0 FreeRTOS SDK..."
bitbake "${LINUX_IMAGE}" -c populate_sdk
bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:zcu106-hsm-r5-freertos-sdk

echo "Generated SDK installers:"
ls -lh "${BUILD_DIR}/tmp/deploy/sdk/"*.sh \
       "${BUILD_DIR}/tmp-zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos/deploy/sdk/"*.sh
