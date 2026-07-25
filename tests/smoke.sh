#!/usr/bin/env bash

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

printf 'Bash syntax...\n'
while IFS= read -r script; do
    bash -n "$script"
done < <(find "$ROOT" -type f -name '*.sh' -print | sort)

printf 'Entry point help...\n'
bash "$ROOT/install.sh" --help | grep -q 'Pterodactyl Docker Installer'
bash "$ROOT/install-cn.sh" --help | grep -q 'Pterodactyl Docker Installer'

printf 'Pinned versions...\n'
grep -q "PANEL_VERSION_DEFAULT='v1.14.1'" "$ROOT/lib/actions.sh"
grep -q "WINGS_VERSION_DEFAULT='v1.13.1'" "$ROOT/lib/actions.sh"
# Literal Compose interpolation syntax is intentional.
# shellcheck disable=SC2016
grep -q 'RECAPTCHA_ENABLED: ${RECAPTCHA_ENABLED}' "$ROOT/templates/docker-compose.yml"

printf 'Direct IP and NAT modes...\n'
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"
[[ "$(infer_network_mode '203.0.113.10' '203.0.113.10')" == 'direct' ]]
[[ "$(infer_network_mode '203.0.113.10' '10.0.0.10')" == 'nat' ]]
[[ "$(resolve_network_mode '' '23333' '23333')" == 'direct' ]]
[[ "$(resolve_network_mode '' '23333' '23334')" == 'nat' ]]
network_settings_valid direct 23333 23333
if network_settings_valid direct 23333 23334; then
    printf 'Direct mode accepted mismatched Panel ports.\n' >&2
    exit 1
fi
network_settings_valid nat 23333 23334
validate_ipv4 '203.0.113.10'
if validate_ipv4 '999.0.0.1'; then
    printf 'Invalid IPv4 address was accepted.\n' >&2
    exit 1
fi
# Literal Compose interpolation syntax is intentional.
# shellcheck disable=SC2016
grep -Fq '0.0.0.0:${PANEL_HOST_PORT}:80' "$ROOT/templates/docker-compose.yml"
(
    set -a
    # shellcheck source=tests/compose-direct.env
    source "$ROOT/tests/compose-direct.env"
    set +a
    [[ "$NETWORK_MODE" == 'direct' ]]
    [[ "$PUBLIC_IP" == "$PRIVATE_IP" ]]
    [[ "$PANEL_HOST_PORT" == "$PANEL_PUBLIC_PORT" ]]
    [[ "$PANEL_URL" == "http://${PUBLIC_IP}:${PANEL_HOST_PORT}" ]]
)

printf 'Safety scan...\n'
if grep -REn --include='*.sh' '^[[:space:]]*(sudo[[:space:]]+)?(rm|rmdir)[[:space:]]' "$ROOT"; then
    printf 'Direct filesystem deletion command found.\n' >&2
    exit 1
fi
if grep -REn --include='*.sh' '^[[:space:]]*docker[[:space:]]+(system|volume)[[:space:]]+prune|^[[:space:]]*docker[[:space:]]+compose[[:space:]]+down[[:space:]]+-v' "$ROOT"; then
    printf 'Destructive Docker cleanup command found.\n' >&2
    exit 1
fi
[[ "$(grep -Ec 'docker network rm' "$ROOT/lib/actions.sh")" == '1' ]]

printf 'Release bootstrap verification...\n'
grep -q 'checksums.txt' "$ROOT/install.sh"
grep -q 'sha256sum' "$ROOT/install.sh"
grep -q 'SHA-256 校验失败' "$ROOT/install.sh"
grep -q 'actual_sha256.*expected_sha256' "$ROOT/install.sh"

printf 'Required files...\n'
for required in README.md README_EN.md CONTRIBUTING.md LICENSE SECURITY.md CHANGELOG.md .github/ISSUE_TEMPLATE/bug_report.yml .github/pull_request_template.md templates/docker-compose.yml scripts/create-empty-server.tinker tests/compose.env tests/compose-direct.env docs/NAT.md docs/OFFLINE-IMAGES-CN.md docs/RECOVERY.md; do
    [[ -s "$ROOT/$required" ]]
done

printf 'PASS\n'
