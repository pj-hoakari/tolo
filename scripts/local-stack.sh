#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "$0")/.."

LOCAL_STATE_DIR="${LOCAL_STATE_DIR:-.local}"
LOCAL_ENV_FILE="${LOCAL_STATE_DIR}/env"
LOCAL_TUNNEL_PID_FILE="${LOCAL_STATE_DIR}/cloudflared.pid"
LOCAL_TUNNEL_LOG="${LOCAL_STATE_DIR}/cloudflared.log"
LOCAL_TUNNEL_CONFIG="${LOCAL_STATE_DIR}/cloudflared.yml"

DEFAULT_COMPOSE_FILE="compose.yml:compose.tm.yml:compose.ga.yml:compose.obs.yml:compose.op.yml:compose.flow.yml:compose.edge.yml:compose.guest.yml:compose.rt.yml:compose.web.yml:compose.idp.yml:compose.idp-web.yml:compose.local.yml"

export LOCAL_COMPOSE_FILE="${LOCAL_COMPOSE_FILE:-${DEFAULT_COMPOSE_FILE}}"
export COMPOSE_FILE="${LOCAL_COMPOSE_FILE}"
export COMPOSE_PROJECT_NAME="${LOCAL_PROJECT_NAME:-tolo-local}"

if [ -n "${TOLO_WEB_IMAGE+x}" ] && [ -z "${LOCAL_WEB_IMAGE+x}" ]; then
    LOCAL_WEB_IMAGE="${TOLO_WEB_IMAGE}"
fi
if [ -n "${TOLO_IDP_IMAGE+x}" ] && [ -z "${LOCAL_IDP_IMAGE+x}" ]; then
    LOCAL_IDP_IMAGE="${TOLO_IDP_IMAGE}"
fi

EXPLICIT_LOCAL_ENV=()
for var in \
    LOCAL_TENANT_SUBDOMAIN \
    LOCAL_ORIGIN_PORT LOCAL_GATEWAY_PORT LOCAL_EDGE_BRIDGE_PORT \
    LOCAL_FIRESTORE_PORT LOCAL_FIREBASE_AUTH_PORT LOCAL_FIREBASE_UI_PORT \
    LOCAL_WEB_DIR LOCAL_WEB_IMAGE LOCAL_IDP_IMAGE LOCAL_FIREBASE_API_KEY \
    TOLO_WEB_AUTH_SECRET TOLO_IDP_CONSOLE_UI_CLIENT_SECRET \
    TOLO_IDP_SEED_CLIENT_SECRET TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET; do
    if [ -n "${!var+x}" ]; then
        EXPLICIT_LOCAL_ENV+=("${var}=${!var}")
    fi
done

LOCAL_ORIGIN_PORT="${LOCAL_ORIGIN_PORT:-18088}"
LOCAL_GATEWAY_PORT="${LOCAL_GATEWAY_PORT:-18190}"
LOCAL_EDGE_BRIDGE_PORT="${LOCAL_EDGE_BRIDGE_PORT:-18787}"
LOCAL_FIRESTORE_PORT="${LOCAL_FIRESTORE_PORT:-18181}"
LOCAL_FIREBASE_AUTH_PORT="${LOCAL_FIREBASE_AUTH_PORT:-19199}"
LOCAL_FIREBASE_UI_PORT="${LOCAL_FIREBASE_UI_PORT:-14000}"
LOCAL_WEB_IMAGE="${LOCAL_WEB_IMAGE:-tolo-web:local}"
LOCAL_IDP_IMAGE="${LOCAL_IDP_IMAGE:-}"
LOCAL_WEB_DIR="${LOCAL_WEB_DIR:-../tolo-web}"

TENANT_ID="${TOLO_TENANT_ID:-0123456789abcdef}"
EVENT_ID="${TOLO_EVENT_ID:-fedcba9876543210}"
OWNER_SUB="71c68dc1-2c72-45ac-a191-1c47c1551011"

log() {
    printf '%s\n' "$*"
}

die() {
    printf 'local-stack: %s\n' "$*" >&2
    exit 1
}

generate_secret() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -hex 32
    else
        od -An -tx1 -N32 /dev/urandom | tr -d ' \n'
    fi
}

