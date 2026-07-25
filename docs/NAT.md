# 独立公网 IP 与 NAT 网络

## 独立公网 IP（`direct`）

适用于公网 IP 直接绑定服务器接口，以及云厂商提供 1:1 公网 IP 转换但不需自定义端口映射的主机。

```text
公网 23333/TCP  Panel
公网 23335/TCP  Wings API/WebSocket
公网 23336/TCP  Wings SFTP
公网 25565/TCP  Minecraft Java
```

`direct` 模式会强制 Panel 对外端口与 Docker 主机监听端口一致，不会再生成一个只有 NAT 映射后才可访问的 URL。只需在云安全组或主机防火墙放行所需端口。

## NAT 云（`nat`）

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

## 模式选择

安装器比较外网查到的公网 IP 与系统默认路由的接口 IP：两者相同时默认 `direct`，不同时默认 `nat`。这只是默认值，可以在交互提示中修改。

如果云服务器显示内网 IP，但公网 IP 是无需配置端口映射的 1:1 绑定，请选择 `direct`。如果需要在厂商控制台建立“公网端口 -> 内网端口”规则，请选择 `nat`。

## 防火墙

安装器不会自动打开 UFW、firewalld 或云安全组。菜单 15 会根据 `direct`/`nat` 输出需要开放或映射的准确端口。

## NAT 回环

Wings 需要从服务器访问 Panel 的公网 URL，Panel 也需要访问 Wings 公网地址。若云厂商不支持 NAT 回环：

1. 使用可以做内外分流解析的域名；或
2. 向云厂商申请 NAT hairpin/loopback；或
3. 使用反向代理并配置内部 DNS。

诊断命令：

```bash
sudo bash install.sh --action diagnose
```
