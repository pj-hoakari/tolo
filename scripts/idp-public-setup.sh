#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

IDP_BASE_URL="${IDP_BASE_URL:-https://auth.tolo.usbharu.dev}"
IDP_WEB_ORIGIN="${IDP_WEB_ORIGIN:-https://tolo.usbharu.dev}"
IDP_RESOURCE_HOST="${IDP_RESOURCE_HOST:-api.example.com}"
IDP_TENANT_ID="${IDP_TENANT_ID:-0123456789abcdef}"
IDP_USERNAME="${IDP_USERNAME:-user-owner}"
IDP_PASSWORD="${IDP_PASSWORD:-password}"
APP_URL="${APP_URL:-https://${TOLO_APP_HOST:-test.tolo.usbharu.dev}}"

status=""
for _ in $(seq 1 60); do
    status="$(curl -sS -o /dev/null -w '%{http_code}' "${IDP_BASE_URL}/.well-known/openid-configuration" || true)"
    [ "${status}" = "200" ] && break
    sleep 1
done
if [ "${status}" != "200" ]; then
    printf 'IdP discovery returned HTTP %s\n' "${status}" >&2
    printf 'Add %s to the Cloudflare Tunnel and make sure Cloudflare Access is not blocking it.\n' "${IDP_BASE_URL#https://}" >&2
    exit 1
fi

printf 'IdP discovery: ok\n'

sub="$(
    IDP_BASE_URL="${IDP_BASE_URL}" \
        IDP_WEB_ORIGIN="${IDP_WEB_ORIGIN}" \
        IDP_RESOURCE_HOST="${IDP_RESOURCE_HOST}" \
        IDP_TENANT_ID="${IDP_TENANT_ID}" \
        IDP_USERNAME="${IDP_USERNAME}" \
        IDP_PASSWORD="${IDP_PASSWORD}" \
        ./scripts/idp-signup.sh
)"
printf 'IdP user sub: %s\n' "${sub}"

TOLO_OWNER_SUB="${sub}" \
    TOLO_TENANT_ID="${IDP_TENANT_ID}" \
    TOLO_TENANT_SUBDOMAIN="${TOLO_TENANT_SUBDOMAIN:-test}" \
    docker compose run --rm tenant-management-seed

printf 'ready: %s (user: %s)\n' "${APP_URL}" "${IDP_USERNAME}"