ensure_local_secrets() {
    [ -n "${TOLO_WEB_AUTH_SECRET:-}" ] || TOLO_WEB_AUTH_SECRET="$(generate_secret)"
    [ -n "${TOLO_IDP_CONSOLE_UI_CLIENT_SECRET:-}" ] || TOLO_IDP_CONSOLE_UI_CLIENT_SECRET="$(generate_secret)"
    [ -n "${TOLO_IDP_SEED_CLIENT_SECRET:-}" ] || TOLO_IDP_SEED_CLIENT_SECRET="$(generate_secret)"
    [ -n "${TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET:-}" ] || TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET="$(generate_secret)"
}

load_state_env() {
    if [ -f "${LOCAL_ENV_FILE}" ]; then
        # shellcheck disable=SC1090
        . "${LOCAL_ENV_FILE}"
    fi
    if [ "${#EXPLICIT_LOCAL_ENV[@]}" -gt 0 ]; then
        local assignment
        for assignment in "${EXPLICIT_LOCAL_ENV[@]}"; do
            export "${assignment}"
        done
    fi
}

write_state_var() {
    printf '%s=%q\n' "$1" "$2" >>"${LOCAL_ENV_FILE}"
}

save_state_env() {
    mkdir -p "${LOCAL_STATE_DIR}"
    : >"${LOCAL_ENV_FILE}"
    write_state_var LOCAL_PUBLIC_HOST "${LOCAL_PUBLIC_HOST}"
    write_state_var LOCAL_TENANT_SUBDOMAIN "${LOCAL_TENANT_SUBDOMAIN}"
    write_state_var LOCAL_ORIGIN_PORT "${LOCAL_ORIGIN_PORT}"
    write_state_var LOCAL_GATEWAY_PORT "${LOCAL_GATEWAY_PORT}"
    write_state_var LOCAL_EDGE_BRIDGE_PORT "${LOCAL_EDGE_BRIDGE_PORT}"
    write_state_var LOCAL_FIRESTORE_PORT "${LOCAL_FIRESTORE_PORT}"
    write_state_var LOCAL_FIREBASE_AUTH_PORT "${LOCAL_FIREBASE_AUTH_PORT}"
    write_state_var LOCAL_FIREBASE_UI_PORT "${LOCAL_FIREBASE_UI_PORT}"
    write_state_var LOCAL_WEB_DIR "${LOCAL_WEB_DIR}"
    write_state_var LOCAL_WEB_IMAGE "${LOCAL_WEB_IMAGE}"
    if [ -n "${LOCAL_IDP_IMAGE}" ]; then
        write_state_var LOCAL_IDP_IMAGE "${LOCAL_IDP_IMAGE}"
    fi
    if [ -n "${LOCAL_FIREBASE_API_KEY:-}" ]; then
        write_state_var LOCAL_FIREBASE_API_KEY "${LOCAL_FIREBASE_API_KEY}"
    fi
    write_state_var TOLO_WEB_AUTH_SECRET "${TOLO_WEB_AUTH_SECRET}"
    write_state_var TOLO_IDP_CONSOLE_UI_CLIENT_SECRET "${TOLO_IDP_CONSOLE_UI_CLIENT_SECRET}"
    write_state_var TOLO_IDP_SEED_CLIENT_SECRET "${TOLO_IDP_SEED_CLIENT_SECRET}"
    write_state_var TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET "${TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET}"
    chmod 600 "${LOCAL_ENV_FILE}"
}

