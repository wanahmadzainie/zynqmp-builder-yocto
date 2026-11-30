SUMMARY = "ZCU106 PQC HSM development image for QEMU prototyping"
DESCRIPTION = "Extends the ZCU106 HSM base packages with OpenSSH/SFTP, passwordless root login for QEMU, debugging tools, and r5-freertos-demo."

require recipes-core/images/zcu106-hsm-image-common.inc

IMAGE_FEATURES += " \
    allow-empty-password \
    empty-root-password \
    allow-root-login \
    ssh-server-openssh \
    tools-debug \
"

IMAGE_INSTALL += " \
    gdbserver \
    openssh-sftp-server \
    openssl-bin \
    rpmsg-echo-test \
    tcf-agent \
    r5-demo-scripts \
"
