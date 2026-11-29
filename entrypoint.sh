#!/usr/bin/env bash
set -euo pipefail

USER_ID="${HOST_UID:-1000}"
GROUP_ID="${HOST_GID:-1000}"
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
