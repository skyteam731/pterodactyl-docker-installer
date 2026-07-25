# Pterodactyl Docker Installer

An unofficial, menu-driven Docker deployment and repair tool for Pterodactyl Panel and Wings, supporting both dedicated public-IP servers and port-mapped NAT hosts.

## Quick start

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install.sh | sudo bash
```

Mainland China mode:

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install-cn.sh | sudo bash
```

The installer pins Panel `v1.14.1` and Wings `v1.13.1`, backs up configuration before replacement, persists all state under `/opt/pterodactyl` and `/var/lib/pterodactyl`, and never runs volume pruning or `docker compose down -v`.

During setup, choose `direct` for a dedicated public IP or 1:1 cloud public IP without custom port mapping, and `nat` for port-mapped hosts. The default is inferred from whether the detected public and interface IPs match. In `direct` mode, the Panel public port is forced to equal its host listening port so the generated URL is reachable without a NAT rule.

The remote bootstrap downloads the release checksum manifest and verifies the archive's SHA-256 before extracting or executing it.

Available actions include full installation, Docker/Panel/Wings repair, reCAPTCHA disablement, offline image import, NAT guidance, database/config backups, diagnostics, and empty Paper server creation.

See [README.md](README.md) for the complete Chinese documentation.

See [CONTRIBUTING.md](CONTRIBUTING.md) before reporting a bug or submitting a patch. Never post `.env`, credentials, Wings tokens, or unredacted diagnostics.
