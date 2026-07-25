# Contributing

Bug reports and focused fixes are welcome. This installer runs as root and manages persistent server data, so changes must preserve existing installations and fail closed when verification is uncertain.

## Before opening an issue

1. Confirm the host is Ubuntu or Debian and record the release, CPU architecture, Docker version, and Compose version.
2. Re-run the failing operation with the smallest matching `--action` command.
3. Include the exact failing step and sanitized output.
4. Remove public IPs, email addresses, passwords, database credentials, Wings tokens, and file contents from `.env`, `credentials.txt`, backups, or diagnostics.

Security vulnerabilities should be reported privately using the instructions in [SECURITY.md](SECURITY.md).

## Pull requests

- Keep destructive operations out of automated paths.
- Back up a file before replacing it.
- Pin upstream image versions; do not introduce `latest` tags.
- Add or update a smoke-test assertion for behavior that can be tested without a live server.
- Run `bash tests/smoke.sh` and `shellcheck -x install.sh install-cn.sh lib/*.sh tests/*.sh`.
- Explain any live Ubuntu/Debian validation performed and any path that remains untested.

Do not include secrets, production configuration, or generated backups in commits.
