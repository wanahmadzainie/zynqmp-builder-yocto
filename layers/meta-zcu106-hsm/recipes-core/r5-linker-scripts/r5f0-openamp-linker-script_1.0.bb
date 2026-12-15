SUMMARY = "ZCU106 Cortex-R5F0 FreeRTOS OpenAMP linker script"
DESCRIPTION = "Derives the isolated Cortex-R5F0 OpenAMP DDR origin/size from CONFIG_DTFILE, places firmware code/data/heap/stack in rproc0 DDR with page-aligned W^X PHDRS, and installs the SDK linker script."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://r5f0-openamp-lscript.ld.in"
S = "${WORKDIR}"

COMPATIBLE_HOST = "[^-]*-[^-]*-eabi"
COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"

do_configure[noexec] = "1"
do_compile[vardeps] += "CONFIG_DTFILE"
do_compile[file-checksums] += "${CONFIG_DTFILE}:True"

python do_compile() {
    import os
    import re

    dtfile = d.getVar("CONFIG_DTFILE")
    if not dtfile or not os.path.isfile(dtfile):
        bb.fatal(f"CONFIG_DTFILE not found: {dtfile}")

    with open(dtfile, "r", encoding="utf-8") as f:
        dts = f.read()

    m = re.search(
        r"psu_r5_ddr_0_memory\s*:\s*memory@[0-9a-fA-F]+\s*\{.*?reg\s*=\s*<([^>]+)>",
        dts,
        re.DOTALL,
    )
    if not m:
        bb.fatal(f"Could not find psu_r5_ddr_0_memory reg property in {dtfile}")

    cells = [int(tok, 16) for tok in m.group(1).split()]
    if len(cells) != 4:
        bb.fatal(f"Expected 4 cells in psu_r5_ddr_0_memory reg, got {len(cells)} in {dtfile}")

    origin = (cells[0] << 32) | cells[1]
    length = (cells[2] << 32) | cells[3]
    if length == 0 or (length & (length - 1)) != 0 or (origin & (length - 1)) != 0:
        bb.fatal(
            f"R5F0 DDR enclave 0x{origin:x} (len 0x{length:x}) must be non-zero, "
            "power-of-two sized, and naturally aligned for Cortex-R5 PMSAv7 MPU"
        )

    tmpl_path = os.path.join(d.getVar("WORKDIR"), "r5f0-openamp-lscript.ld.in")
    out_path = os.path.join(d.getVar("B"), "r5f0-openamp-lscript.ld")
    with open(tmpl_path, "r", encoding="utf-8") as f:
        tmpl = f.read()

    if length < 0x200000:
        bb.fatal(f"R5F0 DDR enclave length 0x{length:x} too small to split ELF load and XMPU enclave")
    half = length // 2
    rendered = (
        tmpl.replace("@R5_DDR_ORIGIN@", f"0x{origin:x}")
            .replace("@R5_DDR_LENGTH@", f"0x{half:x}")
            .replace("@R5_ENCLAVE_ORIGIN@", f"0x{origin + half:x}")
            .replace("@R5_ENCLAVE_LENGTH@", f"0x{half:x}")
    )
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(rendered)
}

do_install() {
    install -Dm 0644 ${B}/r5f0-openamp-lscript.ld \
        ${D}${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld
}

FILES:${PN} = "${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld"
