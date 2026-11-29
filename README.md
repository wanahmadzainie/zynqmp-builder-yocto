# ZCU106 Yocto / AMD EDF (`rel-v2026.1`) Multi-Arch QEMU Setup (A53 Linux + R5F0 FreeRTOS)

Reproducible step-by-step setup for prototyping a **Post-Quantum Cryptography (PQC) Hardware Security Module (HSM)** on **AMD Zynq UltraScale+ MPSoC ZCU106** using **AMD's official `rel-v2026.1` (`amd-edf-rel-v26.06.1-update1`, Yocto 5.0 Scarthgap) System Device Tree (SDT) + `gen-machineconf` + Lopper + Multiconfig + `fw-package`** workflow (no deprecated XSCT/`meta-xilinx-tools` steps).

- **Cortex-A53 APU (4 cores)**: Linux (`6.18.10-xilinx`, `poky` 5.0.15) — host / rich OS / OpenAMP RPMsg master
- **Cortex-R5F0 RPU**: FreeRTOS (`10.6.1`, `xilinx-freertos`) — isolated crypto / HSM firmware (`/lib/firmware/image_echo_test`) loaded via `remoteproc0` and communicating over OpenAMP RPMsg (`libmetal` + `virtio_rpmsg_bus`)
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

For full manual step-by-step details (including `gen-machineconf` SDT generation), see the sections below.

---

## Directory Layout

```text
zynqmp-builder-yocto/
├── Dockerfile                  # Ubuntu 24.04 Yocto Scarthgap + SDT/QEMU build container
├── docker-compose.yml          # Container definition, volume mount, configurable host ports
├── entrypoint.sh               # Maps container 'yocto' user to host UID/GID
├── .dockerignore               # Excludes build/caches/layers from Docker build context
├── downloads/                  # Shared BitBake DL_DIR
├── sstate-cache/               # Shared BitBake SSTATE_DIR
├── layers/
│   ├── poky/                   # rel-v2026.1 (Scarthgap)
│   ├── meta-openembedded/      # rel-v2026.1
│   ├── meta-virtualization/    # rel-v2026.1
│   ├── meta-arm/               # rel-v2026.1
│   ├── meta-openamp/           # rel-v2026.1
│   ├── meta-xilinx/            # rel-v2026.1 (--recurse-submodules -> gen-machine-conf)
│   ├── meta-amd-adaptive-socs/ # rel-v2026.1
│   └── meta-zcu106-hsm/        # Custom BSP/image layer generated with gen-machineconf
├── build/                      # BitBake build directory (conf/, tmp*/, output/, hw-description/)
└── scripts/
    ├── setup-layers.sh         # Clones pinned rel-v2026.1 upstream layers
    ├── init-build.sh           # Initializes build/conf/{bblayers,local}.conf
    ├── build.sh                # Builds A53 Linux + R5F0 FreeRTOS targets
    ├── run-qemu.sh             # Convenience wrapper around runqemu
    └── verify-qemu.py          # Automated PTY boot + R5F0 FreeRTOS OpenAMP RPMsg test
```

---

## Step-by-Step Reproduction Guide (From Scratch)

### Prerequisites on Host Machine
- Linux host with Docker Engine & Docker Compose plugin (`docker compose version`)
- ~100 GB free disk space (build + downloads + sstate-cache) and >= 16–32 GB RAM

---

### Step 1: Build and Start the Ubuntu 24.04 Yocto Container

From an empty project directory (e.g. `mkdir zynqmp-builder-yocto && cd zynqmp-builder-yocto`), create `.dockerignore`, `entrypoint.sh`, `Dockerfile`, and `docker-compose.yml` (already present in this repository).

Start the container in detached mode, matching your host UID/GID (note: do **not** use `UID` in bash since `UID` is a readonly shell variable; use `HOST_UID` and `HOST_GID`):

```bash
HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d --build
```

