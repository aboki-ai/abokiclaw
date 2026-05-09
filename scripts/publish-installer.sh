#!/usr/bin/env bash
# publish-installer.sh — upload install.sh to the abokiclaw.esys.ng web server.
#
# This is a thin convenience wrapper. Configure the remote target via env vars
# (typically in your shell profile or as a `.env.publish` file).
#
# Required env:
#   PUBLISH_HOST    SSH host of the web server (e.g. user@abokiclaw.esys.ng)
#   PUBLISH_PATH    web-root path where install.sh should land
#                   (e.g. /var/www/abokiclaw.esys.ng/install.sh)
#
# Optional env:
#   PUBLISH_KEY     path to ssh private key (overrides default)
#   PUBLISH_PRE_CMD shell command to run on the host BEFORE upload
#                   (e.g. mkdir -p the target dir; chown to webserver)
#   PUBLISH_POST_CMD shell command to run on the host AFTER upload
#                    (e.g. chmod 644, restart reverse proxy)
#
# Usage:
#   ./scripts/publish-installer.sh
#   ./scripts/publish-installer.sh --dry-run

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SRC="$REPO_DIR/install.sh"

# Source .env.publish if present (kept out of git via .gitignore)
if [[ -f "$REPO_DIR/.env.publish" ]]; then
  # shellcheck disable=SC1091
  source "$REPO_DIR/.env.publish"
fi

DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

if [[ ! -f "$SRC" ]]; then
  echo "install.sh not found at $SRC" >&2
  exit 1
fi

if [[ -z "${PUBLISH_HOST:-}" || -z "${PUBLISH_PATH:-}" ]]; then
  cat >&2 <<EOF
ERROR: PUBLISH_HOST and PUBLISH_PATH must be set.

Quickstart — copy this into a new file at the repo root called .env.publish
(it is git-ignored):

  PUBLISH_HOST="user@abokiclaw.esys.ng"
  PUBLISH_PATH="/var/www/abokiclaw.esys.ng/install.sh"
  # Optional:
  # PUBLISH_KEY="\$HOME/.ssh/id_ed25519"
  # PUBLISH_PRE_CMD="sudo mkdir -p /var/www/abokiclaw.esys.ng"
  # PUBLISH_POST_CMD="sudo chmod 644 /var/www/abokiclaw.esys.ng/install.sh"

Then re-run: ./scripts/publish-installer.sh
EOF
  exit 2
fi

SSH_OPTS=("-4" "-o" "ServerAliveInterval=15")
[[ -n "${PUBLISH_KEY:-}" ]] && SSH_OPTS+=("-i" "$PUBLISH_KEY")

run() { if [[ $DRY_RUN -eq 1 ]]; then echo "  [dry-run] $*"; else eval "$@"; fi; }

echo "publishing install.sh -> $PUBLISH_HOST:$PUBLISH_PATH"

if [[ -n "${PUBLISH_PRE_CMD:-}" ]]; then
  echo "pre-cmd: $PUBLISH_PRE_CMD"
  run ssh "${SSH_OPTS[@]}" "$PUBLISH_HOST" "$PUBLISH_PRE_CMD"
fi

run scp "${SSH_OPTS[@]}" "$SRC" "${PUBLISH_HOST}:${PUBLISH_PATH}"

if [[ -n "${PUBLISH_POST_CMD:-}" ]]; then
  echo "post-cmd: $PUBLISH_POST_CMD"
  run ssh "${SSH_OPTS[@]}" "$PUBLISH_HOST" "$PUBLISH_POST_CMD"
fi

echo "done — verify with:"
echo "  curl -sI https://abokiclaw.esys.ng/install.sh | head -5"
echo "  curl -fsSL https://abokiclaw.esys.ng/install.sh | head -10"
