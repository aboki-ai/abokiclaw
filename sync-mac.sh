#!/usr/bin/env bash
# sync-mac.sh — sync abokiclaw fork on this Mac with upstream openclaw, rebuild,
# bounce LaunchAgent, and push to origin.
#
# What this does (in order):
#   1. Verify working tree is clean
#   2. git fetch upstream main
#   3. git merge upstream/main (auto-resolves the standard rebrand-file conflicts)
#   4. Verify divergence list is still exactly the 27 tracked fork files
#   5. pnpm install (only if lockfile changed) — uses ssh -4 to dodge IPv6 issues
#   6. pnpm ui:build && pnpm build
#   7. launchctl bootout/bootstrap — bounce the AbokiClaw gateway daemon
#   8. git push origin main (ssh -4)
#
# Usage:
#   ./sync-mac.sh                # full pipeline (recommended)
#   ./sync-mac.sh --dry-run      # show what would happen, no changes
#   ./sync-mac.sh --no-push      # do everything locally, skip push
#   ./sync-mac.sh --no-bounce    # don't restart the LaunchAgent
#   ./sync-mac.sh --skip-install # assume node_modules is fresh, skip pnpm install
#   ./sync-mac.sh --skip-build   # skip ui:build and build (no daemon restart either)
#   ./sync-mac.sh --check        # just fetch + show new commit count, no merge
#
# Conflict policy (matches CLAUDE.md):
#   In any conflict, keep ours for these files:
#     CLAUDE.md, README.md, package.json, fly.toml, appcast.xml, pull.sh,
#     src/infra/openclaw-root.ts, ui/index.html, ui/public/favicon.svg,
#     ui/src/styles/base.css, ui/src/ui/app-render.ts,
#     ui/src/ui/components/dashboard-header.ts, ui/src/ui/views/login-gate.ts
#   Special case: in package.json, take upstream's file wholesale and splice in
#   our 4 fork fields (name, description, repo URLs, bin key). Keeping ours and
#   only grafting `version` caused dependency drift on big merges (commit b1ef40a89f).
#   For any other conflict, this script aborts and asks you to resolve manually.
#
# If a NEW file appears in the divergence list after the merge, the script
# warns but does not abort — decide intentionally whether to add it to
# CLAUDE.md or revert it.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$REPO_DIR"

LAUNCHD_LABEL="ai.openclaw.gateway"
GATEWAY_PORT=18789
GATEWAY_LOG="$HOME/.openclaw/logs/gateway.log"

# ours-on-conflict allowlist — the files tracked in CLAUDE.md
OURS_FILES=(
  "CLAUDE.md"
  "README.md"
  "package.json"
  "fly.toml"
  "appcast.xml"
  "pull.sh"
  "sync-mac.sh"
  "new-agent.sh"
  "install.sh"
  "scripts/publish-installer.sh"
  "src/infra/openclaw-root.ts"
  "src/version.ts"
  "src/cli/banner.ts"
  "src/cli/banner.test.ts"
  "src/cli/tagline.ts"
  "src/commands/onboard-helpers.ts"
  "src/wizard/setup.ts"
  "src/wizard/setup.security-note.ts"
  "ui/index.html"
  "ui/public/favicon.svg"
  "ui/src/styles/base.css"
  "ui/src/ui/app-render.ts"
  "ui/src/ui/components/dashboard-header.ts"
  "ui/src/ui/views/login-gate.ts"
)

DRY_RUN=0
DO_PUSH=1
DO_BOUNCE=1
DO_INSTALL=1
DO_BUILD=1
CHECK_ONLY=0

for arg in "$@"; do
  case "$arg" in
    --dry-run)      DRY_RUN=1 ;;
    --no-push)      DO_PUSH=0 ;;
    --no-bounce)    DO_BOUNCE=0 ;;
    --skip-install) DO_INSTALL=0 ;;
    --skip-build)   DO_BUILD=0; DO_BOUNCE=0 ;;
    --check)        CHECK_ONLY=1 ;;
    -h|--help)
      grep -E '^# ' "$0" | sed 's/^# \?//'
      exit 0 ;;
    *)
      echo "unknown arg: $arg" >&2
      exit 2 ;;
  esac
done

