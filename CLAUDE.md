# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Fork context — read this first

This repo is **abokiclaw**, a surface-rebrand fork of [openclaw/openclaw](https://github.com/openclaw/openclaw).
The substantive maintainer guide is in `AGENTS.md` (kept byte-identical to upstream so merges stay clean).
The overrides below take precedence over `AGENTS.md` whenever they conflict.

### Remotes & repo identity
- `origin` = `git@github.com:manniru/abokiclaw.git` (private fork, owned by manniru)
- `upstream` = `https://github.com/openclaw/openclaw.git` (read-only source, fully unshallowed)
- `gh` queries: use `repo:manniru/abokiclaw`, not `repo:openclaw/openclaw`

### Rebrand scope — exact divergence from upstream

There are exactly **27 files** that differ between this fork and `upstream/main`. Verify any time with:

```bash
git fetch upstream
git diff --name-status "$(git merge-base HEAD upstream/main)..HEAD"
# Note: comparing against the merge-base avoids false positives from
# unmerged upstream commits. `git diff upstream/main..HEAD` will look
# inflated whenever upstream has advanced since your last merge.
```

The expected list, by category:

**1. Top-level metadata (4 files)** — branding identifiers
- `package.json` — `name: abokiclaw`, `bin.abokiclaw`, repo URLs, **plus** `abokiclaw` and
  `abokiclaw:rpc` pnpm script aliases (so `pnpm abokiclaw onboard` works as well as `pnpm openclaw …`).
  **Take upstream's `version` bump on merge.**
- `README.md` — abokiclaw-branded content + sync workflow docs
- `fly.toml` — `app = "abokiclaw"`
- `appcast.xml` — channel title

**2. User-visible UI labels (4 files)** — strings shown in the browser
- `ui/index.html` — `<title>AbokiClaw Control</title>` (browser tab)
- `ui/src/ui/views/login-gate.ts` — login screen logo `alt` + title
- `ui/src/ui/components/dashboard-header.ts` — breadcrumb root link text
- `ui/src/ui/app-render.ts` — sidebar brand logo `alt` + title (2 spots)

**3. UI theme assets (2 files)** — visual brand
- `ui/src/styles/base.css` — default theme accent changed red → green:
  - dark `:root` (lines 36–94): `#ff5c5c` → `#22c55e`, hover `#ff7070` → `#4ade80`, matching rgba()
  - light `:root[data-theme-mode="light"]` (lines 152–191): `#dc2626` → `#16a34a`, hover `#ef4444` → `#22c55e`
  - `--destructive`/`--danger` deliberately kept red — do not touch on merge
  - other themes (`openknot`, `dash`) keep their own palettes
- `ui/public/favicon.svg` — green-themed robot icon (replaces red lobster)

**4. Core source (8 files)** — fork-recognition shims + CLI banner/wizard rebrand
- `src/infra/openclaw-root.ts` — adds `"abokiclaw"` to `CORE_PACKAGE_NAMES` (alongside `"openclaw"`)
  so the runtime recognizes our package name as a core install. **One-line change**, do not regenerate.
- `src/version.ts` — same shim for version resolution: `CORE_PACKAGE_NAME = "openclaw"` →
  `CORE_PACKAGE_NAMES = new Set(["openclaw", "abokiclaw"])`, plus the corresponding `.has()` check.
  Without this, the runtime reads version as `0.0.0` from a `package.json` named `abokiclaw`, and
  the version-mismatch guard refuses to start the gateway against a config last written by upstream.
- `src/cli/banner.ts` — title constant `"🦞 AbokiClaw"`, OPENCLAW pixel-art removed (kept border bars),
  brand label `"🦞 ABOKICLAW 🦞"`.
- `src/cli/banner.test.ts` — 3 test expectations updated to match the new banner strings.
- `src/cli/tagline.ts` — `DEFAULT_TAGLINE = "All your chats, one AbokiClaw."`. Only one line touched;
  the rest of the tagline pool is left as upstream.
- `src/commands/onboard-helpers.ts` — `printWizardHeader` had a duplicate copy of the OPENCLAW pixel-art
  (separate from `banner.ts`); same simplification applied.
- `src/wizard/setup.ts` — `prompter.intro("AbokiClaw setup")` (one line, line 186).
- `src/wizard/setup.security-note.ts` — security disclaimer prose (4 "OpenClaw" → "AbokiClaw") and
  the two CLI command examples (`openclaw security audit …` → `abokiclaw security audit …`).
  Keep the opening "AbokiClaw is a fork of openclaw…" framing on upstream merges so credit stays visible.

**Note:** deeper "OpenClaw" / "openclaw" mentions in status messages, version-mismatch warnings, internal
log prefixes, and error-recovery hints are deliberately left untouched. The banner + wizard surface is the
only place a new user notices the product name on first run; chasing every internal mention would 5–10×
the merge-conflict surface for no real branding gain.

**5. Fork-only files (9 files)** — never in upstream, no conflict possible
- `CLAUDE.md` — this file. Upstream ships `CLAUDE.md` as a symlink to `AGENTS.md`; ours is a real
  regular file, so `git diff` reports it as a **type change (`T`)**, not a content modification.
- `pull.sh` — deploy script for the multi-gateway server. Fleet is whatever is
  listed in its `GATEWAYS=()` array (the source of truth — do not enumerate elsewhere)
- `sync-mac.sh` — Mac-local sync script (this machine): fetch+merge+install+build+bounce LaunchAgent+push
- `new-agent.sh` — provisions a new isolated openclaw gateway on a deploy VM
- `backup.sh` — deploy-server state backup script (supports `--lean` migration mode)
- `skills/create-agent/SKILL.md` + `skills/create-agent/provision-agent.sh` — fork-only skill that
  provisions new gateways from chat (added on the deploy server)
- `install.sh` — public one-liner installer served at `https://abokiclaw.esys.ng/install.sh`. **Note:**
  upstream has its own `scripts/install.sh` (~90 KB, npm-based). Ours is at the repo root, ~290 lines,
  and clones+builds from source. Different file paths, no conflict.
- `scripts/publish-installer.sh` — uploads `install.sh` to the abokiclaw.esys.ng web server. Reads
  config from `.env.publish` (kept out of git via `.git/info/exclude`).

**Everything else is deliberately identical to upstream** so merges stay cheap: env vars (`OPENCLAW_*`,
~1170 files), state dir (`~/.openclaw/`, ~270 files), workspace package names (`@openclaw/*`, 85+ packages),
CLI entry script (`openclaw.mjs`), Swift modules, internal identifiers, deeper UI strings (system messages,
tool prefixes, talk avatars, i18n locale bundles), the favicon-32.png / apple-touch-icon.png / favicon.ico
raster fallbacks, Dockerfile, Mac LaunchAgent path management. **Do not rename or restyle anything outside
the 27 files above** without first updating this list — renames there create thousands of merge conflicts
on every upstream pull and defeat the entire fork strategy.

### Local-only state outside the repo (track separately, not in git)

These exist on the user's Mac but aren't tracked here. Document them in this section if you change them:
- `~/Library/LaunchAgents/ai.openclaw.gateway.plist` — `ProgramArguments` rewritten to point at
  `/Users/mannir/esystems/abokiclaw/dist/index.js` instead of the global npm install. Backup at
  `ai.openclaw.gateway.plist.bak.<epoch>` if you ever need to revert.
- `~/.openclaw/openclaw.json` — gateway `auth.mode = "token"` and `gateway.bind = "lan"` (0.0.0.0).
  LAN bind was set to allow `pnpm abokiclaw qr` mobile-app pairing; token auth keeps it gated. To
  lock back down for localhost-only: set `gateway.bind = "loopback"` and bounce the LaunchAgent.
  Also: `channels.telegram.dmPolicy = "open"` + `allowFrom: ["*"]` (anyone can DM the bot — set
  intentionally); `agents.defaults.model.primary = "anthropic/claude-opus-4-6"` (doctor migrated
  the legacy `claude-cli/...` form). `commands.ownerAllowFrom = ["telegram:295837129"]`.
- `.git/info/exclude` — local-only ignores: conversation `/export` files (`2026-*-help-me-to-clone-this-*.txt`),
  `.playwright-mcp/`, `abokiclaw-*.png` screenshots from playwright runs, `.env.publish` (config for
  `scripts/publish-installer.sh`).

**Deploy VM** (`root@34.35.30.97`, GCP, Ubuntu 26.04, host `abokiclaw.africa-south1-a`; migrated
here from the decommissioned `kalu01`/`41.73.0.239`, which is retained as a rollback):
- Runs the full fleet — see `pull.sh` `GATEWAYS=()` for the authoritative list (do not hardcode
  a count; it grows as agents are imported). Each invocation
  needs `OPENCLAW_HOME=/root/.openclaw-<name> OPENCLAW_ALLOW_ROOT=1 GEMINI_CLI_TRUST_WORKSPACE=true`.
- `/etc/systemd/system/openclaw-gateways.service` — oneshot unit, `ExecStart=pull.sh --restart-only`,
  enabled; the reboot-recovery path (the VM wipes `/tmp`, killing gateway logs/processes).
- `google-cloud-service-account.json` at repo root — DNS-admin secret, `chmod 600`, git-excluded via
  `.git/info/exclude`. Used by the `create-agent` skill and DNS repointing.
- `/root/esystems/esystems-npm/` — nginx-proxy-manager compose + data + letsencrypt (host bind
  mounts, NOT docker volumes); `backup.sh --include-npm` captures it.
- **8G swapfile is mandatory** (`/swapfile`, in `/etc/fstab`, `vm.swappiness=30`). ~7.7G RAM;
  with ~10 gateways resident (~0.5G each) a `tsdown`/`pnpm build` is OOM-killed (SIGKILL) —
  and since every stale-dist `openclaw` call auto-rebuilds, that wedges all CLI ops. Check
  `swapon --show` before any build or migration.
- **SSH is currently password auth** — hardening (key-only, rotate password + the SA key that was
  transferred over password SSH) is an open security to-do; see README *Security posture*.
- Full deploy + VM-migration runbook: `README.md` (Multi-gateway deployment section).

### Upstream sync workflow — overrides AGENTS.md "no merge commits on main"
The "main: no merge commits; rebase on latest origin/main" rule in `AGENTS.md` applies to openclaw
maintainers, not this fork. This fork's sync model **is** merge commits.

**On this Mac, run:**
```bash
./sync-mac.sh           # full pipeline: fetch+merge+install+build+bounce LaunchAgent+push
./sync-mac.sh --check   # just fetch and show new-commit count, no changes
./sync-mac.sh --no-push  # local-only: skip the push to origin
```

`sync-mac.sh` automates the keep-ours-on-conflict policy for all 27 fork files. **Special case:
`package.json` is taken from upstream wholesale, then our 4 fork fields (name, description, repo
URLs, `bin.abokiclaw`) are spliced back in.** The old strategy (keep ours + graft only `version`)
caused dependency drift on large merges — see commit `b1ef40a89f` where a stale `patchedDependencies`
entry broke `pnpm install`. It aborts on unexpected conflicts and tells you
what to do.

**Manual fallback** (if the script breaks):
```bash
git fetch upstream
git merge upstream/main
# Conflicts appear only in the rebrand files listed above (typically just
# package.json + README.md + occasional ui/* hits when upstream restyles).
# Resolution rule: keep ours for those files, take upstream for everything
# else. Special case: in package.json, take upstream's `version` bump.
pnpm install                       # if lockfile changed
pnpm ui:build && pnpm build
launchctl kickstart -k gui/$UID/ai.openclaw.gateway   # bounce daemon
GIT_SSH_COMMAND="ssh -4" git push origin main

# Re-confirm divergence list after the merge:
git diff --name-status upstream/main..HEAD
# If a file shows up here that isn't in the table above, decide intentionally:
# either revert the change (take upstream) or add it to the table.
```

There's also `pull.sh` in the repo for the deploy server (fleet defined in its `GATEWAYS=()`
array). That script calls `git pull --rebase origin main` (not upstream merge) and then rebuilds +
restarts via `nohup`. Use `./pull.sh --upstream` on the deploy server to also merge upstream/main
during a sync. Full deploy/runbook + the VM-migration playbook live in `README.md`.

