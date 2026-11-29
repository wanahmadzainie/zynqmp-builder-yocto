#!/bin/sh
set -eu

FW_NAME="${1:-image_echo_test}"
RPROC="/sys/class/remoteproc/remoteproc0"

if [ ! -d "${RPROC}" ]; then
    modprobe zynqmp_r5_remoteproc || true
    sleep 1
fi

if [ ! -d "${RPROC}" ]; then
    echo "ERROR: ${RPROC} not found"
    exit 1
fi

STATE=$(cat "${RPROC}/state")
if [ "${STATE}" = "running" ]; then
    echo "Stopping existing R5F0 firmware..."
    echo stop > "${RPROC}/state"
fi

echo "Loading FreeRTOS firmware '${FW_NAME}' onto Cortex-R5F0..."
echo "${FW_NAME}" > "${RPROC}/firmware"
echo start > "${RPROC}/state"
sleep 1

echo "R5F0 state: $(cat "${RPROC}/state")"
modprobe rpmsg_char || true
modprobe rpmsg_ctrl || true
sleep 1

echo "Running OpenAMP RPMsg echo_test against R5F0 FreeRTOS..."
echo_test -n 5