export_compose_env() {
    export LOCAL_PUBLIC_HOST="${LOCAL_PUBLIC_HOST:-localhost}"
    export LOCAL_TENANT_SUBDOMAIN="${LOCAL_TENANT_SUBDOMAIN:-test}"
    export LOCAL_ORIGIN_PORT LOCAL_GATEWAY_PORT LOCAL_EDGE_BRIDGE_PORT
    export LOCAL_FIRESTORE_PORT LOCAL_FIREBASE_AUTH_PORT LOCAL_FIREBASE_UI_PORT
    export LOCAL_WEB_DIR LOCAL_WEB_IMAGE LOCAL_IDP_IMAGE
    export TOLO_WEB_IMAGE="${LOCAL_WEB_IMAGE}"
    if [ -n "${LOCAL_FIREBASE_API_KEY:-}" ]; then
        export LOCAL_FIREBASE_API_KEY
    fi
    export TOLO_TENANT_ID="${TENANT_ID}"
    export TOLO_TENANT_SUBDOMAIN="${LOCAL_TENANT_SUBDOMAIN}"
    export TOLO_EVENT_ID="${EVENT_ID}"
    export TOLO_OWNER_SUB="${OWNER_SUB}"
    export TOLO_WEB_AUTH_SECRET TOLO_IDP_CONSOLE_UI_CLIENT_SECRET
    export TOLO_IDP_SEED_CLIENT_SECRET TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET
}

compose() {
    docker compose "$@"
}

is_tunnel_running() {
    [ -f "${LOCAL_TUNNEL_PID_FILE}" ] || return 1
    local pid
    pid="$(cat "${LOCAL_TUNNEL_PID_FILE}")"
    [ -n "${pid}" ] || return 1
    kill -0 "${pid}" 2>/dev/null || return 1
    ps -p "${pid}" -o comm= 2>/dev/null | grep -q cloudflared
}

stop_tunnel() {
    if is_tunnel_running; then
        local pid
        pid="$(cat "${LOCAL_TUNNEL_PID_FILE}")"
        kill "${pid}" 2>/dev/null || true
        for _ in $(seq 1 20); do
            kill -0 "${pid}" 2>/dev/null || break
            sleep 0.2
        done
        printf 'cloudflared stopped (pid %s)\n' "${pid}"
    fi
    rm -f "${LOCAL_TUNNEL_PID_FILE}"
}

