#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${PROJECT_DIR}/scripts/lib/oe-env.sh"
zcu106_init_oe_env "${PROJECT_DIR}"

MACHINE_NAME="zynqmp-zcu106-hsm-multidomain"
TEMPLATE_YAML="${PROJECT_DIR}/layers/meta-zcu106-hsm-bsp/conf/machineyaml/${MACHINE_NAME}.yaml"
CONF_DIR="${PROJECT_DIR}/layers/meta-zcu106-hsm-bsp/conf"

STAGING="${BUILD_DIR}/.bsp-gen"
rm -rf "${STAGING}"
mkdir -p "${STAGING}/conf"
cleanup() {
    rm -rf "${STAGING}"
}
trap cleanup EXIT

HW_ARGS=()
if [[ $# -gt 0 ]]; then
    HW_ARGS=(--hw-description "$1")
fi

# kconfig-frontends writes .tmpconfig in cwd and renames to KCONFIG_CONFIG;
# keep cwd on the same filesystem as STAGING/out to avoid EXDEV.
cd "${STAGING}"
export PATH="${PATH}:${PROJECT_DIR}/layers/meta-xilinx/meta-xilinx-core/gen-machine-conf"

gen-machineconf \
    --template "${TEMPLATE_YAML}" \
    "${HW_ARGS[@]}" \
    -c "${STAGING}/conf" \
    --output "${STAGING}/out"

# Locate esw-conf-native sysroot populated by gen-machineconf for selective R5 domain_access
ESW_NATIVE=""
for candidate in "${BUILD_DIR}"/tmp/work/x86_64-linux/esw-conf-native/*/recipe-sysroot-native; do
    if [[ -x "${candidate}/usr/bin/lopper" ]]; then
        ESW_NATIVE="${candidate}"
        break
    fi
done
if [[ -z "${ESW_NATIVE}" ]]; then
    echo "Error: esw-conf-native sysroot not found under ${BUILD_DIR}/tmp/work/x86_64-linux/esw-conf-native/" >&2
    exit 1
fi

export PATH="${ESW_NATIVE}/usr/bin/python3-native:${ESW_NATIVE}/usr/bin:${PATH}"
export LOPPER_DTC_FLAGS="-b 0 -@"
LOPPER="${ESW_NATIVE}/usr/bin/lopper"
ESW_DIR="${ESW_NATIVE}/usr/share/embeddedsw"
LOPS_DIR="$("${ESW_NATIVE}/usr/bin/python3-native/python3" -c "import lopper, os; print(os.path.join(os.path.dirname(lopper.__file__), 'lops'))")"

R5_MC="${MACHINE_NAME}-cortexr5-0-freertos"
R5_OUT="${STAGING}/r5-isolated"
mkdir -p "${R5_OUT}"

cat > "${R5_OUT}/lop-r5-hsm.dts" << "LOP_EOF"
/dts-v1/;
/ {
    compatible = "system-device-tree-v1";
    lops {
        lop_0 {
            compatible = "system-device-tree-v1,lop,modify";
            modify = "/chosen:bootargs:";
        };
        lop_1 {
            compatible = "system-device-tree-v1,lop,code-v1";
            code = "
                tcm_updates = {
                    '/axi/psu_r5_0_atcm@0': (0x0, 0x20000),
                    '/axi/psu_r5_0_btcm@20000': (0x20000, 0x20000),
                }
                phandles = {}
                for path, (base, size) in tcm_updates.items():
                    n = tree[path]
                    n['reg'].value = [0, base, 0, size]
                    n['xlnx,bank-size'].value = [size]
                    if n.phandle:
                        phandles[n.phandle] = size
                cpus = tree['/cpus-r5@0']
                amap = list(cpus['address-map'].value)
                for i in range(0, len(amap) - 3, 4):
                    if amap[i + 1] in phandles:
                        amap[i + 3] = phandles[amap[i + 1]]
                cpus['address-map'].value = amap
                return True
            ";
        };
    };
};
LOP_EOF

# Run domain_access strictly on R5_0_FREERTOS (never globally on APU_Linux which has no exhaustive access list)
"${LOPPER}" -O "${R5_OUT}" -f --enhanced \
    -i "${R5_OUT}/lop-r5-hsm.dts" \
    "${STAGING}/out/r5_0_freertos-chosen.dts" \
    "${R5_OUT}/r5-da.dts" \
    -- domain_access -t /domains/R5_0_FREERTOS

"${LOPPER}" -O "${R5_OUT}" -f --enhanced \
    "${R5_OUT}/r5-da.dts" \
    "${R5_OUT}/psu_cortexr5_0-openamp.dts" \
    -- openamp psu_cortexr5_0

"${LOPPER}" -O "${R5_OUT}" -f --enhanced \
    -i "${LOPS_DIR}/lop-r5-imux.dts" \
    "${R5_OUT}/psu_cortexr5_0-openamp.dts" \
    "${STAGING}/conf/dts/${MACHINE_NAME}/${R5_MC}.dts" \
    -- gen_domain_dts psu_cortexr5_0

"${LOPPER}" -O "${R5_OUT}" -f \
    "${R5_OUT}/psu_cortexr5_0-openamp.dts" \
    -- baremetaldrvlist_xlnx psu_cortexr5_0 "${ESW_DIR}"

sed "s/DISTRO_FEATURES/MACHINE_FEATURES/g" "${R5_OUT}/distro.conf" \
    > "${STAGING}/conf/machine/include/${MACHINE_NAME}/${R5_MC}-features.conf"
cp "${R5_OUT}/libxil.conf" \
    "${STAGING}/conf/machine/include/${MACHINE_NAME}/${R5_MC}-libxil.conf"

rm -rf "${CONF_DIR}/dts/${MACHINE_NAME}" \
       "${CONF_DIR}/machine/include/${MACHINE_NAME}" \
       "${CONF_DIR}/multiconfig"
mkdir -p "${CONF_DIR}/dts" "${CONF_DIR}/machine/include" "${CONF_DIR}/multiconfig"
cp -a "${STAGING}/conf/dts/${MACHINE_NAME}" "${CONF_DIR}/dts/"
cp -a "${STAGING}/conf/machine/include/${MACHINE_NAME}" "${CONF_DIR}/machine/include/"
cp -a "${STAGING}/conf/multiconfig/"* "${CONF_DIR}/multiconfig/"

echo "Updated generated BSP artifacts in ${CONF_DIR}."
