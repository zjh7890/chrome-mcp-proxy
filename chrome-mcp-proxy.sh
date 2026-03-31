#!/bin/bash
# Chrome MCP + Persistent CDP Proxy
# Usage: chrome-mcp-proxy.sh [proxy_port] [chrome_port]
# The proxy maintains a persistent connection to Chrome so the
# remote debugging popup only appears once.

PROXY_PORT=${1:-9401}
CHROME_PORT=${2:-9222}

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROXY_SCRIPT="${SCRIPT_DIR}/cdp-proxy.mjs"
PID_DIR="${SCRIPT_DIR}/.pids"
LOG_DIR="${SCRIPT_DIR}/.logs"

mkdir -p "$PID_DIR" "$LOG_DIR"

# Bypass local proxy settings (critical for local connections)
unset http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY
export no_proxy="127.0.0.1,localhost"
export NO_PROXY="127.0.0.1,localhost"

# Start proxy if not already running (persists across Claude Code sessions)
if ! lsof -i :${PROXY_PORT} >/dev/null 2>&1; then
    nohup node "${PROXY_SCRIPT}" \
        --port ${PROXY_PORT} \
        --chrome-port ${CHROME_PORT} \
        &>"${LOG_DIR}/proxy-${PROXY_PORT}.log" &
    echo $! > "${PID_DIR}/proxy-${PROXY_PORT}.pid"
    disown
    sleep 2
fi

# Launch chrome-devtools-mcp, connected to the proxy
exec npx -y chrome-devtools-mcp@latest --browserUrl "http://127.0.0.1:${PROXY_PORT}"
