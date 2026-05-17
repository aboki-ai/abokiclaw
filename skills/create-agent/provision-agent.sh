#!/usr/bin/env bash
# provision-agent.sh — create a brand-new isolated OpenClaw gateway end-to-end:
#   1. verify the Telegram bot token (getMe)
#   2. create a Google Cloud DNS A record  <bot-username>.<PARENT>  ->  PUBLIC_IP
#   3. wait for the record to resolve
#   4. delegate to new-agent.sh (config + workspace + NPM HTTPS + start)
#
# Usage:
#   provision-agent.sh --name <agent-name> --bot-token <telegram-token> [--bot-name "Display"] \
#                       [--workspace-dir /a,/b] [--model provider/model]
#
# Required environment (set once, e.g. in ~/.openclaw config env or shell profile):
#   OPENCLAW_REPO        path to the abokiclaw checkout (has new-agent.sh)
#                        default: /root/esystems/abokiclaw
#   OPENCLAW_DNS_SA_JSON Google Cloud service-account JSON with DNS admin
#                        default: $OPENCLAW_REPO/google-cloud-service-account.json
#   OPENCLAW_DNS_ZONE    Cloud DNS managed-zone name        default: esys
#   OPENCLAW_DNS_PARENT  parent domain                      default: esys.ng
#   OPENCLAW_PUBLIC_IP   IP the A record points to          default: 41.73.0.239
#   NPM_USER / NPM_PASS  nginx-proxy-manager admin creds (for the HTTPS step)
#   DEEPSEEK_KEY         DeepSeek API key (or reused from an existing gateway)
#
# Exit codes: 0 ok, 2 bad args, 1 any provisioning failure.

set -euo pipefail

OPENCLAW_REPO="${OPENCLAW_REPO:-/root/esystems/abokiclaw}"
OPENCLAW_DNS_SA_JSON="${OPENCLAW_DNS_SA_JSON:-$OPENCLAW_REPO/google-cloud-service-account.json}"
OPENCLAW_DNS_ZONE="${OPENCLAW_DNS_ZONE:-esys}"
OPENCLAW_DNS_PARENT="${OPENCLAW_DNS_PARENT:-esys.ng}"
OPENCLAW_PUBLIC_IP="${OPENCLAW_PUBLIC_IP:-41.73.0.239}"

NAME="" BOT_TOKEN="" BOT_NAME="" WS_DIRS="" MODEL=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)          NAME="$2"; shift 2 ;;
    --bot-token)     BOT_TOKEN="$2"; shift 2 ;;
    --bot-name)      BOT_NAME="$2"; shift 2 ;;
    --workspace-dir) WS_DIRS="$2"; shift 2 ;;
    --model)         MODEL="$2"; shift 2 ;;
    -h|--help)       grep -E '^# ' "$0" | sed 's/^# \?//'; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
[[ -z "$NAME" || -z "$BOT_TOKEN" ]] && { echo "need --name and --bot-token" >&2; exit 2; }

log() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
die() { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# ---------- 1) verify bot, derive subdomain from its username ----------
log "verifying Telegram bot"
BOT_JSON=""
for _ in 1 2 3 4 5; do
  BOT_JSON=$(curl -4 -s --max-time 20 "https://api.telegram.org/bot${BOT_TOKEN}/getMe" || true)
  echo "$BOT_JSON" | grep -q '"ok":true' && break
  sleep 3
done
echo "$BOT_JSON" | grep -q '"ok":true' || die "bot token rejected by Telegram"
BOT_USER=$(echo "$BOT_JSON" | python3 -c "import sys,json;print(json.load(sys.stdin)['result']['username'])")
[[ -z "$BOT_NAME" ]] && BOT_NAME=$(echo "$BOT_JSON" | python3 -c "import sys,json;print(json.load(sys.stdin)['result'].get('first_name') or '$NAME')")
DOMAIN="${BOT_USER}.${OPENCLAW_DNS_PARENT}"
echo "  bot=@${BOT_USER}  ->  domain=${DOMAIN}"

# ---------- 2) create Google Cloud DNS A record ----------
log "creating Cloud DNS A record ${DOMAIN} -> ${OPENCLAW_PUBLIC_IP}"
[[ -f "$OPENCLAW_DNS_SA_JSON" ]] || die "service account not found: $OPENCLAW_DNS_SA_JSON"
SA_JSON="$OPENCLAW_DNS_SA_JSON" ZONE="$OPENCLAW_DNS_ZONE" FQDN="${DOMAIN}." IP="$OPENCLAW_PUBLIC_IP" \
python3 - <<'EOF'
import json, os, time, urllib.request, urllib.parse, urllib.error, jwt
sa = json.load(open(os.environ["SA_JSON"]))
now = int(time.time())
assertion = jwt.encode({
    "iss": sa["client_email"],
    "scope": "https://www.googleapis.com/auth/ndev.clouddns.readwrite",
    "aud": sa["token_uri"], "iat": now, "exp": now + 3600,
}, sa["private_key"], algorithm="RS256")
data = urllib.parse.urlencode({
    "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
    "assertion": assertion}).encode()
tok = json.load(urllib.request.urlopen(urllib.request.Request(
    sa["token_uri"], data=data,
    headers={"Content-Type": "application/x-www-form-urlencoded"}), timeout=20))["access_token"]
proj, zone, fqdn, ip = sa["project_id"], os.environ["ZONE"], os.environ["FQDN"], os.environ["IP"]
H = {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}
base = f"https://dns.googleapis.com/dns/v1/projects/{proj}/managedZones/{zone}"
existing = json.load(urllib.request.urlopen(urllib.request.Request(
    f"{base}/rrsets?name={fqdn}&type=A", headers=H), timeout=20)).get("rrsets", [])
if existing and existing[0].get("rrdatas") == [ip]:
    print("  record already correct, skipping"); raise SystemExit(0)
change = {"additions": [{"name": fqdn, "type": "A", "ttl": 300, "rrdatas": [ip]}]}
if existing:
    change["deletions"] = existing
try:
    r = json.load(urllib.request.urlopen(urllib.request.Request(
        f"{base}/changes", data=json.dumps(change).encode(), headers=H, method="POST"), timeout=20))
    print(f"  change id={r.get('id')} status={r.get('status')}")
except urllib.error.HTTPError as e:
    raise SystemExit(f"DNS API error {e.code}: {e.read().decode()[:300]}")
EOF
[[ $? -eq 0 ]] || die "Cloud DNS update failed"

# ---------- 3) wait for DNS to resolve to the right IP ----------
log "waiting for DNS propagation"
for i in $(seq 1 60); do
  GOT=$(getent hosts "$DOMAIN" 2>/dev/null | awk '{print $1}' | head -1)
  [[ "$GOT" == "$OPENCLAW_PUBLIC_IP" ]] && { echo "  resolved after ${i}x5s"; break; }
  sleep 5
done
[[ "$(getent hosts "$DOMAIN" 2>/dev/null | awk '{print $1}' | head -1)" == "$OPENCLAW_PUBLIC_IP" ]] \
  || die "DNS did not resolve to $OPENCLAW_PUBLIC_IP within 5 min"

# ---------- 4) delegate to new-agent.sh ----------
log "provisioning gateway via new-agent.sh"
[[ -x "$OPENCLAW_REPO/new-agent.sh" ]] || die "new-agent.sh not found/executable in $OPENCLAW_REPO"
ARGS=( --name "$NAME" --domain "$DOMAIN" --bot-token "$BOT_TOKEN" --bot-name "$BOT_NAME" --start )
[[ -n "$WS_DIRS" ]] && ARGS+=( --workspace-dir "$WS_DIRS" )
[[ -n "$MODEL"   ]] && ARGS+=( --model "$MODEL" )
[[ -n "${DEEPSEEK_KEY:-}" ]] && ARGS+=( --deepseek-key "$DEEPSEEK_KEY" )
cd "$OPENCLAW_REPO"
./new-agent.sh "${ARGS[@]}"

log "agent '$NAME' fully provisioned"
echo "Telegram: @${BOT_USER}"
echo "Web UI:   https://${DOMAIN}/   (token persisted in ~/.openclaw-${NAME}/.openclaw/openclaw.json)"
