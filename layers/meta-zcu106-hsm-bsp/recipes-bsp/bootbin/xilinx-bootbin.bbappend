# Hardware Root of Trust - RSA-4096 authenticated ZynqMP BOOT.bin
# Uses Boot Header authentication (bh_auth_enable) so CSU BootROM and FSBL
# verify PPK0 + SPK0 + every partition before blowing irreversible eFUSEs.

HSM_BOOTBIN_SIGN ?= "0"
HSM_BOOTBIN_SIGN:zynqmp-zcu106-hsm-multidomain:zcu106-hsm = "1"

# When HSM_R5_EARLY_BOOT="1", embed the R5F lockstep FreeRTOS ELF directly in
# BOOT.bin so CSU BootROM -> FSBL authenticates and boots the HSM core before
# U-Boot/Linux start (and Linux remoteproc0 attaches in RPROC_DETACHED mode).
BIF_APPS_ATTR:append:zynqmp-zcu106-hsm-multidomain = "${@' ' + d.getVar('HSM_R5_BOOTBIN_PKG') if d.getVar('HSM_R5_EARLY_BOOT') == '1' else ''}"

python () {
    sign = d.getVar("HSM_BOOTBIN_SIGN") == "1"
    is_hsm_machine = d.getVar("MACHINE") == "zynqmp-zcu106-hsm-multidomain"
    early_val = d.getVar("HSM_R5_EARLY_BOOT")
    if is_hsm_machine and early_val not in ("0", "1"):
        bb.fatal(f"Invalid HSM_R5_EARLY_BOOT='{early_val}'; expected '0' or '1'")
    early_r5 = is_hsm_machine and early_val == "1"

    if sign:
        d.setVar("BIF_COMMON_ATTR", "pskfile sskfile auth_params fsbl_config")
        d.setVarFlag("BIF_COMMON_ATTR", "pskfile", "${HSM_BOOTGEN_PSK}")
        d.setVarFlag("BIF_COMMON_ATTR", "sskfile", "${HSM_BOOTGEN_SSK}")
        d.setVarFlag("BIF_COMMON_ATTR", "auth_params", "ppk_select=${HSM_PPK_SELECT}; spk_id=${HSM_SPK_ID}")
        d.setVarFlag("BIF_COMMON_ATTR", "fsbl_config", "bh_auth_enable")

        d.setVarFlag("BIF_PARTITION_ATTR", "fsbl", "bootloader, authentication=rsa, destination_cpu=a53-0")
        d.setVarFlag("BIF_PARTITION_ATTR", "pmufw", "authentication=rsa, destination_cpu=pmu")
        d.setVarFlag("BIF_PARTITION_ATTR", "arm-trusted-firmware", "authentication=rsa, destination_cpu=a53-0, exception_level=el-3, trustzone")
        d.setVarFlag("BIF_PARTITION_ATTR", "device-tree", "authentication=rsa, destination_cpu=a53-0, load=0x100000")
        d.setVarFlag("BIF_PARTITION_ATTR", "u-boot-xlnx", "authentication=rsa, destination_cpu=a53-0, exception_level=el-2")

        d.appendVarFlag("do_compile", "file-checksums", " ${HSM_BOOTGEN_PSK}:True ${HSM_BOOTGEN_SSK}:True")

    if early_r5:
        r5_pkg = d.getVar("HSM_R5_BOOTBIN_PKG")
        r5_recipe = d.getVar("HSM_R5_FW_RECIPE")
        r5_attr = "authentication=rsa, destination_cpu=r5-lockstep" if sign else "destination_cpu=r5-lockstep"
        d.setVarFlag("BIF_PARTITION_ATTR", r5_pkg, r5_attr)
        d.setVarFlag("BIF_PARTITION_IMAGE", r5_pkg, "${HSM_R5_FW_ELF}")
        d.appendVarFlag(
            "do_compile",
            "mcdepends",
            f" mc::zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:{r5_recipe}:do_deploy",
        )
}

BOOTGEN_EXTRA_ARGS:append = "${@' -efuseppkbits ' + d.getVar('B') + '/ppk0-efuse.txt' if d.getVar('HSM_BOOTBIN_SIGN') == '1' else ''}"

HSM_BOOTBIN_VARDEPS ?= ""
HSM_BOOTBIN_VARDEPS:zynqmp-zcu106-hsm-multidomain:zcu106-hsm = "HSM_BOOTGEN_PSK HSM_BOOTGEN_SSK HSM_PPK_SELECT HSM_SPK_ID HSM_R5_EARLY_BOOT HSM_R5_BOOTBIN_PKG HSM_R5_FW_RECIPE HSM_R5_FW_ELF"
do_configure[vardeps] += "${HSM_BOOTBIN_VARDEPS}"
do_compile[vardeps] += "${HSM_BOOTBIN_VARDEPS}"

do_compile:prepend:zynqmp-zcu106-hsm-multidomain:zcu106-hsm() {
    if [ "${HSM_BOOTBIN_SIGN}" = "1" ]; then
        if [ ! -f "${HSM_BOOTGEN_PSK}" ] || [ ! -f "${HSM_BOOTGEN_SSK}" ]; then
            bbfatal "Missing Bootgen RSA keys (${HSM_BOOTGEN_PSK}, ${HSM_BOOTGEN_SSK}); run scripts/gen-hsm-keys.sh"
        fi
        rm -f ${B}/ppk0-efuse.txt
    fi
    if [ "${HSM_R5_EARLY_BOOT}" = "1" ] && [ ! -f "${HSM_R5_FW_ELF}" ]; then
        bbfatal "Missing early-boot R5F lockstep ELF: ${HSM_R5_FW_ELF}"
    fi
}

do_compile:append:zynqmp-zcu106-hsm-multidomain:zcu106-hsm() {
    if [ "${HSM_BOOTBIN_SIGN}" = "1" ]; then
        bootgen -arch ${BOOTGEN_ARCH} -verify ${B}/BOOT.bin
    fi
}

do_deploy:append:zynqmp-zcu106-hsm-multidomain:zcu106-hsm() {
    if [ "${HSM_BOOTBIN_SIGN}" = "1" ] && [ -f "${B}/ppk0-efuse.txt" ]; then
        install -m 0644 ${B}/ppk0-efuse.txt ${DEPLOYDIR}/${BOOTBIN_BASE_NAME}.ppk0-efuse.txt
        ln -sf ${BOOTBIN_BASE_NAME}.ppk0-efuse.txt ${DEPLOYDIR}/boot.bin.ppk0-efuse.txt
    fi
}