> **Port Mapping Note:** Inside QEMU/container, SSH, GDB, and TCF use `2222`, `2345`, and `1534`. By default, `docker-compose.yml` maps these to host ports `22222`, `22345`, and `21534` to avoid colliding with existing SSH tunnels on shared build hosts. Override them if needed:
> ```bash
> QEMU_SSH_PORT=2222 QEMU_GDB_PORT=2345 QEMU_TCF_PORT=1534 HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d
> ```

Enter the container as user `yocto`:

```bash
docker exec -it -u yocto zynqmp-zcu106-yocto bash
```

*(Wait ~2 seconds after `docker compose up -d` on first start for `entrypoint.sh` to finish creating the `yocto` user.)*

---

### Step 2: Clone Official AMD `rel-v2026.1` Layers

Inside the container (`/workdir`):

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

2. Add base caches and sanity flags to `/workdir/build/conf/local.conf`:
   ```bitbake
   DL_DIR = "${TOPDIR}/../downloads"
   SSTATE_DIR = "${TOPDIR}/../sstate-cache"
   BB_NUMBER_THREADS ?= "6"
   PARALLEL_MAKE ?= "-j 6"
   LICENSE_FLAGS_ACCEPTED += "xilinx"
   SKIP_META_VIRT_SANITY_CHECK = "1"
   SKIP_META_SECURITY_SANITY_CHECK = "1"
   SKIP_META_TPM_SANITY_CHECK = "1"
   ```

3. Register official layers in `/workdir/build/conf/bblayers.conf`:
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
       /workdir/layers/meta-amd-adaptive-socs/meta-amd-adaptive-socs-bsp
   ```

4. Create custom layer `layers/meta-zcu106-hsm` (`bitbake-layers create-layer --add-layer -p 9 /workdir/layers/meta-zcu106-hsm`) with:
   - `conf/domainyaml/zcu106-openamp-overlay.yaml`: ZynqMP OpenAMP `remoteproc` + `rpmsg` reserved memory (`0x9800000`..`0x9968000`), R5F0 TCM (`psu_r5_0_atcm_global@ffe00000`, `psu_r5_0_btcm_global@ffe20000`), IPI mailbox (`ipi_0_to_ipi_1` / `ipi_1_to_ipi_0`), and TTC timers (`ttc0`, `ttc1`, `ttc3`).
   - `conf/machineyaml/zynqmp-zcu106-hsm-multidomain.yaml`: Inherits AMD's official `zynqmp-zcu106-sdt-full.yaml` (using the official `2026.1` ZCU106 SDT tarball) and adds `zynqmp-multidomain-base.yaml` + `zcu106-openamp-overlay.yaml` + `zcu106-linux-overlay.yaml`.

5. Generate the machine, multiconfigs, and domain DTS files using `gen-machineconf`:
   ```bash
   export PATH="${PATH}:/workdir/layers/meta-xilinx/meta-xilinx-core/gen-machine-conf"
   gen-machineconf \
       --template /workdir/layers/meta-zcu106-hsm/conf/machineyaml/zynqmp-zcu106-hsm-multidomain.yaml \
       -c /workdir/layers/meta-zcu106-hsm/conf
   ```
   This generates:
   - `conf/machine/zynqmp-zcu106-hsm-multidomain.conf`
   - `conf/multiconfig/zynqmp-zcu106-hsm-multidomain-{cortexa53-fsbl,cortexr5-0-freertos,cortexr5-1-baremetal,microblaze-pmu}.conf`
   - `conf/dts/zynqmp-zcu106-hsm-multidomain/cortexa53-linux.dts` (with `remoteproc@ffe00000` / `r5f@0` and RPMsg carveouts)

---

### Step 4: Configure `local.conf` and Build Images

Ensure `/workdir/build/conf/local.conf` includes:

```bitbake
MACHINE = "zynqmp-zcu106-hsm-multidomain"
DISTRO = "poky"
DISTRO_FEATURES:append = " openamp"
ENABLE_OPENAMP_DTSI = "2"
PREFERRED_PROVIDER_openamp-fw-echo-testd = "openamp-fw-echo-testd-freertos"

