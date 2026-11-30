require recipes-core/images/core-image-minimal.bb

IMAGE_INSTALL += " \
    kernel-modules \
    libcrypto \
    libmetal \
    open-amp \
    rpmsg-utils \
    openamp-fw-echo-testd-freertos \
"

TOOLCHAIN_HOST_TASK:append = " nativesdk-ninja"
TOOLCHAIN_TARGET_TASK:append = " openssl-dev"
