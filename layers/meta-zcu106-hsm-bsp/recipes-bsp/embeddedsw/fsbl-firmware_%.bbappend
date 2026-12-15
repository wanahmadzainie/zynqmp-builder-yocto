# Wire XMPU/XPPU bus firewall policy into FSBL psu_init.c and
# guarantee psu_protection() + psu_protection_lock() are never bypassed.
FILESEXTRAPATHS:prepend:zynqmp-zcu106-hsm-multidomain := "${THISDIR}/../hsm-xpu-policy/files:"
SRC_URI:append:zynqmp-zcu106-hsm-multidomain = " file://hsm_xpu_policy.h"
TARGET_CFLAGS:append:zynqmp-zcu106-hsm-multidomain = " -DFSBL_PROT_BYPASS_EXCLUDE"

python do_hsm_patch_psu_init() {
    import os
    import re
    import shutil

    src_dir = d.getVar("S") + d.getVar("ESW_COMPONENT_SRC")
    hdr_src = os.path.join(d.getVar("WORKDIR"), "hsm_xpu_policy.h")
    hdr_dst = os.path.join(src_dir, "hsm_xpu_policy.h")
    if not os.path.isfile(hdr_src):
        bb.fatal("Missing hsm_xpu_policy.h in WORKDIR")
    shutil.copyfile(hdr_src, hdr_dst)

    psu_init = os.path.join(src_dir, "psu_init.c")
    with open(psu_init, "r", encoding="utf-8") as f:
        txt = f.read()

    if "HSM_XPU_POLICY_H" not in txt:
        inject_hdr = (
            '#include <stdint.h>\n'
            '#include "xil_io.h"\n'
            'static inline uint32_t hsm_xpu_read32(uint32_t addr)\n'
            '{\n'
            '\treturn Xil_In32((UINTPTR)(addr));\n'
            '}\n'
            'static inline void hsm_xpu_write32(uint32_t addr, uint32_t val)\n'
            '{\n'
            '\tXil_Out32((UINTPTR)(addr), (u32)(val));\n'
            '}\n'
            '#include "hsm_xpu_policy.h"\n'
        )
        m_inc = re.search(r'(#include\s+"psu_init\.h"\s*\n)', txt)
        if not m_inc:
            bb.fatal("Could not find #include \"psu_init.h\" in psu_init.c")
        txt = txt[:m_inc.end()] + inject_hdr + txt[m_inc.end():]

    replacements = [
        (
            r"static int psu_init_xppu_aper_ram\(void\)\s*\{[^}]*\}",
            "static int psu_init_xppu_aper_ram(void)\n{\n\thsm_xpu_program_lpd_xppu();\n\treturn 0;\n}",
        ),
        (
            r"unsigned long psu_ddr_xmpu0_data\(void\)\s*\{[^}]*\}",
            "unsigned long psu_ddr_xmpu0_data(void)\n{\n\thsm_xpu_program_ddr_xmpus();\n\treturn 1;\n}",
        ),
        (
            r"int psu_protection_lock\(void\)\s*\{[^}]*\}",
            "int psu_protection_lock(void)\n{\n\t(void)psu_protection_lock_data();\n\treturn hsm_xpu_lock_all() ? 0 : 1;\n}",
        ),
    ]
    for pattern, repl in replacements:
        new_txt, count = re.subn(pattern, repl, txt, count=1, flags=re.DOTALL)
        if count != 1:
            bb.fatal(f"Failed to patch psu_init.c pattern: {pattern} (matched {count})")
        txt = new_txt

    with open(psu_init, "w", encoding="utf-8") as f:
        f.write(txt)
}

HSM_FSBL_POSTFUNCS ?= ""
HSM_FSBL_POSTFUNCS:zynqmp-zcu106-hsm-multidomain = "do_hsm_patch_psu_init"
do_configure[postfuncs] += "${HSM_FSBL_POSTFUNCS}"

require ${THISDIR}/../hsm-xpu-policy/hsm-xpu-assert.inc
