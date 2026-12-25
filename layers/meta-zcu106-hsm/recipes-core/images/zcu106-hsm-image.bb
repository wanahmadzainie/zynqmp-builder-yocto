SUMMARY = "ZCU106 PQC HSM base image (Cortex-A53 Linux + Cortex-R5F0 FreeRTOS OpenAMP)"
DESCRIPTION = "Hardened production Linux image for AMD Zynq UltraScale+ MPSoC ZCU106 with read-only rootfs, locked root, dm-verity verified root filesystem, RSA-4096 signed Bootgen/U-Boot FIT boot chain, XMPU/XPPU bus firewalls, OpenAMP, RPMsg, OpenSSL libcrypto, and FreeRTOS R5F0 firmware."

require recipes-core/images/zcu106-hsm-image-common.inc

inherit extrausers image_types_verity

COMPATIBLE_MACHINE = "zynqmp-zcu106-hsm-multidomain"

IMAGE_FEATURES += "read-only-rootfs"

# Exclude deprecated OpenSSL legacy algorithms (MD4/RC4/DES) and DHCP client from hardened HSM rootfs
BAD_RECOMMENDATIONS += " \
    busybox-udhcpc \
    openssl-ossl-module-legacy \
"

IMAGE_FEATURES:remove = " \
    debug-tweaks \
    allow-empty-password \
    empty-root-password \
    allow-root-login \
"

EXTRA_USERS_PARAMS = "usermod -L root;"

# Verified root filesystem via dm-verity + kernel dm-init,
# sealed inside RSA-4096 signed /boot/image.ub (zero unsigned uEnv.txt / Image)
VERITY_SALT ?= "8c4e7f2a19d0b356e148a72c50f9d3b6a41e8c702d5b93f6a104e8c27d5b93f1"
VERITY_IMAGE_FSTYPE = "ext4"
EXTRA_IMAGECMD:ext4 = "-b ${VERITY_BLOCK_SIZE} -i 4096 -O ^has_journal"
IMAGE_FSTYPES += "ext4 verity"

WKS_FILE = "zcu106-hsm-verity.wks.in"
WICVARS:append = " VERITY_IMAGE_FSTYPE VERITY_IMAGE_SUFFIX"

HSM_FIT_USE_VERITY = "1"
HSM_FIT_BOOTARGS = "oops=panic"
inherit hsm-fitimage
do_assemble_hsm_fitimage[vardeps] += "VERITY_SALT VERITY_IMAGE_FSTYPE VERITY_BLOCK_SIZE"

# Production HSM image keeps loopback only (no unrequested eth0 DHCP broadcasts).
hsm_disable_dhcp_interfaces() {
    if [ -d "${IMAGE_ROOTFS}/etc/network" ]; then
        printf 'auto lo\niface lo inet loopback\n' > "${IMAGE_ROOTFS}/etc/network/interfaces"
    fi
}
ROOTFS_POSTPROCESS_COMMAND += "hsm_disable_dhcp_interfaces;"
