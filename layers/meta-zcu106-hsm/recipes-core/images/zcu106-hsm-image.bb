SUMMARY = "ZCU106 PQC HSM base image (Cortex-A53 Linux + Cortex-R5F0 FreeRTOS OpenAMP)"
DESCRIPTION = "Minimal production-oriented Linux image for AMD Zynq UltraScale+ MPSoC ZCU106 with OpenAMP, RPMsg, and FreeRTOS R5F0 firmware."
LICENSE = "MIT"

require recipes-core/images/core-image-minimal.bb

CORE_IMAGE_EXTRA_INSTALL += " \
    kernel-modules \
    libmetal \
    open-amp \
    rpmsg-utils \
    openamp-fw-echo-testd-freertos \
"
