#!/usr/bin/env bash
# Start dufs with the customized shadcn assets (dark theme, Markdown editing, mtime sort).
#
# Usage:
#   ./start-dufs.sh [start|stop|restart|status|build]
#
# Environment overrides:
#   DUFS_PORT=8081          HTTP port
#   DUFS_BIND=0.0.0.0       Bind address
#   DUFS_SERVE_DIR=/        Directory to serve
#   DUFS_ASSETS_DIR=dist    Assets directory (built customized UI)
#   DUFS_RUNTIME_DIR=/tmp/opencode   Where pid/log files live

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="${DUFS_ASSETS_DIR:-$SCRIPT_DIR/dist}"
SERVE_DIR="${DUFS_SERVE_DIR:-/}"
PORT="${DUFS_PORT:-8081}"
BIND="${DUFS_BIND:-0.0.0.0}"
RUNTIME_DIR="${DUFS_RUNTIME_DIR:-/tmp/opencode}"
PID_FILE="$RUNTIME_DIR/dufs-$PORT.pid"
LOG_FILE="$RUNTIME_DIR/dufs-$PORT.log"
ACTION="${1:-start}"

mkdir -p "$RUNTIME_DIR"

info()  { printf '\033[36m[dufs]\033[0m %s\n' "$*"; }
ok()    { printf '\033[32m[dufs]\033[0m %s\n' "$*"; }
warn()  { printf '\033[33m[dufs]\033[0m %s\n' "$*" >&2; }
die()   { printf '\033[31m[dufs]\033[0m %s\n' "$*" >&2; exit 1; }

port_in_use() {
  ss -ltnH 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${PORT}$"
}

read_pid() {
  [[ -f "$PID_FILE" ]] || return 1
  local pid
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  printf '%s' "$pid"
}

find_pid() {
  local pid
  pid="$(read_pid)" && { printf '%s' "$pid"; return 0; }
  # Fallback: only real dufs processes whose cmdline serves our assets.
  while IFS= read -r pid; do
    [[ -r "/proc/$pid/cmdline" ]] || continue
    if tr '\0' ' ' <"/proc/$pid/cmdline" | grep -Fq -- "--assets $ASSETS_DIR"; then
      printf '%s' "$pid"
      return 0
    fi
  done < <(pgrep -x dufs 2>/dev/null || true)
  return 1
}

ensure_assets() {
  if [[ ! -f "$ASSETS_DIR/index.html" ]]; then
    warn "assets not built: $ASSETS_DIR/index.html"
    if [[ -f "$SCRIPT_DIR/package.json" ]] && command -v npm >/dev/null 2>&1; then
      info "running npm run build ..."
      ( cd "$SCRIPT_DIR" && npm run build )
      [[ -f "$ASSETS_DIR/index.html" ]] || die "build finished but $ASSETS_DIR/index.html is missing"
    else
      die "build the UI first (npm run build) or set DUFS_ASSETS_DIR"
    fi
  fi
}

do_build() {
  [[ -f "$SCRIPT_DIR/package.json" ]] || die "no package.json in $SCRIPT_DIR"
  command -v npm >/dev/null 2>&1 || die "npm not found"
  info "building customized assets in $SCRIPT_DIR ..."
  ( cd "$SCRIPT_DIR" && npm run build )
  ok "build complete: $ASSETS_DIR"
}

do_start() {
  command -v dufs >/dev/null 2>&1 || die "dufs not found in PATH"
  [[ -d "$ASSETS_DIR" ]] || die "assets directory not found: $ASSETS_DIR"
  ensure_assets

  local pid
  if pid="$(find_pid)"; then
    ok "dufs already running (pid $pid) on port $PORT"
    info "http://127.0.0.1:$PORT/"
    return 0
  fi
  if port_in_use; then
    die "port $PORT is already in use by another process; set DUFS_PORT or stop it first"
  fi

  rm -f "$PID_FILE"
  info "serving $SERVE_DIR on $BIND:$PORT"
  info "assets: $ASSETS_DIR"

  # New session so the server survives the launching shell/terminal.
  setsid bash -c 'echo $$ >"$0"; exec "$@"' \
    "$PID_FILE" dufs "$SERVE_DIR" \
    -p "$PORT" --bind "$BIND" --allow-all --assets "$ASSETS_DIR" \
    >"$LOG_FILE" 2>&1 </dev/null &

  local i
  for i in $(seq 1 40); do
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
      pid="$(read_pid || true)"
      ok "dufs started${pid:+ (pid $pid)}"
      info "local:   http://127.0.0.1:$PORT/"
      local ip
      ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
      [[ -n "$ip" ]] && info "network: http://$ip:$PORT/"
      info "log:     $LOG_FILE"
      return 0
    fi
    sleep 0.25
  done

  warn "dufs did not respond; last log lines:"
  tail -n 20 "$LOG_FILE" >&2 || true
  rm -f "$PID_FILE"
  exit 1
}

do_stop() {
  local pid
  if ! pid="$(find_pid)"; then
    rm -f "$PID_FILE"
    warn "dufs is not running on port $PORT"
    return 0
  fi
  info "stopping dufs (pid $pid) ..."
  kill "$pid" 2>/dev/null || true
  local i
  for i in $(seq 1 20); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.25
  done
  if kill -0 "$pid" 2>/dev/null; then
    warn "still alive, sending SIGKILL"
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$PID_FILE"
  ok "stopped"
}

do_status() {
  local pid
  if pid="$(find_pid)"; then
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
      ok "running (pid $pid) on port $PORT"
    else
      warn "process $pid exists but HTTP is not responding"
      return 1
    fi
  else
    warn "not running on port $PORT"
    return 3
  fi
}

case "$ACTION" in
  start)   do_start ;;
  stop)    do_stop ;;
  restart) do_stop; do_start ;;
  status)  do_status ;;
  build)   do_build ;;
  *)
    echo "Usage: $0 [start|stop|restart|status|build]" >&2
    exit 2
    ;;
esac
