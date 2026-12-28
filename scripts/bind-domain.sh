#!/usr/bin/env bash
# Request the free certificate for a hostname and bind it to its app.
# Run once per domain, after applying with connect_domains = true.
#
#   bind-domain.sh PROJECT APP HOSTNAME [HTTP|CNAME]
#
# HTTP works for hostnames that use an A record, CNAME for those that use a CNAME.
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "usage: bind-domain.sh PROJECT APP HOSTNAME [HTTP|CNAME]" >&2
  exit 2
fi

az containerapp hostname bind \
  --resource-group "$1-rg" \
  --environment "$1-env" \
  --name "$1-$2" \
  --hostname "$3" \
  --validation-method "${4:-HTTP}"
