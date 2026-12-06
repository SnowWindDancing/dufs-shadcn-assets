#!/usr/bin/env bash
# Manage the dufs file server through its systemd user service.
#
# Usage:
#   ./start-dufs-service.sh [start|stop|restart|status|logs|enable|disable|build]
#
# The service (its ExecStart holds the real port, bind address, served
# directory and assets path):
#   ~/.config/systemd/user/dufs-assets.service
#
# Environment overrides here only affect the build and the printed URL:
#   DUFS_PORT=8081   DUFS_BIND=0.0.0.0   DUFS_ASSETS_DIR=dist
#
# Change how dufs actually runs with:
#   systemctl --user edit dufs-assets.service

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="${DUFS_ASSETS_DIR:-$SCRIPT_DIR/dist}"
PORT="${DUFS_PORT:-8081}"
BIND="${DUFS_BIND:-0.0.0.0}"
SERVICE="dufs-assets.service"
ACTION="${1:-start}"

# systemctl --user needs the user manager's runtime directory.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

info()  { printf '\033[36m[dufs-service]\033[0m %s\n' "$*"; }
ok()    { printf '\033[32m[dufs-service]\033[0m %s\n' "$*"; }
warn()  { printf '\033[33m[dufs-service]\033[0m %s\n' "$*" >&2; }
die()   { printf '\033[31m[dufs-service]\033[0m %s\n' "$*" >&2; exit 1; }

sctl() { systemctl --user "$@"; }

require_systemd() {
  command -v systemctl >/dev/null 2>&1 \
    || die "systemctl not found; this script now drives a systemd user service"
  sctl show-environment >/dev/null 2>&1 \
    || die "the systemd user manager is not reachable (XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR)"
  sctl cat "$SERVICE" >/dev/null 2>&1 \
    || die "service $SERVICE is not installed (~/.config/systemd/user/$SERVICE)"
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

wait_for_http() {
  local i
  for i in $(seq 1 40); do
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
      return 0
    fi
    sleep 0.25
  done
  return 1
}

show_urls() {
  info "local:   http://127.0.0.1:$PORT/"
  local ip
  ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  [[ -n "$ip" ]] && info "network: http://$ip:$PORT/"
  info "logs:    journalctl --user -u $SERVICE -f"
}

do_start() {
  require_systemd
  ensure_assets
  if ! sctl is-enabled --quiet "$SERVICE" 2>/dev/null; then
    info "enabling $SERVICE (starts with WSL) ..."
    sctl enable "$SERVICE" >/dev/null
  fi
  info "starting $SERVICE ..."
  sctl start "$SERVICE"
  if wait_for_http; then
    ok "dufs started via systemd (pid $(sctl show -p MainPID --value "$SERVICE"))"
    show_urls
    return 0
  fi
  warn "service is started but HTTP is not responding on port $PORT"
  warn "check: journalctl --user -u $SERVICE -n 50"
  exit 1
}

do_stop() {
  require_systemd
  if ! sctl is-active --quiet "$SERVICE"; then
    warn "dufs is not running"
    return 0
  fi
  info "stopping $SERVICE ..."
  sctl stop "$SERVICE"
  ok "stopped"
}

do_restart() {
  require_systemd
  ensure_assets
  info "restarting $SERVICE ..."
  sctl restart "$SERVICE"
  if wait_for_http; then
    ok "dufs restarted (pid $(sctl show -p MainPID --value "$SERVICE"))"
    show_urls
    return 0
  fi
  warn "service is active but HTTP is not responding on port $PORT"
  exit 1
}

do_status() {
  require_systemd
  if sctl is-active --quiet "$SERVICE"; then
    sctl --no-pager --lines=0 status "$SERVICE" | sed -n '1,8p'
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
      ok "running (pid $(sctl show -p MainPID --value "$SERVICE")) on port $PORT"
    else
      warn "service is active but HTTP is not responding on port $PORT"
      return 1
    fi
  else
    sctl --no-pager status "$SERVICE" 2>&1 | sed -n '1,6p' || true
    warn "not running on port $PORT"
    return 3
  fi
}

do_logs() {
  require_systemd
  journalctl --user -u "$SERVICE" -f
}

do_enable() {
  require_systemd
  sctl enable "$SERVICE"
  ok "enabled: starts with the systemd user manager (and at WSL boot with linger)"
}

do_disable() {
  require_systemd
  sctl disable "$SERVICE"
  ok "disabled: no longer starts automatically"
}

do_build() {
  [[ -f "$SCRIPT_DIR/package.json" ]] || die "no package.json in $SCRIPT_DIR"
  command -v npm >/dev/null 2>&1 || die "npm not found"
  info "building customized assets in $SCRIPT_DIR ..."
  ( cd "$SCRIPT_DIR" && npm run build )
  ok "build complete: $ASSETS_DIR"
}

case "$ACTION" in
  start)   do_start ;;
  stop)    do_stop ;;
  restart) do_restart ;;
  status)  do_status ;;
  logs)    do_logs ;;
  enable)  do_enable ;;
  disable) do_disable ;;
  build)   do_build ;;
  *)
    echo "Usage: $0 [start|stop|restart|status|logs|enable|disable|build]" >&2
    exit 2
    ;;
esac
