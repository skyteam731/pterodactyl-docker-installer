#!/usr/bin/env bash

set -Eeuo pipefail

if SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"; then
    :
else
    SCRIPT_DIR=''
fi

if [[ -f "${SCRIPT_DIR}/install.sh" && -f "${SCRIPT_DIR}/lib/common.sh" ]]; then
    exec "${SCRIPT_DIR}/install.sh" --mode cn "$@"
fi

if ! command -v curl >/dev/null 2>&1; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl
fi

curl -fL --retry 3 --connect-timeout 10 \
    https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install.sh \
    | bash -s -- --mode cn "$@"
