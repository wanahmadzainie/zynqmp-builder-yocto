#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${PROJECT_DIR}/scripts/lib/oe-env.sh"
zcu106_init_oe_env "${PROJECT_DIR}"
zcu106_ensure_hsm_keys "${PROJECT_DIR}"

LINUX_IMAGE="${1:-zcu106-hsm-image}"
EARLY_BOOT="${HSM_R5_EARLY_BOOT:-default(1)}"
echo "Building A53 Linux SDK (${LINUX_IMAGE}) and R5F0 FreeRTOS SDK (HSM_R5_EARLY_BOOT=${EARLY_BOOT})..."
bitbake "${LINUX_IMAGE}" -c populate_sdk
bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:zcu106-hsm-r5-freertos-sdk

echo "Generated SDK installers:"
ls -lh "${BUILD_DIR}/tmp/deploy/sdk/"*.sh \
       "${BUILD_DIR}/tmp-zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos/deploy/sdk/"*.sh
