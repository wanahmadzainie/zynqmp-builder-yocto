#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEYDIR="${ZCU106_HSM_KEYDIR:-${HSM_KEYDIR:-${PROJECT_DIR}/build/hsm-keys}}"
FORCE=0

usage() {
    cat <<USAGE
Usage: $0 [--force] [keydir]

Generates local 4096-bit RSA prototyping keys:
  - psk.pem / ssk.pem : AMD Bootgen CSU Root-of-Trust keys (BOOT.bin)
  - fit.key / fit.crt : U-Boot FIT verified-boot signing keypair (image.ub)

NOTE: Keys generated here are for QEMU/lab prototyping only. For production
silicon, override ZCU106_HSM_KEYDIR / HSM_KEYDIR with externally managed keys
or HSM-backed PKCS#11 signing before programming ZynqMP PPK eFUSEs.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --force) FORCE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*)
            echo "Error: unknown option '$1'" >&2
            usage >&2
            exit 2
            ;;
        *) KEYDIR="$1"; shift ;;
    esac
done

if [[ "${FORCE}" -eq 0 && -f "${KEYDIR}/psk.pem" && -f "${KEYDIR}/ssk.pem" && -f "${KEYDIR}/fit.key" && -f "${KEYDIR}/fit.crt" ]]; then
    echo "HSM RSA-4096 keys ready in ${KEYDIR}"
    exit 0
fi

umask 077
mkdir -p "${KEYDIR}"
chmod 700 "${KEYDIR}"

TMP_FILES=()
cleanup() {
    if [[ ${#TMP_FILES[@]} -gt 0 ]]; then
        rm -f "${TMP_FILES[@]}"
    fi
}
trap cleanup EXIT

gen_rsa4096_pem() {
    local out="$1"
    local label="$2"
    if [[ ! -f "${out}" || "${FORCE}" -eq 1 ]]; then
        echo "Generating ${label} (${out})..."
        local tmp
        tmp="$(mktemp "${KEYDIR}/.tmp.XXXXXX")"
        TMP_FILES+=("${tmp}")
        openssl genrsa -F4 -out "${tmp}" 4096 2>/dev/null
        chmod 600 "${tmp}"
        mv -f "${tmp}" "${out}"
    fi
}

gen_rsa4096_pem "${KEYDIR}/psk.pem" "Bootgen Primary Secret Key (PSK0, RSA-4096)"
gen_rsa4096_pem "${KEYDIR}/ssk.pem" "Bootgen Secondary Secret Key (SSK0, RSA-4096)"

if [[ ! -f "${KEYDIR}/fit.key" || ! -f "${KEYDIR}/fit.crt" || "${FORCE}" -eq 1 ]]; then
    echo "Generating U-Boot FIT signing keypair (${KEYDIR}/fit.key + fit.crt, RSA-4096)..."
    tmp_key="$(mktemp "${KEYDIR}/.tmp.fitkey.XXXXXX")"
    tmp_crt="$(mktemp "${KEYDIR}/.tmp.fitcrt.XXXXXX")"
    TMP_FILES+=("${tmp_key}" "${tmp_crt}")
    openssl genrsa -F4 -out "${tmp_key}" 4096 2>/dev/null
    openssl req -batch -new -x509 -sha256 -days 3650 \
        -subj "/CN=ZCU106-HSM-FIT-Dev-Root/" \
        -key "${tmp_key}" \
        -out "${tmp_crt}" 2>/dev/null
    chmod 600 "${tmp_key}"
    chmod 644 "${tmp_crt}"
    mv -f "${tmp_key}" "${KEYDIR}/fit.key"
    mv -f "${tmp_crt}" "${KEYDIR}/fit.crt"
fi

chmod 600 "${KEYDIR}/psk.pem" "${KEYDIR}/ssk.pem" "${KEYDIR}/fit.key"
echo "HSM RSA-4096 keys ready in ${KEYDIR}"
