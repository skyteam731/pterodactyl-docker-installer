#!/usr/bin/env bash

set -Eeuo pipefail

PTERO_INSTALL_DIR="${PTERO_INSTALL_DIR:-/opt/pterodactyl}"
PTERO_BACKUP_ROOT="${PTERO_BACKUP_ROOT:-${PTERO_INSTALL_DIR}/backups}"
PTERO_RUN_ID="${PTERO_RUN_ID:-$(date +%Y%m%d-%H%M%S)}"
PTERO_REGION="${PTERO_REGION:-global}"

if [[ -t 1 ]]; then
    C_RESET=$'\033[0m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
else
    C_RESET=''
    C_RED=''
    C_GREEN=''
    C_YELLOW=''
    C_BLUE=''
fi

log_info() { printf '%s[INFO]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
log_ok() { printf '%s[ OK ]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
log_warn() { printf '%s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
log_error() { printf '%s[ERR ]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die() { log_error "$*"; exit 1; }

require_root() {
    [[ ${EUID:-$(id -u)} -eq 0 ]] || die '请使用 root 运行：sudo bash install.sh'
}

require_linux() {
    [[ "$(uname -s)" == 'Linux' ]] || die '安装操作仅支持 Linux；--help 和测试可在其他系统运行。'
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

confirm() {
    local prompt="$1"
    local default="${2:-N}"
    local answer=''
    local suffix='[y/N]'
    [[ "$default" == 'Y' ]] && suffix='[Y/n]'
    read -r -p "$prompt $suffix " answer || true
    [[ -z "$answer" ]] && answer="$default"
    [[ "$answer" =~ ^[Yy]$ ]]
}

prompt_default() {
    local __name="$1"
    local prompt="$2"
    local default="$3"
    local value=''
    read -r -p "$prompt [$default]: " value || true
    [[ -z "$value" ]] && value="$default"
    printf -v "$__name" '%s' "$value"
}

prompt_secret() {
    local __name="$1"
    local prompt="$2"
    local value=''
    read -r -s -p "$prompt: " value || true
    printf '\n'
    printf -v "$__name" '%s' "$value"
}

random_hex() {
    local bytes="${1:-24}"
    openssl rand -hex "$bytes"
}

backup_target() {
    local target="$1"
    local label="${2:-$(basename "$target")}"
    local destination="${PTERO_BACKUP_ROOT}/${PTERO_RUN_ID}/${label}"
    if [[ -e "$target" || -L "$target" ]]; then
        mkdir -p "$(dirname "$destination")"
        cp -a "$target" "$destination"
        log_ok "已备份 $target -> $destination"
    fi
}

safe_replace_file() {
    local source="$1"
    local target="$2"
    local mode="${3:-600}"
    local label="${4:-$(basename "$target").before}"
    backup_target "$target" "$label"
    mkdir -p "$(dirname "$target")"
    chmod "$mode" "$source"
    mv "$source" "$target"
    log_ok "已写入 $target"
}

retry() {
    local attempts="$1"
    local delay="$2"
    shift 2
    local n=1
    until "$@"; do
        if (( n >= attempts )); then
            return 1
        fi
        log_warn "命令失败，${delay}s 后重试（$n/$attempts）：$*"
        sleep "$delay"
        n=$((n + 1))
    done
}

load_project_env() {
    local env_file="${PTERO_INSTALL_DIR}/.env"
    [[ -f "$env_file" ]] || die "缺少 $env_file，请先执行完整安装或 Panel 安装。"
    set -a
    # shellcheck disable=SC1090
    source "$env_file"
    set +a
}

detect_private_ip() {
    ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}'
}

detect_public_ip() {
    local result=''
    if command_exists curl; then
        result="$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
    fi
    printf '%s' "$result"
}

validate_port() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( 1 <= 10#$1 && 10#$1 <= 65535 ))
}

validate_ipv4() {
    local ip="$1" octet
    local -a octets
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    IFS='.' read -r -a octets <<< "$ip"
    [[ "${#octets[@]}" -eq 4 ]] || return 1
    for octet in "${octets[@]}"; do
        (( 10#$octet <= 255 )) || return 1
    done
}

infer_network_mode() {
    local public_ip="$1"
    local private_ip="$2"
    if [[ -n "$public_ip" && "$public_ip" == "$private_ip" ]]; then
        printf 'direct'
    else
        printf 'nat'
    fi
}

resolve_network_mode() {
    local configured_mode="${1:-}"
    local panel_host_port="${2:-}"
    local panel_public_port="${3:-}"
    if [[ -n "$configured_mode" ]]; then
        printf '%s' "$configured_mode"
    elif [[ -n "$panel_host_port" && "$panel_host_port" == "$panel_public_port" ]]; then
        printf 'direct'
    else
        printf 'nat'
    fi
}

network_settings_valid() {
    local mode="$1"
    local panel_host_port="$2"
    local panel_public_port="$3"
    case "$mode" in
        direct) [[ "$panel_host_port" == "$panel_public_port" ]] ;;
        nat) return 0 ;;
        *) return 1 ;;
    esac
}

compose() {
    docker compose --env-file "${PTERO_INSTALL_DIR}/.env" -f "${PTERO_INSTALL_DIR}/docker-compose.yml" "$@"
}

wait_for_container_health() {
    local container="$1"
    local timeout="${2:-180}"
    local elapsed=0
    local state=''
    while (( elapsed < timeout )); do
        state="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$container" 2>/dev/null || true)"
        case "$state" in
            healthy|running) return 0 ;;
            unhealthy|exited|dead) return 1 ;;
        esac
        sleep 3
        elapsed=$((elapsed + 3))
    done
    return 1
}

print_header() {
    printf '\n%sPterodactyl Docker Installer%s  region=%s  run=%s\n' "$C_GREEN" "$C_RESET" "$PTERO_REGION" "$PTERO_RUN_ID"
    printf '%s\n' '所有覆盖操作都会先备份；不会执行 docker volume prune、compose down -v、rm 或 rmdir。'
}
