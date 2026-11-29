SUMMARY = "ZCU106 PQC HSM base image (Cortex-A53 Linux + Cortex-R5F0 FreeRTOS OpenAMP)"
DESCRIPTION = "Minimal production-oriented Linux image for AMD Zynq UltraScale+ MPSoC ZCU106 with OpenAMP, RPMsg, OpenSSL libcrypto, and FreeRTOS R5F0 firmware."

require recipes-core/images/zcu106-hsm-image-common.inc

IMAGE_FEATURES:remove = " \
    debug-tweaks \
    allow-empty-password \
    empty-root-password \
    allow-root-login \
"
