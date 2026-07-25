## Summary

Describe the user-visible problem and the smallest fix.

## Safety

- [ ] Existing files are backed up before replacement.
- [ ] No destructive cleanup, secret, production configuration, or generated backup is included.
- [ ] Upstream versions are pinned; no `latest` tag is introduced.

## Verification

- [ ] `bash tests/smoke.sh`
- [ ] `shellcheck -x install.sh install-cn.sh lib/*.sh tests/*.sh`
- [ ] Live Ubuntu/Debian validation is described below, or the untested path is explicit.
