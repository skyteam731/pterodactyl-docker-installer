#!/usr/bin/env bash

set -Eeuo pipefail

INSTALLER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PANEL_VERSION_DEFAULT='v1.14.1'
WINGS_VERSION_DEFAULT='v1.13.1'

# Values are loaded from /opt/pterodactyl/.env by load_project_env(). Explicit
# defaults keep static analysis honest without changing the runtime values.
DB_IMAGE="${DB_IMAGE:-}"
REDIS_IMAGE="${REDIS_IMAGE:-}"
PANEL_IMAGE="${PANEL_IMAGE:-}"
WINGS_IMAGE="${WINGS_IMAGE:-}"
YOLKS_IMAGE="${YOLKS_IMAGE:-}"
DB_DATABASE="${DB_DATABASE:-}"
DB_USERNAME="${DB_USERNAME:-}"
DB_PASSWORD="${DB_PASSWORD:-}"
PANEL_URL="${PANEL_URL:-}"
PUBLIC_IP="${PUBLIC_IP:-}"
PRIVATE_IP="${PRIVATE_IP:-}"
NETWORK_MODE="${NETWORK_MODE:-}"
PANEL_HOST_PORT="${PANEL_HOST_PORT:-}"
PANEL_PUBLIC_PORT="${PANEL_PUBLIC_PORT:-}"
WINGS_API_PORT="${WINGS_API_PORT:-}"
WINGS_SFTP_PORT="${WINGS_SFTP_PORT:-}"
GAME_PORT="${GAME_PORT:-}"
ADMIN_EMAIL="${ADMIN_EMAIL:-}"
ADMIN_USERNAME="${ADMIN_USERNAME:-}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
NODE_MEMORY="${NODE_MEMORY:-}"
NODE_DISK="${NODE_DISK:-}"
GAME_SUBNET="${GAME_SUBNET:-}"

validate_loaded_network_settings() {
    NETWORK_MODE="$(resolve_network_mode "${NETWORK_MODE:-}" "${PANEL_HOST_PORT:-}" "${PANEL_PUBLIC_PORT:-}")"
    network_settings_valid "$NETWORK_MODE" "${PANEL_HOST_PORT:-}" "${PANEL_PUBLIC_PORT:-}" || \
        die '网络配置无效：direct 模式要求 Panel 内外端口一致，NETWORK_MODE 只能是 direct 或 nat。'
}

preflight() {
    require_root
    require_linux
    [[ -r /etc/os-release ]] || die '无法识别 Linux 发行版。'
    # shellcheck disable=SC1091
    source /etc/os-release
    case "${ID:-}" in
        ubuntu|debian) ;;
        *) die "当前仅支持 Ubuntu/Debian，检测到 ${ID:-unknown}。" ;;
    esac
    local virt
    virt="$(systemd-detect-virt 2>/dev/null || true)"
    case "$virt" in
        openvz|lxc) log_warn "检测到 $virt；Wings 需要可用的嵌套 Docker，请先向云厂商确认。" ;;
    esac
    local free_mb
    free_mb="$(df -Pm /opt 2>/dev/null | awk 'NR==2 {print $4}' || df -Pm / | awk 'NR==2 {print $4}')"
    (( free_mb >= 8192 )) || log_warn "可用磁盘不足 8 GB：${free_mb} MB。"
    if ip -4 route show 2>/dev/null | grep -qE '^10\.250\.'; then
        log_warn '主机已有 10.250.x 路由，请在 .env 中改用不冲突的 PANEL_SUBNET/WINGS_SUBNET/GAME_SUBNET。'
    fi
    log_ok "预检完成：${PRETTY_NAME:-$ID}，虚拟化=${virt:-unknown}，磁盘可用=${free_mb}MB"
}

install_docker() {
    preflight
    export DEBIAN_FRONTEND=noninteractive
    log_info '安装 Docker 与基础依赖（使用发行版仓库，不移除现有软件包）。'
    retry 3 5 apt-get update
    apt-get install -y ca-certificates curl jq openssl tar gzip iproute2 docker.io
    if apt-cache show docker-compose-v2 >/dev/null 2>&1; then
        apt-get install -y docker-compose-v2
    elif apt-cache show docker-compose-plugin >/dev/null 2>&1; then
        apt-get install -y docker-compose-plugin
    else
        die '仓库中没有 Docker Compose v2 插件，请按 Docker 官方文档安装后重试。'
    fi
    systemctl enable --now docker
    docker version >/dev/null
    docker compose version >/dev/null
    if [[ "$PTERO_REGION" == 'cn' ]]; then
        configure_docker_for_cn
    fi
    log_ok "Docker 就绪：$(docker --version)；$(docker compose version)"
}

