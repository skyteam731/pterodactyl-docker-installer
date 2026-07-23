# Security Policy

Please report security issues privately through GitHub Security Advisories instead of opening a public issue.

The installer handles database passwords, administrator credentials, the Panel APP_KEY, and Wings node tokens. Never attach `/opt/pterodactyl/.env`, `credentials.txt`, `panel-app.env`, `config.yml`, or SQL backups to a public issue.

HTTP mode is intentionally supported for NAT-only test environments, but it does not protect credentials in transit. Restrict inbound source addresses or add TLS before exposing a production panel.