valid_tenant_subdomain() {
    local value="$1"
    [[ "${value}" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || return 1
    [[ "${value}" =~ ^[0-9a-f]{16}$ ]] && return 1
    [[ "${value}" =~ ^..-- ]] && return 1
    [[ "${value}" =~ ^(www|api|admin|auth)$ ]] && return 1
    [[ "${value}" =~ ^s[0-9]+$ ]] && return 1
    return 0
}

derive_tenant_subdomain() {
    local host="$1"
    local subdomain="${LOCAL_TENANT_SUBDOMAIN:-}"
    if [ -z "${subdomain}" ]; then
        subdomain="${host%%.*}"
    fi
    subdomain="$(printf '%s' "${subdomain}" | tr '[:upper:]' '[:lower:]')"
    valid_tenant_subdomain "${subdomain}" ||
        die "tenant subdomain '${subdomain}' is invalid; set LOCAL_TENANT_SUBDOMAIN to a valid subdomain"
    printf '%s' "${subdomain}"
}

start_tunnel_quick() {
    rm -f "${LOCAL_TUNNEL_PID_FILE}"
    : >"${LOCAL_TUNNEL_LOG}"
    env -u TUNNEL_TOKEN cloudflared tunnel --no-autoupdate --protocol http2 \
        --url "http://localhost:${LOCAL_ORIGIN_PORT}" >>"${LOCAL_TUNNEL_LOG}" 2>&1 &
    local pid=$!
    printf '%s\n' "${pid}" >"${LOCAL_TUNNEL_PID_FILE}"
    local url=""
    for _ in $(seq 1 60); do
        if ! kill -0 "${pid}" 2>/dev/null; then
            break
        fi
        url="$(grep -Eo 'https://[a-z0-9-]+\.trycloudflare\.com' "${LOCAL_TUNNEL_LOG}" | head -1 || true)"
        if [ -n "${url}" ] && grep -q 'Registered tunnel connection' "${LOCAL_TUNNEL_LOG}"; then
            printf '%s' "${url#https://}"
            return 0
        fi
        if grep -Eqi 'provisioning failed|429|error' "${LOCAL_TUNNEL_LOG}"; then
            break
        fi
        sleep 1
    done
    kill "${pid}" 2>/dev/null || true
    rm -f "${LOCAL_TUNNEL_PID_FILE}"
    tail -20 "${LOCAL_TUNNEL_LOG}" >&2 || true
    die "Quick Tunnel を開始できませんでした。Cloudflare のレート制限(429)などの場合は LOCAL_TUNNEL_HOSTNAME と LOCAL_TUNNEL_NAME（または LOCAL_TUNNEL_ID / LOCAL_TUNNEL_TOKEN）で名前付きトンネルを指定してください"
}

start_tunnel_named() {
    local host="$1"
    [ -n "${host}" ] || die "LOCAL_TUNNEL_HOSTNAME is required for a named tunnel"
    rm -f "${LOCAL_TUNNEL_PID_FILE}"
    : >"${LOCAL_TUNNEL_LOG}"

    if [ -n "${LOCAL_TUNNEL_TOKEN:-}" ]; then
        env TUNNEL_TOKEN="${LOCAL_TUNNEL_TOKEN}" cloudflared tunnel --no-autoupdate --protocol http2 run >>"${LOCAL_TUNNEL_LOG}" 2>&1 &
    else
        local tunnel_id="${LOCAL_TUNNEL_ID:-}"
        if [ -z "${tunnel_id}" ]; then
            local tunnel_name="${LOCAL_TUNNEL_NAME:-}"
            [ -n "${tunnel_name}" ] ||
                die "set LOCAL_TUNNEL_TOKEN, LOCAL_TUNNEL_ID, or LOCAL_TUNNEL_NAME for a named tunnel"
            command -v jq >/dev/null 2>&1 || die "jq is required to resolve LOCAL_TUNNEL_NAME"
            tunnel_id="$(cloudflared tunnel list --output json |
                jq -r --arg name "${tunnel_name}" '.[] | select(.name == $name) | .id' | head -1)"
            [ -n "${tunnel_id}" ] ||
                die "named tunnel '${tunnel_name}' was not found; create it with: cloudflared tunnel create ${tunnel_name}"
        fi
        local credentials="${HOME}/.cloudflared/${tunnel_id}.json"
        [ -f "${credentials}" ] ||
            die "credentials file not found: ${credentials}"
        cat >"${LOCAL_TUNNEL_CONFIG}" <<EOF
tunnel: ${tunnel_id}
credentials-file: ${credentials}
protocol: http2
ingress:
  - hostname: ${host}
    service: http://localhost:${LOCAL_ORIGIN_PORT}
    originRequest:
      httpHostHeader: ${host}
  - service: http_status:404
EOF
        env -u TUNNEL_TOKEN cloudflared tunnel --no-autoupdate --protocol http2 --config "${LOCAL_TUNNEL_CONFIG}" run "${tunnel_id}" >>"${LOCAL_TUNNEL_LOG}" 2>&1 &
    fi

    local pid=$!
    printf '%s\n' "${pid}" >"${LOCAL_TUNNEL_PID_FILE}"
    for _ in $(seq 1 60); do
        if ! kill -0 "${pid}" 2>/dev/null; then
            break
        fi
        if grep -q 'Registered tunnel connection' "${LOCAL_TUNNEL_LOG}"; then
            printf '%s' "${host}"
            return 0
        fi
        sleep 1
    done
    kill "${pid}" 2>/dev/null || true
    rm -f "${LOCAL_TUNNEL_PID_FILE}"
    tail -20 "${LOCAL_TUNNEL_LOG}" >&2 || true
    die "cloudflared が ${host} で接続できませんでした"
}

wait_http() {
    local url="$1" name="$2" accepted="$3"
    local code=""
    for _ in $(seq 1 120); do
        code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${url}" 2>/dev/null || true)"
        case " ${accepted} " in
            *" ${code} "*) return 0 ;;
        esac
        sleep 1
    done
    die "${name} (${url}) did not become ready (last HTTP ${code})"
}

resolve_web_dir() {
    if [ "${LOCAL_SKIP_BUILD:-0}" = "1" ]; then
        if [ -d "${LOCAL_WEB_DIR}" ]; then
            LOCAL_WEB_DIR="$(cd "${LOCAL_WEB_DIR}" && pwd)"
        fi
        return 0
    fi
    [ -d "${LOCAL_WEB_DIR}" ] ||
        die "tolo-web checkout not found: ${LOCAL_WEB_DIR}; set LOCAL_WEB_DIR"
    [ -f "${LOCAL_WEB_DIR}/Dockerfile" ] ||
        die "tolo-web checkout has no Dockerfile: ${LOCAL_WEB_DIR}"
    LOCAL_WEB_DIR="$(cd "${LOCAL_WEB_DIR}" && pwd)"
}

