# ZCU106 Yocto / AMD EDF (`rel-v2026.1`) Multi-Arch QEMU Setup (A53 Linux + R5F0 FreeRTOS)

Reproducible step-by-step setup for prototyping a **Post-Quantum Cryptography (PQC) Hardware Security Module (HSM)** on **AMD Zynq UltraScale+ MPSoC ZCU106** using **AMD's official `rel-v2026.1` (`amd-edf-rel-v26.06.1-update1`, Yocto 5.0 Scarthgap) System Device Tree (SDT) + `gen-machineconf` + Lopper + Multiconfig + `fw-package`** workflow (no deprecated XSCT/`meta-xilinx-tools` steps).

- **Cortex-A53 APU (4 cores)**: Linux (`6.18.10-xilinx`, `zcu106-hsm` 1.0 based on Poky Scarthgap 5.0.15) — host / rich OS / OpenAMP RPMsg master
- **Cortex-R5F Lockstep RPU (`psu_cortexr5_0`)**: FreeRTOS (`10.6.1`, `xilinx-freertos`) — isolated crypto / HSM firmware with 256 KiB combined ECC TCM (`128 KiB` ATCM + `128 KiB` BTCM) and 16 MiB `rproc0` DDR carveout, booted early from RSA-4096 signed `boot.bin` (`HSM_R5_EARLY_BOOT=1`, default) or dynamically via `remoteproc0` (`HSM_R5_EARLY_BOOT=0`), communicating over OpenAMP RPMsg (`libmetal` + `virtio_rpmsg_bus`)
- **MicroBlaze PMU**: PMU Firmware (platform management & power domains)
- **Emulator**: AMD Multi-Arch QEMU (`qemu-system-amd-fpga-multiarch`) via `runqemu`

---

## Quick Reproduction (From Git Clone)

```bash
git clone git@github.com:wanahmadzainie/zynqmp-builder-yocto.git
cd zynqmp-builder-yocto
HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d --build
docker exec -it -u yocto zynqmp-zcu106-yocto bash -lc '
  /workdir/scripts/setup-layers.sh &&
  /workdir/scripts/init-build.sh &&
  /workdir/scripts/build.sh &&
  python3 /workdir/scripts/verify-qemu.py
'
```

To build both Linux and R5F0 FreeRTOS application SDK installers as well:

```bash
docker exec -it -u yocto zynqmp-zcu106-yocto /workdir/scripts/build-sdks.sh
```

For full manual step-by-step details (including `gen-machineconf` SDT generation), see the sections below.

---

## Directory Layout

```text
zynqmp-builder-yocto/
├── Dockerfile                  # Ubuntu 24.04 headless Yocto Scarthgap + SDT/QEMU container
├── docker-compose.yml          # Container definition (init PID 1), volume mount, host ports
├── entrypoint.sh               # Adapts container 'yocto' UID/GID when HOST_UID/GID != 1000
├── .dockerignore               # Excludes build/caches/layers/sdk from Docker build context
├── .gitattributes              # Enforces LF line endings across Linux and Windows checkouts
├── .gitignore                  # Ignores build outputs, caches, SDK installs, and cloned upstream layers
├── downloads/                  # Shared BitBake DL_DIR
├── sstate-cache/               # Shared BitBake SSTATE_DIR
├── sdk/                        # Optional local SDK install target (gitignored)
├── layers/
│   ├── poky/                   # rel-v2026.1 (Scarthgap)
│   ├── meta-openembedded/      # rel-v2026.1
│   ├── meta-virtualization/    # rel-v2026.1
│   ├── meta-arm/               # rel-v2026.1
│   ├── meta-openamp/           # rel-v2026.1
│   ├── meta-xilinx/            # rel-v2026.1 (--recurse-submodules -> gen-machine-conf)
│   ├── meta-amd-adaptive-socs/ # rel-v2026.1
│   ├── meta-zcu106-hsm-bsp/    # Custom SDT multiconfig BSP, bootloaders, and XMPU/XPPU layer
│   └── meta-zcu106-hsm/        # Custom zcu106-hsm distro, kmeta, images, and R5 FreeRTOS SDK layer
├── build/                      # BitBake build directory (conf/, tmp*/, output/, hw-description/)
└── scripts/
    ├── lib/oe-env.sh           # Shared OE environment, conf validation & HSM key env passthrough
    ├── setup-layers.sh         # Clones pinned rel-v2026.1 upstream layers
    ├── gen-bsp.sh              # Runs gen-machineconf + selective R5F0 Lopper isolation
    ├── init-build.sh           # Generates build/conf/{bblayers.conf,auto.conf} and dev keys
    ├── gen-hsm-keys.sh         # Generates gitignored dev RSA-4096 Bootgen + FIT keys
    ├── build.sh                # Builds A53 Linux + R5F0 FreeRTOS targets
    ├── build-sdks.sh           # Builds A53 Linux + R5F0 FreeRTOS SDK installers
    ├── run-qemu.sh             # Convenience wrapper around runqemu
    ├── verify-qemu.py          # Automated PTY boot + security verification (dev & prod)
    └── check-layers.sh         # Runs yocto-check-layer, Bootgen/FIT verify, and syntax checks
```

---

### Windows Compatibility & Mixed Linux/Windows Team Setup

