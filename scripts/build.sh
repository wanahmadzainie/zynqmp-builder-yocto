#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${PROJECT_DIR}/scripts/lib/oe-env.sh"
zcu106_init_oe_env "${PROJECT_DIR}"

zcu106_ensure_hsm_keys "${PROJECT_DIR}"

TARGET="${1:-zcu106-hsm-image-dev}"
EARLY_BOOT="${HSM_R5_EARLY_BOOT:-default(1)}"
echo "Building '${TARGET}' and standalone R5F0 FreeRTOS hello-world (HSM_R5_EARLY_BOOT=${EARLY_BOOT})..."
bitbake "${TARGET}"
exec bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:freertos-hello-world
