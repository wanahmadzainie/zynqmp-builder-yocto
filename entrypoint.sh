#!/usr/bin/env bash
set -euo pipefail

USER_ID="${HOST_UID:-1000}"
GROUP_ID="${HOST_GID:-1000}"

if ! [[ "${USER_ID}" =~ ^[0-9]+$ ]] || ! [[ "${GROUP_ID}" =~ ^[0-9]+$ ]]; then
    echo "Error: HOST_UID ('${USER_ID}') and HOST_GID ('${GROUP_ID}') must be numeric." >&2
    exit 1
fi

if [ "${USER_ID}" -eq 0 ] || [ "${GROUP_ID}" -eq 0 ]; then
    echo "Warning: HOST_UID/HOST_GID=0 is not supported for non-root BitBake user 'yocto'; keeping UID/GID 1000." >&2
    USER_ID=1000
    GROUP_ID=1000
fi

CUR_UID="$(id -u yocto)"
CUR_GID="$(id -g yocto)"

if [ "${CUR_GID}" != "${GROUP_ID}" ]; then
    if getent group "${GROUP_ID}" >/dev/null 2>&1; then
        TARGET_GROUP="$(getent group "${GROUP_ID}" | cut -d: -f1)"
    else
        groupmod -g "${GROUP_ID}" yocto
        TARGET_GROUP="yocto"
    fi
    usermod -g "${TARGET_GROUP}" yocto
fi

if [ "${CUR_UID}" != "${USER_ID}" ]; then
    if getent passwd "${USER_ID}" >/dev/null 2>&1; then
        EXISTING_USER="$(getent passwd "${USER_ID}" | cut -d: -f1)"
        if [ "${EXISTING_USER}" != "yocto" ]; then
            userdel "${EXISTING_USER}" || true
        fi
    fi
    usermod -u "${USER_ID}" yocto
fi

if [ "${CUR_UID}" != "${USER_ID}" ] || [ "${CUR_GID}" != "${GROUP_ID}" ]; then
    chown -R "${USER_ID}:${GROUP_ID}" /home/yocto
fi

exec gosu yocto "$@"