- **Generated `.wic` / FIT images are hardware-portable**, whereas Yocto builds (`scripts/run-qemu.sh`, AMD multi-arch QEMU, and `*-x86_64-toolchain-*.sh` SDKs) require **Linux x86_64**.
- **Running QEMU images on Windows:** AMD's co-simulated `qemu-system-amd-fpga-multiarch` (PMU + APU + RPU5) is Linux-only. On Windows hosts, run `./scripts/run-qemu.sh` / `./scripts/verify-qemu.py` inside **WSL 2 (Ubuntu 24.04)** with Docker Desktop (or Podman/Docker inside WSL 2), or SSH to the shared Linux build host. Stock Windows upstream QEMU lacks AMD's co-simulated R5/PMU multi-arch device trees.
- **Mixed Linux + Windows Team Workflow:** Keep `.gitattributes` enforcing LF (`eol=lf`) so Windows Git checkouts never inject CRLF into BitBake recipes, shell scripts, or `.dtsi`/`.ld.in` files; clone into the WSL 2 ext4 filesystem (`~/work/...`, not `/mnt/c/...`) for native Linux I/O performance, or use VS Code Remote-SSH against a central Linux build/sstate server while sharing verified `.wic` images across Linux/Windows lab benches.

---

## Step-by-Step Reproduction Guide (From Scratch)

### Prerequisites on Host Machine
- Linux host with Docker Engine & Docker Compose plugin (`docker compose version`), or Windows with WSL 2 (Ubuntu 24.04) + Docker
- ~100 GB free disk space (build + downloads + sstate-cache) and >= 16–32 GB RAM

---

### Step 1: Build and Start the Ubuntu 24.04 Yocto Container

From the project directory, build and start the container in detached mode matching your host UID/GID (note: do **not** use `UID` in bash since `UID` is a readonly shell variable; use `HOST_UID` and `HOST_GID`):

```bash
HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d --build
```

> **Port Mapping Note:** Inside QEMU/container, SSH, GDB, and TCF use `2222`, `2345`, and `1534`. By default, `docker-compose.yml` binds these to **loopback (`127.0.0.1`)** on host ports `22222`, `22345`, and `21534` so passwordless dev SSH and unauthenticated GDB/TCF are not exposed to the LAN. Override ports or bind address only when needed:
> ```bash
> QEMU_BIND_ADDR=127.0.0.1 QEMU_SSH_PORT=2222 QEMU_GDB_PORT=2345 QEMU_TCF_PORT=1534 HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d
> ```

Enter the container as user `yocto`:

```bash
docker exec -it -u yocto zynqmp-zcu106-yocto bash
```

---

### Step 2: Clone Official AMD `rel-v2026.1` Layers

Inside the container (`/workdir`), run `/workdir/scripts/setup-layers.sh` or clone the pinned revisions manually:

```bash
mkdir -p /workdir/layers /workdir/downloads /workdir/sstate-cache /workdir/hw-description
cd /workdir/layers

git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/poky.git
git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/meta-openembedded.git
git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/meta-virtualization.git
git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/meta-arm.git
git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/meta-openamp.git
git clone -b rel-v2026.1 --depth 1 --recurse-submodules https://github.com/Xilinx/meta-xilinx.git
git clone -b rel-v2026.1 --depth 1 https://github.com/Xilinx/meta-amd-adaptive-socs.git
```

> `--recurse-submodules` on `meta-xilinx` is required so `meta-xilinx-core/gen-machine-conf` is populated.

---

### Step 3: Initialize Build Environment, Add Layers, and Generate SDT Multiconfig BSP

1. Initialize BitBake:
   ```bash
   cd /workdir
   source /workdir/layers/poky/oe-init-build-env /workdir/build
   ```

2. Register official layers in `/workdir/build/conf/bblayers.conf`:
   ```bash
   bitbake-layers remove-layer meta-yocto-bsp || true
   bitbake-layers add-layer \
       /workdir/layers/meta-openembedded/meta-oe \
       /workdir/layers/meta-openembedded/meta-python \
       /workdir/layers/meta-openembedded/meta-networking \
       /workdir/layers/meta-openembedded/meta-filesystems \
       /workdir/layers/meta-virtualization \
       /workdir/layers/meta-arm/meta-arm-toolchain \
       /workdir/layers/meta-arm/meta-arm \
       /workdir/layers/meta-openamp \
       /workdir/layers/meta-xilinx/meta-microblaze \
       /workdir/layers/meta-xilinx/meta-xilinx-core \
       /workdir/layers/meta-xilinx/meta-xilinx-standalone \
       /workdir/layers/meta-xilinx/meta-xilinx-standalone-sdt \
       /workdir/layers/meta-xilinx/meta-xilinx-bsp \
       /workdir/layers/meta-xilinx/meta-xilinx-multimedia \
       /workdir/layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-core \
       /workdir/layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-bsp \
       /workdir/layers/meta-zcu106-hsm-bsp \
       /workdir/layers/meta-zcu106-hsm
   ```

