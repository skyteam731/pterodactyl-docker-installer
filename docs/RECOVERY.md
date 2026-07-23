# 备份与恢复参考

菜单 `13` 会创建新的时间戳目录，不覆盖旧备份：

```text
/opt/pterodactyl/backups/YYYYMMDD-HHMMSS-manual/
```

内容包括：

- `panel.sql`
- `docker-compose.yml`
- `root-compose.env`
- `credentials.txt`
- `wings-config.yml`
- `panel-app.env`

## 恢复原则

自动安装器不提供无确认的一键覆盖恢复。恢复前应：

1. 记录当前容器状态与磁盘空间。
2. 再创建一份当前状态备份。
3. 停止 Panel/Wings 写入。
4. 核对目标备份的 SHA-256 与版本。
5. 分别恢复数据库、Compose 环境、Panel APP_KEY 和 Wings token。

错误的 APP_KEY 会导致数据库中的加密 token 无法解密，因此 `panel-app.env` 必须与数据库备份配套保存。

禁止使用：

```text
docker compose down -v
docker system prune --volumes
```

需要恢复时建议先运行诊断并人工核对路径，避免把备份恢复到错误实例。
