SUMMARY = "ZCU106 PQC HSM development image for QEMU prototyping"
DESCRIPTION = "Extends zcu106-hsm-image with OpenSSH/SFTP, passwordless root login for QEMU, debugging tools, and r5-freertos-demo."
LICENSE = "MIT"

require recipes-core/images/zcu106-hsm-image.bb

IMAGE_FEATURES += " \
    allow-empty-password \
    empty-root-password \
    allow-root-login \
    ssh-server-openssh \
    tools-debug \
"

CORE_IMAGE_EXTRA_INSTALL += " \
    gdbserver \
    openssh-sftp-server \
    rpmsg-echo-test \
    tcf-agent \
    r5-demo-scripts \
"
