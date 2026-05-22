#!/usr/bin/env bash
# auto-approve-pairings.sh — sweep every gateway in pull.sh and auto-approve
# any pending device pairing requests. Run periodically via systemd timer
# (openclaw-pairings-approve.timer).
#
# Fork-only file. Not present in upstream openclaw.
#
# Why this exists: the upstream gateway hardcodes browser/Control-UI pairings
# to require explicit approval (src/gateway/node-pairing-auto-approve.ts gates
# on role/scopes/origin in ways that no config knob can flip). Our threat
# model treats the gateway token in the dashboard URL as the real security
# boundary, so the pairing prompt is workflow friction rather than a gate.
# This sweeper removes that friction without patching core source — keeps the
# 27-file fork divergence stable across upstream merges.
#
# Usage: ./auto-approve-pairings.sh   (idempotent, safe to run anytime)
# Logs:  /tmp/openclaw-auto-approve.log

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

LOG=/tmp/openclaw-auto-approve.log
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)

mapfile -t entries < <(awk '/^GATEWAYS=\(/,/^\)/' pull.sh | grep -E '^\s*"[a-z]')

approved=0
checked=0
failed=0

for entry in "${entries[@]}"; do
  entry=$(sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//' <<<"$entry")
  IFS='|' read -r name home _port _logpath <<<"$entry"
  [ -n "${name:-}" ] && [ -n "${home:-}" ] || continue
  checked=$((checked + 1))

  json=$(timeout 25 env OPENCLAW_HOME="$home" OPENCLAW_ALLOW_ROOT=1 \
    pnpm -s openclaw devices list --json 2>/dev/null || true)
  [ -z "$json" ] && continue

  request_ids=$(printf '%s' "$json" | python3 -c '
import json, sys
try:
  d = json.load(sys.stdin)
  for r in d.get("pending", []) or []:
    rid = r.get("requestId")
    if rid:
      print(rid)
except Exception:
  pass
' || true)

  [ -z "$request_ids" ] && continue

  while IFS= read -r rid; do
    [ -z "$rid" ] && continue
    if timeout 25 env OPENCLAW_HOME="$home" OPENCLAW_ALLOW_ROOT=1 \
        pnpm -s openclaw devices approve "$rid" >/dev/null 2>&1; then
      approved=$((approved + 1))
      echo "$TS approved $name $rid" >>"$LOG"
    else
      failed=$((failed + 1))
      echo "$TS FAILED to approve $name $rid" >>"$LOG"
    fi
  done <<<"$request_ids"
done

if [ "$approved" -gt 0 ] || [ "$failed" -gt 0 ]; then
  echo "$TS sweep: checked=$checked approved=$approved failed=$failed" >>"$LOG"
fi
exit 0
