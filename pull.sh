#!/usr/bin/env bash
# pull.sh — sync abokiclaw fork with origin/main, rebuild, and restart all gateways.
#
# Usage:
#   ./pull.sh                # pull + reinstall (if lockfile changed) + build + restart
#   ./pull.sh --no-restart   # pull + build only; leave gateways alone
#   ./pull.sh --skip-build   # pull only, no rebuild or restart
#   ./pull.sh --upstream     # also merge upstream/main (openclaw) before rebuild
#   ./pull.sh --restart-only # skip pull/install/build, just restart gateways
#
# Manages isolated gateways listed in GATEWAYS below.
# Each entry: name|home|port|log
# To add a new gateway, run ./new-agent.sh <name> ... and update GATEWAYS here.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$REPO_DIR"

# Gateway definitions: name|home|port|log
GATEWAYS=(
  # Active fleet (7) — kept enabled to fit the 4-core / 15 GiB VM.
  "npay|/root/.openclaw-npay|18794|/tmp/openclaw-npay-gateway.log"
  "elitehopefx|/root/.openclaw-elitehopefx|18797|/tmp/openclaw-elitehopefx-gateway.log"
  "shekarau|/root/.openclaw-shekarau|18802|/tmp/openclaw-shekarau-gateway.log"
  "zazutv|/root/.openclaw-zazutv|18805|/tmp/openclaw-zazutv-gateway.log"
  "hudarecites|/root/.openclaw-hudarecites|18806|/tmp/openclaw-hudarecites-gateway.log"
  "abokifather|/root/.openclaw-abokifather|18809|/tmp/openclaw-abokifather-gateway.log"
  "abokiai|/root/.openclaw-abokiai|18810|/tmp/openclaw-abokiai-gateway.log"
  # Disabled to free CPU/RAM for the active fleet. Re-enable by removing leading "#".
  # 2026-05-22: sufuri + gps disabled (load 16 on 4 cores).
  # "sufuri|/root/.openclaw-sufuri|18789|/tmp/openclaw-sufuri-gateway.log"
  # "gps|/root/.openclaw-gps|18790|/tmp/openclaw-gps-gateway.log"
  # 2026-05-25: 12 more disabled after agent-creator added 8 new bots; full 19 hit load 24 + OOM.
  # "abuja|/root/.openclaw-abuja|18793|/tmp/openclaw-abuja-gateway.log"
  # "maljau|/root/.openclaw-maljau|18791|/tmp/openclaw-maljau-gateway.log"
  # "nooraiagent|/root/.openclaw-nooraiagent|18798|/root/.openclaw-nooraiagent/gateway.log"
  # "emirelinkbot|/root/.openclaw-emirelinkbot|18801|/tmp/openclaw-emirelinkbot-gateway.log"
  # "esystems|/root/.openclaw-esystems|18792|/tmp/openclaw-esystems-gateway.log"
  # "binauamar|/root/.openclaw-binauamar|18813|/tmp/openclaw-binauamar-gateway.log"
  # "maitamabot|/root/.openclaw-maitamabot|18814|/tmp/openclaw-maitamabot-gateway.log" # moved to dedicated meezzybot-gateway.service (auto-restart)
  # "imamunabot|/root/.openclaw-imamunabot|18817|/tmp/openclaw-imamunabot-gateway.log"
  # "maitamasbot|/root/.openclaw-maitamasbot|18820|/tmp/openclaw-maitamasbot-gateway.log"
  # "asl-bot|/root/.openclaw-asl-bot|18790|/tmp/openclaw-asl-bot-gateway.log"
  # "izzyinkbot|/root/.openclaw-izzyinkbot|18821|/tmp/openclaw-izzyinkbot-gateway.log"
  # "anayahaibot|/root/.openclaw-anayahaibot|18824|/tmp/openclaw-anayahaibot-gateway.log"
  # "weddinggptbot|/root/.openclaw-weddinggptbot|18825|/tmp/openclaw-weddinggptbot-gateway.log"
)

DO_RESTART=1
DO_BUILD=1
DO_PULL=1
DO_INSTALL=1
PULL_UPSTREAM=0

for arg in "$@"; do
  case "$arg" in
    --no-restart)   DO_RESTART=0 ;;
    --skip-build)   DO_BUILD=0; DO_RESTART=0 ;;
    --upstream)     PULL_UPSTREAM=1 ;;
    --restart-only) DO_PULL=0; DO_INSTALL=0; DO_BUILD=0; DO_RESTART=1 ;;
    -h|--help)
      grep -E '^# ' "$0" | sed 's/^# \?//'
      exit 0 ;;
    *)
      echo "unknown arg: $arg" >&2
      exit 2 ;;
  esac
done

