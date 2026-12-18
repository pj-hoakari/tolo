#!/usr/bin/env bash
set -euo pipefail
umask 077

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
STATE_DIR="${TOLO_TUNNEL_STATE_DIR:-${ROOT_DIR}/.local}"
PID_FILE="${TUNNEL_PID_FILE:-${STATE_DIR}/host-tunnel.pid}"
LOG_FILE="${TUNNEL_LOG:-${STATE_DIR}/host-tunnel.log}"
HOSTNAME_VALUE="${TUNNEL_HOSTNAME:-}"

is_running() {
    [ -f "${PID_FILE}" ] || return 1
    local pid
    pid="$(cat "${PID_FILE}")"
    kill -0 "${pid}" 2>/dev/null || return 1
    ps -p "${pid}" -o comm= 2>/dev/null | grep -q cloudflared
}

up() {
    if is_running; then
        printf 'cloudflared is already running (pid %s)\n' "$(cat "${PID_FILE}")"
        return 0
    fi
    if [ -z "${TUNNEL_TOKEN:-}" ]; then
        printf 'TUNNEL_TOKEN is not set in .env\n' >&2
        return 1
    fi
    command -v cloudflared >/dev/null 2>&1 || {
        printf 'cloudflared is not installed; run mise install\n' >&2
        return 1
    }
    rm -f "${PID_FILE}"
    mkdir -p "$(dirname "${PID_FILE}")" "$(dirname "${LOG_FILE}")"
    nohup cloudflared tunnel --no-autoupdate --loglevel info run >"${LOG_FILE}" 2>&1 &
    local pid=$!
    printf '%s\n' "${pid}" >"${PID_FILE}"
    for _ in $(seq 1 30); do
        if ! kill -0 "${pid}" 2>/dev/null; then
            break
        fi
        if grep -q 'Registered tunnel connection' "${LOG_FILE}" 2>/dev/null; then
            printf 'cloudflared connected (pid %s)\n' "${pid}"
            return 0
        fi
        sleep 1
    done
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
    rm -f "${PID_FILE}"
    printf 'cloudflared did not connect; see %s\n' "${LOG_FILE}" >&2
    tail -20 "${LOG_FILE}" >&2 || true
    return 1
}

down() {
    if ! [ -f "${PID_FILE}" ]; then
        printf 'cloudflared is not running\n'
        return 0
    fi
    local pid
    pid="$(cat "${PID_FILE}")"
    if kill -0 "${pid}" 2>/dev/null && ps -p "${pid}" -o comm= 2>/dev/null | grep -q cloudflared; then
        kill "${pid}"
        printf 'cloudflared stopped\n'
    else
        printf 'cloudflared is not running\n'
    fi
    rm -f "${PID_FILE}"
}

status() {
    if is_running; then
        printf 'cloudflared: running (pid %s)\n' "$(cat "${PID_FILE}")"
        grep 'Updated to new configuration' "${LOG_FILE}" 2>/dev/null | tail -1 || true
    else
        printf 'cloudflared: stopped\n'
    fi
}

case "${1:-}" in
    up) up ;;
    down) down ;;
    status) status ;;
    logs) exec tail -f "${LOG_FILE}" ;;
    url)
        if [ -z "${HOSTNAME_VALUE}" ]; then
            printf 'TUNNEL_HOSTNAME is not set in .env\n' >&2
            exit 1
        fi
        printf 'https://%s\n' "${HOSTNAME_VALUE}"
        ;;
    *)
        printf 'usage: %s {up|down|status|logs|url}\n' "$0" >&2
        exit 2
        ;;
esac
