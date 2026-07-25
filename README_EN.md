# Pterodactyl Docker Installer

An unofficial, menu-driven Docker deployment and repair tool for Pterodactyl Panel and Wings, designed for HTTP-only NAT hosts and constrained network routes.

## Quick start

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install.sh | sudo bash
```

Mainland China mode:

```bash
curl -fsSL https://raw.githubusercontent.com/skyteam731/pterodactyl-docker-installer/main/install-cn.sh | sudo bash
```

The installer pins Panel `v1.14.1` and Wings `v1.13.1`, backs up configuration before replacement, persists all state under `/opt/pterodactyl` and `/var/lib/pterodactyl`, and never runs volume pruning or `docker compose down -v`.

The remote bootstrap downloads the release checksum manifest and verifies the archive's SHA-256 before extracting or executing it.

Available actions include full installation, Docker/Panel/Wings repair, reCAPTCHA disablement, offline image import, NAT guidance, database/config backups, diagnostics, and empty Paper server creation.

See [README.md](README.md) for the complete Chinese documentation.

See [CONTRIBUTING.md](CONTRIBUTING.md) before reporting a bug or submitting a patch. Never post `.env`, credentials, Wings tokens, or unredacted diagnostics.
