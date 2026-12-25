# Shared OpenEmbedded environment validation and initialization helper.
zcu106_init_oe_env() {
    local project_dir="$1"
    local build_dir="${project_dir}/build"

    if [ ! -f "${build_dir}/conf/auto.conf" ] || [ ! -f "${build_dir}/conf/bblayers.conf" ]; then
        echo "Error: ${build_dir}/conf/{auto.conf,bblayers.conf} not found. Run /workdir/scripts/init-build.sh first." >&2
        return 1
    fi

    export BUILD_DIR="${build_dir}"
    export BB_ENV_PASSTHROUGH_ADDITIONS="${BB_ENV_PASSTHROUGH_ADDITIONS:-} HSM_KEYDIR HSM_BOOTGEN_PSK HSM_BOOTGEN_SSK UBOOT_SIGN_KEYDIR VERITY_SALT HSM_R5_EARLY_BOOT HSM_R5_BOOTBIN_PKG HSM_R5_FW_RECIPE HSM_R5_FW_ELF"

    set +euo pipefail
    # shellcheck disable=SC1091
    source "${project_dir}/layers/poky/oe-init-build-env" "${build_dir}" > /dev/null
    set -euo pipefail
}

# Ensure RSA-4096 signing keys exist unless externally supplied paths are valid.
zcu106_ensure_hsm_keys() {
    local project_dir="$1"
    local keydir="${ZCU106_HSM_KEYDIR:-${HSM_KEYDIR:-${project_dir}/build/hsm-keys}}"
    local psk="${HSM_BOOTGEN_PSK:-${keydir}/psk.pem}"
    local ssk="${HSM_BOOTGEN_SSK:-${keydir}/ssk.pem}"
    local fit_dir="${UBOOT_SIGN_KEYDIR:-${keydir}}"

    if [ -f "${psk}" ] && [ -f "${ssk}" ] && \
       [ -f "${fit_dir}/fit.key" ] && [ -f "${fit_dir}/fit.crt" ]; then
        return 0
    fi
    "${project_dir}/scripts/gen-hsm-keys.sh"
}
