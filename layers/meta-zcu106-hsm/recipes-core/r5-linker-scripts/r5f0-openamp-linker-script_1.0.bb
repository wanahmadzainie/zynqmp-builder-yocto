SUMMARY = "ZCU106 Cortex-R5F0 FreeRTOS OpenAMP linker script"
DESCRIPTION = "Derives the isolated Cortex-R5F0 OpenAMP DDR origin/size from CONFIG_DTFILE, places firmware code/data/heap/stack in rproc0 DDR with page-aligned W^X PHDRS, and installs the SDK linker script."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://r5f0-openamp-lscript.ld.in"
S = "${WORKDIR}"

COMPATIBLE_HOST = "[^-]*-[^-]*-eabi"
COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"

do_configure[noexec] = "1"
do_compile[vardeps] += "CONFIG_DTFILE HSM_R5_EARLY_BOOT"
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
    early_val = d.getVar("HSM_R5_EARLY_BOOT")
    if early_val not in ("0", "1"):
        bb.fatal(f"Invalid HSM_R5_EARLY_BOOT='{early_val}'; expected '0' or '1'")
    early_boot = early_val == "1"
    if early_boot:
        # Option 2 (early boot): 1 MiB OpenAMP resource-table IPC window at origin,
        # followed by 7 MiB XMPU-locked code/data/heap/stack + 8 MiB XMPU-locked .pqc_enclave.
        ipc_length = 0x100000
    else:
        # Option 1 (Linux remoteproc0 load): 4 KiB resource-table page at origin,
        # followed by (8 MiB - 4 KiB) loadable code/data + 8 MiB XMPU-locked .pqc_enclave.
        ipc_length = 0x1000
    ddr_origin = origin + ipc_length
    ddr_length = half - ipc_length
    if ddr_length <= 0:
        bb.fatal(f"R5F0 DDR code/data length 0x{ddr_length:x} must be positive")
    rendered = (
        tmpl.replace("@R5_IPC_ORIGIN@", f"0x{origin:x}")
            .replace("@R5_IPC_LENGTH@", f"0x{ipc_length:x}")
            .replace("@R5_DDR_ORIGIN@", f"0x{ddr_origin:x}")
            .replace("@R5_DDR_LENGTH@", f"0x{ddr_length:x}")
            .replace("@R5_ENCLAVE_ORIGIN@", f"0x{origin + half:x}")
            .replace("@R5_ENCLAVE_LENGTH@", f"0x{half:x}")
            .replace("@HSM_R5_EARLY_BOOT@", early_val)
            .replace("@HSM_XMPU_LOCKED_ORIGIN@", f"0x{(origin + ipc_length) if early_boot else (origin + half):x}")
            .replace("@HSM_XMPU_LOCKED_END@", f"0x{origin + length:x}")
    )
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(rendered)
}

do_install() {
    install -Dm 0644 ${B}/r5f0-openamp-lscript.ld \
        ${D}${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld
}

FILES:${PN} = "${datadir}/zcu106-hsm/r5f0-openamp-lscript.ld"
