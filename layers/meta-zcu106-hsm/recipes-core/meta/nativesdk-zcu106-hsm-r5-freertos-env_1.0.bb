SUMMARY = "SDK environment and CMake defaults for ZCU106 R5F0 FreeRTOS"
DESCRIPTION = "Installs environment-setup.d and OEToolchainConfig.cmake.d hooks so CMake/Ninja builds target FreeRTOS + SDT + OpenAMP out of the box."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = " \
    file://r5-freertos.sh \
    file://r5-freertos.cmake \
"
S = "${WORKDIR}"

inherit nativesdk

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
    install -Dm 0644 ${WORKDIR}/r5-freertos.sh \
        ${D}${SDKPATHNATIVE}/environment-setup.d/r5-freertos.sh
    install -Dm 0644 ${WORKDIR}/r5-freertos.cmake \
        ${D}${datadir}/cmake/OEToolchainConfig.cmake.d/r5-freertos.cmake
}

FILES:${PN} = " \
    ${SDKPATHNATIVE}/environment-setup.d/r5-freertos.sh \
    ${datadir}/cmake/OEToolchainConfig.cmake.d/r5-freertos.cmake \
"

FILES:${PN}-dev = ""
