#!/usr/bin/env bash
# shellcheck disable=SC2016 # Dollar signs in single quotes are deliberate.
# Runs scripts/deploy.sh against a fake az that records its arguments.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\nfor a in "$@"; do printf "[%%s]" "$a"; done >> "$AZ_LOG"\necho >> "$AZ_LOG"\n' > "$tmp/az"
chmod +x "$tmp/az"
export PATH="$tmp:$PATH" AZ_LOG="$tmp/log" RESOURCE_GROUP=orbit-rg

check() {
  if ! diff "$tmp/want" "$AZ_LOG"; then echo "FAIL: $1"; exit 1; fi
  echo "ok: $1"
  : > "$AZ_LOG"
}
: > "$AZ_LOG"

# Values keep their spaces and equals signs.
SECRETS="SECRET_KEY DATABASE_URL" SECRET_KEY='a b$c' DATABASE_URL='postgres://h/db?x=1' \
  REGISTRY_SERVER=ghcr.io REGISTRY_USER=me REGISTRY_PASSWORD=pw \
  scripts/deploy.sh app orbit-web img:1 > /dev/null
cat > "$tmp/want" <<'W'
[containerapp][registry][set][-n][orbit-web][-g][orbit-rg][-o][none][--server][ghcr.io][--username][me][--password][pw]
[containerapp][secret][set][-n][orbit-web][-g][orbit-rg][-o][none][--secrets][secret-key=a b$c][database-url=postgres://h/db?x=1]
[containerapp][update][-n][orbit-web][-g][orbit-rg][-o][none][--image][img:1]
W
check "app with secrets and a private registry"

scripts/deploy.sh job orbit-report img:2 > /dev/null
echo '[containerapp][job][update][-n][orbit-report][-g][orbit-rg][-o][none][--image][img:2]' > "$tmp/want"
check "job without secrets"

if SECRETS="MISSING_ONE" scripts/deploy.sh app orbit-web img:1 2> /dev/null; then
  echo "FAIL: a missing value was accepted"; exit 1
fi
: > "$tmp/want"
check "a missing value stops before any change"