3. `layers/meta-zcu106-hsm-bsp` defines the ZCU106 HSM SDT domain and BSP configuration:
   - `conf/domainyaml/zcu106-hsm-domains.yaml`: Enables `APU_Linux` and isolated **lockstep** `R5_0_FREERTOS` (`psu_cortexr5_0`, `lockstep: true`, 16 MiB DDR enclave at `0xa000000`, `uart1` console via `serial1:115200n8`, explicit peripheral access to `serial@ff010000`, `timer@ff140000`, `ipi@ff310000`, `interrupt-controller@f9000000`, ATCM, BTCM, combined TCM RAM) without unused `R5_1_BAREMETAL`.
   - `conf/domainyaml/zcu106-openamp-overlay.yaml`: ZynqMP OpenAMP `remoteproc` + `rpmsg` reserved memory (`rproc0@a000000` 16 MiB aligned for Cortex-R5 PMSAv7 MPU, `vdev0vring0@b000000`, `vdev0vring1@b004000`, `vdev0buffer@b008000`), R5F0 ATCM/BTCM (`psu_r5_0_atcm_global@ffe00000` / `psu_r5_0_btcm_global@ffe20000`), IPI mailbox (`ipi_0_to_ipi_1` / `ipi_1_to_ipi_0`), and TTC timers (`ttc0`, `ttc1`, `ttc3`).
   - `conf/machineyaml/zynqmp-zcu106-hsm-multidomain.yaml`: Inherits AMD's official `zynqmp-zcu106-sdt-full.yaml` (using the `2026.1` ZCU106 SDT tarball), attaches the domain files above plus `conf/dts/linux-domain-isolation.dtsi` (configures `remoteproc@ffe00000` lockstep combined 256 KiB TCM banks `atcm0`/`btcm0`/`atcm1`/`btcm1` with power domains `0xf..0x12`, disables `uart1`, `gpu`, `sata`, `usb0`, `dwc3_0`, `zynqmp_dpdma`, and `zynqmp_dpsub` in Linux, and removes `init_fatal_sh=1`), and sets `CONFIG_YOCTO_BBMC_CORTEXR5_1_BAREMETAL: n`.

4. (Only needed if regenerating from updated SDT/domain YAML) Run `/workdir/scripts/gen-bsp.sh` inside the container (wraps `gen-machineconf` and applies Lopper `domain_access` selectively to `R5_0_FREERTOS` under `layers/meta-zcu106-hsm-bsp/conf/`, leaving hand-maintained `conf/machine/zynqmp-zcu106-hsm-multidomain.conf` intact):
   ```bash
   /workdir/scripts/gen-bsp.sh
   ```
   This regenerates under `layers/meta-zcu106-hsm-bsp/conf/`:
   - `conf/machine/include/zynqmp-zcu106-hsm-multidomain/` (`*-features.conf`, `*-libxil.conf`)
   - `conf/multiconfig/zynqmp-zcu106-hsm-multidomain-{cortexa53-fsbl,cortexr5-0-freertos,microblaze-pmu}.conf`
   - `conf/dts/zynqmp-zcu106-hsm-multidomain/cortexa53-linux.dts` (with lockstep `remoteproc@ffe00000` / `r5f@0` and RPMsg carveouts)

---

### Step 4: Configure `auto.conf` and Build Images

Run `/workdir/scripts/init-build.sh` to generate `/workdir/build/conf/bblayers.conf` and `/workdir/build/conf/auto.conf`:
- Sets `MACHINE = "zynqmp-zcu106-hsm-multidomain"` and `DISTRO = "zcu106-hsm"` in `auto.conf` (distro features, `EXTRA_IMAGE_FEATURES = ""`, OpenAMP defaults, and kernel hardening live in `layers/meta-zcu106-hsm/conf/distro/zcu106-hsm.conf`).
- Enables `INHERIT += "rm_work"`, `BB_HASHSERVE ?= "auto"`, `BB_SIGNATURE_HANDLER ?= "OEEquivHash"`, and `oe.utils.cpu_count(at_most=16)`.

Build the images:

```bash
source /workdir/layers/poky/oe-init-build-env /workdir/build
bitbake -p
/workdir/scripts/build.sh                                    # builds zcu106-hsm-image-dev + freertos-hello-world (HSM_R5_EARLY_BOOT=1 default)
/workdir/scripts/build.sh zcu106-hsm-image                   # builds production dm-verity image (HSM_R5_EARLY_BOOT=1)
HSM_R5_EARLY_BOOT=0 /workdir/scripts/build.sh                # Option 1 rapid prototyping (Linux remoteproc0 /lib/firmware load)
```

> **Two-Stage R5F Lockstep Boot Toggle (`HSM_R5_EARLY_BOOT`):**
> - **`HSM_R5_EARLY_BOOT=1` (Option 2, default):** Embeds the RSA-4096 signed `destination_cpu=r5-lockstep` R5F ELF in `boot.bin` so CSU BootROM → FSBL (and multi-arch QEMU) boots R5F lockstep before U-Boot/Linux start, omits duplicate `/lib/firmware/image_echo_test` from Linux rootfs, locks **15 MiB** (`0x0a100000..0x0affffff` — R5 code/data + `.pqc_enclave`) in `DDR_XMPU0..5`, and attaches Linux `remoteproc0` in `RPROC_DETACHED` mode via the 1 MiB OpenAMP IPC window (`0x0a000000..0x0a0fffff`).
> - **`HSM_R5_EARLY_BOOT=0` (Option 1, rapid prototyping):** Omits the R5F partition from `boot.bin`, installs `/lib/firmware/image_echo_test` into Linux rootfs for fast dynamic `remoteproc0` reload, and locks the upper **8 MiB** `.pqc_enclave` (`0x0a800000..0x0affffff`) in `DDR_XMPU0..5`.
> - Invalid values (anything other than `"0"` or `"1"`) fail closed at BitBake configure/compile time.

