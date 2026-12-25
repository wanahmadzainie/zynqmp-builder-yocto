# Scoped strictly to DISTRO=zcu106-hsm so yocto-check-layer (poky) signatures are untouched.
FILESEXTRAPATHS:prepend:zcu106-hsm := "${THISDIR}/files:"
SRC_URI:append:zcu106-hsm = " file://0001-zynqmp-support-r5-lockstep-bootbin.patch"
