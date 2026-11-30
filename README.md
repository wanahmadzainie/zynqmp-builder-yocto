# ZCU106 Yocto / AMD EDF (`rel-v2026.1`) Multi-Arch QEMU Setup (A53 Linux + R5F0 FreeRTOS)

Reproducible step-by-step setup for prototyping a **Post-Quantum Cryptography (PQC) Hardware Security Module (HSM)** on **AMD Zynq UltraScale+ MPSoC ZCU106** using **AMD's official `rel-v2026.1` (`amd-edf-rel-v26.06.1-update1`, Yocto 5.0 Scarthgap) System Device Tree (SDT) + `gen-machineconf` + Lopper + Multiconfig + `fw-package`** workflow (no deprecated XSCT/`meta-xilinx-tools` steps).

- **Cortex-A53 APU (4 cores)**: Linux (`6.18.10-xilinx`, `poky` 5.0.15) — host / rich OS / OpenAMP RPMsg master
- **Cortex-R5F0 RPU**: FreeRTOS (`10.6.1`, `xilinx-freertos`) — isolated crypto / HSM firmware (`/lib/firmware/image_echo_test`, 16 MiB `rproc0` DDR carveout) loaded via `remoteproc0` and communicating over OpenAMP RPMsg (`libmetal` + `virtio_rpmsg_bus`)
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
├── docker-compose.yml          # Container definition, volume mount, configurable host ports
├── entrypoint.sh               # Adapts container 'yocto' UID/GID when HOST_UID/GID != 1000
├── .dockerignore               # Excludes build/caches/layers/sdk from Docker build context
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
│   └── meta-zcu106-hsm/        # Custom BSP, images, and R5 FreeRTOS SDK layer
├── build/                      # BitBake build directory (conf/, tmp*/, output/, hw-description/)
└── scripts/
    ├── setup-layers.sh         # Clones pinned rel-v2026.1 upstream layers
    ├── init-build.sh           # Generates build/conf/{bblayers.conf,auto.conf}
    ├── build.sh                # Builds A53 Linux + R5F0 FreeRTOS targets
    ├── build-sdks.sh           # Builds A53 Linux + R5F0 FreeRTOS SDK installers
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

From the project directory, build and start the container in detached mode matching your host UID/GID (note: do **not** use `UID` in bash since `UID` is a readonly shell variable; use `HOST_UID` and `HOST_GID`):

```bash
HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d --build
```

> **Port Mapping Note:** Inside QEMU/container, SSH, GDB, and TCF use `2222`, `2345`, and `1534`. By default, `docker-compose.yml` maps these to host ports `22222`, `22345`, and `21534` to avoid colliding with existing services on shared build hosts. Override them if needed:
> ```bash
> QEMU_SSH_PORT=2222 QEMU_GDB_PORT=2345 QEMU_TCF_PORT=1534 HOST_UID=$(id -u) HOST_GID=$(id -g) docker compose up -d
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
       /workdir/layers/meta-zcu106-hsm
   ```

3. `layers/meta-zcu106-hsm` defines the ZCU106 HSM domain configuration:
   - `conf/domainyaml/zcu106-hsm-domains.yaml`: Enables `APU_Linux` and `R5_0_FREERTOS` (`psu_cortexr5_0`) without unused `R5_1_BAREMETAL`.
   - `conf/domainyaml/zcu106-openamp-overlay.yaml`: ZynqMP OpenAMP `remoteproc` + `rpmsg` reserved memory (`rproc0@9800000` 16 MiB, `vdev0vring0@a800000`, `vdev0vring1@a804000`, `vdev0buffer@a808000`), R5F0 ATCM (`psu_r5_0_atcm_global@ffe00000`), IPI mailbox (`ipi_0_to_ipi_1` / `ipi_1_to_ipi_0`), and TTC timers (`ttc0`, `ttc1`, `ttc3`).
   - `conf/machineyaml/zynqmp-zcu106-hsm-multidomain.yaml`: Inherits AMD's official `zynqmp-zcu106-sdt-full.yaml` (using the `2026.1` ZCU106 SDT tarball), attaches the domain files above, and sets `CONFIG_YOCTO_BBMC_CORTEXR5_1_BAREMETAL: n`.

