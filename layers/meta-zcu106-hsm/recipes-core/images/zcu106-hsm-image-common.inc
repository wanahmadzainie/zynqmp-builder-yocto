LICENSE = "MIT"

require recipes-core/images/core-image-minimal.bb

CORE_IMAGE_EXTRA_INSTALL += " \
    kernel-modules \
    libmetal \
    open-amp \
    openssl \
    rpmsg-utils \
    openamp-fw-echo-testd-freertos \
"

TOOLCHAIN_HOST_TASK:append = " nativesdk-ninja"
