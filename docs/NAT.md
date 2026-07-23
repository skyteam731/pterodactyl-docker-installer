# NAT 云端口映射

默认映射：

```text
公网 23334/TCP -> 内网 23333/TCP  Panel
公网 23335/TCP -> 内网 23335/TCP  Wings API/WebSocket
公网 23336/TCP -> 内网 23336/TCP  Wings SFTP
公网 25565/TCP -> 内网 25565/TCP  Minecraft Java
```

如平台区分 UDP，可同时映射 `25565/UDP`，方便后续使用需要 UDP 的服务。

## 为什么 Wings 要 1:1

Panel 节点记录中的 daemon 端口同时用于浏览器访问 Wings 和生成 Wings 配置。使用不同的内外端口会让其中一侧得到错误端口。最省事且可复现的方案是 Wings API、SFTP 和游戏 Allocation 都使用 1:1 映射。

Panel 可以使用不同的外部端口，因为 `APP_URL` 与 Docker 的 Panel 监听端口是分开的。

## 防火墙

安装器不会自动打开 UFW、firewalld 或云安全组。菜单 15 会输出需要开放的准确端口。若服务器防火墙未启用，只需要配置 NAT 控制台或云安全组。

## NAT 回环

Wings 需要从服务器访问 Panel 的公网 URL，Panel 也需要访问 Wings 公网地址。若云厂商不支持 NAT 回环：

1. 使用可以做内外分流解析的域名；或
2. 向云厂商申请 NAT hairpin/loopback；或
3. 使用反向代理并配置内部 DNS。

诊断命令：

```bash
sudo bash install.sh --action diagnose
```