configure_docker_for_cn() {
    local target='/etc/docker/daemon.json'
    local base temp mirror=''
    temp="$(mktemp /tmp/pterodactyl-daemon-json.XXXXXX)"
    if [[ -s "$target" ]]; then
        jq empty "$target" || die "$target 不是有效 JSON，已停止且未覆盖。"
        base="$target"
    else
        base="$(mktemp /tmp/pterodactyl-daemon-base.XXXXXX)"
        printf '{}\n' > "$base"
    fi
    prompt_default mirror '可选 Docker Hub 镜像地址（留空不写入第三方镜像）' ''
    if [[ -n "$mirror" ]]; then
        jq --arg mirror "$mirror" '. + {"max-concurrent-downloads":1,"max-download-attempts":10,"registry-mirrors":[$mirror]}' "$base" > "$temp"
    else
        jq '. + {"max-concurrent-downloads":1,"max-download-attempts":10}' "$base" > "$temp"
    fi
    safe_replace_file "$temp" "$target" 644 'docker-daemon.before.json'
    systemctl restart docker
    log_ok '已应用中国大陆弱网参数；未默认植入不受信任的第三方镜像。'
}

collect_settings() {
    require_root
    local public_ip private_ip network_mode inferred_mode panel_host_port panel_public_port wings_port sftp_port game_port
    local panel_version wings_version timezone admin_email admin_username admin_password
    local db_password db_root_password node_memory node_disk default_memory default_disk
    public_ip="$(detect_public_ip)"
    private_ip="$(detect_private_ip)"
    [[ -n "$public_ip" ]] || public_ip="$private_ip"
    prompt_default public_ip '公网 IP（NAT 云填写映射后的公网 IP）' "$public_ip"
    validate_ipv4 "$public_ip" || die '公网 IP 格式无效。'
    prompt_default private_ip '服务器内网 IP' "$private_ip"
    validate_ipv4 "$private_ip" || die '内网 IP 格式无效。'
    inferred_mode="$(infer_network_mode "$public_ip" "$private_ip")"
    prompt_default network_mode '网络模式（direct=独立公网 IP，nat=端口映射）' "$inferred_mode"
    [[ "$network_mode" == 'direct' || "$network_mode" == 'nat' ]] || die '网络模式只能是 direct 或 nat。'
    prompt_default panel_host_port 'Panel 内部监听端口' '23333'
    if [[ "$network_mode" == 'direct' ]]; then
        panel_public_port="$panel_host_port"
        log_info "独立公网 IP 模式：Panel 对外端口与监听端口一致（$panel_host_port）。"
    else
        prompt_default panel_public_port 'Panel 外部映射端口' '23334'
    fi
    prompt_default wings_port 'Wings API 内外端口（要求 1:1）' '23335'
    prompt_default sftp_port 'Wings SFTP 内外端口（要求 1:1）' '23336'
    prompt_default game_port '默认 Minecraft 内外端口（要求 1:1）' '25565'
    for port in "$panel_host_port" "$panel_public_port" "$wings_port" "$sftp_port" "$game_port"; do
        validate_port "$port" || die "端口无效：$port"
    done
    network_settings_valid "$network_mode" "$panel_host_port" "$panel_public_port" || die '独立公网 IP 模式下 Panel 内外端口必须一致。'
    prompt_default panel_version 'Panel 版本' "$PANEL_VERSION_DEFAULT"
    prompt_default wings_version 'Wings 版本' "$WINGS_VERSION_DEFAULT"
    prompt_default timezone '时区' 'Asia/Shanghai'
    prompt_default admin_email '管理员邮箱' 'admin@pterodactyl.local'
    prompt_default admin_username '管理员用户名' 'admin'
    [[ "$panel_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'Panel 版本必须类似 v1.14.1。'
    [[ "$wings_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'Wings 版本必须类似 v1.13.1。'
    [[ "$timezone" =~ ^[A-Za-z0-9_+/-]+$ ]] || die '时区格式无效。'
    [[ "$admin_email" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || die '管理员邮箱格式无效。'
    [[ "$admin_username" =~ ^[A-Za-z0-9_.-]+$ ]] || die '管理员用户名仅允许字母、数字、点、下划线和短横线。'
    prompt_secret admin_password '管理员密码（留空自动生成）'
    [[ -n "$admin_password" ]] || admin_password="Ptero-$(random_hex 12)"
    [[ "$admin_password" =~ ^[A-Za-z0-9._@%+=:-]{12,128}$ ]] || die '密码需为 12-128 位，仅使用字母、数字和 ._@%+=:-，避免 .env 解析歧义。'
    db_password="$(random_hex 24)"
    db_root_password="$(random_hex 24)"
    default_memory="$(( $(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo) - 1024 ))"
    (( default_memory >= 1024 )) || default_memory=1024
    default_disk="$(( $(df -Pm / | awk 'NR==2 {print $4}') * 80 / 100 ))"
    prompt_default node_memory '节点可分配内存 MB' "$default_memory"
    prompt_default node_disk '节点可分配磁盘 MB' "$default_disk"

    local db_image redis_image env_temp
    if [[ "$PTERO_REGION" == 'cn' ]]; then
        db_image='public.ecr.aws/docker/library/mariadb:11'
        redis_image='public.ecr.aws/docker/library/redis:7.4-alpine'
    else
        db_image='mariadb:11'
        redis_image='redis:7.4-alpine'
    fi
    mkdir -p "$PTERO_INSTALL_DIR"
    env_temp="$(mktemp /tmp/pterodactyl-env.XXXXXX)"
    cat > "$env_temp" <<EOF
PANEL_VERSION=$panel_version
WINGS_VERSION=$wings_version
PANEL_IMAGE=ghcr.io/pterodactyl/panel:$panel_version
WINGS_IMAGE=ghcr.io/pterodactyl/wings:$wings_version
YOLKS_IMAGE=ghcr.io/pterodactyl/yolks:java_21
DB_IMAGE=$db_image
REDIS_IMAGE=$redis_image
DB_DATABASE=panel
DB_USERNAME=pterodactyl
DB_PASSWORD=$db_password
DB_ROOT_PASSWORD=$db_root_password
PANEL_URL=http://$public_ip:$panel_public_port
PUBLIC_IP=$public_ip
PRIVATE_IP=$private_ip
NETWORK_MODE=$network_mode
PANEL_HOST_PORT=$panel_host_port
PANEL_PUBLIC_PORT=$panel_public_port
WINGS_API_PORT=$wings_port
WINGS_SFTP_PORT=$sftp_port
GAME_PORT=$game_port
APP_TIMEZONE=$timezone
RECAPTCHA_ENABLED=false
ADMIN_EMAIL=$admin_email
ADMIN_USERNAME=$admin_username
ADMIN_PASSWORD=$admin_password
NODE_MEMORY=$node_memory
NODE_DISK=$node_disk
PANEL_SUBNET=10.250.0.0/24
WINGS_SUBNET=10.250.1.0/24
GAME_SUBNET=10.250.2.0/24
EOF
    safe_replace_file "$env_temp" "${PTERO_INSTALL_DIR}/.env" 600 'root-compose.before.env'
    local credentials_temp
    credentials_temp="$(mktemp /tmp/pterodactyl-credentials.XXXXXX)"
    cat > "$credentials_temp" <<EOF
Panel URL: http://$public_ip:$panel_public_port
Panel username: $admin_username
Panel email: $admin_email
Panel password: $admin_password
Wings API: $public_ip:$wings_port
Wings SFTP: $public_ip:$sftp_port
Minecraft allocation: $public_ip:$game_port
EOF
    safe_replace_file "$credentials_temp" "${PTERO_INSTALL_DIR}/credentials.txt" 600 'credentials.before.txt'
    log_ok '安装参数与随机数据库密码已保存。'
}

ensure_compose_file() {
    local target="${PTERO_INSTALL_DIR}/docker-compose.yml"
    if [[ ! -f "$target" ]]; then
        local temp
        temp="$(mktemp /tmp/pterodactyl-compose.XXXXXX)"
        cp "$INSTALLER_ROOT/templates/docker-compose.yml" "$temp"
        safe_replace_file "$temp" "$target" 640 'docker-compose.before.yml'
    fi
    compose config --quiet
}

prepare_directories() {
    mkdir -p \
        "${PTERO_INSTALL_DIR}/data/database" \
        "${PTERO_INSTALL_DIR}/data/redis" \
        "${PTERO_INSTALL_DIR}/data/panel/var" \
        "${PTERO_INSTALL_DIR}/data/panel/nginx" \
        "${PTERO_INSTALL_DIR}/data/panel/logs" \
        "${PTERO_INSTALL_DIR}/image-archives" \
        /etc/pterodactyl \
        /var/lib/pterodactyl/volumes \
        /var/log/pterodactyl \
        /tmp/pterodactyl \
        /run/wings
}

load_offline_images() {
    local archive found=0
    shopt -s nullglob
    for archive in "${PTERO_INSTALL_DIR}/image-archives/"*.tar; do
        found=1
        log_info "导入离线镜像：$archive"
        docker load -i "$archive"
    done
    shopt -u nullglob
    (( found == 0 )) && log_info '未发现离线 .tar 镜像，继续检查本地镜像与远程仓库。'
}

pull_images() {
    require_root
    load_project_env
    command_exists docker || install_docker
    load_offline_images
    local image
    for image in "$DB_IMAGE" "$REDIS_IMAGE" "$PANEL_IMAGE" "$WINGS_IMAGE" "$YOLKS_IMAGE"; do
        if docker image inspect "$image" >/dev/null 2>&1; then
            log_ok "镜像已存在：$image"
        else
            log_info "拉取镜像：$image"
            retry 4 8 docker pull "$image" || die "镜像拉取失败：$image。中国大陆用户请参考 docs/OFFLINE-IMAGES-CN.md。"
        fi
    done
}

install_panel() {
    require_root
    load_project_env
    validate_loaded_network_settings
    ensure_compose_file
    prepare_directories
    compose up -d database cache panel
    wait_for_container_health pterodactyl-database 180 || die '数据库未进入健康状态。'
    wait_for_container_health pterodactyl-cache 90 || die 'Redis 未进入健康状态。'
    wait_for_container_health pterodactyl-panel 180 || die 'Panel 未正常启动。'
    local elapsed=0 code=''
    while (( elapsed < 180 )); do
        code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:${PANEL_HOST_PORT}/auth/login" 2>/dev/null || true)"
        [[ "$code" == '200' ]] && break
        sleep 3
        elapsed=$((elapsed + 3))
    done
    [[ "$code" == '200' ]] || die 'Panel 容器已运行，但登录页在 180 秒内未就绪。'
    log_ok "Panel 已启动：$PANEL_URL"
}

db_query() {
    local sql="$1"
    compose exec -T database mariadb -N -u"$DB_USERNAME" -p"$DB_PASSWORD" "$DB_DATABASE" -e "$sql"
}

create_admin() {
    require_root
    load_project_env
    local count
    count="$(db_query "SELECT COUNT(*) FROM users WHERE username='${ADMIN_USERNAME}';")"
    if [[ "$count" != '0' ]]; then
        log_ok "管理员已存在：$ADMIN_USERNAME"
        return
    fi
    compose exec -T panel php artisan p:user:make \
        --email="$ADMIN_EMAIL" \
        --username="$ADMIN_USERNAME" \
        --name-first='Panel' \
        --name-last='Admin' \
        --password="$ADMIN_PASSWORD" \
        --admin=1
    log_ok "管理员已创建：$ADMIN_USERNAME"
}

create_node_and_wings_config() {
    require_root
    load_project_env
    validate_loaded_network_settings
    local location_id node_id count config_temp patched_temp game_gateway
    count="$(db_query 'SELECT COUNT(*) FROM locations;')"
    if [[ "$count" == '0' ]]; then
        compose exec -T panel php artisan p:location:make --short=local --long='Docker local node'
    fi
    location_id="$(db_query 'SELECT id FROM locations ORDER BY id LIMIT 1;')"
    count="$(db_query 'SELECT COUNT(*) FROM nodes;')"
    if [[ "$count" == '0' ]]; then
        compose exec -T panel php artisan p:node:make \
            --name='Local-Minecraft' \
            --description='Docker Wings node created by installer' \
            --locationId="$location_id" \
            --fqdn="$PUBLIC_IP" \
            --public=1 \
            --scheme=http \
            --proxy=0 \
            --maintenance=0 \
            --maxMemory="$NODE_MEMORY" \
            --overallocateMemory=0 \
            --maxDisk="$NODE_DISK" \
            --overallocateDisk=0 \
            --uploadSize=1024 \
            --daemonListeningPort="$WINGS_API_PORT" \
            --daemonSFTPPort="$WINGS_SFTP_PORT" \
            --daemonBase='/var/lib/pterodactyl/volumes'
    fi
    node_id="$(db_query 'SELECT id FROM nodes ORDER BY id LIMIT 1;')"
    config_temp="$(mktemp /tmp/pterodactyl-wings-config.XXXXXX)"
    patched_temp="$(mktemp /tmp/pterodactyl-wings-config-patched.XXXXXX)"
    compose exec -T panel php artisan p:node:configuration "$node_id" --format=yaml > "$config_temp"
    [[ "$GAME_SUBNET" =~ ^([0-9]{1,3}\.){3}0/24$ ]] || die 'GAME_SUBNET 当前仅支持 IPv4 /24 且末位为 0。'
    game_gateway="${GAME_SUBNET%0/24}1"
    sed \
        -e "s/interface: 172\.18\.0\.1/interface: $game_gateway/" \
        -e "s#subnet: 172\.18\.0\.0/16#subnet: $GAME_SUBNET#" \
        -e "s/gateway: 172\.18\.0\.1/gateway: $game_gateway/" \
        "$config_temp" > "$patched_temp"
    grep -Fq "subnet: $GAME_SUBNET" "$patched_temp" || die '未能安全替换 Wings 游戏子网，原配置未覆盖。'
    grep -Fq "interface: $game_gateway" "$patched_temp" || die '未能安全替换 Wings 游戏网关，原配置未覆盖。'
    safe_replace_file "$patched_temp" /etc/pterodactyl/config.yml 600 'wings-config.before.yml'
    log_ok "Wings 配置已生成，节点 ID=$node_id，游戏网段=$GAME_SUBNET"
}

start_wings() {
    require_root
    load_project_env
    validate_loaded_network_settings
    [[ -s /etc/pterodactyl/config.yml ]] || die '缺少 /etc/pterodactyl/config.yml，请先执行节点/Wings 配置。'
    compose up -d wings
    wait_for_container_health pterodactyl-wings 90 || die 'Wings 未正常启动。'
    local elapsed=0 code=''
    while (( elapsed < 90 )); do
        code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:${WINGS_API_PORT}/api/system" 2>/dev/null || true)"
        [[ "$code" == '401' ]] && break
        sleep 3
        elapsed=$((elapsed + 3))
    done
    [[ "$code" == '401' ]] || die 'Wings 容器已运行，但 API 未返回预期的 401 鉴权响应。'
    log_ok "Wings API=$PUBLIC_IP:$WINGS_API_PORT，SFTP=$PUBLIC_IP:$WINGS_SFTP_PORT"
}

create_default_allocation() {
    require_root
    load_project_env
    local node_id
    node_id="$(db_query 'SELECT id FROM nodes ORDER BY id LIMIT 1;')"
    [[ -n "$node_id" ]] || die '没有节点，无法创建 Allocation。'
    db_query "INSERT INTO allocations (node_id,ip,ip_alias,port,created_at,updated_at) SELECT $node_id,'$PRIVATE_IP','$PUBLIC_IP',$GAME_PORT,NOW(),NOW() WHERE NOT EXISTS (SELECT 1 FROM allocations WHERE node_id=$node_id AND ip='$PRIVATE_IP' AND port=$GAME_PORT);"
    log_ok "默认 Allocation：$PUBLIC_IP:$GAME_PORT -> $PRIVATE_IP:$GAME_PORT"
}

create_empty_server() {
    require_root
    load_project_env
    local allocation_id script_target result
    allocation_id="$(db_query 'SELECT id FROM allocations WHERE server_id IS NULL ORDER BY id LIMIT 1;')"
    [[ -n "$allocation_id" ]] || die '没有空闲 Allocation。'
    script_target="${PTERO_INSTALL_DIR}/data/panel/var/create-empty-server.tinker"
    if [[ ! -f "$script_target" ]]; then
        cp "$INSTALLER_ROOT/scripts/create-empty-server.tinker" "$script_target"
        chmod 600 "$script_target"
    fi
    # The command substitution must be evaluated inside the Panel container.
    # shellcheck disable=SC2016
    result="$(compose exec -T \
        -e PTERO_ADMIN_USERNAME="$ADMIN_USERNAME" \
        -e PTERO_ALLOCATION_ID="$allocation_id" \
        -e PTERO_YOLKS_IMAGE="$YOLKS_IMAGE" \
        panel sh -lc 'php artisan tinker --execute="$(cat /app/var/create-empty-server.tinker)"')"
    printf '%s\n' "$result"
    log_ok '空 Paper/Java 21 实例已创建；上传 server.jar 后可启动。'
}

disable_recaptcha() {
    require_root
    load_project_env
    local source="${PTERO_INSTALL_DIR}/.env" temp
    temp="$(mktemp /tmp/pterodactyl-env-recaptcha.XXXXXX)"
    if grep -q '^RECAPTCHA_ENABLED=' "$source"; then
        sed 's/^RECAPTCHA_ENABLED=.*/RECAPTCHA_ENABLED=false/' "$source" > "$temp"
    else
        cp "$source" "$temp"
        printf '\nRECAPTCHA_ENABLED=false\n' >> "$temp"
    fi
    safe_replace_file "$temp" "$source" 600 'root-compose.before-recaptcha.env'
    load_project_env
    compose up -d panel
    wait_for_container_health pterodactyl-panel 180 || die 'Panel 重建后未启动。'
    local value
    value="$(compose exec -T panel php artisan tinker --execute='echo config("recaptcha.enabled") ? "true" : "false";')"
    [[ "$value" == 'false' ]] || die "reCAPTCHA 运行时值异常：$value"
    log_ok 'reCAPTCHA 已关闭。'
}

repair_resolver_and_dpkg() {
    require_root
    require_linux
    local target candidate
    target="$(readlink /etc/resolv.conf 2>/dev/null || true)"
    if [[ "$target" != '/etc/resolv.conf' && "$target" != 'resolv.conf' ]]; then
        log_ok '/etc/resolv.conf 未检测到自指向软链接。'
    else
        candidate=''
        for path_candidate in /run/systemd/resolve/resolv.conf /run/systemd/resolve/stub-resolv.conf /run/NetworkManager/resolv.conf; do
            if [[ -f "$path_candidate" ]]; then
                candidate="$path_candidate"
                break
            fi
        done
        [[ -n "$candidate" ]] || die '没有找到可用的系统 resolver 文件。'
        confirm "将保留原软链接并改指向 $candidate，继续吗？" N || return
        backup_target /etc/resolv.conf 'resolv.conf.before'
        mv /etc/resolv.conf "${PTERO_BACKUP_ROOT}/${PTERO_RUN_ID}/resolv.conf.moved"
        ln -s "$candidate" /etc/resolv.conf
        log_ok 'resolver 软链接已修复。'
    fi
    confirm '执行 dpkg --configure -a 修复未完成的软件包配置吗？' N || return
    DEBIAN_FRONTEND=noninteractive dpkg --configure -a
    log_ok 'dpkg 配置完成。'
}

repair_game_network() {
    require_root
    load_project_env
    [[ -s /etc/pterodactyl/config.yml ]] || die '缺少 Wings 配置。'
    local network='pterodactyl_nw' attached phrase config_temp gateway
    attached="$(docker network inspect "$network" --format '{{len .Containers}}' 2>/dev/null || printf 'missing')"
    if [[ "$attached" == 'missing' ]]; then
        log_ok '游戏网络尚未创建；重启 Wings 后会按当前配置创建。'
        return
    fi
    if [[ "$attached" != '0' ]]; then
        die "网络中仍有 $attached 个容器。为保护服务器，本操作拒绝继续。"
    fi
    printf '该操作会移除一个空 Docker 网络（不含卷和服务器文件）。输入 DELETE EMPTY NETWORK 继续：'
    read -r phrase
    [[ "$phrase" == 'DELETE EMPTY NETWORK' ]] || { log_warn '已取消。'; return; }
    backup_target /etc/pterodactyl/config.yml 'wings-config.before-network-repair.yml'
    config_temp="$(mktemp /tmp/pterodactyl-wings-network.XXXXXX)"
    [[ "$GAME_SUBNET" =~ ^([0-9]{1,3}\.){3}0/24$ ]] || die 'GAME_SUBNET 当前仅支持 IPv4 /24 且末位为 0。'
    gateway="${GAME_SUBNET%0/24}1"
    sed \
        -e "s/interface: 172\.18\.0\.1/interface: $gateway/" \
        -e "s#subnet: 172\.18\.0\.0/16#subnet: $GAME_SUBNET#" \
        -e "s/gateway: 172\.18\.0\.1/gateway: $gateway/" \
        /etc/pterodactyl/config.yml > "$config_temp"
    grep -Fq "subnet: $GAME_SUBNET" "$config_temp" || die '未能生成目标游戏子网配置，未停止 Wings。'
    grep -Fq "interface: $gateway" "$config_temp" || die '未能生成目标游戏网关配置，未停止 Wings。'
    compose stop wings
    docker network rm "$network"
    safe_replace_file "$config_temp" /etc/pterodactyl/config.yml 600 'wings-config.before-network-switch.yml'
    compose up -d wings
    log_ok "空网络已按 $GAME_SUBNET 重建。"
}

backup_stack() {
    require_root
    load_project_env
    local destination="${PTERO_BACKUP_ROOT}/${PTERO_RUN_ID}-manual"
    mkdir -p "$destination"
    compose exec -T database mariadb-dump -u"$DB_USERNAME" -p"$DB_PASSWORD" --single-transaction --routines --triggers "$DB_DATABASE" > "$destination/panel.sql"
    [[ -f "${PTERO_INSTALL_DIR}/docker-compose.yml" ]] && cp -a "${PTERO_INSTALL_DIR}/docker-compose.yml" "$destination/docker-compose.yml"
    [[ -f "${PTERO_INSTALL_DIR}/.env" ]] && cp -a "${PTERO_INSTALL_DIR}/.env" "$destination/root-compose.env"
    [[ -f "${PTERO_INSTALL_DIR}/credentials.txt" ]] && cp -a "${PTERO_INSTALL_DIR}/credentials.txt" "$destination/credentials.txt"
    [[ -f /etc/pterodactyl/config.yml ]] && cp -a /etc/pterodactyl/config.yml "$destination/wings-config.yml"
    [[ -f "${PTERO_INSTALL_DIR}/data/panel/var/.env" ]] && cp -a "${PTERO_INSTALL_DIR}/data/panel/var/.env" "$destination/panel-app.env"
    chmod 600 "$destination"/*
    sha256sum "$destination"/*
    log_ok "备份完成：$destination"
}

diagnose() {
    require_root
    printf '\n--- System ---\n'
    uname -a
    systemd-detect-virt 2>/dev/null || true
    free -h || true
    df -h / "$PTERO_INSTALL_DIR" 2>/dev/null || true
    printf '\n--- Routes ---\n'
    ip -4 route show || true
    printf '\n--- Docker ---\n'
    docker version --format 'server={{.Server.Version}} client={{.Client.Version}}' 2>/dev/null || true
    docker compose version 2>/dev/null || true
    if [[ -f "${PTERO_INSTALL_DIR}/.env" && -f "${PTERO_INSTALL_DIR}/docker-compose.yml" ]]; then
        load_project_env
        compose ps || true
        printf '\n--- HTTP ---\n'
        curl -sS -o /dev/null -w "panel=%{http_code} time=%{time_total}s\n" --max-time 10 "$PANEL_URL/auth/login" || true
        curl -sS -o /dev/null -w "wings=%{http_code} time=%{time_total}s\n" --max-time 10 "http://${PUBLIC_IP}:${WINGS_API_PORT}/api/system" || true
        printf '\n--- Recent logs ---\n'
        compose logs --no-color --tail=80 panel wings || true
    fi
}

show_nat_guide() {
    if [[ -f "${PTERO_INSTALL_DIR}/.env" ]]; then
        load_project_env
        validate_loaded_network_settings
        if [[ "$NETWORK_MODE" == 'direct' ]]; then
            cat <<EOF

独立公网 IP 放行清单（无需 NAT 端口映射）：
  Panel:      $PUBLIC_IP:$PANEL_HOST_PORT/TCP
  Wings:     $PUBLIC_IP:$WINGS_API_PORT/TCP
  SFTP:      $PUBLIC_IP:$WINGS_SFTP_PORT/TCP
  Minecraft: $PUBLIC_IP:$GAME_PORT/TCP（需要时同时放行 UDP）
EOF
        else
            cat <<EOF

NAT 映射清单（Wings 与游戏端口要求 1:1）：
  Panel:    公网 $PUBLIC_IP:$PANEL_PUBLIC_PORT -> 内网 $PRIVATE_IP:$PANEL_HOST_PORT/TCP
  Wings:   公网 $PUBLIC_IP:$WINGS_API_PORT -> 内网 $PRIVATE_IP:$WINGS_API_PORT/TCP
  SFTP:    公网 $PUBLIC_IP:$WINGS_SFTP_PORT -> 内网 $PRIVATE_IP:$WINGS_SFTP_PORT/TCP
  Minecraft: 公网 $PUBLIC_IP:$GAME_PORT -> 内网 $PRIVATE_IP:$GAME_PORT/TCP（需要时同时 UDP）
EOF
        fi
    else
        cat "$INSTALLER_ROOT/docs/NAT.md"
    fi
}

full_install() {
    print_header
    preflight
    local existing_install=0
    if [[ -f "${PTERO_INSTALL_DIR}/.env" ]]; then
        existing_install=1
        confirm '检测到现有安装。完整安装会先备份配置并复用持久化数据，继续吗？' N || return
        load_project_env
        backup_target "${PTERO_INSTALL_DIR}/.env" 'root-compose.before-full-install.env'
        backup_target "${PTERO_INSTALL_DIR}/docker-compose.yml" 'docker-compose.before-full-install.yml'
    fi
    install_docker
    if (( existing_install == 0 )); then
        collect_settings
    fi
    ensure_compose_file
    prepare_directories
    pull_images
    install_panel
    create_admin
    show_nat_guide
    local active_network_mode
    active_network_mode="$(resolve_network_mode "${NETWORK_MODE:-}" "$PANEL_HOST_PORT" "$PANEL_PUBLIC_PORT")"
    if [[ "$active_network_mode" == 'nat' ]]; then
        printf '\n请先在 NAT 云控制台完成以上映射，然后按 Enter 继续配置 Wings。\n'
    else
        printf '\n请先在云安全组或主机防火墙放行以上端口，然后按 Enter 继续配置 Wings。\n'
    fi
    read -r _ || true
    create_node_and_wings_config
    start_wings
    create_default_allocation
    if confirm '创建一个可直接上传文件的空 Paper/Java 21 服务器吗？' Y; then
        create_empty_server
    fi
    backup_stack
    diagnose
    log_ok '完整安装流程结束。'
}

menu_loop() {
    while true; do
        print_header
        cat <<'EOF'
  1) 完整自动安装 Panel + Wings
  2) 安装/修复 Docker 与 Compose
  3) 安装/修复 Panel 容器
  4) 创建/修复节点与 Wings 配置
  5) 启动/修复 Wings 容器
  6) 创建管理员
  7) 关闭 reCAPTCHA（修复 20000ms exceeded）
  8) 拉取或导入离线镜像
  9) 创建默认 Minecraft Allocation
 10) 创建空 Paper/Java 21 服务器
 11) 修复 resolv.conf 自指向与 dpkg
 12) 修复冲突的空游戏 Docker 网络
 13) 立即备份数据库与配置
 14) 诊断
 15) 显示 NAT/防火墙映射清单
  0) 退出
EOF
        local choice=''
        read -r -p '请输入数字: ' choice || return
        case "$choice" in
            1) full_install ;;
            2) install_docker ;;
            3) install_panel ;;
            4) create_node_and_wings_config ;;
            5) start_wings ;;
            6) create_admin ;;
            7) disable_recaptcha ;;
            8) pull_images ;;
            9) create_default_allocation ;;
            10) create_empty_server ;;
            11) repair_resolver_and_dpkg ;;
            12) repair_game_network ;;
            13) backup_stack ;;
            14) diagnose ;;
            15) show_nat_guide ;;
            0) return ;;
            *) log_warn '无效选项。' ;;
        esac
        printf '\n按 Enter 返回菜单。'
        read -r _ || true
    done
}
