# 🦞 abokiclaw

**abokiclaw** is a personal fork of [openclaw/openclaw](https://github.com/openclaw/openclaw) — a personal AI assistant that runs on your own devices and answers you on the channels you already use (WhatsApp, Telegram, Slack, Discord, Signal, iMessage, Microsoft Teams, Matrix, Google Chat, and 15+ others).

This fork is a **surface rebrand** of upstream openclaw. The internal codebase — workspace package names (`@openclaw/*`), environment variables (`OPENCLAW_*`), state directory (`~/.openclaw/`), and all code identifiers — is kept identical to upstream so that pulling updates from openclaw stays low-friction. Only the user-facing labels are renamed.

| Area | upstream | abokiclaw |
|---|---|---|
| npm package name | `openclaw` | `abokiclaw` |
| CLI command (via `bin`) | `openclaw` | `abokiclaw` |
| Fly.io app name | `openclaw` | `abokiclaw` |
| Appcast channel title | OpenClaw | abokiclaw |
| Git remote (`origin`) | — | `git@github.com:manniru/abokiclaw.git` |

Everything else (env vars, config dir, internal packages, branding in logs/UI strings, Swift module names in `apps/macos/`, etc.) is still `openclaw`.

---

## Table of contents

- [Requirements](#requirements)
- [Clone this fork](#clone-this-fork)
- [Install dependencies](#install-dependencies)
- [Build from source](#build-from-source)
- [Run](#run)
- [Keeping this fork in sync with upstream](#keeping-this-fork-in-sync-with-upstream)
- [Repo layout](#repo-layout)
- [Common troubleshooting](#common-troubleshooting)
- [License](#license)

---

## Requirements

- **Node** `>=22.14.0` (24 or 25 work fine; tested with Node 25.9)
- **pnpm** `10.32.x` or newer (the `packageManager` field pins `pnpm@10.32.1`; later 10.x minors work)
- **git** 2.40+
- ~5 GB of free disk space (`node_modules` is ~1.5 GB, `dist/` is ~230 MB after build)
- Platform: macOS (tested), Linux, or Windows via WSL2

Verify your toolchain:

```bash
node --version    # must be >= 22.14.0
pnpm --version    # should be >= 10.32
git --version
```

## Clone this fork

```bash
git clone git@github.com:manniru/abokiclaw.git
cd abokiclaw
```

This repo is already configured with two git remotes:

- `origin` → `git@github.com:manniru/abokiclaw.git` (this fork)
- `upstream` → `https://github.com/openclaw/openclaw.git` (source project — shallow, depth=1)

Verify:

```bash
git remote -v
```

## Install dependencies

```bash
pnpm install
```

This takes ~2–3 minutes on a fast connection and produces a ~1.5 GB `node_modules/` directory (monorepo with 85+ workspace packages). The install also runs a few postinstall steps (bundled plugin staging, a `@whiskeysockets/baileys` patch, git hooks wiring).

If `pnpm` complains about the `packageManager` version pin, bypass it with:

```bash
COREPACK_ENABLE_STRICT=0 pnpm install
```

## Build from source

Two build steps, in order:

```bash
pnpm ui:build     # builds the control-ui bundle via Vite (~1s)
pnpm build        # main build: tsdown + plugin-sdk dts + asset copy (~2–4 min)
```

After `pnpm build` completes you should see:

```
dist/
├── index.js                        # CLI entry point
├── control-ui/                     # web UI bundle
├── plugin-sdk/                     # plugin SDK exports
├── extensions/                     # channel extensions
└── …                               # ~2600 files total, ~230 MB
```

## Run

### CLI

The CLI entry point is `openclaw.mjs` (filename kept as upstream for low-conflict merges). Invoke it directly:

```bash
node openclaw.mjs --help
# or via pnpm (uses the renamed `bin` key):
pnpm abokiclaw --help
```

If you want a global `abokiclaw` command on your `$PATH`:

```bash
pnpm link --global
abokiclaw --help
```

### Onboarding

First-time setup installs the gateway daemon and walks you through authentication and channel configuration:

```bash
pnpm abokiclaw onboard --install-daemon
```

### Dev mode

Run the gateway in watch mode (auto-restart on code changes):

```bash
pnpm gateway:watch
```

### Configuration and state

Even under the abokiclaw label, the runtime still reads/writes `~/.openclaw/` and honors `OPENCLAW_*` environment variables (this is by design — see the rebrand trade-off above).

Key env vars (from upstream docs):

| Env var | Purpose |
|---|---|
| `OPENCLAW_GATEWAY_TOKEN` | Auth token for the local gateway |
| `OPENCLAW_STATE_DIR` | Override state directory (default `~/.openclaw`) |
| `OPENCLAW_CONFIG_PATH` | Override config file path |
| `OPENCLAW_EXTENSIONS` | Comma-separated extension allowlist |
| `OPENCLAW_VARIANT` | Build variant selector |

See [`.env.example`](./.env.example) for the full list.

For the complete operations / channels / provider setup docs, refer to the [upstream documentation](https://github.com/openclaw/openclaw/tree/main/docs) — everything applies to this fork.

## Keeping this fork in sync with upstream

Pull the latest openclaw changes into abokiclaw:

```bash
git fetch upstream
git merge upstream/main

# Conflicts will typically appear only in the handful of rebranded files:
#   package.json   (name, bin, repo URLs)
#   README.md      (this file)
#   fly.toml       (app name)
#   appcast.xml    (channel title)
#
# Resolution rule:
#   - In conflicts, keep the abokiclaw versions of these 4 files
#   - For everything else, take upstream (`git checkout --theirs <path>`)

pnpm install      # if lockfile or dependencies changed
pnpm ui:build
pnpm build

git push origin main
```

If the upstream remote is still shallow and you hit pack-transfer errors, deepen the fetch:

```bash
git fetch upstream --deepen=50
# or unshallow entirely (slower):
# git fetch upstream --unshallow
```

If GitHub closes the connection mid-fetch (large repo over HTTP/2), retry with HTTP/1.1:

```bash
git -c http.version=HTTP/1.1 -c http.postBuffer=524288000 fetch upstream
```

## Repo layout

```
abokiclaw/
├── openclaw.mjs                  # CLI entry — invoked by `abokiclaw` bin
├── package.json                  # root, name="abokiclaw", bin=abokiclaw→openclaw.mjs
├── pnpm-workspace.yaml           # workspace definition
├── src/                          # core TypeScript source
├── packages/
│   ├── plugin-sdk/               # @openclaw/plugin-sdk (not renamed)
│   ├── memory-host-sdk/          # @openclaw/memory-host-sdk
│   └── plugin-package-contract/
├── extensions/                   # 80+ channel/tool extensions (whatsapp, telegram, discord, …)
├── ui/                           # control-ui frontend source (Vite)
├── apps/                         # platform apps (macos Swift, ios, android)
├── skills/                       # agent skill definitions
├── scripts/                      # build and ops scripts
├── docs/                         # upstream documentation
├── test/                         # tests
├── Dockerfile                    # container build
├── docker-compose.yml            # compose stack
├── fly.toml                      # Fly.io deploy (app = "abokiclaw")
├── appcast.xml                   # Sparkle auto-update manifest
└── dist/                         # build output (gitignored)
```

## Common troubleshooting

**`pnpm install` fails on macOS with native build errors**
→ Install Xcode Command Line Tools: `xcode-select --install`.

**Build fails with "Cannot find module '@openclaw/…'"**
→ You renamed a workspace package by accident. This fork leaves `@openclaw/*` names intact. Check `packages/*/package.json` and `extensions/*/package.json`.

**Gateway can't find its state / config**
→ By design it still uses `~/.openclaw/`. Don't move state unless you also change `OPENCLAW_STATE_DIR`.

**Upstream merge produces thousands of conflicts**
→ You probably renamed env vars or `~/.openclaw/` paths in source. Revert those — the rebrand is intentionally kept to 4 files.

**Slow `git fetch upstream`**
→ Repo is ~150 MB over the wire. Use shallow fetch, or keep the existing `--depth=1` clone. See the sync section above.

## License

MIT — same as upstream openclaw. See [LICENSE](./LICENSE).

**Credit:** all substantive work is by the [openclaw](https://github.com/openclaw/openclaw) maintainers. This fork only renames the user-facing labels.