---

### Step 5: Boot and Verify on Multi-Arch QEMU

Launch interactive QEMU inside the container (optionally capturing R5F0's isolated `UART1` output to `/tmp/r5-uart1.log`):

```bash
/workdir/scripts/run-qemu.sh
# Or with R5F0 UART1 console captured to a log file:
/workdir/scripts/run-qemu.sh zcu106-hsm-image-dev 'qemuparams=-serial mon:stdio -serial file:/tmp/r5-uart1.log'
```

*(Note: with default `HSM_R5_EARLY_BOOT=1`, QEMU starts PMU + R5F Lockstep FreeRTOS + A53 Linux concurrently so `remoteproc0` comes up in `detached` state ready for `r5-freertos-demo` to attach; with `HSM_R5_EARLY_BOOT=0`, R5F remains `offline` until Linux `remoteproc0` loads `/lib/firmware/image_echo_test`. Both `zcu106-hsm-image` and `zcu106-hsm-image-dev` also emit `.wic.bmap` files alongside `.wic.qemu-sd` for fast `bmaptool` ZCU106 SD card flashing.)*

Or run the raw Yocto command:

```bash
source /workdir/layers/poky/oe-init-build-env /workdir/build
runqemu zcu106-hsm-image-dev nographic slirp
```

Inside the ZCU106 Linux guest (`login: root`, no password):

```sh
uname -a
nproc
cat /sys/class/remoteproc/remoteproc0/state     # 'detached' when HSM_R5_EARLY_BOOT=1; 'offline' when =0
ls -l /lib/firmware/image_echo_test 2>&1 || true # absent in default early-boot mode; present when HSM_R5_EARLY_BOOT=0
r5-freertos-demo | tail -n 15                   # concise output (echo_test -n 5 logs ~9,500 lines if unfiltered)
```

Expected result:
- In default `HSM_R5_EARLY_BOOT=1` mode, R5F lockstep is already booted early from `boot.bin` (`remoteproc0/state` = `detached`), `r5-freertos-demo` attaches cleanly (`R5F0 state: attached`), and `echo_test -n 5` completes Rounds 0–4 with `Error count = 0`. In `HSM_R5_EARLY_BOOT=0` mode, `remoteproc0` loads `/lib/firmware/image_echo_test` (`R5F0 state: running`). In both modes, R5F0 prints `FreeRTOS Version: 10.6.1`, `openamp lib version: 1.9.0`, and `libmetal lib version: 1.9.1` on `UART1` (`/tmp/r5-uart1.log` when passed via `qemuparams`).
- Press `Ctrl+A` then `X` to exit QEMU.

Run the automated end-to-end QEMU smoke and layer checks:

```bash
python3 /workdir/scripts/verify-qemu.py                                                 # auto-detect R5 mode, R5 UART1, 4 TCM banks, RPMsg echo test
python3 /workdir/scripts/verify-qemu.py --expect-r5-mode early-boot                     # assert Option 2 early-boot attach, fail-closed --reload & 15 MiB XMPU
HSM_R5_EARLY_BOOT=0 python3 /workdir/scripts/verify-qemu.py --expect-r5-mode remoteproc # assert Option 1 dynamic load, R5 UART1 & 8 MiB XMPU
python3 /workdir/scripts/verify-qemu.py zcu106-hsm-image                                # prod dm-verity, locked root, R5 early-boot UART1 & hardening checks
python3 /workdir/scripts/verify-qemu.py --all --negative-tamper                         # dev, prod, FIT + dm-verity tamper checks
/workdir/scripts/check-layers.sh --quick --require-artifacts                            # syntax (bash/sh/py), bitbake -p, and Bootgen/FIT sign checks
/workdir/scripts/check-layers.sh --require-artifacts                                    # full yocto-check-layer + Bootgen/FIT checks
```

SSH into the running QEMU Linux guest from the host machine:

```bash
ssh -p 22222 root@localhost
```

---

## Development vs. Production Baseline Images

Two image recipes are provided in `layers/meta-zcu106-hsm/recipes-core/images/`:

| Dimension | Development (`zcu106-hsm-image-dev`) | Production Baseline (`zcu106-hsm-image`) |
|---|---|---|
| **Root & Login** | `allow-empty-password`, `empty-root-password`, `allow-root-login` | `EXTRA_IMAGE_FEATURES = ""` (`zcu106-hsm.conf`) + `IMAGE_FEATURES:remove` + `extrausers` (`usermod -L root;`) in `zcu106-hsm-image.bb`; `root` is locked (`Login incorrect`); add an account/SSH key via `EXTRA_USERS_PARAMS` when customizing for field use |
| **Network & Debug** | `ssh-server-openssh`, `openssh-sftp-server`, `tools-debug`, `gdbserver`, `tcf-agent` | Not installed |
| **Test/Demo Tools** | `rpmsg-echo-test`, `r5-demo-scripts` (`r5-freertos-demo`) | Not installed (only `kernel-module-rpmsg-char`, `kernel-module-rpmsg-ctrl`, `libcrypto`, `libmetal`, `open-amp`, `rpmsg-utils`; full `kernel-modules`, `openssl-bin`, VCU/Mali400/EFI/SATA/USB/DRM/sound bloat excluded) |
| **R5F0 Firmware** | `HSM_R5_BOOTBIN_PKG` (default `openamp-fw-echo-testd-freertos`): embedded in signed `boot.bin` when `HSM_R5_EARLY_BOOT=1`, or `/lib/firmware/image_echo_test` when `HSM_R5_EARLY_BOOT=0` | Placeholder `openamp-fw-echo-testd-freertos` (override `HSM_R5_BOOTBIN_PKG` / `HSM_R5_FW_ELF` with your PQC HSM firmware recipe) |
| **Security Baseline** | Signed `boot.bin` + `image.ub` FIT and `DDR_XMPU` enclave lock enabled with dev tools and passwordless root shell active (`scripts/build.sh`, `scripts/run-qemu.sh`) | **OS & Kernel Hardening**: `zcu106-hsm` distro with `hsm-kmeta` `.scc`/`.cfg` fragments (`seccomp`, `SW_TTBR0_PAN`, `INIT_ON_ALLOC_DEFAULT_ON`, `MODULE_SIG_FORCE`, `SECURITY_LOCKDOWN_LSM`, `SECURITY_YAMA`, `# CONFIG_BPF_SYSCALL`, `DEBUG_FS_ALLOW_NONE`, `PANIC_TIMEOUT=5`, headless `# CONFIG_ATA`/`USB_SUPPORT`/`MEDIA_SUPPORT`/`DRM`/`SOUND`/`BTRFS_FS`/`NFS_FS`, `# CONFIG_COREDUMP`), `read-only-rootfs`, `BAD_RECOMMENDATIONS` pruning `openssl-ossl-module-legacy` and `busybox-udhcpc`, loopback-only network, locked `root`, `oops=panic`; **Domain Isolation**: lockstep `R5_0_FREERTOS` (`256 KiB` combined ECC TCM with `.tcm_text`/`.tcm_enclave`, isolated `uart1`/`ttc3`/`ipi1`), `1 MiB` IPC + `15 MiB` XMPU-locked code/data/`.pqc_enclave` (`HSM_R5_EARLY_BOOT=1` default, or `8 MiB` loadable ELF + `8 MiB` `.pqc_enclave` when `=0`) with `:NONE` NOLOAD enclaves and linker `ASSERT()` bounds; **Verified Rootfs**: deterministic `PARTUUID` `dm-verity` (`panic_on_corruption`) mounted without initramfs; **Hardware RoT & Firewalls**: RSA-4096 `boot.bin` (`bh_auth_enable`, `FSBL_PROT_BYPASS_EXCLUDE`, signed `destination_cpu=r5-lockstep` ELF in early-boot mode), RSA-4096 FIT `image.ub` (`/boot/*` pruned from ext4), U-Boot `OF_SEPARATE` + `ENV_IS_NOWHERE` + `BOOTDELAY=-2` + `# CONFIG_ZYNQ_GEM`/unused commands/buses stripped, and MISRA-C typed XMPU/XPPU firewalls (`DDR_XMPU0..5`, `XMPU_FPD`, `XMPU_OCM`, `LPD_XPPU`) |

### Hardware Root of Trust, Verified Boot & Bus Firewalls

1. **Development Key Generation & Production Override (`scripts/gen-hsm-keys.sh`)**:
   - `scripts/init-build.sh` and `scripts/build.sh` call `zcu106_ensure_hsm_keys()` (`scripts/lib/oe-env.sh`) to idempotently generate development RSA-4096 keys under `build/hsm-keys/` (honoring `ZCU106_HSM_KEYDIR` / `HSM_KEYDIR`), skipping `mkdir`/`chmod`/generation when external or read-only `HSM_KEYDIR` / `HSM_BOOTGEN_PSK` / `HSM_BOOTGEN_SSK` / `UBOOT_SIGN_KEYDIR` keys already exist.
   - To supply externally managed/HSM keys without committing secrets, export `HSM_KEYDIR` (or `HSM_BOOTGEN_PSK`, `HSM_BOOTGEN_SSK`, `UBOOT_SIGN_KEYDIR`) before running `scripts/build.sh` (`scripts/lib/oe-env.sh` forwards them automatically via `BB_ENV_PASSTHROUGH_ADDITIONS`, and `xilinx-bootbin`/`hsm-fitimage` track key `[file-checksums]`).
2. **RSA-4096 Signed `boot.bin` (`layers/meta-zcu106-hsm-bsp/recipes-bsp/bootbin/xilinx-bootbin.bbappend`)**:
   - Signs FSBL, PMUFW, TF-A BL31, Linux DTB, `u-boot.elf`, and (when `HSM_R5_EARLY_BOOT=1`) the `destination_cpu=r5-lockstep` FreeRTOS firmware ELF (`HSM_R5_FW_ELF`) with `[auth_params] ppk_select=0; spk_id=0x00000000` and `[fsbl_config] bh_auth_enable`, exports `boot.bin.ppk0-efuse.txt` (`-efuseppkbits` SHA-3 PPK0 digest for silicon eFUSE provisioning), and runs `bootgen -arch zynqmp -verify` on every build.
   - *QEMU note:* `qemu-system-amd-fpga-multiarch` (patched via `qemu-xilinx-multiarch-helper-native_%.bbappend` for `R5_LOCKSTEP` TCM translation, `RPU_GLBL_CNTL=0x250`, `RST_LPD_TOP=0x80008fc8`, `RPU_0/1_CFG=0x1`, and `PMU_GLOBAL_GLOBAL_GEN_STORAGE4=0x22`) extracts ELF partitions from `boot.bin` via `ZynqmpBootImageLoader` without running CSU BootROM/FSBL, so `Secure Boot: not authenticated` appears in QEMU serial output even when `boot.bin` passes `bootgen -verify`.
3. **U-Boot Verified Boot & Single-Image `image.ub` (`layers/meta-zcu106-hsm-bsp/recipes-bsp/u-boot/u-boot-xlnx_%.bbappend`, `layers/meta-zcu106-hsm/classes/hsm-fitimage.bbclass`)**:
   - `CONFIG_OF_SEPARATE=y` (`# CONFIG_OF_BOARD is not set`) forces U-Boot to use its embedded `u-boot.dtb` carrying the `/signature/key-fit` (`required = "conf"`) RSA-4096 public key inside `u-boot.elf`, while `# CONFIG_DISTRO_DEFAULTS`, `# CONFIG_BOOTSTD`, `# CONFIG_EFI_LOADER`, `# CONFIG_LEGACY_IMAGE_FORMAT`, `# CONFIG_CMD_BOOTI`, `# CONFIG_USB`/`SATA`/`SCSI`/`AHCI`, `# CONFIG_ZYNQ_GEM`, `# CONFIG_CMD_NET`/`MEMORY`/`LOADB`/`LOADS`, `CONFIG_ENV_IS_NOWHERE=y`, `CONFIG_BOOTDELAY=-2`, and `UBOOT_BOOT_SCRIPT = ""` lock down the boot path to `mmc 0:1 /image.ub` (fallback `mmc 1:1 /image.ub`).
   - `hsm-fitimage.bbclass` deterministically `gzip`-compresses the Linux kernel (`mtime=0`, `~9.1 MB` `image.ub`, deployed with stable `*.rootfs.image.ub` symlinks) and signs per-image FIT images with deterministic `PARTUUID=<SOURCE_DATE_EPOCH>-02` `dm-verity` `bootargs` (`dm-mod.waitfor=PARTUUID=...`, `dm-mod.create="vroot..."`, `oops=panic`) for `zcu106-hsm-image` (and clean rootfs `bootargs` for `zcu106-hsm-image-dev`), pruning `/boot/*` from ext4 so the `128 MiB` Partition 1 carries only `boot.bin` and `image.ub`. Both `u-boot-xlnx_%.bbappend` and `hsm-fitimage.bbclass` track FIT key `[file-checksums]` so key rotation cleanly invalidates `sstate-cache`.
   - Linux kernel configuration uses `hsm-kmeta` `.scc`/`.cfg` fragments (`layers/meta-zcu106-hsm/recipes-kernel/linux/files/hsm-kmeta/`): `hsm-hardening.scc` (including `CONFIG_SECURITY_YAMA=y`, `# CONFIG_BPF_SYSCALL`, `CONFIG_PANIC_TIMEOUT=5`, and `# CONFIG_COREDUMP`), `hsm-dm-verity.scc`, and `hsm-headless.scc` (`# CONFIG_ATA`, `# CONFIG_USB_SUPPORT`, `# CONFIG_MEDIA_SUPPORT`, `# CONFIG_DRM`, `# CONFIG_SOUND`, `# CONFIG_BTRFS_FS`, `# CONFIG_NFS_FS`); `VERITY_SALT` is exposed via `BB_ENV_PASSTHROUGH_ADDITIONS` (always override the default dev salt per release in production), and `zcu106-hsm-image` excludes `openssl-ossl-module-legacy` + `busybox-udhcpc` via `BAD_RECOMMENDATIONS` and restricts `/etc/network/interfaces` to loopback (`lo`) only.
4. **Shared XMPU/XPPU Firewalls & Split `.pqc_enclave` (`layers/meta-zcu106-hsm-bsp/recipes-bsp/hsm-xpu-policy/files/hsm_xpu_policy.h`)**:
   - `rproc0@a000000` (`16 MiB`) is partitioned in `r5f0-openamp-lscript.ld` according to `HSM_R5_EARLY_BOOT`:
     - **`HSM_R5_EARLY_BOOT=1` (Option 2, default):** `0x0a000000..0x0a0fffff` (`1 MiB` OpenAMP resource-table IPC window), `0x0a100000..0x0a7fffff` (`7 MiB` XMPU-locked R5 `.text`/`.rodata`/`.data`/`.bss`/`.heap`/`.stack`), and `0x0a800000..0x0affffff` (`8 MiB` XMPU-locked `.pqc_enclave` `NOLOAD`), with `DDR_XMPU0..5` locking the full **15 MiB** (`0x0a100000..0x0affffff`) to `RPU0`-only.
     - **`HSM_R5_EARLY_BOOT=0` (Option 1, prototyping):** `0x0a000000..0x0a7fffff` (`8 MiB` Linux-loadable ELF region) and `0x0a800000..0x0affffff` (`8 MiB` XMPU-locked `.pqc_enclave` `NOLOAD`), with `DDR_XMPU0..5` locking `0x0a800000..0x0affffff` to `RPU0`-only.
   - Wired identically into silicon FSBL (`fsbl-firmware_%.bbappend`) and TF-A BL31 (`trusted-firmware-a_%.bbappend` + `0001-plat-xilinx-enforce-hsm-xpu-policy.patch`), with compile-time DT alignment verified by `hsm-xpu-assert.inc`:
     - `DDR_XMPU0` (`CTRL = 0xB`, `AlignCfg=1` 1 MiB): denies LPD non-RPU0 masters (`R00`), allows RPU0 SMIDs (`R01`/`R02`) into the locked enclave (`0x0a100000..0x0affffff` or `0x0a800000..0x0affffff`).
     - `DDR_XMPU1..5`: denies APU, FPD DMA, DP/GPU/USB/SATA, and PL HP masters from reading or writing the locked enclave.
     - `LPD_XPPU`: isolates `UART1` (`0xff010000`), `TTC3` (`0xff140000`), and `IPI1` (`0xff310000`) to `RPU0 + PMU`, `IPI0` (`0xff300000`) to `APU + PMU`, and `LPD_XPPU`/`SINK` (`ap 152, 156`) and `OCM_XMPU_CFG` (`ap 167`) control registers to `PMU`-only, locking `XMPU_DDR0..5`, `XMPU_FPD`, and `XMPU_OCM` via `LOCK.REGWRDIS = 1`.
     - *QEMU note:* `hsm_apply_xpu_policy()` programs all bus firewalls and verifies `LOCK.REGWRDIS` readback (calling `panic()` in TF-A BL31 on mismatch; `fsbl-firmware` compiles with `-DFSBL_PROT_BYPASS_EXCLUDE`). Under QEMU (`CSU_VERSION.PLATFORM == 0x3`), readback verification runs on `DDR_XMPU0..5` and `XMPU_OCM` (`XMPU_FPD` `0xFD5D0000` is omitted in upstream `board-zynqmp-zcu102.dtb`), and `LPD_XPPU` populates the master/aperture permission tables while leaving `CTRL.ENABLE` bypassed because upstream QEMU `xlnx-zynqmp-xppu` enforces `min_access_size = 4` and drops 16-bit writes such as `sdhci_writew(SDHCI_CLOCK_CONTROL)`. Silicon verifies all 8 XMPUs and sets `LPD_XPPU.CTRL.ENABLE = 1`.

---

## Application & Library SDKs (A53 Linux + R5F0 FreeRTOS)

Build both self-extracting SDK installers inside the container:

```bash
/workdir/scripts/build-sdks.sh
```

By default, this builds:
1. **A53 Linux SDK** (`bitbake zcu106-hsm-image -c populate_sdk`):
   * Output: `build/tmp/deploy/sdk/zcu106-hsm-glibc-x86_64-zcu106-hsm-image-cortexa72-cortexa53-zynqmp-zcu106-hsm-multidomain-toolchain-*.sh`
   * Includes `aarch64-poky-linux-gcc/g++/gdb`, `cmake`, `ninja`, `meson`, `pkg-config`, and target sysroot headers/libraries for `glibc`, `openssl` (`libcrypto`), `libmetal`, and `open-amp`.
   * *(Pass `zcu106-hsm-image-dev` as an argument to `build-sdks.sh` if you also want debug/dev target packages in the Linux SDK sysroot.)*
2. **R5F0 FreeRTOS SDK** (`bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:zcu106-hsm-r5-freertos-sdk`):
   * Recipe: `layers/meta-zcu106-hsm/recipes-core/meta/zcu106-hsm-r5-freertos-sdk.bb`
   * Output: `build/tmp-zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos/deploy/sdk/zcu106-hsm-r5-freertos-x86_64-toolchain-1.0.sh`
   * Includes `arm-xilinx-eabi-gcc/g++/gdb`, `cmake`, `ninja`, `pkg-config`, `Xilinx.spec`, DT-derived `r5f0-openamp-lscript.ld` (`/usr/share/zcu106-hsm/r5f0-openamp-lscript.ld` with W^X `PHDRS`, 256 KiB combined lockstep TCM `.tcm_text`/`.tcm_enclave`, `:NONE` NOLOAD `.pqc_enclave`, and `HSM_R5_EARLY_BOOT`-aware XMPU DDR layout), `newlib`, `libgloss`, `freertos10-xilinx` (`FreeRTOS.h`, `libfreertos.a`), `libxil` (pruned to `common`, `scugic`, `uartps`, `ipipsu`, `ttcps`), `xilstandalone`, `xiltimer`, `libmetal-xlnx`, `open-amp-xlnx`, SDT/device-tree headers, and automatic `environment-setup.d` / CMake toolchain hooks.

### Installing and Using the SDKs

```bash
mkdir -p /workdir/sdk/linux /workdir/sdk/freertos-r5
./build/tmp/deploy/sdk/zcu106-hsm-glibc-x86_64-zcu106-hsm-image-*.sh -y -d /workdir/sdk/linux
./build/tmp-zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos/deploy/sdk/zcu106-hsm-r5-freertos-x86_64-toolchain-1.0.sh -y -d /workdir/sdk/freertos-r5
```

**A53 Linux custom CMake app/library example:**

```bash
source /workdir/sdk/linux/environment-setup-cortexa72-cortexa53-poky-linux
cmake -S /path/to/linux-app -B build-linux -G Ninja
cmake --build build-linux
```

**R5F0 FreeRTOS custom CMake app/library example:**

```bash
source /workdir/sdk/freertos-r5/environment-setup-cortexr5-vfpv3d16-xilinx-eabi
cmake -S /path/to/r5-app -B build-r5 -G Ninja
cmake --build build-r5
```

*(Pass `-DR5_FREERTOS_LSCRIPT=/path/to/custom-lscript.ld` if overriding the default `${SDKTARGETSYSROOT}/usr/share/zcu106-hsm/r5f0-openamp-lscript.ld`.)*

> Link R5F0 FreeRTOS executables with `-Wl,--start-group -lfreertos -lopen_amp -lmetal -lxilstandalone -lxil -lxiltimer -lscugic -luartps -lipipsu -lttcps -lc -lgcc -Wl,--end-group` and the SDK's DT-derived `r5f0-openamp-lscript.ld` matching `rproc0` (`0xa000000`, `16 MiB`) and R5F0 ATCM/BTCM (`0x0` / `0x20000`).

---

## Rapid Prototyping Guide for PQC HSM

- **R5F0 FreeRTOS firmware (HSM crypto enclave side)**:
  - Built under multiconfig `zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos` (`DISTRO = "xilinx-freertos"`, `ESW_MACHINE = "psu_cortexr5_0"`).
  - Upstream OpenAMP FreeRTOS recipe: `layers/meta-xilinx/meta-xilinx-core/dynamic-layers/openamp-layer/recipes-openamp/rpmsg-examples/open-amp-xlnx-echo_v2026.1.bb` (paired with `layers/meta-xilinx/meta-xilinx-standalone-sdt/recipes-applications/openamp-fw/openamp-fw-echo-testd.bb`).
  - Prototype rapidly using `/workdir/sdk/freertos-r5`, then integrate into Yocto via `layers/meta-zcu106-hsm/recipes-firmware/`:
    - For **Option 2 (`HSM_R5_EARLY_BOOT=1`, default)**, override `HSM_R5_FW_RECIPE`, `HSM_R5_FW_ELF`, and `HSM_R5_BOOTBIN_PKG` (via `auto.conf`/`local.conf` or environment variables forwarded by `scripts/lib/oe-env.sh`) so `xilinx-bootbin` embeds and signs your custom PQC ELF directly inside `boot.bin`.
    - For **Option 1 (`HSM_R5_EARLY_BOOT=0`)**, package its `.elf` into Linux `/lib/firmware/` using `inherit fw-package` (matching `layers/meta-xilinx/docs/README.fw.package.md`) and point `HSM_R5_BOOTBIN_PKG` at your firmware package.
  - **Linker note:** The SDK's `r5f0-openamp-lscript.ld` (derived from `CONFIG_DTFILE` and `HSM_R5_EARLY_BOOT` by `r5f0-openamp-linker-script_1.0.bb`) exposes 256 KiB combined lockstep TCM (`128 KiB` ATCM `0x0..0x1ffff` with optional `.tcm_text`, and `128 KiB` BTCM `0x20000..0x3ffff` with `.tcm_enclave` `NOLOAD` for zero-wait-state ECC key scratchpad), exports `__hsm_r5_early_boot__`, `__hsm_xmpu_locked_start__`, `__hsm_xmpu_locked_end__`, and `__tcm_enclave_{start,end}__`, and splits the 16 MiB `rproc0` DDR carveout (`0xa000000`) into a `1 MiB` OpenAMP IPC window (`0x0a000000..0x0a0fffff`) + `7 MiB` XMPU-locked code/data/heap/stack (`0x0a100000..0x0a7fffff`) + `8 MiB` XMPU-locked `.pqc_enclave` (`0x0a800000..0x0affffff`) when `HSM_R5_EARLY_BOOT=1` (or `4 KiB` IPC + `8 MiB - 4 KiB` loadable ELF + `8 MiB` `.pqc_enclave` when `HSM_R5_EARLY_BOOT=0`). *(Note: the placeholder upstream `open-amp-xlnx-echo-freertos.elf` uses AMD's stock linker layout placing `.text` at `0x0a000200` inside the 1 MiB IPC window; custom PQC firmware linked with the SDK's `r5f0-openamp-lscript.ld` places all code and data inside the XMPU-locked `0x0a100000..0x0affffff` region.)*
- **A53 Linux client / HSM service (rich OS side)**:
  - Prototype rapidly using `/workdir/sdk/linux` (`libcrypto`, `libmetal`, `libopen_amp`), then add Linux daemon/CLI recipes in `layers/meta-zcu106-hsm/recipes-apps/` and append them to `IMAGE_INSTALL` in `layers/meta-zcu106-hsm/recipes-core/images/zcu106-hsm-image-common.inc`.
  - Rebuild incrementally via `/workdir/scripts/build.sh` (reusing `sstate-cache/`).
