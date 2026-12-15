# Hardware Root of Trust - RSA-4096 authenticated ZynqMP BOOT.bin
# Uses Boot Header authentication (bh_auth_enable) so CSU BootROM and FSBL
# verify PPK0 + SPK0 + every partition before blowing irreversible eFUSEs.

HSM_BOOTBIN_SIGN ?= "0"
HSM_BOOTBIN_SIGN:zynqmp-zcu106-hsm-multidomain:zcu106-hsm = "1"

python () {
    if d.getVar("HSM_BOOTBIN_SIGN") != "1":
        return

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
}

BOOTGEN_EXTRA_ARGS:append = "${@' -efuseppkbits ' + d.getVar('B') + '/ppk0-efuse.txt' if d.getVar('HSM_BOOTBIN_SIGN') == '1' else ''}"

HSM_BOOTBIN_VARDEPS ?= ""
HSM_BOOTBIN_VARDEPS:zynqmp-zcu106-hsm-multidomain:zcu106-hsm = "HSM_BOOTGEN_PSK HSM_BOOTGEN_SSK HSM_PPK_SELECT HSM_SPK_ID"
do_configure[vardeps] += "${HSM_BOOTBIN_VARDEPS}"

do_compile:prepend:zynqmp-zcu106-hsm-multidomain:zcu106-hsm() {
    if [ "${HSM_BOOTBIN_SIGN}" = "1" ]; then
        if [ ! -f "${HSM_BOOTGEN_PSK}" ] || [ ! -f "${HSM_BOOTGEN_SSK}" ]; then
            bbfatal "Missing Bootgen RSA keys (${HSM_BOOTGEN_PSK}, ${HSM_BOOTGEN_SSK}); run scripts/gen-hsm-keys.sh"
        fi
        rm -f ${B}/ppk0-efuse.txt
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
