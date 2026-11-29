SUMMARY = "ZCU106 Cortex-R5F0 FreeRTOS + OpenAMP standalone SDK"
DESCRIPTION = "Installable cross-compilation SDK for custom Cortex-R5F0 FreeRTOS, libmetal, and OpenAMP applications and libraries on ZCU106."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://r5f0-openamp-lscript.ld"
S = "${WORKDIR}"

inherit populate_sdk

COMPATIBLE_HOST = "[^-]*-[^-]*-eabi"
COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"

python () {
    if d.getVar("DISTRO") != "xilinx-freertos":
        raise bb.parse.SkipRecipe("zcu106-hsm-r5-freertos-sdk requires DISTRO=xilinx-freertos")
}

TOOLCHAIN_HOST_TASK = " \
    packagegroup-cross-canadian-${MACHINE} \
    nativesdk-cmake \
    nativesdk-ninja \
    nativesdk-pkgconfig \
    nativesdk-sdk-provides-dummy \
"

TOOLCHAIN_TARGET_TASK = " \
    newlib-dev \
    newlib-staticdev \
    libgloss \
    libgloss-dev \
    libgloss-staticdev \
    libgcc-dev \
    libstdc++-dev \
    libstdc++-staticdev \
    libxil-dev \
    libxil-staticdev \
    xilstandalone-dev \
    xilstandalone-staticdev \
    xiltimer-dev \
    xiltimer-staticdev \
    freertos10-xilinx-dev \
    freertos10-xilinx-staticdev \
    libmetal-xlnx-dev \
    libmetal-xlnx-staticdev \
    libmetal-xlnx-extension-dev \
    libmetal-xlnx-extension-staticdev \
    open-amp-xlnx-dev \
    open-amp-xlnx-staticdev \
    scugic-dev \
    scugic-staticdev \
    uartps-dev \
    uartps-staticdev \
    ipipsu-dev \
    ipipsu-staticdev \
    ttcps-dev \
    ttcps-staticdev \
    device-tree-dev \
    sdt-artifacts-dev \
"

TOOLCHAIN_OUTPUTNAME = "zcu106-hsm-r5-freertos-${SDK_ARCH}-toolchain-${DISTRO_VERSION}"

create_sdk_files:append () {
    install -Dm 0644 ${WORKDIR}/r5f0-openamp-lscript.ld \
        ${SDK_OUTPUT}${SDKTARGETSYSROOT}${libdir}/r5f0-openamp-lscript.ld
}
