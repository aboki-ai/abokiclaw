#!/usr/bin/env bash
# install.sh — abokiclaw one-liner installer
# Public URL (after you upload this to your web server):
#   curl -sSL https://raw.githubusercontent.com/aboki-ai/abokiclaw/main/install.sh | sudo bash
#
# What it does:
#   1. Detect platform (macOS/Linux, arm64/x64) — exit cleanly if unsupported.
#   2. Check/install prerequisites: git, node >=22.14, pnpm >=10.32.
#   3. Clone aboki-ai/abokiclaw into $PREFIX (default: $HOME/abokiclaw).
#   4. Add 'upstream' remote pointing at openclaw/openclaw for future syncs.
#   5. pnpm install && pnpm ui:build && pnpm build.
#   6. Optionally install + start a per-user daemon
#      (macOS: LaunchAgent at ~/Library/LaunchAgents/ai.abokiclaw.gateway.plist;
#       Linux: systemd --user unit at ~/.config/systemd/user/abokiclaw-gateway.service).
#
# Flags (export before piping, e.g. ABOKICLAW_PREFIX=/opt/abokiclaw curl … | bash):
#   ABOKICLAW_PREFIX     install dir (default: $HOME/abokiclaw)
#   ABOKICLAW_NO_DAEMON  set to 1 to skip daemon install/start
#   ABOKICLAW_NO_BUILD   set to 1 to clone only, skip install/build
#   ABOKICLAW_FORCE      set to 1 to wipe an existing $PREFIX and reclone
#   ABOKICLAW_REPO       git URL (default: https://github.com/aboki-ai/abokiclaw.git)
#   ABOKICLAW_BRANCH     branch (default: main)
#   ABOKICLAW_PORT       gateway port (default: 18789)
#
# Equivalent CLI flags (when running locally):
#   --prefix DIR | --no-daemon | --no-build | --force | --repo URL | --branch B | --port N
#
# Idempotent: re-running is safe; existing installs get a 'git pull' instead
# of a re-clone, daemons get reloaded.

set -euo pipefail

# ---------- determine user and home (for sudo compatibility) ----------
OS="$(uname -s)"
REAL_USER="${SUDO_USER:-$(whoami)}"
if [[ -n "${SUDO_USER:-}" ]] && [[ "$SUDO_USER" != "root" ]]; then
  REAL_HOME="$(eval echo "~$SUDO_USER")"
else
  REAL_HOME="$HOME"
fi

as_user() {
  if [[ -n "${SUDO_USER:-}" ]] && [[ "$SUDO_USER" != "root" ]]; then
    local env_vars=""
    local var
    for var in $(env | grep -E '^ABOKICLAW_' | cut -d= -f1); do
      env_vars="$env_vars $var='${!var}'"
    done
    if [[ -d "$PWD" ]]; then
      sudo -u "$SUDO_USER" -i sh -c "cd '$PWD' && env $env_vars $*"
    else
      sudo -u "$SUDO_USER" -i sh -c "env $env_vars $*"
    fi
  else
    "$@"
  fi
}

# ---------- defaults ----------
PREFIX="${ABOKICLAW_PREFIX:-$REAL_HOME/abokiclaw}"
NO_DAEMON="${ABOKICLAW_NO_DAEMON:-0}"
NO_BUILD="${ABOKICLAW_NO_BUILD:-0}"
FORCE="${ABOKICLAW_FORCE:-0}"
REPO_URL="${ABOKICLAW_REPO:-https://github.com/aboki-ai/abokiclaw.git}"
UPSTREAM_URL="https://github.com/openclaw/openclaw.git"
BRANCH="${ABOKICLAW_BRANCH:-main}"
GATEWAY_PORT="${ABOKICLAW_PORT:-18789}"
NODE_MIN_MAJOR=22
NODE_MIN_MINOR=14

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)    PREFIX="$2"; shift 2 ;;
    --no-daemon) NO_DAEMON=1; shift ;;
    --no-build)  NO_BUILD=1; shift ;;
    --force)     FORCE=1; shift ;;
    --repo)      REPO_URL="$2"; shift 2 ;;
    --branch)    BRANCH="$2"; shift 2 ;;
    --port)      GATEWAY_PORT="$2"; shift 2 ;;
    -h|--help)   sed -n '2,/^set -euo/p' "$0" | sed 's/^# \?//; s/^set.*$//'; exit 0 ;;
    *)           echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

# ---------- output helpers (work without a tty when piped from curl) ----------
if [[ -t 1 ]]; then
  C_BOLD='\033[1m'; C_DIM='\033[2m'; C_GREEN='\033[1;32m'; C_RED='\033[1;31m'
  C_YELLOW='\033[1;33m'; C_CYAN='\033[1;36m'; C_NC='\033[0m'
else
  C_BOLD=''; C_DIM=''; C_GREEN=''; C_RED=''; C_YELLOW=''; C_CYAN=''; C_NC=''