XILINX_QEMUBOOT = "1"
QB_SLIRP_OPT:forcevariable = "-netdev user,id=net0,hostfwd=tcp:0.0.0.0:2222-:22,hostfwd=tcp:0.0.0.0:2345-:2345,hostfwd=tcp:0.0.0.0:1534-:1534"
PACKAGECONFIG:remove:pn-qemu-xilinx-system-native = "virglrenderer epoxy"
PACKAGECONFIG:remove:pn-qemu-xilinx-native = "virglrenderer epoxy sdl"
PACKAGECONFIG:remove:pn-qemu-system-native = "virglrenderer epoxy sdl"

EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login ssh-server-openssh tools-debug"
IMAGE_INSTALL:append = " gdbserver tcf-agent"
```

Verify recipe parsing and build the A53 Linux image (which automatically builds FSBL, PMU firmware, and the R5F0 FreeRTOS OpenAMP firmware packaged into `/lib/firmware/image_echo_test`) plus the standalone R5F0 FreeRTOS hello-world ELF:

```bash
bitbake -p
bitbake zcu106-hsm-image mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:freertos-hello-world
```

---

### Step 5: Boot and Verify on Multi-Arch QEMU

Launch interactive QEMU inside the container:

```bash
/workdir/scripts/run-qemu.sh
```

Or run the raw Yocto command:

```bash
source /workdir/layers/poky/oe-init-build-env /workdir/build
runqemu zcu106-hsm-image nographic slirp
```

Inside the ZCU106 Linux guest (`login: root`, no password):

```sh
uname -a
nproc
ls -l /lib/firmware/image_echo_test
r5-freertos-demo
```

Expected result:
- `remoteproc0` boots `/lib/firmware/image_echo_test` (`FreeRTOS Version: 10.6.1`, `openamp lib version: 1.9.0`, `libmetal lib version: 1.9.1`).
- `echo_test -n 5` completes Rounds 0–4 with `Error count = 0`.
- Press `Ctrl+A` then `X` to exit QEMU.

To run the automated end-to-end QEMU smoke test:

```bash
python3 /workdir/scripts/verify-qemu.py
```

To SSH into the running QEMU Linux guest from the host machine:

```bash
ssh -p 22222 root@localhost
```

---

## Rapid Prototyping Guide for PQC HSM

- **R5F0 FreeRTOS firmware (HSM crypto enclave side)**:
  - Built under multiconfig `zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos` (`DISTRO = "xilinx-freertos"`, `ESW_MACHINE = "psu_cortexr5_0"`).
  - Upstream OpenAMP FreeRTOS recipe: `layers/meta-xilinx/meta-xilinx-standalone-sdt/recipes-libraries/open-amp/open-amp-xlnx-echo.bb` (paired with `layers/meta-xilinx/meta-xilinx-standalone-sdt/recipes-applications/openamp-fw/openamp-fw-echo-testd.bb`).
  - Add your custom PQC FreeRTOS firmware recipe in `layers/meta-zcu106-hsm/recipes-firmware/` and package its `.elf` into Linux `/lib/firmware/` using `inherit fw-package` (matching `layers/meta-xilinx/docs/README.fw.package.md`).
- **A53 Linux client / HSM service (rich OS side)**:
  - Add Linux userspace daemon/CLI recipes (e.g., PKCS#11 / RPMsg `/dev/rpmsg*` client) in `layers/meta-zcu106-hsm/recipes-apps/` and append them to `IMAGE_INSTALL:append` in `layers/meta-zcu106-hsm/recipes-core/images/zcu106-hsm-image.bb`.
  - Rebuild incrementally in seconds/minutes via `bitbake zcu106-hsm-image` (reusing `sstate-cache/`).
