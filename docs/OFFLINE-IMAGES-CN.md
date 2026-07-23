# 中国大陆离线镜像方案

`install-cn.sh` 的默认策略：

- Docker 使用 Ubuntu/Debian 发行版软件包。
- MariaDB 与 Redis 使用 AWS Public ECR 的 Docker Official Images 镜像。
- Docker 下载并发限制为 1、失败重试为 10。
- 不默认植入来源不明的第三方镜像站。

Panel、Wings 和 Java 21 镜像位于 GHCR。服务器无法访问时，可在境外机器使用 `crane` 下载：

```bash
crane pull --platform linux/amd64 \
  ghcr.io/pterodactyl/panel:v1.14.1 \
  pterodactyl-panel-v1.14.1-linux-amd64.tar

crane pull --platform linux/amd64 \
  ghcr.io/pterodactyl/wings:v1.13.1 \
  pterodactyl-wings-v1.13.1-linux-amd64.tar

crane pull --platform linux/amd64 \
  ghcr.io/pterodactyl/yolks:java_21 \
  pterodactyl-yolks-java21-linux-amd64.tar
```

上传到服务器：

```bash
scp *.tar root@SERVER:/opt/pterodactyl/image-archives/
```

然后选择菜单 `8`，或执行：

```bash
sudo bash install-cn.sh --action images
```

安装器会保留归档文件，执行 `docker load` 后再检查镜像是否齐全。

建议在两端校验：

```bash
sha256sum /opt/pterodactyl/image-archives/*.tar
```