4. (Only needed if regenerating from updated SDT/domain YAML) Run `gen-machineconf`:
   ```bash
   export PATH="${PATH}:/workdir/layers/meta-xilinx/meta-xilinx-core/gen-machine-conf"
   gen-machineconf \
       --template /workdir/layers/meta-zcu106-hsm/conf/machineyaml/zynqmp-zcu106-hsm-multidomain.yaml \
       -c /workdir/layers/meta-zcu106-hsm/conf
   ```
   This generates:
   - `conf/machine/zynqmp-zcu106-hsm-multidomain.conf`
   - `conf/multiconfig/zynqmp-zcu106-hsm-multidomain-{cortexa53-fsbl,cortexr5-0-freertos,microblaze-pmu}.conf`
   - `conf/dts/zynqmp-zcu106-hsm-multidomain/cortexa53-linux.dts` (with `remoteproc@ffe00000` / `r5f@0` and RPMsg carveouts)

---

### Step 4: Configure `auto.conf` and Build Images

Run `/workdir/scripts/init-build.sh` to generate `/workdir/build/conf/bblayers.conf` and `/workdir/build/conf/auto.conf`:
- Sets `EXTRA_IMAGE_FEATURES = ""` in `auto.conf` so Poky's default `local.conf` (`EXTRA_IMAGE_FEATURES ?= "debug-tweaks"`) does **not** leak passwordless root login into `zcu106-hsm-image`.
- Enables `INHERIT += "rm_work"`, `BB_HASHSERVE ?= "auto"`, `BB_SIGNATURE_HANDLER ?= "OEEquivHash"`, and `oe.utils.cpu_count(at_most=16)`.

Build the images:

```bash
source /workdir/layers/poky/oe-init-build-env /workdir/build
bitbake -p
/workdir/scripts/build.sh                  # builds zcu106-hsm-image-dev + freertos-hello-world
/workdir/scripts/build.sh zcu106-hsm-image # builds production baseline image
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
runqemu zcu106-hsm-image-dev nographic slirp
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

Run the automated end-to-end QEMU smoke test:

```bash
python3 /workdir/scripts/verify-qemu.py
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
| **Root & Login** | `allow-empty-password`, `empty-root-password`, `allow-root-login` | `EXTRA_IMAGE_FEATURES = ""` + `IMAGE_FEATURES:remove` in `zcu106-hsm-image.bb`; passwordless `root` blocked (`Login incorrect`); add an account/SSH key via `extrausers` (`EXTRA_USERS_PARAMS`) when customizing for field use |
| **Network & Debug** | `ssh-server-openssh`, `openssh-sftp-server`, `tools-debug`, `gdbserver`, `tcf-agent` | Not installed |
| **Test/Demo Tools** | `rpmsg-echo-test`, `r5-demo-scripts` (`r5-freertos-demo`) | Not installed (only `kernel-modules`, `libcrypto`, `libmetal`, `open-amp`, `rpmsg-utils`; `openssl-bin` is in dev only) |
| **R5F0 Firmware** | `openamp-fw-echo-testd-freertos` (`/lib/firmware/image_echo_test`) | Placeholder `openamp-fw-echo-testd-freertos` until replaced by your PQC HSM firmware recipe |
| **Status / Hardening Roadmap** | Ready for QEMU prototyping (`scripts/build.sh`, `scripts/run-qemu.sh`) | Baseline only: before field deployment, move from reference `DISTRO = "poky"` to a hardened custom distro, restrict R5F0 DDR/UART (`uart1`) + enable XMPU/XPPU, enable read-only rootfs/`dm-verity`, and sign/encrypt `BOOT.bin` via Bootgen |

---

## Application & Library SDKs (A53 Linux + R5F0 FreeRTOS)

Build both self-extracting SDK installers inside the container:

```bash
/workdir/scripts/build-sdks.sh
```

By default, this builds:
1. **A53 Linux SDK** (`bitbake zcu106-hsm-image -c populate_sdk`):
   * Output: `build/tmp/deploy/sdk/poky-glibc-x86_64-zcu106-hsm-image-cortexa72-cortexa53-zynqmp-zcu106-hsm-multidomain-toolchain-*.sh`
   * Includes `aarch64-poky-linux-gcc/g++/gdb`, `cmake`, `ninja`, `meson`, `pkg-config`, and target sysroot headers/libraries for `glibc`, `openssl` (`libcrypto`), `libmetal`, and `open-amp`.
   * *(Pass `zcu106-hsm-image-dev` as an argument to `build-sdks.sh` if you also want debug/dev target packages in the Linux SDK sysroot.)*
