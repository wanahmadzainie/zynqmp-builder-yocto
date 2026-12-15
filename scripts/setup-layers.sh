#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAYERS_DIR="${PROJECT_DIR}/layers"
BRANCH="rel-v2026.1"

mkdir -p "${LAYERS_DIR}" "${PROJECT_DIR}/downloads" "${PROJECT_DIR}/sstate-cache" "${PROJECT_DIR}/hw-description"
cd "${LAYERS_DIR}"

clone_pinned() {
    local url="$1"
    local dir="$2"
    local sha="$3"
    local with_submodules="${4:-no}"

    if [ -d "${dir}/.git" ]; then
        local cur_sha
        cur_sha="$(git -C "${dir}" rev-parse HEAD)"
        if [ "${cur_sha}" = "${sha}" ]; then
            echo "Layer '${dir}' already at pinned commit ${cur_sha:0:12}, skipping."
            return 0
        fi
        if [ -n "$(git -C "${dir}" status --porcelain)" ]; then
            echo "Warning: '${dir}' is at ${cur_sha:0:12} (expected ${sha:0:12}) with local changes; leaving untouched." >&2
            return 0
        fi
        echo "Updating '${dir}' from ${cur_sha:0:12} to pinned ${sha:0:12}..."
        git -C "${dir}" fetch --depth 1 origin "${sha}"
        git -C "${dir}" checkout -B "${BRANCH}" "${sha}"
        if [ "${with_submodules}" = "yes" ]; then
            git -C "${dir}" submodule update --init --recursive --depth 1
        fi
        return 0
    fi

    echo "Cloning ${dir} (${BRANCH} @ ${sha:0:12})..."
    git clone -b "${BRANCH}" --depth 1 "${url}" "${dir}"
    if [ "$(git -C "${dir}" rev-parse HEAD)" != "${sha}" ]; then
        git -C "${dir}" fetch --depth 1 origin "${sha}"
        git -C "${dir}" checkout -B "${BRANCH}" "${sha}"
    fi
    if [ "${with_submodules}" = "yes" ]; then
        git -C "${dir}" submodule update --init --recursive --depth 1
    fi
}

clone_pinned "https://github.com/Xilinx/poky.git"                   "poky"                   "1d54d1c4736a114e1cecbe85a0306e3814d5ce70"
clone_pinned "https://github.com/Xilinx/meta-openembedded.git"      "meta-openembedded"      "4d3e2639dec542b58708244662d5ce36810fc510"
clone_pinned "https://github.com/Xilinx/meta-virtualization.git"    "meta-virtualization"    "6415d786379505f3af2849bc56baa5246250f729"
clone_pinned "https://github.com/Xilinx/meta-arm.git"               "meta-arm"               "a81c19915b5b9e71ed394032e9a50fd06919e1cd"
clone_pinned "https://github.com/Xilinx/meta-openamp.git"           "meta-openamp"           "b2e2e8083235b6c9a673b0a4d0219ddca0701b12"
clone_pinned "https://github.com/Xilinx/meta-xilinx.git"            "meta-xilinx"            "f55a2890a9fdca73e14253d2383823eff513ba9b" "yes"
clone_pinned "https://github.com/Xilinx/meta-amd-adaptive-socs.git" "meta-amd-adaptive-socs" "89bbf690a4da83bfea6e67f8e7660c6064e2517f"

echo "All rel-v2026.1 layers ready in ${LAYERS_DIR}."
