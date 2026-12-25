# Compile-time consistency check between rproc0 in cortexa53-linux.dts and
# DDR XMPU enclave bounds defined in hsm_xpu_policy.h.
python do_hsm_assert_xpu_enclave() {
    import os
    import re

    early_val = d.getVar("HSM_R5_EARLY_BOOT")
    if early_val not in ("0", "1"):
        bb.fatal(f"Invalid HSM_R5_EARLY_BOOT='{early_val}'; expected '0' or '1'")

    dtfile = bb.utils.which(
        d.getVar("BBPATH"),
        "conf/dts/zynqmp-zcu106-hsm-multidomain/cortexa53-linux.dts",
    )
    if not dtfile or not os.path.isfile(dtfile):
        bb.fatal(f"Could not locate cortexa53-linux.dts via BBPATH for XPU check: {dtfile}")

    dts = open(dtfile, "r", encoding="utf-8").read()
    m = re.search(r"rproc0\s*:\s*rproc0@[0-9a-fA-F]+\s*\{.*?reg\s*=\s*<([^>]+)>", dts, re.DOTALL)
    if not m:
        bb.fatal(f"Missing rproc0 reg property in {dtfile}")

    cells = [int(tok, 16) for tok in m.group(1).split()]
    if len(cells) != 4:
        bb.fatal(f"Expected 4 cells in rproc0 reg in {dtfile}, got {len(cells)}")

    origin = (cells[0] << 32) | cells[1]
    length = (cells[2] << 32) | cells[3]
    if length < 0x200000 or (length & (length - 1)) != 0 or (origin & (length - 1)) != 0:
        bb.fatal(f"rproc0 0x{origin:x} (len 0x{length:x}) must be aligned power-of-two >= 2 MiB")

    enclave_split_start = origin + (length // 2)
    enclave_early_start = origin + 0x100000
    enclave_end = origin + length
    if (enclave_split_start & 0xFFFFF) or (enclave_early_start & 0xFFFFF) or (enclave_end & 0xFFFFF):
        bb.fatal(
            f"R5 enclaves 0x{enclave_early_start:x}/0x{enclave_split_start:x}..0x{enclave_end:x} "
            "must be 1 MiB XMPU-aligned"
        )

    exp = {
        "HSM_R5_ENCLAVE_BASE_4K_SPLIT_LOAD": enclave_split_start >> 12,
        "HSM_R5_ENCLAVE_BASE_4K_EARLY_BOOT": enclave_early_start >> 12,
        "HSM_R5_ENCLAVE_END_SILICON": (enclave_end - 0x100000) >> 12,
        "HSM_R5_ENCLAVE_END_QEMU": enclave_end >> 12,
    }

    hdr_path = os.path.join(d.getVar("WORKDIR"), "hsm_xpu_policy.h")
    if not os.path.isfile(hdr_path):
        bb.fatal(f"Missing {hdr_path}")
    hdr = open(hdr_path, "r", encoding="utf-8").read()

    for sym, val in exp.items():
        mh = re.search(rf"^\s*#define\s+{sym}\s+(0x[0-9a-fA-F]+|[0-9]+)U?", hdr, re.MULTILINE)
        if not mh:
            bb.fatal(f"Missing macro {sym} in {hdr_path}")
        actual = int(mh.group(1), 0)
        if actual != val:
            bb.fatal(
                f"{sym} mismatch: hsm_xpu_policy.h has 0x{actual:x}, "
                f"expected 0x{val:x} from {dtfile}"
            )
}

HSM_XPU_ASSERT_FUNCS ?= ""
HSM_XPU_ASSERT_FUNCS:zynqmp-zcu106-hsm-multidomain = "do_hsm_assert_xpu_enclave"
do_compile[prefuncs] += "${HSM_XPU_ASSERT_FUNCS}"
