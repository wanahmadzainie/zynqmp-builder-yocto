SUMMARY = "ZCU106 PQC HSM prototyping image (Cortex-A53 Linux + Cortex-R5F0 FreeRTOS OpenAMP)"
DESCRIPTION = "Minimal Linux image for AMD Zynq UltraScale+ MPSoC ZCU106 with OpenAMP, RPMsg echo_test, and FreeRTOS R5F0 firmware."
LICENSE = "MIT"

require recipes-core/images/core-image-minimal.bb

IMAGE_INSTALL:append = " \
    kernel-modules \
    libmetal \
    open-amp \
    rpmsg-echo-test \
    rpmsg-utils \
    openamp-fw-echo-testd-freertos \
    r5-demo-scripts \
"
