# Pterodactyl Docker Installer

同时支持独立公网 IP 服务器与 NAT 云、无域名 HTTP 和中国大陆弱网环境的 Pterodactyl Panel + Wings 菜单式部署工具。

> 非 Pterodactyl 官方项目。脚本固定经过验证的版本，不使用 `latest`：Panel `v1.14.1`、Wings `v1.13.1`。

## 特点

- 数字菜单：完整安装或只修复某一模块。
- Docker Compose 部署，数据库、Panel、Wings 和 Minecraft 文件全部持久化。
- 独立公网 IP 与 NAT 双模式：自动推断并允许手动选择，避免直连主机生成不可达的 Panel 外部端口。
- 中国大陆独立入口：发行版 Docker、AWS Public ECR 基础镜像、低并发重试、离线镜像导入。
- 默认关闭 reCAPTCHA，避免 Google 校验导致 `20000ms exceeded`。
- 自动创建管理员、节点、Wings 配置、Minecraft Allocation 和可上传文件的空 Paper 实例。
- 每次覆盖配置前自动备份；不执行 `docker compose down -v`、卷清理、`rm` 或 `rmdir`。
- 对空 Docker 网络的移除是唯一需要输入完整确认语句的操作，并且会先验证网络中没有容器。

## 一键启动

全球线路：

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install.sh | sudo bash
```

中国大陆线路：

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install-cn.sh | sudo bash
```

也可以下载 Release 后本地执行：

```bash
curl -fLO https://github.com/skyteam731/pterodactyl-docker-installer/releases/latest/download/pterodactyl-docker-installer.tar.gz
curl -fLO https://github.com/skyteam731/pterodactyl-docker-installer/releases/latest/download/checksums.txt
sha256sum --check --ignore-missing checksums.txt
tar -xzf pterodactyl-docker-installer.tar.gz
cd pterodactyl-docker-installer
sudo bash install.sh
```

从一键入口启动时，引导程序也会在解压前自动核对 Release 中的 SHA-256。

## 菜单

```text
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
```

单项命令示例：

```bash
sudo bash install.sh --action diagnose
sudo bash install.sh --action recaptcha
sudo bash install-cn.sh --action images
```

## 独立公网 IP 与 NAT

安装时会询问网络模式：

- `direct`：独立公网 IP，无需端口映射。Panel 默认使用 `23333` 作为监听和对外端口。
- `nat`：端口映射主机。Panel 默认映射如下。

公网 IP 与服务器接口 IP 相同时默认选择 `direct`，不同时默认选择 `nat`。某些云厂商使用 1:1 公网 IP 转换，虽然两个 IP 不同，但无需自定义端口映射，此时应手动选择 `direct`。

NAT 默认映射：

| 用途 | 公网 | 内网 | 协议 |
| --- | ---: | ---: | --- |
| Panel | 23334 | 23333 | TCP |
| Wings API | 23335 | 23335 | TCP |
| SFTP | 23336 | 23336 | TCP |
| Minecraft | 25565 | 25565 | TCP，可选 UDP |

Wings、SFTP 和 Minecraft 在 NAT 模式下默认要求 1:1 映射。两种模式的完整说明见 [docs/NAT.md](docs/NAT.md)。

## 文件位置

- 部署根目录：`/opt/pterodactyl`
- Compose 数据：`/opt/pterodactyl/data`
- Wings 配置：`/etc/pterodactyl/config.yml`
- Minecraft 文件：`/var/lib/pterodactyl/volumes`
- 统一备份：`/opt/pterodactyl/backups`
- 离线镜像：`/opt/pterodactyl/image-archives/*.tar`

## 中国大陆与离线安装

中国大陆入口不会默认写入第三方 Docker 镜像站。MariaDB/Redis 使用 AWS Public ECR；Panel、Wings、Java 镜像若无法访问 GHCR，可在境外机器下载成 `.tar` 后上传。见 [docs/OFFLINE-IMAGES-CN.md](docs/OFFLINE-IMAGES-CN.md)。

## 安全说明

- HTTP 会明文传输 Panel 登录凭据，仅建议用于受控环境；独立 IP 和 NAT 主机都应限制云安全组或防火墙的来源 IP。
- `.env`、`credentials.txt`、数据库备份和 Wings token 均含敏感信息，默认权限为 `600`。
- 恢复、替换网络和修改 resolver 前请阅读终端提示与 [docs/RECOVERY.md](docs/RECOVERY.md)。

## 验证

```bash
bash tests/smoke.sh
```

CI 会执行 Bash 语法、ShellCheck、入口帮助、版本固定和危险命令扫描。

问题反馈和补丁提交见 [CONTRIBUTING.md](CONTRIBUTING.md)。请勿在 Issue 中粘贴 `.env`、`credentials.txt`、Wings token 或完整诊断日志。

## 上游资料

- [Pterodactyl Panel releases](https://github.com/pterodactyl/panel/releases)
- [Pterodactyl Wings releases](https://github.com/pterodactyl/wings/releases)
- [Pterodactyl Wings installation](https://pterodactyl.io/wings/1.0/installing.html)
- [Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

## License

MIT