fi
log()  { printf "${C_CYAN}== %s ==${C_NC}\n" "$*"; }
ok()   { printf "${C_GREEN}✓${C_NC} %s\n" "$*"; }
warn() { printf "${C_YELLOW}!${C_NC} %s\n" "$*"; }
err()  { printf "${C_RED}✗${C_NC} %s\n" "$*" >&2; }

trap 'err "install failed at line $LINENO"' ERR

# ---------- platform detection ----------
ARCH="$(uname -m)"
case "$OS" in
  Darwin) PLATFORM=macos ;;
  Linux)  PLATFORM=linux ;;
  *)      err "unsupported OS: $OS (macOS or Linux only; Windows users: use WSL2)"; exit 1 ;;
esac
case "$ARCH" in
  arm64|aarch64) ARCH_CANON=arm64 ;;
  x86_64|amd64)  ARCH_CANON=x64 ;;
  *) err "unsupported arch: $ARCH"; exit 1 ;;
esac
log "platform: $PLATFORM/$ARCH_CANON, prefix: $PREFIX, port: $GATEWAY_PORT, user: $REAL_USER"

# ---------- prereqs ----------
need_cmd() { as_user command -v "$1" >/dev/null 2>&1; }

ensure_git() {
  if need_cmd git; then ok "git: $(as_user git --version)"; return 0; fi
  err "git is missing. Install it first:"
  case "$PLATFORM" in
    macos) echo "  xcode-select --install" ;;
    linux) echo "  sudo apt-get install -y git    (Debian/Ubuntu)"
           echo "  sudo dnf install  -y git        (Fedora/RHEL)" ;;
  esac
  exit 1
}

ensure_node() {
  if need_cmd node; then
    local v major minor rest
    v="$(as_user node -v 2>/dev/null | sed 's/^v//')"
    major="${v%%.*}"
    rest="${v#*.}"
    minor="${rest%%.*}"
    if [[ "$major" -gt "$NODE_MIN_MAJOR" ]] || \
       { [[ "$major" -eq "$NODE_MIN_MAJOR" ]] && [[ "$minor" -ge "$NODE_MIN_MINOR" ]]; }; then
      ok "node: v$v"; return 0
    fi
    warn "node v$v is below required v$NODE_MIN_MAJOR.$NODE_MIN_MINOR"
  else
    warn "node not found"
  fi

  err "node $NODE_MIN_MAJOR.$NODE_MIN_MINOR+ is required. Install it first:"
  case "$PLATFORM" in
    macos) echo "  brew install node@24    (or use nvm/fnm/asdf)" ;;
    linux) echo "  curl -fsSL https://fnm.vercel.app/install | bash"
           echo "  fnm install 24 && fnm use 24" ;;
  esac
  exit 1
}

ensure_pnpm() {
  if need_cmd pnpm; then ok "pnpm: $(as_user pnpm --version)"; return 0; fi
  warn "pnpm not found — installing via corepack"
  if ! need_cmd corepack; then
    err "corepack missing (it ships with Node 16+). Install Node properly first."
    exit 1
  fi
  as_user corepack enable >/dev/null 2>&1 || corepack enable >/dev/null 2>&1 || true
  as_user corepack prepare pnpm@10.33.2 --activate >/dev/null 2>&1 || corepack prepare pnpm@10.33.2 --activate >/dev/null 2>&1 || {
    err "corepack failed to prepare pnpm; install manually:  npm install -g pnpm"
    exit 1
  }
  ok "pnpm: $(as_user pnpm --version)"
}

# ---------- main ----------

log "1/5 — checking prerequisites"
ensure_git
ensure_node
ensure_pnpm

log "2/5 — fetching abokiclaw to $PREFIX"
if as_user test -d "$PREFIX/.git"; then
  if [[ "$FORCE" == "1" ]]; then
    warn "--force: removing existing $PREFIX"
    rm -rf "$PREFIX"
  else
    ok "existing checkout found — pulling latest"
    cd "$PREFIX"
    as_user git fetch origin "$BRANCH" --quiet
    as_user git checkout "$BRANCH" --quiet
    as_user git pull --ff-only origin "$BRANCH"
  fi
fi

if [[ ! -d "$PREFIX" ]] || ! as_user test -d "$PREFIX/.git"; then
  as_user mkdir -p "$(dirname "$PREFIX")"
  as_user git clone --branch "$BRANCH" "$REPO_URL" "$PREFIX"
  cd "$PREFIX"
  if ! as_user git remote get-url upstream >/dev/null 2>&1; then
    as_user git remote add upstream "$UPSTREAM_URL"
  fi
  ok "cloned $REPO_URL ($BRANCH)"
fi

cd "$PREFIX"
ok "abokiclaw $(as_user node -p "require('./package.json').version" 2>/dev/null || echo '?') @ $(as_user git log -1 --pretty=%h)"