log()  { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
warn() { printf '\033[1;33m! %s\033[0m\n' "$*"; }

stop_gateways() {
  local stopped=0
  for entry in "${GATEWAYS[@]}"; do
    IFS='|' read -r name home port _ <<< "$entry"
    local pid
    pid=$(ss -ltnp 2>/dev/null | awk -F'pid=' "/:${port} /{split(\$2,a,\",\"); print a[1]; exit}")
    if [[ -n "$pid" ]]; then
      kill -9 "$pid" 2>/dev/null || true
      echo "  killed $name pid=$pid (port $port)"
      stopped=1
    fi
  done
  pkill -9 -f "node.*scripts/run-node.mjs gateway run" 2>/dev/null || true
  if [[ $stopped -eq 1 ]]; then
    # Build a regex like ":(18789|18790|18793|18794) " from GATEWAYS
    local port_re
    port_re=$(printf '%s|' "${GATEWAYS[@]}" | awk -F'|' '{for(i=3;i<=NF;i+=4) printf "%s|",$i}' | sed 's/|$//')
    for _ in {1..15}; do
      ss -ltnp 2>/dev/null | grep -qE ":(${port_re}) " || break
      sleep 1
    done
  fi
}

start_gateways() {
  for entry in "${GATEWAYS[@]}"; do
    IFS='|' read -r name home port logfile <<< "$entry"
    log "starting $name (port $port, OPENCLAW_HOME=$home)"
    OPENCLAW_HOME="$home" GEMINI_CLI_TRUST_WORKSPACE=true OPENCLAW_ALLOW_ROOT=1 \
      nohup pnpm openclaw gateway run --bind lan --port "$port" --force \
      > "$logfile" 2>&1 &
    disown
  done
}

wait_ready() {
  log "waiting for all gateways to bind"
  for _ in {1..120}; do
    local all=1
    for entry in "${GATEWAYS[@]}"; do
      IFS='|' read -r _ _ port _ <<< "$entry"
      ss -ltnp 2>/dev/null | grep -q ":${port} " || { all=0; break; }
    done
    [[ $all -eq 1 ]] && break
    sleep 2
  done

  log "waiting for ready (max 5 min)"
  for _ in {1..150}; do
    local all=1
    for entry in "${GATEWAYS[@]}"; do
      IFS='|' read -r _ _ _ logfile <<< "$entry"
      grep -q 'ready' "$logfile" 2>/dev/null || { all=0; break; }
    done
    [[ $all -eq 1 ]] && break
    sleep 2
  done

  echo
  for entry in "${GATEWAYS[@]}"; do
    IFS='|' read -r name _ _ logfile <<< "$entry"
    echo "== $name =="
    grep -E 'ready|telegram.*starting provider' "$logfile" 2>/dev/null | tail -3
  done
}

# ---------- main ----------

if [[ $DO_PULL -eq 1 ]]; then
  LOCK_BEFORE=$(sha256sum pnpm-lock.yaml 2>/dev/null | awk '{print $1}')
  PKG_BEFORE=$(sha256sum package.json   2>/dev/null | awk '{print $1}')

  log "stopping running gateways"
  stop_gateways

  # Drop regenerated build artifacts before pull so they don't fight stash/pop.
  # extensions/canvas/src/host/a2ui/.bundle.hash is written by pnpm build; it
  # routinely conflicts with upstream changes and is always safe to re-checkout.
  git checkout HEAD -- extensions/canvas/src/host/a2ui/.bundle.hash 2>/dev/null || true

  STASHED=0
  if ! git diff --quiet HEAD -- 2>/dev/null; then
    warn "uncommitted changes detected — stashing"
    git stash push -u -m "pull.sh autostash $(date -Iseconds)"
    STASHED=1
  fi

  log "git pull --rebase origin main"
  git fetch origin
  git pull --rebase origin main

  if [[ $PULL_UPSTREAM -eq 1 ]]; then
    if git remote get-url upstream >/dev/null 2>&1; then
      log "git fetch upstream && merge upstream/main"
      git fetch upstream
      git merge --no-edit upstream/main || {
        warn "upstream merge had conflicts — resolve, then re-run with --skip-build"
        exit 1
      }
    else
      warn "no 'upstream' remote configured — skipping --upstream"
    fi
  fi

  if [[ $STASHED -eq 1 ]]; then
    log "restoring autostash"
    git stash pop || warn "stash pop reported conflicts — resolve manually"
  fi

  LOCK_AFTER=$(sha256sum pnpm-lock.yaml 2>/dev/null | awk '{print $1}')
  PKG_AFTER=$(sha256sum package.json   2>/dev/null | awk '{print $1}')
  if [[ $DO_INSTALL -eq 1 && ( "$LOCK_BEFORE" != "$LOCK_AFTER" || "$PKG_BEFORE" != "$PKG_AFTER" ) ]]; then
    log "deps changed — pnpm install (CI=true skips the no-TTY confirm prompt)"
    CI=true pnpm install
  else
    log "deps unchanged — skipping pnpm install"
  fi
fi

if [[ $DO_BUILD -eq 1 ]]; then
  log "pnpm ui:build"
  pnpm ui:build
  log "pnpm build"
  pnpm build
fi

if [[ $DO_RESTART -eq 1 ]]; then
  if [[ $DO_PULL -eq 0 ]]; then
    log "stopping running gateways (--restart-only)"
    stop_gateways
  fi
  start_gateways
  wait_ready
fi

log "done — abokiclaw $(node -p "require('./package.json').version") @ $(git log -1 --pretty=%h)"