2. **R5F0 FreeRTOS SDK** (`bitbake mc:zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos:zcu106-hsm-r5-freertos-sdk`):
   * Recipe: `layers/meta-zcu106-hsm/recipes-core/meta/zcu106-hsm-r5-freertos-sdk.bb`
   * Output: `build/tmp-zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos/deploy/sdk/zcu106-hsm-r5-freertos-x86_64-toolchain-1.0.sh`
   * Includes `arm-xilinx-eabi-gcc/g++/gdb`, `cmake`, `ninja`, `pkg-config`, `Xilinx.spec`, `r5f0-openamp-lscript.ld` (`/usr/share/zcu106-hsm/r5f0-openamp-lscript.ld`), `newlib`, `libgloss`, `freertos10-xilinx` (`FreeRTOS.h`, `libfreertos.a`), `libxil`, `xilstandalone`, `xiltimer`, `libmetal-xlnx`, `open-amp-xlnx`, `scugic`, `uartps`, `ipipsu`, `ttcps`, SDT/device-tree headers, and automatic `environment-setup.d` / CMake toolchain hooks.

### Installing and Using the SDKs

```bash
mkdir -p /workdir/sdk/linux /workdir/sdk/freertos-r5
./build/tmp/deploy/sdk/poky-glibc-x86_64-zcu106-hsm-image-*.sh -y -d /workdir/sdk/linux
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

> Link R5F0 FreeRTOS executables with `-Wl,--start-group -lfreertos -lopen_amp -lmetal -lxilstandalone -lxil -lxiltimer -lscugic -luartps -lipipsu -lttcps -lc -lgcc -Wl,--end-group` and a linker script matching `rproc0` (`0x9800000`, `16 MiB`) and R5F0 ATCM/BTCM (`0x0` / `0x20000`).

---

## Rapid Prototyping Guide for PQC HSM

- **R5F0 FreeRTOS firmware (HSM crypto enclave side)**:
  - Built under multiconfig `zynqmp-zcu106-hsm-multidomain-cortexr5-0-freertos` (`DISTRO = "xilinx-freertos"`, `ESW_MACHINE = "psu_cortexr5_0"`).
  - Upstream OpenAMP FreeRTOS recipe: `layers/meta-xilinx/meta-xilinx-core/dynamic-layers/openamp-layer/recipes-openamp/rpmsg-examples/open-amp-xlnx-echo_v2026.1.bb` (paired with `layers/meta-xilinx/meta-xilinx-standalone-sdt/recipes-applications/openamp-fw/openamp-fw-echo-testd.bb`).
  - Prototype rapidly using `/workdir/sdk/freertos-r5`, then integrate into Yocto via `layers/meta-zcu106-hsm/recipes-firmware/` and package its `.elf` into Linux `/lib/firmware/` using `inherit fw-package` (matching `layers/meta-xilinx/docs/README.fw.package.md`).
  - **Linker note:** `open-amp-xlnx-echo-freertos` places `.rodata`/`.data`/`.bss`/`.heap`/`.stack` in `psu_r5_0_btcm_MEM_0` (64 KiB). For large PQC key/polynomial tables and stacks (ML-KEM / ML-DSA / SLH-DSA), customize `lscript.ld` in your firmware recipe to place bulk data/heap/stack sections in the 16 MiB `rproc0` DDR region (`0x9800000`).
- **A53 Linux client / HSM service (rich OS side)**:
  - Prototype rapidly using `/workdir/sdk/linux` (`libcrypto`, `libmetal`, `libopen_amp`), then add Linux daemon/CLI recipes in `layers/meta-zcu106-hsm/recipes-apps/` and append them to `IMAGE_INSTALL` in `layers/meta-zcu106-hsm/recipes-core/images/zcu106-hsm-image-common.inc`.
  - Rebuild incrementally via `/workdir/scripts/build.sh` (reusing `sstate-cache/`).
