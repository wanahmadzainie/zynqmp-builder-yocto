SUMMARY = "ZCU106 Cortex-R5F0 FreeRTOS OpenAMP linker script"
DESCRIPTION = "Provides the OpenAMP rproc0 DDR (0x9800000, 16 MiB) and ATCM/BTCM linker script for Cortex-R5F0 FreeRTOS firmware and SDK builds on ZCU106."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://r5f0-openamp-lscript.ld"
S = "${WORKDIR}"

COMPATIBLE_HOST = "[^-]*-[^-]*-eabi"
COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
    install -Dm 0644 ${WORKDIR}/r5f0-openamp-lscript.ld \
        ${D}${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld
}

FILES:${PN} = "${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld"
