FILESEXTRAPATHS:prepend:zcu106-hsm := "${THISDIR}/files:"

SRC_URI:append:zcu106-hsm = " \
    file://hsm-kmeta;type=kmeta;destsuffix=hsm-kmeta \
"

KERNEL_FEATURES:append:zcu106-hsm = " \
    hsm-hardening.scc \
    hsm-dm-verity.scc \
    hsm-headless.scc \
"

KERNEL_FEATURES_KPROBES:zcu106-hsm = ""