preflight() {
    command -v docker >/dev/null 2>&1 || die "docker is not installed"
    command -v curl >/dev/null 2>&1 || die "curl is not installed"
    command -v cloudflared >/dev/null 2>&1 ||
        die "cloudflared is not installed; run mise install"
    if [ "${LOCAL_SKIP_BUILD:-0}" != "1" ] && [ -z "${NPM_TOKEN:-}" ]; then
        die "NPM_TOKEN is required to build tolo-web; add it to .env or set LOCAL_SKIP_BUILD=1 with a prebuilt LOCAL_WEB_IMAGE"
    fi
}

print_summary() {
    local scheme_host="$1"
    local firebase_api_key="${LOCAL_FIREBASE_API_KEY:-demo-tolo-web}"
    cat <<EOF
ready: ${scheme_host}/management
  web: ${scheme_host}/management
  idp: ${scheme_host}
  gateway: ${scheme_host} (path /tolo.*)
  login: user-123 / password
  tenant subdomain: ${LOCAL_TENANT_SUBDOMAIN}

  ESP / device settings:
    idp_url=${scheme_host}
    signaling_url=${scheme_host}
    firestore_emulator_host=${scheme_host}
    firebase_auth_emulator_host=${scheme_host}
    firebase_project_id=demo-tolo
    firebase_api_key=${firebase_api_key}

  service endpoints on loopback:
    gateway: http://127.0.0.1:${LOCAL_GATEWAY_PORT}
    edge-bridge: http://127.0.0.1:${LOCAL_EDGE_BRIDGE_PORT}
    firestore: http://127.0.0.1:${LOCAL_FIRESTORE_PORT}
    firebase auth: http://127.0.0.1:${LOCAL_FIREBASE_AUTH_PORT}
    firebase ui: http://127.0.0.1:${LOCAL_FIREBASE_UI_PORT}

  cloudflared log: ${LOCAL_TUNNEL_LOG}
EOF
}

on_startup_exit() {
    local status=$?
    trap - EXIT
    if [ "${status}" -eq 0 ] || [ "${LOCAL_STARTUP_OK:-0}" = "1" ]; then
        exit "${status}"
    fi
    printf 'local-stack: startup failed\n' >&2
    if [ "${LOCAL_STARTED_TUNNEL:-0}" = "1" ]; then
        stop_tunnel
    fi
    compose ps >&2 || true
    exit "${status}"
}

