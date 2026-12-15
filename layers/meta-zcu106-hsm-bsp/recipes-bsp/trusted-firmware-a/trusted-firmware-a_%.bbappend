# Apply shared XMPU/XPPU bus firewall policy at EL3 before BL33 handoff
# (idempotent when FSBL already locked XMPUs on silicon; enforces firewalls in
# multi-arch QEMU where runqemu loads BL31/BL33 via -device loader).
FILESEXTRAPATHS:prepend:zynqmp-zcu106-hsm-multidomain := "${THISDIR}/files:${THISDIR}/../hsm-xpu-policy/files:"
SRC_URI:append:zynqmp-zcu106-hsm-multidomain = " \
    file://0001-plat-xilinx-enforce-hsm-xpu-policy.patch \
    file://hsm_xpu_policy.h \
"

do_compile:prepend:zynqmp-zcu106-hsm-multidomain() {
    install -m 0644 "${WORKDIR}/hsm_xpu_policy.h" "${S}/plat/xilinx/common/include/hsm_xpu_policy.h"
}

require ${THISDIR}/../hsm-xpu-policy/hsm-xpu-assert.inc
