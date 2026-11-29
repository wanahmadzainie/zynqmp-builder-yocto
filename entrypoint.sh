#!/usr/bin/env bash
set -euo pipefail

USER_ID="${HOST_UID:-1000}"
GROUP_ID="${HOST_GID:-1000}"

if getent passwd "${USER_ID}" >/dev/null 2>&1; then
    EXISTING_USER=$(getent passwd "${USER_ID}" | cut -d: -f1)
    if [ "${EXISTING_USER}" != "yocto" ]; then
        userdel -r "${EXISTING_USER}" 2>/dev/null || userdel "${EXISTING_USER}" || true
    fi
fi

if ! getent group "${GROUP_ID}" >/dev/null 2>&1; then
    groupadd -g "${GROUP_ID}" yocto
fi

if ! id -u yocto >/dev/null 2>&1; then
    useradd -m -u "${USER_ID}" -g "${GROUP_ID}" -s /bin/bash yocto
fi

mkdir -p /home/yocto
chown -R "${USER_ID}:${GROUP_ID}" /home/yocto

exec gosu yocto "$@"
