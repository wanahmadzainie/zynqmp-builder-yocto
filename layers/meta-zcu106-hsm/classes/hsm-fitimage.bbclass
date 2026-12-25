# SPDX-License-Identifier: MIT
# Assemble, RSA-4096 sign, and verify per-image image.ub FIT images outside
# ${IMAGE_ROOTFS} (for bootimg-partition wic + IMGDEPLOYDIR) so pseudo inodes on
# ${IMAGE_ROOTFS} remain invariant across do_image_* tasks.

DEPENDS:append = " u-boot-tools-native dtc-native"

HSM_FIT_DTB_NAME ?= "${@os.path.basename((d.getVar('CONFIG_DTFILE') or '').replace('.dts', '.dtb'))}"
HSM_FIT_USE_VERITY ?= "0"
HSM_FIT_TASK_AFTER ?= "${@'do_image_verity' if d.getVar('HSM_FIT_USE_VERITY') == '1' else 'do_rootfs'}"
HSM_FIT_VERITY_DEV ?= "auto"
HSM_FIT_BOOTARGS ?= ""
HSM_FIT_STAGE_DIR = "${WORKDIR}/hsm-fitimage"

IMAGE_BOOT_FILES = "boot.bin ${HSM_FIT_STAGE_DIR}/image.ub;image.ub"