log()    { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
warn()   { printf '\033[1;33m! %s\033[0m\n' "$*"; }
err()    { printf '\033[1;31mx %s\033[0m\n' "$*" >&2; }
dryrun() { [[ $DRY_RUN -eq 1 ]] && printf '\033[1;90m  [dry-run]\033[0m %s\n' "$*"; }
run()    {
  if [[ $DRY_RUN -eq 1 ]]; then
    dryrun "$*"
  else
    eval "$@"
  fi
}

require_clean_tree() {
  if ! git diff --quiet || ! git diff --cached --quiet; then
    err "working tree is dirty. commit, stash, or revert before syncing:"
    git status --short
    exit 1
  fi
}

ssh_ipv4_env() {
  echo 'GIT_SSH_COMMAND="ssh -4 -o ServerAliveInterval=15 -o ServerAliveCountMax=120 -o TCPKeepAlive=yes"'
}

# ---------- 1. fetch ----------

log "fetching upstream openclaw/main"
run "$(ssh_ipv4_env) git fetch upstream main"

CURRENT_HEAD="$(git rev-parse HEAD)"
UPSTREAM_TIP="$(git rev-parse upstream/main)"
NEW_COUNT="$(git rev-list --count HEAD..upstream/main 2>/dev/null || echo '?')"

echo "  HEAD              = $(git log -1 --pretty='%h %s' HEAD)"
echo "  upstream/main     = $(git log -1 --pretty='%h %s' upstream/main)"
echo "  new on upstream   = $NEW_COUNT commits"

if [[ "$CURRENT_HEAD" == "$UPSTREAM_TIP" ]] || [[ "$NEW_COUNT" == "0" ]]; then
  log "already up to date"
  exit 0
fi

if [[ $CHECK_ONLY -eq 1 ]]; then
  log "--check: showing top 15 new commits"
  git log --oneline -15 HEAD..upstream/main
  exit 0
fi

# ---------- 2. merge ----------

require_clean_tree

log "merging upstream/main into main"

if [[ $DRY_RUN -eq 1 ]]; then
  dryrun "git merge upstream/main --no-edit"
else
  if git merge upstream/main --no-edit -m "Merge upstream openclaw/main ($NEW_COUNT commits)" 2>&1 | tee /tmp/sync-mac-merge.log; then
    : # clean merge, no conflicts
  else
    # conflicts — apply policy
    log "resolving conflicts: keep ours for tracked rebrand files"

    # Build a regex of allowlisted files for grep
    OURS_REGEX="$(printf '%s\n' "${OURS_FILES[@]}" | paste -sd'|' -)"

    UNMERGED="$(git diff --name-only --diff-filter=U)"
    UNEXPECTED=""
    while IFS= read -r f; do
      [[ -z "$f" ]] && continue
      if [[ "$f" == "package.json" ]]; then
        # Special case: take upstream's package.json wholesale, then splice in
        # our 4 fork-specific fields (name, description, repo URLs, bin key).
        # Previous strategy (keep ours, take only `version`) caused drift when
        # upstream changed deps/overrides/patchedDependencies — see commit
        # b1ef40a89f for the merge where the stale ours-strategy broke install.
        echo "  package.json: take upstream + splice fork fields"
        git show upstream/main:package.json > /tmp/sync-mac-upstream-pkg.json
        python3 - <<'PY'
import json
SRC = "/tmp/sync-mac-upstream-pkg.json"
DST = "package.json"
with open(SRC) as f: u = json.load(f)
u["name"] = "abokiclaw"
u["description"] = "abokiclaw — personal AI assistant (fork of openclaw/openclaw)"
u["homepage"] = "https://github.com/aboki-ai/abokiclaw#readme"
u["bugs"] = {"url": "https://github.com/aboki-ai/abokiclaw/issues"}
u["repository"] = {"type": "git", "url": "git+https://github.com/aboki-ai/abokiclaw.git"}
bin = u.get("bin", {})
if isinstance(bin, dict) and "openclaw" in bin and "abokiclaw" not in bin:
    bin["abokiclaw"] = bin.pop("openclaw")
    u["bin"] = bin
with open(DST, "w") as f:
    json.dump(u, f, indent=2); f.write("\n")
print(f"    -> name={u['name']} version={u['version']} bin={u.get('bin')}")
PY
        rm -f /tmp/sync-mac-upstream-pkg.json
        git add package.json
      elif echo "$f" | grep -qE "^($OURS_REGEX)$"; then
        echo "  $f: keep ours"
        git checkout --ours -- "$f"
        git add "$f"
      else
        UNEXPECTED+="$f"$'\n'
      fi
    done <<< "$UNMERGED"

    if [[ -n "$UNEXPECTED" ]]; then
      err "unexpected conflicts in non-rebrand files. Resolve manually:"
      printf '%s' "$UNEXPECTED" | sed 's/^/    /'
      err "after resolving, run:  git commit -m 'Merge upstream openclaw/main ($NEW_COUNT commits)' && pnpm install && pnpm ui:build && pnpm build && launchctl kickstart -k gui/\$UID/$LAUNCHD_LABEL && git push origin main"
      exit 1
    fi

    log "committing merge"
    git commit --no-verify -m "Merge upstream openclaw/main ($NEW_COUNT commits)"
  fi
fi

# ---------- 3. verify divergence ----------

log "verifying divergence list (expect exactly the 27 tracked files)"
# Compare against the merge-base, not upstream/main, so unmerged upstream
# commits don't show up as false positives.
MERGE_BASE="$(git merge-base HEAD upstream/main)"
DIVERGENCE_LIST="$(git diff --name-status "$MERGE_BASE..HEAD")"
DIVERGENCE_COUNT="$(printf '%s\n' "$DIVERGENCE_LIST" | wc -l | tr -d ' ')"
printf '%s\n' "$DIVERGENCE_LIST" | sed 's/^/  /'
echo ""
if [[ "$DIVERGENCE_COUNT" -ne 24 ]]; then
  warn "divergence is $DIVERGENCE_COUNT files, expected 27 — review the list above and CLAUDE.md (decide intentionally: revert or add to CLAUDE.md)"
fi

# ---------- 4. install ----------

LOCK_CHANGED=0
if git diff HEAD~1 HEAD --quiet -- pnpm-lock.yaml 2>/dev/null; then
  : # unchanged
else
  LOCK_CHANGED=1
fi

if [[ $DO_INSTALL -eq 1 && $LOCK_CHANGED -eq 1 ]]; then
  log "lockfile changed — pnpm install (this can be slow on bad networks)"
  run "COREPACK_ENABLE_STRICT=0 pnpm install"
elif [[ $DO_INSTALL -eq 1 ]]; then
  log "lockfile unchanged — skipping pnpm install"
else
  log "--skip-install — skipping pnpm install"
fi

# ---------- 5. build ----------

if [[ $DO_BUILD -eq 1 ]]; then
  log "pnpm ui:build"
  run "pnpm run ui:build"
  log "pnpm build"
  run "pnpm run build"
fi

# ---------- 6. bounce daemon ----------

if [[ $DO_BOUNCE -eq 1 ]]; then
  log "bouncing LaunchAgent ($LAUNCHD_LABEL)"
  if launchctl print "gui/$UID/$LAUNCHD_LABEL" >/dev/null 2>&1; then
    run "launchctl kickstart -k gui/\$UID/$LAUNCHD_LABEL"
    if [[ $DRY_RUN -eq 0 ]]; then
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        if curl -s -o /dev/null -w '%{http_code}' "http://localhost:$GATEWAY_PORT/" 2>/dev/null | grep -q 200; then
          echo "  gateway responding on $GATEWAY_PORT"
          break
        fi
        sleep 1
      done
    fi
  else
    warn "LaunchAgent $LAUNCHD_LABEL not loaded — skipping bounce. Load it manually with:"
    warn "  launchctl bootstrap gui/\$UID ~/Library/LaunchAgents/$LAUNCHD_LABEL.plist"
  fi
fi

# ---------- 7. push ----------

if [[ $DO_PUSH -eq 1 ]]; then
  log "pushing to origin"
  run "$(ssh_ipv4_env) git push origin main"
fi

log "done — abokiclaw $(node -p 'require(\"./package.json\").version' 2>/dev/null || echo '?') @ $(git log -1 --pretty=%h)"
