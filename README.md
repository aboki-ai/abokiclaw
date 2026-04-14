# 🦞 abokiclaw

**abokiclaw** is a personal fork of [openclaw/openclaw](https://github.com/openclaw/openclaw) — a personal AI assistant that runs on your own devices and answers you on the channels you already use (WhatsApp, Telegram, Slack, Discord, Signal, iMessage, Teams, Matrix, and more).

This fork is a **surface rebrand** of upstream openclaw. The codebase — workspace package names (`@openclaw/*`), environment variables (`OPENCLAW_*`), state directory (`~/.openclaw/`), and most internal identifiers — is kept identical to upstream so that pulling updates from openclaw is low-friction. Only the user-facing bits are renamed:

| Area | upstream | abokiclaw |
|---|---|---|
| npm package name | `openclaw` | `abokiclaw` |
| CLI command | `openclaw` | `abokiclaw` |
| Fly.io app name | `openclaw` | `abokiclaw` |
| Appcast channel title | OpenClaw | abokiclaw |

Everything else (env vars, config dir, internal packages, branding in logs/UI strings, Swift module names, etc.) is still `openclaw`.

---

## Requirements

- **Node** 22.16+ (24 recommended)
- **pnpm** 10+
- macOS, Linux, or Windows (WSL2)

## Build from source

```bash
git clone https://github.com/manniru/abokiclaw.git
cd abokiclaw
pnpm install
pnpm ui:build
pnpm build
```

The built output lands in `dist/`. After that you can invoke the CLI via:

```bash
pnpm abokiclaw --help
# or, after `pnpm link --global`:
abokiclaw --help
```

## Onboarding & running

Follow the same onboarding flow as upstream:

```bash
pnpm abokiclaw onboard --install-daemon
pnpm gateway:watch
```

Refer to the [upstream docs](https://github.com/openclaw/openclaw/tree/main/docs) for channel setup, configuration, and operations — everything applies to this fork.

## Keeping this fork in sync with upstream

The repo is configured with two remotes:

- `origin` → `https://github.com/manniru/abokiclaw.git` (your fork)
- `upstream` → `https://github.com/openclaw/openclaw.git` (source project)

To pull the latest openclaw changes into abokiclaw:

```bash
git fetch upstream
git merge upstream/main

# Conflicts will typically only appear in the handful of rebranded files:
#   package.json, README.md, fly.toml, appcast.xml
# In conflicts: keep the abokiclaw-renamed versions and take upstream for everything else.

pnpm install   # if lockfile or deps changed
pnpm build
git push origin main
```

## License

MIT — same as upstream openclaw. See [LICENSE](LICENSE).

Credit: all substantive work is by the openclaw maintainers. This fork only renames the user-facing labels.
