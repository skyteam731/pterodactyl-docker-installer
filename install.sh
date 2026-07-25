#!/usr/bin/env bash

set -Eeuo pipefail

show_help_early() {
    cat <<'EOF'
Pterodactyl Docker Installer

Usage:
  sudo bash install.sh
  sudo bash install.sh --mode cn
  sudo bash install.sh --action <name>

Actions:
  full, docker, panel, node, wings, admin, recaptcha, images,
  allocation, empty-server, resolver, network, backup, diagnose, nat

Options:
  --mode global|cn   Select image and Docker strategy.
  --action NAME      Run one action directly instead of the menu.
  --help             Show this help.
EOF
}

for early_arg in "$@"; do
    if [[ "$early_arg" == '--help' || "$early_arg" == '-h' ]]; then
        show_help_early
        exit 0
    fi
done

if SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"; then
    :
else
    SCRIPT_DIR=''
fi

bootstrap_release() {
    [[ ${EUID:-$(id -u)} -eq 0 ]] || { printf '请使用 root 运行。\n' >&2; exit 1; }
    local bootstrap_root archive archive_name url checksums_url checksums_file expected_sha256 actual_sha256
    bootstrap_root="/opt/pterodactyl-installer/source-$(date +%Y%m%d-%H%M%S)"
    archive="${bootstrap_root}/pterodactyl-docker-installer.tar.gz"
    archive_name="$(basename "$archive")"
    url="${PTERO_RELEASE_URL:-https://github.com/skyteam731/pterodactyl-docker-installer/releases/latest/download/pterodactyl-docker-installer.tar.gz}"
    checksums_url="${PTERO_CHECKSUMS_URL:-${url%/*}/checksums.txt}"
    checksums_file="${bootstrap_root}/checksums.txt"
    mkdir -p "$bootstrap_root"
    if ! command -v curl >/dev/null 2>&1 || ! command -v sha256sum >/dev/null 2>&1; then
        apt-get update
        DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates coreutils curl tar gzip
    fi
    printf '下载安装器 Release 与 SHA-256 校验文件。\n'
    curl -fL --retry 3 --connect-timeout 10 "$url" -o "$archive"
    if [[ -n "${PTERO_RELEASE_SHA256:-}" ]]; then
        expected_sha256="$PTERO_RELEASE_SHA256"
    else
        curl -fL --retry 3 --connect-timeout 10 "$checksums_url" -o "$checksums_file"
        expected_sha256="$(awk -v name="$archive_name" '$2 == name { print $1; exit }' "$checksums_file")"
    fi
    [[ "$expected_sha256" =~ ^[[:xdigit:]]{64}$ ]] || {
        printf '未找到有效的 SHA-256 校验值，拒绝解压。\n' >&2
        exit 1
    }
    expected_sha256="$(printf '%s' "$expected_sha256" | tr '[:upper:]' '[:lower:]')"
    actual_sha256="$(sha256sum "$archive" | awk '{ print $1 }')"
    [[ "$actual_sha256" == "$expected_sha256" ]] || {
        printf 'SHA-256 校验失败，拒绝执行下载内容。\n' >&2
        exit 1
    }
    printf 'SHA-256 校验通过。\n'
    tar -xzf "$archive" -C "$bootstrap_root"
    exec "$bootstrap_root/install.sh" "$@"
}

if [[ ! -f "${SCRIPT_DIR}/lib/common.sh" || ! -f "${SCRIPT_DIR}/lib/actions.sh" ]]; then
    bootstrap_release "$@"
fi

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/actions.sh
source "${SCRIPT_DIR}/lib/actions.sh"

action=''
while (( $# > 0 )); do
    case "$1" in
        --mode)
            [[ $# -ge 2 ]] || die '--mode 缺少值。'
            PTERO_REGION="$2"
            shift 2
            ;;
        --action)
            [[ $# -ge 2 ]] || die '--action 缺少值。'
            action="$2"
            shift 2
            ;;
        *) die "未知参数：$1" ;;
    esac
done

case "$PTERO_REGION" in
    global|cn) ;;
    *) die "无效模式：$PTERO_REGION" ;;
esac
export PTERO_REGION

case "$action" in
    '') menu_loop ;;
    full) full_install ;;
    docker) install_docker ;;
    panel) install_panel ;;
    node) create_node_and_wings_config ;;
    wings) start_wings ;;
    admin) create_admin ;;
    recaptcha) disable_recaptcha ;;
    images) pull_images ;;
    allocation) create_default_allocation ;;
    empty-server) create_empty_server ;;
    resolver) repair_resolver_and_dpkg ;;
    network) repair_game_network ;;
    backup) backup_stack ;;
    diagnose) diagnose ;;
    nat) show_nat_guide ;;
    *) die "未知 action：$action" ;;
esac
