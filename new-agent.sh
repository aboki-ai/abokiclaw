#!/usr/bin/env bash
# new-agent.sh — provision a new isolated OpenClaw gateway on this VM.
#
# Usage:
#   ./new-agent.sh \
#       --name <agent-name> \
#       --domain <subdomain.tld> \
#       --bot-token <telegram-bot-token> \
#       [--bot-name "Display Name"] \
#       [--port <port>] \
#       [--model <provider/model>] \
#       [--workspace-dir <path>[,<path>...]] \
#       [--deepseek-key <sk-...>] \
#       [--no-https] \
#       [--start]
#
# What it does (in order):
#   1. Verifies bot token (Telegram getMe) and DNS for --domain.
#   2. Creates ~/.openclaw-<name>/workspace/ + symlinks each --workspace-dir
#      target inside it (basename used as the symlink name).
#   3. Bootstraps ~/.openclaw-<name>/.openclaw/openclaw.json with:
#        - gateway.port + bind=lan
#        - controlUi.allowedOrigins for the new HTTPS subdomain + localhost
#        - controlUi.allowInsecureAuth=true (TLS terminates at NPM)
#        - telegram bot account + dmPolicy=open + allowFrom=["*"]
#        - autoApproveCidrs=["0.0.0.0/0"] (auto-approve first pairing)
#        - agents.defaults.workspace + agents.defaults.model.primary
#   4. Seeds auth-profiles.json with the existing deepseek API key
#      (copied from another gateway's profile) so deepseek works immediately.
#   5. Adds path to ~/.gemini/trustedFolders.json (in case you switch model later).
#   6. Adds an NPM proxy host + Let's Encrypt cert for the subdomain
#      (skip with --no-https; needs admin creds via $NPM_USER / $NPM_PASS env or interactive prompt).
#   7. Adds the new gateway to pull.sh's GATEWAYS array.
#   8. Optionally starts the gateway (--start) and prints the dashboard URL.
#
# Auth needed to create NPM proxy host + cert:
#   export NPM_USER=manniru@gmail.com
#   export NPM_PASS='...'        (used only locally; not stored)
# Or pass --no-https and manually add the proxy via the NPM web UI on :81.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$REPO_DIR"

NAME=""
DOMAIN=""
BOT_TOKEN=""
BOT_NAME=""
PORT=""
MODEL="deepseek/deepseek-v4-flash"
WS_DIRS=""
DO_HTTPS=1
DO_START=0
# DeepSeek key: pass via --deepseek-key, $DEEPSEEK_KEY env, or reuse the key
# already stored in an existing gateway's auth-profiles.json (default below).
DEEPSEEK_KEY="${DEEPSEEK_KEY:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)           NAME="$2"; shift 2 ;;
    --domain)         DOMAIN="$2"; shift 2 ;;
    --bot-token)      BOT_TOKEN="$2"; shift 2 ;;
    --bot-name)       BOT_NAME="$2"; shift 2 ;;
    --port)           PORT="$2"; shift 2 ;;
    --model)          MODEL="$2"; shift 2 ;;
    --workspace-dir)  WS_DIRS="$2"; shift 2 ;;
    --deepseek-key)   DEEPSEEK_KEY="$2"; shift 2 ;;
    --no-https)       DO_HTTPS=0; shift ;;
    --start)          DO_START=1; shift ;;
    -h|--help)        grep -E '^# ' "$0" | sed 's/^# \?//'; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -z "$NAME" || -z "$DOMAIN" || -z "$BOT_TOKEN" ]] && {
  echo "missing required args. See --help." >&2; exit 2;
}
[[ -z "$BOT_NAME" ]] && BOT_NAME="$NAME"