# Remove unverified /boot files inside do_rootfs (under pseudo) so ext4 stays
# clean and Partition 1 comes strictly from bootimg-partition IMAGE_BOOT_FILES.
hsm_clean_bootdir() {
    rm -rf "${IMAGE_ROOTFS}/boot"/*
}
ROOTFS_POSTPROCESS_COMMAND += "hsm_clean_bootdir;"

def hsm_resolve_fit_bootargs(d):
    import os

    if d.getVar("HSM_FIT_USE_VERITY") != "1":
        return (d.getVar("HSM_FIT_BOOTARGS") or "").strip()

    params_path = os.path.realpath(
        os.path.join(
            d.getVar("IMGDEPLOYDIR"),
            d.getVar("IMAGE_LINK_NAME") + "." + d.getVar("VERITY_IMAGE_FSTYPE") + ".verity-params",
        )
    )
    if not os.path.isfile(params_path):
        bb.fatal("dm-verity params file not found: " + params_path)

    params = {}
    with open(params_path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if "=" in line:
                k, v = line.split("=", 1)
                params[k] = v

    required = (
        "VERITY_DATA_SECTORS",
        "VERITY_DATA_BLOCK_SIZE",
        "VERITY_HASH_BLOCK_SIZE",
        "VERITY_DATA_BLOCKS",
        "VERITY_HASH_ALGORITHM",
        "VERITY_ROOT_HASH",
        "VERITY_SALT",
    )
    for key in required:
        if not params.get(key):
            bb.fatal("Missing " + key + " in " + params_path)

    import random

    verity_dev = (d.getVar("HSM_FIT_VERITY_DEV") or "").strip()
    if not verity_dev or verity_dev == "auto":
        sde = (d.getVar("SOURCE_DATE_EPOCH") or "").strip()
        if not sde:
            bb.fatal("SOURCE_DATE_EPOCH must be set when HSM_FIT_VERITY_DEV='auto'")
        # Matches Poky wic direct.py msdos nt_signature calculation for p2.
        disk_id = random.Random(int(sde)).randint(1, 0xffffffff)
        verity_dev = f"PARTUUID={disk_id:08x}-02"
    verity_tail = " ".join([
        params["VERITY_DATA_BLOCK_SIZE"],
        params["VERITY_HASH_BLOCK_SIZE"],
        params["VERITY_DATA_BLOCKS"],
        params["VERITY_DATA_BLOCKS"],
        params["VERITY_HASH_ALGORITHM"],
        params["VERITY_ROOT_HASH"],
        params["VERITY_SALT"],
        "1 panic_on_corruption",
    ])
    dm_create = (
        f"vroot,,,ro,0 {params['VERITY_DATA_SECTORS']} "
        f"verity 1 {verity_dev} {verity_dev} {verity_tail}"
    )
    extra = (d.getVar("HSM_FIT_BOOTARGS") or "").strip()
    parts = [
        f"dm-mod.waitfor={verity_dev}",
        f'dm-mod.create="{dm_create}"',
        "root=/dev/dm-0",
        "ro",
        "rootwait",
    ]
    if extra:
        parts.append(extra)
    return " ".join(parts)

python do_assemble_hsm_fitimage() {
    import os
    import shutil
    import subprocess

    deploy_dir = d.getVar("DEPLOY_DIR_IMAGE")
    fit_dir = d.getVar("HSM_FIT_STAGE_DIR")
    os.makedirs(fit_dir, exist_ok=True)

    kernel_src = os.path.realpath(os.path.join(deploy_dir, "Image"))
    dtb_src = os.path.realpath(os.path.join(deploy_dir, "devicetree", d.getVar("HSM_FIT_DTB_NAME")))
    uboot_dtb = os.path.realpath(os.path.join(deploy_dir, "u-boot.dtb"))

    for path, label in [
        (kernel_src, "kernel Image"),
        (dtb_src, "Linux DTB"),
        (uboot_dtb, "signed U-Boot DTB"),
    ]:
        if not os.path.isfile(path):
            bb.fatal(f"Missing {label} at {path}")

    keydir = d.getVar("UBOOT_SIGN_KEYDIR")
    keyname = d.getVar("UBOOT_SIGN_KEYNAME")
    for ext in ("key", "crt"):
        kp = os.path.join(keydir, f"{keyname}.{ext}")
        if not os.path.isfile(kp):
            bb.fatal(f"Missing FIT signing {ext} at {kp}; run scripts/gen-hsm-keys.sh")

    import gzip

    kernel_dst = os.path.join(fit_dir, "Image.gz")
    dtb_dst = os.path.join(fit_dir, "linux.dtb")
    with open(kernel_src, "rb") as f_in, open(kernel_dst, "wb") as f_out:
        f_out.write(gzip.compress(f_in.read(), compresslevel=6, mtime=0))
    shutil.copyfile(dtb_src, dtb_dst)

    base_bootargs = subprocess.check_output(
        ["fdtget", "-t", "s", dtb_dst, "/chosen", "bootargs"],
        text=True,
    ).strip()
    extra_bootargs = hsm_resolve_fit_bootargs(d)
    full_bootargs = " ".join(part for part in (base_bootargs, extra_bootargs) if part)
    subprocess.run(
        ["fdtput", "-t", "s", dtb_dst, "/chosen", "bootargs", full_bootargs],
        check=True,
    )

    its_path = os.path.join(fit_dir, "image.its")
    image_ub = os.path.join(fit_dir, "image.ub")
    hash_alg = d.getVar("FIT_HASH_ALG") or "sha256"
    sign_alg = d.getVar("FIT_SIGN_ALG") or "rsa4096"
    load_addr = d.getVar("UBOOT_LOADADDRESS") or "0x200000"
    entry_addr = d.getVar("UBOOT_ENTRYPOINT") or "0x200000"

    its_body = f"""/dts-v1/;

/ {{
\tdescription = "ZCU106 HSM Verified Linux FIT Image ({d.getVar('IMAGE_BASENAME')})";
\t#address-cells = <1>;

\timages {{
\t\tkernel-1 {{
\t\t\tdescription = "Linux Kernel";
\t\t\tdata = /incbin/("Image.gz");
\t\t\ttype = "kernel";
\t\t\tarch = "arm64";
\t\t\tos = "linux";
\t\t\tcompression = "gzip";
\t\t\tload = <{load_addr}>;
\t\t\tentry = <{entry_addr}>;
\t\t\thash-1 {{
\t\t\t\talgo = "{hash_alg}";
\t\t\t}};
\t\t}};
\t\tfdt-1 {{
\t\t\tdescription = "ZCU106 Linux Device Tree";
\t\t\tdata = /incbin/("linux.dtb");
\t\t\ttype = "flat_dt";
\t\t\tarch = "arm64";
\t\t\tcompression = "none";
\t\t\thash-1 {{
\t\t\t\talgo = "{hash_alg}";
\t\t\t}};
\t\t}};
\t}};

\tconfigurations {{
\t\tdefault = "conf-1";
\t\tconf-1 {{
\t\t\tdescription = "Verified ZCU106 HSM configuration";
\t\t\tkernel = "kernel-1";
\t\t\tfdt = "fdt-1";
\t\t\thash-1 {{
\t\t\t\talgo = "{hash_alg}";
\t\t\t}};
\t\t\tsignature-1 {{
\t\t\t\talgo = "{hash_alg},{sign_alg}";
\t\t\t\tkey-name-hint = "{keyname}";
\t\t\t\tsign-images = "kernel", "fdt";
\t\t\t}};
\t\t}};
\t}};
}};
"""
    with open(its_path, "w", encoding="utf-8") as f:
        f.write(its_body)

    if os.path.exists(image_ub):
        os.remove(image_ub)

    dtcopts = d.getVar("UBOOT_MKIMAGE_DTCOPTS") or "-I dts -O dtb -p 2000"
    subprocess.run(
        ["mkimage", "-D", dtcopts, "-f", its_path, "-k", keydir, "-r", image_ub],
        check=True,
    )
    subprocess.run(
        ["fit_check_sign", "-k", uboot_dtb, "-f", image_ub],
        check=True,
    )

    imgdeploydir = d.getVar("IMGDEPLOYDIR")
    os.makedirs(imgdeploydir, exist_ok=True)
    image_name_ub = d.getVar("IMAGE_NAME") + ".image.ub"
    shutil.copyfile(
        image_ub,
        os.path.join(imgdeploydir, image_name_ub),
    )
    image_link_name = d.getVar("IMAGE_LINK_NAME")
    if image_link_name:
        link_path = os.path.join(imgdeploydir, image_link_name + ".image.ub")
        if os.path.lexists(link_path):
            os.unlink(link_path)
        os.symlink(image_name_ub, link_path)
}

do_assemble_hsm_fitimage[cleandirs] = "${HSM_FIT_STAGE_DIR}"
addtask do_assemble_hsm_fitimage after ${HSM_FIT_TASK_AFTER} before do_image_wic
do_assemble_hsm_fitimage[depends] += "virtual/kernel:do_deploy virtual/bootloader:do_deploy device-tree:do_deploy virtual/boot-bin:do_deploy"
do_assemble_hsm_fitimage[vardeps] += "HSM_FIT_DTB_NAME HSM_FIT_USE_VERITY HSM_FIT_VERITY_DEV HSM_FIT_BOOTARGS SOURCE_DATE_EPOCH FIT_HASH_ALG FIT_SIGN_ALG UBOOT_SIGN_KEYNAME UBOOT_LOADADDRESS UBOOT_ENTRYPOINT"

python () {
    if d.getVar("UBOOT_SIGN_ENABLE") == "1":
        keydir = d.getVar("UBOOT_SIGN_KEYDIR")
        keyname = d.getVar("UBOOT_SIGN_KEYNAME")
        if keydir and keyname:
            d.appendVarFlag(
                "do_assemble_hsm_fitimage",
                "file-checksums",
                f" {keydir}/{keyname}.key:True {keydir}/{keyname}.crt:True",
            )
}
