require recipes-core/images/core-image-minimal.bb

IMAGE_INSTALL += " \
    kernel-module-rpmsg-char \
    kernel-module-rpmsg-ctrl \
    libcrypto \
    libmetal \
    open-amp \
    rpmsg-utils \
    ${@'' if d.getVar('HSM_R5_EARLY_BOOT') == '1' else (d.getVar('HSM_R5_BOOTBIN_PKG') or 'openamp-fw-echo-testd-freertos')} \
"

TOOLCHAIN_HOST_TASK:append = " nativesdk-ninja"
TOOLCHAIN_TARGET_TASK:append = " openssl-dev"

IMAGE_FSTYPES += "wic.bmap"