cmd_up() {
    preflight
    mkdir -p "${LOCAL_STATE_DIR}"
    load_state_env
    resolve_web_dir

    LOCAL_STARTED_TUNNEL=0
    LOCAL_STARTUP_OK=0
    trap on_startup_exit EXIT

    local host=""
    if is_tunnel_running && [ -f "${LOCAL_ENV_FILE}" ]; then
        host="${LOCAL_PUBLIC_HOST:-}"
        if [ -n "${host}" ] && [ -n "${LOCAL_TUNNEL_HOSTNAME:-}" ]; then
            local requested
            requested="$(printf '%s' "${LOCAL_TUNNEL_HOSTNAME}" | tr '[:upper:]' '[:lower:]')"
            if [ "${requested}" != "${host}" ]; then
                stop_tunnel
                host=""
            fi
        fi
        if [ -n "${host}" ]; then
            log "reusing tunnel: https://${host}"
        fi
    fi

    if [ -z "${host}" ]; then
        stop_tunnel
        if [ -n "${LOCAL_TUNNEL_HOSTNAME:-}" ]; then
            host="${LOCAL_TUNNEL_HOSTNAME}"
            host="$(printf '%s' "${host}" | tr '[:upper:]' '[:lower:]')"
            [[ "${host}" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] ||
                die "LOCAL_TUNNEL_HOSTNAME is invalid: ${host}"
            LOCAL_TENANT_SUBDOMAIN="$(derive_tenant_subdomain "${host}")"
            start_tunnel_named "${host}" >/dev/null
            LOCAL_STARTED_TUNNEL=1
        else
            if [ -n "${LOCAL_TENANT_SUBDOMAIN:-}" ]; then
                derive_tenant_subdomain "localhost" >/dev/null
            fi
            host="$(start_tunnel_quick)"
            LOCAL_STARTED_TUNNEL=1
            LOCAL_TENANT_SUBDOMAIN="$(derive_tenant_subdomain "${host}")"
        fi
        LOCAL_PUBLIC_HOST="${host}"
        save_state_env
    fi

    LOCAL_PUBLIC_HOST="${host}"
    LOCAL_TENANT_SUBDOMAIN="${LOCAL_TENANT_SUBDOMAIN:-$(derive_tenant_subdomain "${host}")}"
    ensure_local_secrets
    save_state_env
    export_compose_env

    if [ "${LOCAL_SKIP_BUILD:-0}" != "1" ]; then
        log "building tolo-web and firebase-emulator from ${LOCAL_WEB_DIR}"
        compose build web firebase-emulator
    fi

    log "starting local stack with https://${LOCAL_PUBLIC_HOST}"
    compose up -d --wait

    wait_http "https://${LOCAL_PUBLIC_HOST}/.well-known/openid-configuration" "IdP discovery" "200"
    wait_http "https://${LOCAL_PUBLIC_HOST}/login" "web /login" "200 302 307"
    wait_http "http://127.0.0.1:${LOCAL_GATEWAY_PORT}/readyz" "gateway /readyz" "200"

    LOCAL_STARTUP_OK=1
    trap - EXIT
    print_summary "https://${LOCAL_PUBLIC_HOST}"
}

cmd_down() {
    load_state_env
    export_compose_env
    stop_tunnel
    compose down --remove-orphans "$@"
    rm -f "${LOCAL_ENV_FILE}" "${LOCAL_TUNNEL_CONFIG}"
}

cmd_status() {
    load_state_env
    if [ -z "${LOCAL_PUBLIC_HOST:-}" ]; then
        printf 'local stack is not configured\n' >&2
        exit 1
    fi
    export_compose_env
    if is_tunnel_running; then
        printf 'tunnel: running (pid %s, https://%s)\n' "$(cat "${LOCAL_TUNNEL_PID_FILE}")" "${LOCAL_PUBLIC_HOST}"
    else
        printf 'tunnel: stopped\n' >&2
    fi
    compose ps
    local ok=0
    for check in \
        "https://${LOCAL_PUBLIC_HOST}/login|web /login|200 302 307" \
        "https://${LOCAL_PUBLIC_HOST}/.well-known/openid-configuration|IdP discovery|200" \
        "http://127.0.0.1:${LOCAL_GATEWAY_PORT}/readyz|gateway /readyz|200"; do
        IFS='|' read -r url name accepted <<<"${check}"
        code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${url}" 2>/dev/null || true)"
        case " ${accepted} " in
            *" ${code} "*) printf '%s: ok (%s)\n' "${name}" "${code}" ;;
            *)
                printf '%s: NG (%s)\n' "${name}" "${code}" >&2
                ok=1
                ;;
        esac
    done
    if ! is_tunnel_running; then ok=1; fi
    return "${ok}"
}

cmd_logs() {
    load_state_env
    export_compose_env
    if [ "$#" -gt 0 ]; then
        compose logs -f --tail=100 "$@"
    else
        printf 'cloudflared log: %s\n' "${LOCAL_TUNNEL_LOG}"
        compose logs -f --tail=100 web idp server tunnel-proxy
    fi
}

cmd_reset() {
    load_state_env
    export_compose_env
    stop_tunnel
    compose down -v --remove-orphans
    rm -rf "${LOCAL_STATE_DIR}"
}

case "${1:-}" in
    up) shift; cmd_up "$@" ;;
    down) shift; cmd_down "$@" ;;
    status) shift; cmd_status "$@" ;;
    logs) shift; cmd_logs "$@" ;;
    reset) shift; cmd_reset "$@" ;;
    *)
        printf 'usage: %s {up|down|status|logs|reset}\n' "$0" >&2
        exit 2
        ;;
esac
