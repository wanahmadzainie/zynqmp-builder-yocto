SUMMARY = "Helper script to launch and verify Cortex-R5F0 FreeRTOS OpenAMP RPMsg demo"
DESCRIPTION = "Installs r5-freertos-demo to load the R5F0 FreeRTOS firmware via remoteproc0 and run OpenAMP RPMsg echo_test."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://r5-freertos-demo.sh"
S = "${WORKDIR}"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${WORKDIR}/r5-freertos-demo.sh ${D}${bindir}/r5-freertos-demo
}

RDEPENDS:${PN} = "rpmsg-echo-test"
FILES:${PN} = "${bindir}/r5-freertos-demo"