if [[ "$NO_BUILD" == "1" ]]; then
  log "3/5 — --no-build: skipping pnpm install and build"
else
  log "3/5 — pnpm install (this can take 5–60 min depending on network)"
  as_user env COREPACK_ENABLE_STRICT=0 pnpm install

  log "4/5 — pnpm ui:build && pnpm build"
  as_user pnpm run ui:build
  as_user pnpm run build
  ok "built dist/ ($(du -sh dist 2>/dev/null | awk '{print $1}'))"
fi

# ---------- daemon ----------

install_macos_daemon() {
  local label="ai.abokiclaw.gateway"
  local plist="$REAL_HOME/Library/LaunchAgents/$label.plist"
  local node_bin
  node_bin="$(as_user command -v node)"
  local user_path
  user_path="$(as_user printenv PATH)"
  as_user mkdir -p "$REAL_HOME/Library/LaunchAgents" "$REAL_HOME/.openclaw/logs"
  as_user tee "$plist" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key><string>$label</string>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>ThrottleInterval</key><integer>1</integer>
    <key>ProgramArguments</key>
    <array>
      <string>$node_bin</string>
      <string>$PREFIX/dist/index.js</string>
      <string>gateway</string>
      <string>--port</string>
      <string>$GATEWAY_PORT</string>
    </array>
    <key>StandardOutPath</key><string>$REAL_HOME/.openclaw/logs/gateway.log</string>
    <key>StandardErrorPath</key><string>$REAL_HOME/.openclaw/logs/gateway.err.log</string>
    <key>EnvironmentVariables</key>
    <dict>
      <key>HOME</key><string>$REAL_HOME</string>
      <key>PATH</key><string>$user_path</string>
      <key>NODE_USE_SYSTEM_CA</key><string>1</string>
      <key>OPENCLAW_GATEWAY_PORT</key><string>$GATEWAY_PORT</string>
    </dict>
  </dict>
</plist>
EOF
  # Reload (idempotent)
  local real_uid
  real_uid="$(as_user id -u)"
  as_user launchctl bootout "gui/$real_uid/$label" 2>/dev/null || true
  as_user launchctl bootstrap "gui/$real_uid" "$plist"
  ok "LaunchAgent loaded: $label"
}

install_linux_daemon() {
  local unit_dir="$REAL_HOME/.config/systemd/user"
  local unit="$unit_dir/abokiclaw-gateway.service"
  local node_bin
  node_bin="$(as_user command -v node)"
  as_user mkdir -p "$unit_dir" "$REAL_HOME/.openclaw/logs"
  as_user tee "$unit" >/dev/null <<EOF
[Unit]
Description=AbokiClaw Gateway
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$node_bin $PREFIX/dist/index.js gateway --port $GATEWAY_PORT
Restart=always
RestartSec=2
Environment=NODE_USE_SYSTEM_CA=1
Environment=OPENCLAW_GATEWAY_PORT=$GATEWAY_PORT
StandardOutput=append:$REAL_HOME/.openclaw/logs/gateway.log
StandardError=append:$REAL_HOME/.openclaw/logs/gateway.err.log

[Install]
WantedBy=default.target
EOF
  as_user systemctl --user daemon-reload
  as_user systemctl --user enable --now abokiclaw-gateway.service
  ok "systemd --user unit started: abokiclaw-gateway.service"
}

if [[ "$NO_BUILD" == "1" ]]; then
  log "5/5 — --no-build: skipping daemon (nothing to run yet)"
elif [[ "$NO_DAEMON" == "1" ]]; then
  log "5/5 — --no-daemon: skipping daemon install"
  echo
  echo "${C_DIM}Run the gateway manually with:${C_NC}"
  echo "  cd $PREFIX && node dist/index.js gateway --port $GATEWAY_PORT"
else
  log "5/5 — installing daemon"
  case "$PLATFORM" in
    macos) install_macos_daemon ;;
    linux)
      if need_cmd systemctl; then
        install_linux_daemon
      else
        warn "systemctl not available — skipping daemon. Run manually:"
        echo "  cd $PREFIX && node dist/index.js gateway --port $GATEWAY_PORT"
      fi ;;
  esac
fi

# ---------- done ----------

version_str="$(as_user node -p "require('./package.json').version" 2>/dev/null || echo '?')"
commit_str="$(as_user git -C "$PREFIX" log -1 --pretty=%h 2>/dev/null || echo '?')"
cat <<EOF

${C_GREEN}${C_BOLD}abokiclaw installed at $PREFIX${C_NC}
${C_DIM}version: $version_str   commit: $commit_str${C_NC}

Open the dashboard:    ${C_BOLD}http://localhost:${GATEWAY_PORT}/${C_NC}
View gateway logs:     tail -f $REAL_HOME/.openclaw/logs/gateway.log
Sync upstream later:   cd $PREFIX && ./sync-mac.sh         (macOS)
                        cd $PREFIX && ./pull.sh             (deploy server)
EOF
