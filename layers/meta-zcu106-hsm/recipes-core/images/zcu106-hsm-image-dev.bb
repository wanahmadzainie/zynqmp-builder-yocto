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
    kernel-modules \
    openssh-sftp-server \
    openssl-bin \
    rpmsg-echo-test \
    tcf-agent \
    r5-demo-scripts \
"

WKS_FILE = "zcu106-hsm-dev.wks"
COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"
inherit hsm-fitimage
HSM_FIT_BOOTARGS = "root=/dev/mmcblk0p2 rw rootwait"
