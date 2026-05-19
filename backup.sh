#!/usr/bin/env bash
# backup.sh — snapshot OpenClaw configs, sessions, OAuth, and (optionally)
# nginx-proxy-manager state into a single tarball.
#
# Usage:
#   ./backup.sh                         # full snapshot to /root/backups/ (incl. caches)
#   ./backup.sh --lean                  # MIGRATION snapshot: drop re-downloadable
#                                       # caches (plugin-runtime-deps, npm). ~4x smaller.
#                                       # This is the "move to a new VPS" path.
#   ./backup.sh --out /path/file.tar.gz # custom destination
#   ./backup.sh --include-npm           # also include NPM docker volume (needs root)
#   ./backup.sh --include-workspaces    # also include the symlink targets (project dirs)
#   ./backup.sh --restore <file.tar.gz> # restore a backup (extracts to /, with confirmation)
#
# What's always included (auto-discovered):
#   every /root/.openclaw-*/  gateway home + legacy /root/.openclaw/
#   ~/.gemini/   (shared OAuth / trusted-folders / settings)
#   a MANIFEST.txt (host, repo HEAD, dirty state, fleet list)
#
# Migration to a new VPS: `./backup.sh --lean`, copy the tarball, on the new
# box clone the repo + pnpm install/ui:build/build, `--restore` the tarball,
# recreate workspace symlink targets, re-add NPM proxy hosts + certs, repoint
# DNS A records, then `./pull.sh --restart-only`. Caches rebuild on first run.

set -euo pipefail

TIMESTAMP=$(date -u +%Y-%m-%dT%H-%M-%SZ)
DEFAULT_OUT="/root/backups/openclaw-${TIMESTAMP}.tar.gz"

OUT="$DEFAULT_OUT"
INCLUDE_NPM=0
INCLUDE_WS=0
LEAN=0
RESTORE_FROM=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)                OUT="$2"; shift 2 ;;
    --lean)               LEAN=1; shift ;;
    --include-npm)        INCLUDE_NPM=1; shift ;;
    --include-workspaces) INCLUDE_WS=1; shift ;;
    --restore)            RESTORE_FROM="$2"; shift 2 ;;
    -h|--help)            grep -E '^# ' "$0" | sed 's/^# \?//'; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
[[ $LEAN -eq 1 ]] && OUT="${OUT/openclaw-/openclaw-lean-}"

