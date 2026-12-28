#!/usr/bin/env bash
# Point one app or job at a new image and refresh its secrets.
#
#   deploy.sh app|job NAME IMAGE
#
# Environment:
#   RESOURCE_GROUP     Resource group of the app or job.
#   SECRETS            Space-separated variable names, such as "SECRET_KEY DATABASE_URL".
#                      Each one must also be set, to its value.
#   REGISTRY_SERVER, REGISTRY_USER, REGISTRY_PASSWORD
#                      Optional login for a private image registry.
#
# Use a new image tag every time. A new tag creates a new revision, which is what
# makes an app pick up changed secrets.
set -euo pipefail

usage() { echo "usage: deploy.sh app|job NAME IMAGE" >&2; exit 2; }
[ $# -eq 3 ] || usage
kind=$1 name=$2 image=$3
: "${RESOURCE_GROUP:?RESOURCE_GROUP is not set}"

case $kind in
  app) az_cmd=(az containerapp) ;;
  job) az_cmd=(az containerapp job) ;;
  *) usage ;;
esac
target=(-n "$name" -g "$RESOURCE_GROUP" -o none)

# Check every value before changing anything.
secrets=()
for variable in ${SECRETS:-}; do
  if [ -z "${!variable:-}" ]; then
    echo "$variable is listed in SECRETS but has no value" >&2
    exit 1
  fi
  secret=${variable,,}
  secrets+=("${secret//_/-}=${!variable}")
done

if [ -n "${REGISTRY_SERVER:-}" ]; then
  "${az_cmd[@]}" registry set "${target[@]}" --server "$REGISTRY_SERVER" \
    --username "${REGISTRY_USER:?}" --password "${REGISTRY_PASSWORD:?}"
fi
if [ ${#secrets[@]} -gt 0 ]; then
  "${az_cmd[@]}" secret set "${target[@]}" --secrets "${secrets[@]}"
fi
"${az_cmd[@]}" update "${target[@]}" --image "$image"
echo "$name now runs $image"
