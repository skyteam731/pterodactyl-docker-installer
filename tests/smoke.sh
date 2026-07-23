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

printf 'Required files...\n'
for required in README.md README_EN.md LICENSE SECURITY.md CHANGELOG.md templates/docker-compose.yml scripts/create-empty-server.tinker docs/NAT.md docs/OFFLINE-IMAGES-CN.md docs/RECOVERY.md; do
    [[ -s "$ROOT/$required" ]]
done

printf 'PASS\n'