log()  { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
warn() { printf '\033[1;33m! %s\033[0m\n' "$*"; }

# ----- restore mode -----
if [[ -n "$RESTORE_FROM" ]]; then
  [[ -f "$RESTORE_FROM" ]] || { echo "not found: $RESTORE_FROM" >&2; exit 1; }
  log "RESTORE from $RESTORE_FROM"
  echo "This extracts the archive to / (overwriting existing OpenClaw state)."
  read -r -p "Stop all gateways and proceed? [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]] || { echo "aborted"; exit 0; }

  # Stop running gateways so their files aren't mid-write
  pkill -9 -f "node.*scripts/run-node.mjs gateway run" 2>/dev/null || true
  pkill -9 -f "openclaw-gateway" 2>/dev/null || true
  for _ in {1..15}; do
    pgrep -f "scripts/run-node.mjs gateway run" >/dev/null 2>&1 || break
    sleep 1
  done

  tar -xzpf "$RESTORE_FROM" -C / --numeric-owner
  echo
  echo "Restore complete. Run ./pull.sh --restart-only to bring gateways back up."
  exit 0
fi

# ----- backup mode -----

mkdir -p "$(dirname "$OUT")"
WORK=$(mktemp -d)
trap "rm -rf '$WORK'" EXIT

# Manifest: what we're including, plus meta info
log "preparing $OUT"
{
  echo "OpenClaw backup created $TIMESTAMP"
  echo "Host: $(hostname -f 2>/dev/null || hostname)"
  echo "Repo: $(cd /root/esystems/abokiclaw && git log -1 --pretty='%H %s')"
  echo "Repo branch: $(cd /root/esystems/abokiclaw && git branch --show-current)"
  echo "Repo dirty? : $(cd /root/esystems/abokiclaw && git status --short | head -10 || true)"
  echo "Gateway PIDs: $(pgrep -af openclaw-gateway | head)"
  echo "lean = $LEAN  include-npm = $INCLUDE_NPM  include-workspaces = $INCLUDE_WS"
  echo "Fleet: $(ls -d /root/.openclaw-* 2>/dev/null | sed 's|/root/.openclaw-||' | tr '\n' ' ')"
} > "$WORK/MANIFEST.txt"

# Build the tar list. Use absolute paths; tar will store them as relative.
LIST=()

# Every per-agent gateway home, auto-discovered. The legacy combined
# /root/.openclaw home (pre-split, unused) is large dead weight — include it
# only in a full backup, never in --lean (migration) snapshots.
for HOME_DIR in /root/.openclaw-*; do
  [[ -d "$HOME_DIR" ]] && LIST+=("$HOME_DIR")
done
if [[ $LEAN -eq 0 && -d /root/.openclaw ]]; then
  LIST+=(/root/.openclaw)
fi

# Gemini CLI shared state
[[ -d /root/.gemini ]] && LIST+=(/root/.gemini)

# NPM (HTTPS termination). nginx-proxy-manager uses HOST BIND MOUNTS, not
# docker volumes — discover the real source dirs from the container itself
# (.../data holds the SQLite db + proxy_host nginx confs; .../letsencrypt
# holds the issued *bot.esys.ng certs). Fall back to the known path.
if [[ $INCLUDE_NPM -eq 1 ]]; then
  NPM_ROOT="/root/esystems/esystems-npm"
  if [[ -d "$NPM_ROOT" ]]; then
    # Compose root holds data/ (SQLite + proxy_host confs) and letsencrypt/
    # (issued *bot.esys.ng certs) — the actual container bind sources.
    LIST+=("$NPM_ROOT")
  else
    # Discover bind sources straight from the container as a fallback.
    if command -v docker >/dev/null 2>&1 && docker inspect nginx-proxy-manager >/dev/null 2>&1; then
      while IFS= read -r src; do
        [[ -n "$src" && -d "$src" ]] && LIST+=("$src")
      done < <(docker inspect nginx-proxy-manager \
        --format '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}}{{"\n"}}{{end}}{{end}}' 2>/dev/null)
    else
      warn "could not locate nginx-proxy-manager data — skipping NPM"
    fi
  fi
fi

# Workspaces (symlink targets) — usually backed up separately by the user
if [[ $INCLUDE_WS -eq 1 ]]; then
  for WS in /root/esystems/sufuri-core /root/esystems/sufuri-tracker /home/kano-01/esys/sufuri-tracker-app; do
    [[ -e "$WS" ]] && LIST+=("$WS")
  done
fi

if [[ ${#LIST[@]} -eq 0 ]]; then
  echo "nothing to back up — none of the expected paths exist." >&2
  exit 1
fi

# Excludes — never back up runtime trash that changes constantly.
EXCLUDES=(
  --exclude='*/node_modules'
  --exclude='*/.cache'
  --exclude='*/dist'
  --exclude='*.tmp'
  --exclude='*/logs/*.log'
  --exclude='*/log'
)

# --lean: also drop the big re-downloadable caches. pnpm install + the first
# gateway start rebuild plugin-runtime-deps and the per-home npm cache, so
# they never need to travel to a new VPS (~4x smaller archive).
if [[ $LEAN -eq 1 ]]; then
  EXCLUDES+=(
    --exclude='*/.openclaw/plugin-runtime-deps'
    --exclude='*/.openclaw/npm'
    --exclude='*/.openclaw/canvas'
  )
fi

log "writing tarball (${#LIST[@]} root paths)"
# chmod FIRST so the token-bearing archive is never world-readable, even if
# tar exits non-zero. Live session logs are append-only and may change mid-read;
# that only warrants a warning, so tolerate tar's "file changed" exit (1) and
# ignore vanished files. A real failure (exit >=2) still aborts.
umask 077
: > "$OUT"; chmod 600 "$OUT"
set +e
tar -czpf "$OUT" \
  --acls --xattrs --numeric-owner \
  --warning=no-file-changed --ignore-failed-read \
  -C "$WORK" MANIFEST.txt \
  "${EXCLUDES[@]}" \
  "${LIST[@]}"
TAR_RC=$?
set -e
if [[ $TAR_RC -ge 2 ]]; then
  echo "tar failed (exit $TAR_RC)" >&2; exit 1
fi
[[ $TAR_RC -eq 1 ]] && warn "tar: some files changed during read (live sessions) — snapshot still usable"
chmod 600 "$OUT"

log "done"
ls -lh "$OUT"
echo
echo "Verify contents with: tar -tzf $OUT | head -40"
echo "Restore later with:    ./backup.sh --restore $OUT"
