#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

ENV_FILE="${ENV_FILE:-.env}"
TTL="${TOKEN_TTL_SECONDS:-604800}"
REFRESH_MIN="${TOKEN_REFRESH_MIN_SECONDS:-3600}"
TENANT_ID="${TOLO_TENANT_ID:-0123456789abcdef}"
EVENT_ID="${TOLO_EVENT_ID:-fedcba9876543210}"
OWNER_SUB="${TOLO_OWNER_SUB:-user-owner}"
FAKEIDP_CONTAINER="${FAKEIDP_CONTAINER:-tolo-fakeidp}"

if [ ! -f "${ENV_FILE}" ]; then
    printf '%s not found; copy .env.example and set NPM_TOKEN and TUNNEL_TOKEN\n' "${ENV_FILE}" >&2
    exit 1
fi

if [ "${FAKEIDP_BASE_URL:-http://localhost:8082}" = "http://localhost:8082" ] &&
    [ -z "$(docker ps --filter name=^tolo-fakeidp$ --quiet 2>/dev/null || true)" ]; then
    printf 'fake IdP is not running; run task fakeidp:up first\n' >&2
    exit 1
fi

token_claim() {
    local token="$1" claim="$2" payload
    payload="$(printf '%s' "${token}" | cut -d. -f2 | tr '_-' '/+')"
    case $((${#payload} % 4)) in
        2) payload="${payload}==" ;;
        3) payload="${payload}=" ;;
    esac
    printf '%s' "${payload}" | base64 -d 2>/dev/null | jq -r --arg claim "${claim}" '.[$claim] // 0'
}

format_time() {
    date -r "$1" '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null ||
        date -d "@$1" '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null ||
        printf '%s' "$1"
}

container_started_at() {
    local started
    started="$(docker inspect -f '{{.State.StartedAt}}' "${FAKEIDP_CONTAINER}" 2>/dev/null || true)"
    [ -n "${started}" ] || return 0
    started="${started%%.*}"
    date -j -u -f '%Y-%m-%dT%H:%M:%S' "${started}" '+%s' 2>/dev/null ||
        TZ=UTC date -d "${started}" '+%s' 2>/dev/null ||
        true
}

now="$(date +%s)"
started_epoch="$(container_started_at || true)"
all_valid=1
if [ "${FORCE:-0}" = "1" ]; then
    all_valid=0
fi

for key in TENANT_ACCESS_TOKEN GRAPH_ACCESS_TOKEN OBSERVATION_ACCESS_TOKEN; do
    [ "${all_valid}" -eq 1 ] || break
    value="$(grep -E "^${key}=" "${ENV_FILE}" | head -1 | cut -d= -f2- || true)"
    if [ -z "${value}" ]; then
        all_valid=0
        break
    fi
    exp="$(token_claim "${value}" exp)"
    iat="$(token_claim "${value}" iat)"
    if [ "${exp}" -lt $((now + REFRESH_MIN)) ]; then
        all_valid=0
        break
    fi
    if [ -n "${started_epoch}" ] && [ "${iat}" -lt "${started_epoch}" ]; then
        all_valid=0
        break
    fi
done

if [ "${all_valid}" -eq 1 ]; then
    printf 'web tokens are still valid; skipping generation (FORCE=1 to regenerate)\n'
    exit 0
fi

TENANT_ACCESS_TOKEN="$(
    "${FAKEIDP_TOKEN_SCRIPT:-./scripts/fakeidp-token.sh}" -k tenant_access \
        -b "${OWNER_SUB}" -t "${TENANT_ID}" \
        -s 'tenant.read tenant.write events.read events.manage' -l "${TTL}"
)"
GRAPH_ACCESS_TOKEN="$(
    "${FAKEIDP_TOKEN_SCRIPT:-./scripts/fakeidp-token.sh}" -k event_access \
        -b "${OWNER_SUB}" -c console-ui -t "${TENANT_ID}" -e "${EVENT_ID}" \
        -s 'events.read events.manage events.operate' -l "${TTL}"
)"
OBSERVATION_ACCESS_TOKEN="$(
    "${FAKEIDP_TOKEN_SCRIPT:-./scripts/fakeidp-token.sh}" -k event_access \
        -b dev-edge -c edge-page -t "${TENANT_ID}" -e "${EVENT_ID}" \
        -s 'events.read events.report' -l "${TTL}"
)"

update_env() {
    local key="$1" value="$2" tmp
    tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
    VALUE="${value}" awk -v key="${key}" '
        BEGIN { done = 0 }
        $0 ~ "^" key "=" {
            if (!done) { print key "=" ENVIRON["VALUE"]; done = 1 }
            next
        }
        { print }
        END { if (!done) print key "=" ENVIRON["VALUE"] }
    ' "${ENV_FILE}" >"${tmp}"
    mv "${tmp}" "${ENV_FILE}"
}

update_env TENANT_ACCESS_TOKEN "${TENANT_ACCESS_TOKEN}"
update_env GRAPH_ACCESS_TOKEN "${GRAPH_ACCESS_TOKEN}"
update_env OBSERVATION_ACCESS_TOKEN "${OBSERVATION_ACCESS_TOKEN}"
chmod 600 "${ENV_FILE}"

printf 'updated %s\n' "${ENV_FILE}"
for key in TENANT_ACCESS_TOKEN GRAPH_ACCESS_TOKEN OBSERVATION_ACCESS_TOKEN; do
    value="$(grep -E "^${key}=" "${ENV_FILE}" | head -1 | cut -d= -f2-)"
    printf '  %s expires %s\n' "${key}" "$(format_time "$(token_claim "${value}" exp)")"
done