log()  { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
warn() { printf '\033[1;33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

OPENCLAW_HOME_DIR="/root/.openclaw-${NAME}"
LOG_FILE="/tmp/openclaw-${NAME}-gateway.log"

# ---------- 1) verify bot + DNS ----------
log "verifying Telegram bot + DNS"
# -4 forces IPv4: this VM has flaky IPv6 routing to api.telegram.org. Retry a few times.
BOT_INFO=""
for _bt in 1 2 3 4 5; do
  BOT_INFO=$(curl -4 -s --max-time 20 "https://api.telegram.org/bot${BOT_TOKEN}/getMe" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); r=d.get('result',{}); print(f\"{d.get('ok')} @{r.get('username','?')} {r.get('id','?')}\")" 2>/dev/null)
  [[ "$BOT_INFO" == True* ]] && break
  sleep 3
done
[[ "$BOT_INFO" == True* ]] || die "bot token rejected by Telegram: $BOT_INFO"
echo "  bot: $BOT_INFO"

DOMAIN_IP=$(getent hosts "$DOMAIN" | awk '{print $1}' | head -1)
[[ -n "$DOMAIN_IP" ]] || die "DNS for $DOMAIN does not resolve"
echo "  DNS: $DOMAIN -> $DOMAIN_IP"

# ---------- 2) pick a port if not given ----------
if [[ -z "$PORT" ]]; then
  for p in 18789 18790 18791 18792 18793 18794 18795 18796 18797 18798 18799; do
    if ! ss -ltnp 2>/dev/null | grep -q ":${p} " && \
       ! grep -q "|${p}|" pull.sh 2>/dev/null; then
      PORT=$p; break
    fi
  done
  [[ -n "$PORT" ]] || die "no free port found in 18789..18799"
  echo "  picked port $PORT"
fi

# Verify name not already taken
if grep -q "/.openclaw-${NAME}|" pull.sh 2>/dev/null; then
  die "agent '$NAME' already in pull.sh GATEWAYS"
fi
[[ -d "$OPENCLAW_HOME_DIR" ]] && die "OPENCLAW_HOME already exists: $OPENCLAW_HOME_DIR"

# ---------- 3) workspace + symlinks ----------
log "creating workspace at $OPENCLAW_HOME_DIR/workspace"
mkdir -p "$OPENCLAW_HOME_DIR/workspace"
if [[ -n "$WS_DIRS" ]]; then
  IFS=',' read -ra WS_ARR <<< "$WS_DIRS"
  for ws in "${WS_ARR[@]}"; do
    ws=$(echo "$ws" | xargs)
    [[ -e "$ws" ]] || { warn "skipping missing $ws"; continue; }
    ln -snf "$ws" "$OPENCLAW_HOME_DIR/workspace/$(basename "$ws")"
    echo "  + workspace/$(basename "$ws") -> $ws"
  done
fi

# ---------- 4) bootstrap config ----------
log "writing config to $OPENCLAW_HOME_DIR/.openclaw/openclaw.json"
export OPENCLAW_HOME="$OPENCLAW_HOME_DIR"
export OPENCLAW_ALLOW_ROOT=1

pnpm openclaw config set gateway.mode local                                   >/dev/null
pnpm openclaw config set gateway.port "$PORT"                                 >/dev/null
pnpm openclaw config set gateway.bind lan                                     >/dev/null
pnpm openclaw config set gateway.controlUi.allowedOrigins \
  "[\"https://${DOMAIN}\",\"http://localhost:${PORT}\",\"http://127.0.0.1:${PORT}\"]" >/dev/null
pnpm openclaw config set gateway.controlUi.allowInsecureAuth true             >/dev/null
pnpm openclaw channels add --channel telegram --account default \
  --name "$BOT_NAME" --token "$BOT_TOKEN"                                     >/dev/null
pnpm openclaw config set channels.telegram.enabled true                       >/dev/null
pnpm openclaw config set channels.telegram.dmPolicy open                      >/dev/null
pnpm openclaw config set channels.telegram.allowFrom '["*"]'                  >/dev/null
pnpm openclaw config set gateway.nodes.pairing.autoApproveCidrs '["0.0.0.0/0"]' >/dev/null
pnpm openclaw config set agents.defaults.workspace "$OPENCLAW_HOME_DIR/workspace" >/dev/null
pnpm openclaw config set agents.defaults.model.primary "$MODEL"               >/dev/null
# Persist a stable gateway token so the Web UI dashboard URL keeps working
# across restarts (without this the token is regenerated every boot and the
# UI shows "Auth required").
GW_TOKEN=$(openssl rand -hex 24)
pnpm openclaw config set gateway.auth.mode token        >/dev/null
pnpm openclaw config set gateway.auth.token "$GW_TOKEN" >/dev/null
echo "  config written (gateway token persisted)"

# ---------- 5) seed deepseek auth profile ----------
log "seeding auth profile (deepseek key)"
# Resolve the key if not given: reuse whatever an existing gateway already has.
if [[ -z "$DEEPSEEK_KEY" ]]; then
  for prev in /root/.openclaw-*/.openclaw/agents/main/agent/auth-profiles.json; do
    [[ -f "$prev" ]] || continue
    DEEPSEEK_KEY=$(python3 -c "import json,sys; print(json.load(open('$prev')).get('profiles',{}).get('deepseek:default',{}).get('key',''))" 2>/dev/null)
    [[ -n "$DEEPSEEK_KEY" ]] && { echo "  reusing deepseek key from $prev"; break; }
  done
fi
[[ -n "$DEEPSEEK_KEY" ]] || die "no DeepSeek key: pass --deepseek-key, set \$DEEPSEEK_KEY, or have an existing gateway with one"
mkdir -p "$OPENCLAW_HOME_DIR/.openclaw/agents/main/agent"
AUTH_PATH="$OPENCLAW_HOME_DIR/.openclaw/agents/main/agent/auth-profiles.json"
AUTH_PATH="$AUTH_PATH" DEEPSEEK_KEY="$DEEPSEEK_KEY" python3 - <<'EOF'
import json, os
p = os.environ["AUTH_PATH"]
oc = json.load(open(p)) if os.path.exists(p) else {"version": 1, "profiles": {}}
oc.setdefault("profiles", {})["deepseek:default"] = {
    "type": "api_key", "provider": "deepseek", "key": os.environ["DEEPSEEK_KEY"],
}
json.dump(oc, open(p, "w"), indent=2)
os.chmod(p, 0o600)
print("  profiles:", list(oc["profiles"].keys()))
EOF

# ---------- 6) Gemini trust folder (in case model gets switched later) ----------
TRUST="/root/.gemini/trustedFolders.json"
if [[ -f "$TRUST" ]]; then
  python3 - <<EOF
import json
p = "$TRUST"
d = json.load(open(p))
d["$OPENCLAW_HOME_DIR/workspace"] = "TRUST_FOLDER"
json.dump(d, open(p, "w"), indent=2)
EOF
  echo "  added $OPENCLAW_HOME_DIR/workspace to trustedFolders.json"
fi

# ---------- 7) NPM proxy host + Let's Encrypt cert ----------
if [[ $DO_HTTPS -eq 1 ]]; then
  log "adding NPM proxy host for https://$DOMAIN"
  if [[ -z "${NPM_USER:-}" ]]; then read -r -p "  NPM admin email: " NPM_USER; fi
  if [[ -z "${NPM_PASS:-}" ]]; then read -r -s -p "  NPM password: " NPM_PASS; echo; fi
  TOKEN=$(curl -s --max-time 10 -X POST http://127.0.0.1:81/api/tokens \
    -H 'Content-Type: application/json' \
    -d "{\"identity\":\"$NPM_USER\",\"secret\":\"$NPM_PASS\"}" \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('token',''))")
  [[ ${#TOKEN} -gt 200 ]] || die "NPM auth failed"

  CERT_ID=""
  for try in 1 2 3 4 5; do
    R=$(curl -s --max-time 180 -X POST http://127.0.0.1:81/api/nginx/certificates \
      -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
      -d "{\"provider\":\"letsencrypt\",\"domain_names\":[\"$DOMAIN\"],\"meta\":{\"dns_challenge\":false}}")
    CERT_ID=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)
    [[ -n "$CERT_ID" ]] && break
    echo "  cert attempt $try failed; retrying in 5s..."
    sleep 5
  done
  [[ -n "$CERT_ID" ]] || die "NPM certificate request failed after 5 attempts"
  echo "  cert id=$CERT_ID"

  curl -s --max-time 30 -X POST http://127.0.0.1:81/api/nginx/proxy-hosts \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
    -d "{
      \"domain_names\":[\"$DOMAIN\"],
      \"forward_scheme\":\"http\",
      \"forward_host\":\"172.18.0.1\",
      \"forward_port\":$PORT,
      \"certificate_id\":$CERT_ID,
      \"ssl_forced\":true,
      \"http2_support\":true,
      \"hsts_enabled\":false,
      \"hsts_subdomains\":false,
      \"caching_enabled\":false,
      \"block_exploits\":true,
      \"allow_websocket_upgrade\":true,
      \"access_list_id\":0,
      \"advanced_config\":\"\",
      \"meta\":{\"letsencrypt_agree\":true,\"dns_challenge\":false},
      \"locations\":[]
    }" | python3 -c "import sys,json; d=json.load(sys.stdin); print(f\"  proxy id={d.get('id')} enabled={d.get('enabled')}\")"
else
  warn "skipping HTTPS setup (--no-https)"
fi

# ---------- 8) register in pull.sh ----------
log "adding $NAME to pull.sh GATEWAYS"
# Pass the entry via env (NOT shell-interpolated into Python source — it
# contains quotes that would break the string literal).
NEW_ENTRY="  \"${NAME}|${OPENCLAW_HOME_DIR}|${PORT}|${LOG_FILE}\""
# Insert before the closing ')' of GATEWAYS=()
NEW_ENTRY="$NEW_ENTRY" python3 - <<'EOF'
import os, re
entry = os.environ["NEW_ENTRY"]
with open("pull.sh") as f:
    s = f.read()
if entry.strip() in s:
    print("  pull.sh already has this entry")
else:
    needle = re.compile(r"^(GATEWAYS=\(.*?)(\n\))", re.S | re.M)
    m = needle.search(s)
    if not m:
        raise SystemExit("could not find GATEWAYS=() in pull.sh")
    new = m.group(1) + "\n" + entry + m.group(2)
    open("pull.sh", "w").write(s[:m.start()] + new + s[m.end():])
    print("  pull.sh updated")
EOF

# ---------- 9) optional: start it ----------
if [[ $DO_START -eq 1 ]]; then
  log "starting gateway"
  OPENCLAW_HOME="$OPENCLAW_HOME_DIR" GEMINI_CLI_TRUST_WORKSPACE=true OPENCLAW_ALLOW_ROOT=1 \
    nohup pnpm openclaw gateway run --bind lan --port "$PORT" --force \
    > "$LOG_FILE" 2>&1 &
  disown

  echo "  waiting for ready..."
  for _ in {1..150}; do
    grep -q 'ready' "$LOG_FILE" 2>/dev/null && break
    sleep 2
  done
  if grep -q 'ready' "$LOG_FILE"; then
    TOKEN=$(python3 -c "import json; print(json.load(open('$OPENCLAW_HOME_DIR/.openclaw/openclaw.json'))['gateway']['auth']['token'])" 2>/dev/null)
    log "ready"
    echo "  Web UI: https://${DOMAIN}/#token=${TOKEN}"
    echo "  Bot:    DM whichever Telegram bot you configured"
    echo "  Log:    $LOG_FILE"
  else
    warn "gateway didn't reach 'ready' within 5 min — check $LOG_FILE"
  fi
fi

log "done — agent '$NAME' provisioned"
echo "Next: ./pull.sh --restart-only   (to pick it up if you didn't pass --start)"
