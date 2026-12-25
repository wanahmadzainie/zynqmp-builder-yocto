#!/bin/sh
set -eu

RELOAD=0
FW_NAME="image_echo_test"
for arg in "$@"; do
    case "${arg}" in
        --reload) RELOAD=1 ;;
        *) FW_NAME="${arg}" ;;
    esac
done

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
case "${STATE}" in
    detached)
        if [ "${RELOAD}" -eq 1 ]; then
            echo "ERROR: --reload is not permitted in early-boot HSM mode (state: detached); rebuild with HSM_R5_EARLY_BOOT=0 to load from /lib/firmware" >&2
            exit 1
        fi
        echo "R5F0 lockstep already booted early from boot.bin (state: detached); attaching..."
        echo start > "${RPROC}/state"
        sleep 1
        ;;
    attached)
        if [ "${RELOAD}" -eq 1 ]; then
            echo "ERROR: --reload is not permitted in early-boot HSM mode (state: attached); rebuild with HSM_R5_EARLY_BOOT=0 to load from /lib/firmware" >&2
            exit 1
        fi
        echo "R5F0 lockstep already attached; reusing active RPMsg channel..."
        ;;
    offline)
        echo "Loading FreeRTOS firmware '${FW_NAME}' onto Cortex-R5F0..."
        echo "${FW_NAME}" > "${RPROC}/firmware"
        echo start > "${RPROC}/state"
        sleep 1
        ;;
    running)
        if [ "${RELOAD}" -eq 1 ]; then
            echo "Stopping existing R5F0 firmware (--reload)..."
            echo stop > "${RPROC}/state"
            echo "Loading FreeRTOS firmware '${FW_NAME}' onto Cortex-R5F0..."
            echo "${FW_NAME}" > "${RPROC}/firmware"
            echo start > "${RPROC}/state"
            sleep 1
        else
            echo "R5F0 firmware already running; reusing active RPMsg channel..."
        fi
        ;;
    *)
        echo "ERROR: Unexpected remoteproc0 state: ${STATE}" >&2
        exit 1
        ;;
esac

echo "R5F0 state: $(cat "${RPROC}/state")"
modprobe rpmsg_char || true
modprobe rpmsg_ctrl || true
sleep 1

echo "Running OpenAMP RPMsg echo_test against R5F0 FreeRTOS..."
echo_test -n 5