### Not applicable to this fork — skip when AGENTS.md references them
- Maintainer skills: `$openclaw-pr-maintainer`, `$openclaw-release-maintainer`, `$openclaw-ghsa-maintainer`,
  `$openclaw-parallels-smoke`, `parallels-discord-roundtrip`
- Maintainer tooling: `scripts/committer`, `pnpm ci:full-release`, `/landpr` (`~/.codex/prompts/landpr.md`)
- CI infra: Blacksmith / Testbox / Crabbox runners — broad gates run locally only
- Maintainer references: "Peter", "Shadow / @thewilloftheshadow", `@codex` / `@openclaw` / `@clawsweeper` /
  `@steipete` attribution rules
- Releases: npm publish, version bumps, appcast updates, GHSA workflows — this fork does not release
- ClawSweeper hook protocol; the auto-symlink rule for *new subtree* `AGENTS.md` files
- Private docs: the `openclaw/maintainers` repo

### Naming override (overrides AGENTS.md line ~130)
- User-facing docs originating in this fork: prefer **abokiclaw**
- The installed CLI command: `abokiclaw`
- Everything else (logs, env vars, state paths, package names): leave as `openclaw`

### Local environment quirks
- **Push to github.com SSH fails with "Can't assign requested address"** on this Mac (broken IPv6 routing).
  Always prefix with `GIT_SSH_COMMAND="ssh -4"` for `git push`/`git fetch`.
- **Commit authorship**: do **not** add `Co-Authored-By: Claude…` trailers. The user wants only
  `manniru@gmail.com` as commit author.
- **Conversation export files** (`2026-*-help-me-to-clone-this-*.txt`) are auto-staged by `/export`;
  they are kept out of git via `.git/info/exclude`, not `.gitignore`.

---

For everything else — architecture boundaries, build/test/lint commands, plugin SDK rules, code style,
gates, security — read `AGENTS.md`.
