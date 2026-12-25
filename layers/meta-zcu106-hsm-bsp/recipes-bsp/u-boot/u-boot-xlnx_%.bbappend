FILESEXTRAPATHS:prepend:zynqmp-zcu106-hsm-multidomain := "${THISDIR}/files:"
SRC_URI:append:zynqmp-zcu106-hsm-multidomain = " file://hsm-verified-boot.cfg"

HSM_UBOOT_SIGN_VARDEPS ?= ""
HSM_UBOOT_SIGN_VARDEPS:zynqmp-zcu106-hsm-multidomain = "UBOOT_SIGN_ENABLE UBOOT_SIGN_KEYDIR UBOOT_SIGN_KEYNAME"
do_uboot_assemble_fitimage[vardeps] += "${HSM_UBOOT_SIGN_VARDEPS}"

python () {
    if d.getVar("MACHINE") == "zynqmp-zcu106-hsm-multidomain" and d.getVar("UBOOT_SIGN_ENABLE") == "1":
        keydir = d.getVar("UBOOT_SIGN_KEYDIR")
        keyname = d.getVar("UBOOT_SIGN_KEYNAME")
        if keydir and keyname:
            d.appendVarFlag(
                "do_uboot_assemble_fitimage",
                "file-checksums",
                f" {keydir}/{keyname}.key:True {keydir}/{keyname}.crt:True",
            )
}

do_uboot_assemble_fitimage:prepend:zynqmp-zcu106-hsm-multidomain() {
    if [ "${UBOOT_SIGN_ENABLE}" = "1" ]; then
        if [ ! -f "${UBOOT_SIGN_KEYDIR}/${UBOOT_SIGN_KEYNAME}.key" ] || \
           [ ! -f "${UBOOT_SIGN_KEYDIR}/${UBOOT_SIGN_KEYNAME}.crt" ]; then
            bbfatal "Missing U-Boot FIT keys in ${UBOOT_SIGN_KEYDIR}; run scripts/gen-hsm-keys.sh"
        fi
    fi
}

do_uboot_assemble_fitimage:append:zynqmp-zcu106-hsm-multidomain() {
    if [ "${UBOOT_SIGN_ENABLE}" = "1" ] && [ -n "${UBOOT_ELF}" ]; then
        if [ ! -f "${B}/${UBOOT_DTB_SIGNED}" ]; then
            bbfatal "Missing signed U-Boot DTB: ${B}/${UBOOT_DTB_SIGNED}"
        fi
        req=$(fdtget "${B}/${UBOOT_DTB_SIGNED}" "/signature/key-${UBOOT_SIGN_KEYNAME}" required 2>/dev/null || true)
        if [ "${req}" != "conf" ]; then
            bbfatal "Expected /signature/key-${UBOOT_SIGN_KEYNAME} required='conf' in ${UBOOT_DTB_SIGNED}, got '${req}'"
        fi
        # uboot-sign updates u-boot.bin, but xilinx-bootbin packages u-boot.elf;
        # pass EXT_DTB so Make does not overwrite u-boot.bin with an unsigned DTB.
        rm -f "${B}/${UBOOT_ELF}" "${B}/u-boot-elf.o"
        oe_runmake -C "${B}" EXT_DTB="${B}/${UBOOT_DTB_SIGNED}" "${UBOOT_ELF}"
        if ! grep -a -q "key-${UBOOT_SIGN_KEYNAME}" "${B}/${UBOOT_ELF}"; then
            bbfatal "Public key node key-${UBOOT_SIGN_KEYNAME} missing from ${B}/${UBOOT_ELF}"
        fi
    fi
}
