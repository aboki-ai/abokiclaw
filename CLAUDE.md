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

### Rebrand scope — only 8 files diverge from upstream

Top-level metadata:
- `package.json` — `name: abokiclaw`, `bin.abokiclaw`, repo URLs (take upstream's `version` bump on merge)
- `README.md` — abokiclaw branding
- `fly.toml` — `app = "abokiclaw"`
- `appcast.xml` — channel title

User-visible UI labels (control-ui, served at `http://<gateway>/chat?session=…`):
- `ui/index.html` — `<title>AbokiClaw Control</title>` (browser tab)
- `ui/src/ui/views/login-gate.ts` — login screen logo `alt` + title
- `ui/src/ui/components/dashboard-header.ts` — breadcrumb root link text
- `ui/src/ui/app-render.ts` — sidebar brand logo `alt` + title

Everything else is **deliberately identical to upstream**: env vars (`OPENCLAW_*`, ~1170 files), state dir
(`~/.openclaw/`, ~270 files), workspace package names (`@openclaw/*`, 85+ packages), CLI entry script
(`openclaw.mjs`), Swift modules, internal identifiers, deeper UI strings (system messages, tool prefixes,
talk avatars, locale files). **Do not rename them.** Renaming creates thousands of merge conflicts on every
upstream pull, defeating the entire fork strategy.

### Upstream sync workflow — overrides AGENTS.md "no merge commits on main"
The "main: no merge commits; rebase on latest origin/main" rule in `AGENTS.md` applies to openclaw
maintainers, not this fork. This fork's sync model **is** merge commits:

```bash
git fetch upstream
git merge upstream/main
# Conflicts appear only in the 4 rebrand files above.
# Keep ours, except take upstream's `version` bump in package.json.
pnpm install                       # if lockfile changed
pnpm ui:build && pnpm build
GIT_SSH_COMMAND="ssh -4" git push origin main
```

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
