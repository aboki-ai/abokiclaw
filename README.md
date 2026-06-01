# 🦞 abokiclaw

> [!IMPORTANT]
> ### Announcing the Open-Sourcing of the Aboki AI Stack
> **Celebrating 20 Years of Building Aboki AI — June 1, 2006 to June 1, 2026**
> 
> Today, June 1, 2026, marks a milestone two decades in the making. We are proud to announce that Brilliant Esystems Limited is open-sourcing AbokiClaw, the first component in a phased release of the complete Aboki AI ecosystem. Over the coming months, we will progressively open-source the remaining Aboki AI systems and modules to the public, including:
> 
> * **Aboki Mobile App**
> * **WhatsApp Chatbot**
> * **Telegram Chatbot**
> * **SMS Gateway**
> * **RCS Messaging System**
> * **Aboki IVR (Interactive Voice Response)**
> * **Aboki AVR (Automated Voice Response)**
> 
> This release is our way of giving back to the global developer community and celebrating 20 years of innovation in intelligent automation.
> 
> #### Where It All Began
> Our journey started on June 1, 2006, with the development of **MannirMacro** — a program capable of generating automation scripts based on user activity, such as mouse movements, menu navigation, and tab selection. MannirMacro was inspired by WinMacro, an early Windows macro recorder and player developed by S. Senthil Kumar. WinMacro captured mouse movements, clicks, and keyboard input using Windows hooking mechanisms — rather than recording video — and replayed those actions to automate repetitive tasks, producing exceptionally small macro files in the process.
> 
> From that foundation, we set out on a long-term mission: to build a system capable of observing user behavior and automating tasks intelligently and autonomously. What began as simple input recording has, over twenty years, evolved into a comprehensive agentic platform.
> 
> #### Why We Are Open-Sourcing Now
> In recent years, the technology landscape has shifted dramatically. Many AI companies now release autonomous AI agents powered by large language models (LLMs) to handle complex tasks. The emergence of frameworks such as OpenClaw has made building AI agents and automation pipelines more accessible than ever.
> 
> In light of these advances, we have made the decision to open-source the entire Aboki AI stack — including all repositories, systems, and supporting infrastructure — to the public. Our goal is simple: to help humanity by democratizing access to intelligent automation.
> 
> #### About the Aboki Ecosystem
> The Aboki project is maintained and developed by **Brilliant Esystems Limited**, under our Research & Development Department. Our vision is to build a complete agentic ecosystem — named **Aboki** — that can integrate seamlessly with any user's social media and communication platforms, connect to the metaverse, and power the creation and deployment of intelligent NPCs (Non-Player Characters) that users can interact with naturally.
> 
> Our mission is to make AI agents accessible to everyone. With Aboki, anyone can build, create, develop, and deploy their own AI agent. These agents can connect across a wide range of channels, including:
> 
> * SMS
> * WhatsApp
> * Telegram
> * IVR & Voice Calls
> * RCS Messaging
> * And many more — wherever your users are
> 
> Aboki agents are designed to be omnipresent and modular, with dedicated components such as:
> 
> * **Agentic Finance** — intelligent financial services and automation
> * **Agentic Marketplace** — a platform for discovering, sharing, and monetizing AI agents
> * **Agentic Commerce** — automated, agent-driven commerce and transactions
> 
> …with more modules planned as the ecosystem grows.
> 
> #### Join Us
> We warmly invite developers, contributors, partners, and investors to be part of this journey. Whether you want to contribute code, build on the Aboki platform, or explore investment and partnership opportunities, we would love to hear from you.
> 
> 📧 **Email**: brilliantesystems@gmail.com
> 
> *Together, let's build the future of AI agents — for everyone.*
> 
> — **The Aboki AI Team, Brilliant Esystems Limited**

---
**abokiclaw** is a personal fork of [openclaw/openclaw](https://github.com/openclaw/openclaw) — a personal AI assistant that runs on your own devices and answers you on the channels you already use (WhatsApp, Telegram, Slack, Discord, Signal, iMessage, Microsoft Teams, Matrix, Google Chat, and 15+ others).

This fork is a **surface rebrand** of upstream openclaw. The internal codebase — workspace package names (`@openclaw/*`), environment variables (`OPENCLAW_*`), state directory (`~/.openclaw/`), and all code identifiers — is kept identical to upstream so that pulling updates from openclaw stays low-friction. Only the user-facing labels are renamed.

| Area                    | upstream   | abokiclaw                              |
| ----------------------- | ---------- | -------------------------------------- |
| npm package name        | `openclaw` | `abokiclaw`                            |
| CLI command (via `bin`) | `openclaw` | `abokiclaw`                            |
| Fly.io app name         | `openclaw` | `abokiclaw`                            |
| Appcast channel title   | OpenClaw   | abokiclaw                              |
| Git remote (`origin`)   | —          | `git@github.com:manniru/abokiclaw.git` |

Everything else (env vars, config dir, internal packages, branding in logs/UI strings, Swift module names in `apps/macos/`, etc.) is still `openclaw`. The exact, file-by-file divergence from upstream is documented in [`CLAUDE.md`](./CLAUDE.md).

---

## Table of contents

- [Two ways this repo is used](#two-ways-this-repo-is-used)
- [Requirements](#requirements)
- [Clone, install, build](#clone-install-build)
- [Run a single gateway (dev / Mac)](#run-a-single-gateway-dev--mac)
- [Multi-gateway deployment (the GCP VM)](#multi-gateway-deployment-the-gcp-vm)
  - [Architecture](#architecture)
  - [The operational scripts](#the-operational-scripts)
  - [Provisioning a new agent](#provisioning-a-new-agent)
  - [The `create-agent` skill (provision by chat)](#the-create-agent-skill-provision-by-chat)
  - [Reboot persistence (systemd)](#reboot-persistence-systemd)
  - [Public HTTPS via nginx-proxy-manager](#public-https-via-nginx-proxy-manager)
  - [Google Cloud DNS automation](#google-cloud-dns-automation)
  - [The AI model: DeepSeek](#the-ai-model-deepseek)
  - [Per-gateway config invariants](#per-gateway-config-invariants)
  - [Backups](#backups)
- [Keeping this fork in sync with upstream](#keeping-this-fork-in-sync-with-upstream)
- [Repo layout](#repo-layout)
- [Troubleshooting](#troubleshooting)
- [Security posture](#security-posture)
- [License](#license)

---

## Two ways this repo is used

1. **Single gateway, dev / Mac** — clone, build, `pnpm openclaw …`. State in `~/.openclaw/`. This is upstream's normal model and what the _Run a single gateway_ section covers.
2. **Multi-gateway deploy VM** (`root@34.35.30.97`, GCP, Ubuntu 26.04, host `abokiclaw.africa-south1-a`) — many fully isolated gateways side by side, each its own `OPENCLAW_HOME`, port, bot, HTTPS subdomain, workspace. Orchestrated by the fork-only scripts (`pull.sh`, `new-agent.sh`, `backup.sh`) and the `create-agent` skill. This is the _Multi-gateway deployment_ section and is the bulk of this README. (The prior host `kalu01` / `41.73.0.239` was decommissioned during the GCP migration and kept only as a rollback window.)

---

## Requirements

- **Node** `>= 22.14.0` (tested on 24.x; the deploy VM runs 24.12.0)
- **pnpm** `10.32.x`+ (the deploy VM runs 11.1.0; `packageManager` pins a 10.x — bypass strictness with `COREPACK_ENABLE_STRICT=0` if needed)
- **git** 2.40+
- ~5 GB free disk (`node_modules` ~1.5 GB, `dist/` ~230 MB)
- Platform: macOS, Linux, or Windows/WSL2

---

## Clone, install, build

```bash
git clone git@github.com:manniru/abokiclaw.git
cd abokiclaw

# remotes are preconfigured:
#   origin   -> git@github.com:manniru/abokiclaw.git   (this fork)
#   upstream -> https://github.com/openclaw/openclaw.git (read-only source)

pnpm install                       # ~1–3 min; runs postinstall plugin staging
pnpm ui:build                      # control-ui bundle (Vite) -> dist/control-ui/
pnpm build                         # main build (tsdown + plugin-sdk dts) ~2–4 min
```

Build order matters: `ui:build` **before** `build`. If a gateway ever logs
`Control UI assets not found`, run `pnpm ui:build` again — `dist/control-ui/`
can get cleaned by an aggressive `pnpm build`.

---

## Run a single gateway (dev / Mac)

```bash
node openclaw.mjs --help          # CLI entry (filename kept as upstream)
pnpm abokiclaw --help             # via the renamed bin
pnpm openclaw --help              # the underlying script name also works
pnpm abokiclaw onboard            # guided first-run setup
pnpm gateway:watch                # gateway in watch mode (dev)
```

State + config live in `~/.openclaw/` and honor `OPENCLAW_*` env vars (by
design — see the rebrand trade-off above).

On the **Mac** the upstream sync is automated by `./sync-mac.sh` (fetch +
merge + install + build + bounce the `ai.openclaw.gateway` LaunchAgent +
push). See `CLAUDE.md` for the Mac-specific LaunchAgent / `ssh -4` details.

---

## Multi-gateway deployment (the GCP VM)

> **Current deploy host:** `root@34.35.30.97` (GCP, Ubuntu 26.04, hostname
> `abokiclaw.africa-south1-a`). SSH is currently **password auth** — see
> _Security posture_ for the hardening to-do. Migrated here from the old
> `kalu01` / `41.73.0.239` box (now decommissioned, retained as a rollback).

### Architecture

The deploy VM runs **N isolated OpenClaw gateways**, one per "agent". Each is
completely independent — separate config, sessions, memory, paired devices,
OAuth, Telegram/WhatsApp bot, public HTTPS vhost, and workspace. They share
nothing except the single checkout they all run from and the host's
nginx-proxy-manager.

Per-agent layout:

```
/root/.openclaw-<name>/                      OPENCLAW_HOME for the agent
  └── .openclaw/                             state dir (config, sessions, …)
        ├── openclaw.json                    gateway + channel + model config
        └── agents/main/agent/auth-profiles.json   model API keys (chmod 600)
  └── workspace/                             agent workspace (symlinks to projects)
/tmp/openclaw-<name>-gateway.log             stdout log (wiped on reboot)
```

The **authoritative fleet list lives in `pull.sh`** (`GATEWAYS=()` array).
As provisioned in this deployment:

| name         | port  | channel                     | HTTPS vhost            |
| ------------ | ----- | --------------------------- | ---------------------- |
| sufuri       | 18789 | Telegram `@sufuriagentbot`  | sufuribot.esys.ng      |
| gps          | 18790 | Telegram `@gpsagentbot`     | gpsbot.esys.ng         |
| maljau       | 18791 | Telegram `@maljaubot`       | maljaubot.esys.ng      |
| abuja        | 18793 | Telegram `@abujaaibot`      | abujabot.esys.ng       |
| npay         | 18794 | Telegram `@npaybot`         | npaybot.esys.ng        |
| elitehopefx  | 18797 | WhatsApp `+234817…`         | elitehopefxbot.esys.ng |
| nooraiagent  | 18798 | Telegram `@nooraiagent_bot` | nooraiagentbot.esys.ng |
| emirelinkbot | 18801 | Telegram `@emirelinkbot`    | emirelinkbot.esys.ng   |

This list drifts as agents are added — **`pull.sh`'s `GATEWAYS=()` array is
the source of truth**, not this table.

Ports 18791/18792/18795/18796 are also used by per-gateway loopback
_sidecars_ (browser control etc.); `new-agent.sh` skips taken ports
automatically.

**Every CLI/gateway invocation on this VM needs:**

```bash
OPENCLAW_HOME=/root/.openclaw-<name> \
OPENCLAW_ALLOW_ROOT=1 \
GEMINI_CLI_TRUST_WORKSPACE=true \
  pnpm openclaw <cmd> …
```

- `OPENCLAW_ALLOW_ROOT=1` — upstream refuses to run as root by default; this VM is root-only.
- `GEMINI_CLI_TRUST_WORKSPACE=true` — required if a gateway uses the Gemini CLI backend.
- `OPENCLAW_HOME=…` — selects which isolated gateway you're operating on. **Omitting it targets the unused legacy `~/.openclaw/` home — almost always a mistake here.**

### The operational scripts

All three are fork-only files at the repo root.

**`pull.sh`** — sync + rebuild + restart the whole fleet:

```bash
./pull.sh                  # git pull --rebase origin main, install (CI=true),
                           # ui:build, build, restart ALL gateways
./pull.sh --restart-only   # just bounce all gateways (use after config edits)
./pull.sh --skip-build     # pull only
./pull.sh --upstream       # also merge upstream/main before building
./pull.sh --no-restart     # pull + build, leave gateways running old code
```

It stops gateways first, auto-checks-out the regenerated
`extensions/canvas/src/host/a2ui/.bundle.hash` (so stash/pop stops
conflicting), runs `pnpm install` with `CI=true` (skips the no-TTY
modules-purge prompt), and starts each gateway from the `GATEWAYS` array with
the right env. The stop-loop port set is derived from `GATEWAYS` — adding an
entry needs no other edit.

**`new-agent.sh`** — provision one new isolated gateway (config + workspace +
HTTPS + start):

```bash
NPM_USER='…' NPM_PASS='…' ./new-agent.sh \
  --name falcon \
  --domain falconbot.esys.ng \
  --bot-token '<telegram-token>' \
  --bot-name 'Falcon' \
  [--workspace-dir /root/proj-a,/root/proj-b] \
  [--model deepseek/deepseek-v4-flash] \
  [--deepseek-key sk-…] \
  --start
```

It verifies the bot (IPv4, retried), picks a free port, writes the isolated
config, seeds the DeepSeek key (or reuses one from an existing gateway),
adds the workspace to `~/.gemini/trustedFolders.json`, requests a Let's
Encrypt cert + nginx-proxy-manager proxy host, registers the agent in
`pull.sh`'s `GATEWAYS`, and (with `--start`) launches it and prints the
dashboard URL. No secrets are hardcoded — the DeepSeek key comes from
`--deepseek-key`, `$DEEPSEEK_KEY`, or an existing gateway's
`auth-profiles.json`.

**`backup.sh`** — snapshot everything to a single tarball:

```bash
./backup.sh                       # ~/.openclaw-*/ + ~/.gemini/ -> /root/backups/openclaw-<UTC>.tar.gz
./backup.sh --include-npm         # also the nginx-proxy-manager docker volume + /etc/letsencrypt
./backup.sh --include-workspaces  # also the real project dirs the workspaces symlink to
./backup.sh --restore <file.tar.gz>   # stop gateways, extract back into place
```

Output is `chmod 600` (it contains plaintext bot/API tokens). Excludes
`node_modules`, `dist`, logs.

### Provisioning a new agent

Manual path: run `new-agent.sh` as above (you must point DNS yourself, or use
the skill which does DNS for you). Chat path: the `create-agent` skill.

Importing an existing agent from a backup of another VPS:

1. Extract the backup's `root/.openclaw` to `/root/.openclaw-<name>/.openclaw`.
2. Move its `workspace/` to `/root/.openclaw-<name>/workspace`.
3. Rewrite live state files: `/root/.openclaw/` → `/root/.openclaw-<name>/`
   (skip `.bak.*`, `.reset.*`, `.deleted.*`).
4. `config set` the new port, `bind=lan`, `controlUi.allowedOrigins`,
   `agents.defaults.workspace`, `gateway.trustedProxies`.
5. Add a `trustedFolders.json` entry, NPM proxy + cert, `pull.sh` entry, start.

(This is exactly how `elitehopefx` was imported.)

### The `create-agent` skill (provision by chat)

`skills/create-agent/` is auto-discovered as an `openclaw-bundled` skill, so
**every gateway running from this checkout already has it** (`openclaw skills
list` shows it `✓ ready`). It lets an operator provision a whole new gateway
by messaging an existing bot:

> "create a new agent named **falcon** with token `123456:ABC…`"

The skill (`SKILL.md` = the playbook, `provision-agent.sh` = the worker):

1. Parses name + bot token (rejects bad names; asks if missing).
2. **Confirms** with the operator (tokens masked) before doing anything public.
3. Verifies the bot, derives the subdomain from its username
   (`@falconbot` → `falconbot.esys.ng`).
4. Creates the Google Cloud DNS A record → the public IP (idempotent).
5. Waits for DNS to resolve.
6. Delegates to `new-agent.sh` (config, HTTPS, register, start).
7. Reports the `@handle` + `https://…` URL.

Config is via env with deploy-VM defaults (`OPENCLAW_REPO`,
`OPENCLAW_DNS_SA_JSON`, `OPENCLAW_DNS_ZONE`, `OPENCLAW_DNS_PARENT`,
`OPENCLAW_PUBLIC_IP`, `NPM_USER`/`NPM_PASS`, `DEEPSEEK_KEY`) so the skill is
portable to another host by overriding them.

> OpenClaw rejects workspace `skills/` **symlinks** that escape the workspace
> root. The repo `skills/` directory is the correct, version-controlled home —
> it is auto-loaded for all gateways; do not symlink it into a workspace.

### Reboot persistence (systemd)

The VM reboots unpredictably and wipes `/tmp` (including gateway logs),
killing every gateway. Recovery is automated:

```
/etc/systemd/system/openclaw-gateways.service   (Type=oneshot, enabled)
  ExecStart = /root/esystems/abokiclaw/pull.sh --restart-only
```

```bash
systemctl status openclaw-gateways      # state
systemctl start  openclaw-gateways      # bring the whole fleet up
systemctl stop   openclaw-gateways      # kill all gateways
```

After any reboot, the fleet self-heals via this unit. Manual recovery is just
`./pull.sh --restart-only`.

### Public HTTPS via nginx-proxy-manager

The VM already runs **nginx-proxy-manager (NPM)** in Docker on ports
80 / 81 / 443. **Do not install Caddy/another proxy.** Each `<name>bot.esys.ng`
is an NPM _proxy host_ forwarding HTTP to `172.18.0.1:<gateway-port>` (the
docker-bridge gateway IP), with a Let's Encrypt cert, websockets enabled, and
forced SSL. TLS terminates at NPM; the gateway upstream is plain HTTP, which
is why each gateway sets `controlUi.allowInsecureAuth=true`.

- NPM API: `http://127.0.0.1:81/api/` (token via `POST /api/tokens`).
- `new-agent.sh` / the skill add proxy hosts + certs through this API.
- Default-site is set to redirect unknown `Host` (e.g. bare-IP hits) →
  `https://abujabot.esys.ng`.
- Direct `https://<ip>:<gatewayport>/` will **always** fail
  (`ERR_SSL_PROTOCOL_ERROR`) — those ports are plain HTTP behind NPM, not TLS.

### Google Cloud DNS automation

DNS for `*.esys.ng` is Google Cloud DNS (project `manniru`, managed zone
`esys`). The service-account JSON `google-cloud-service-account.json` (repo
root, **git-excluded via `.git/info/exclude`, `chmod 600`**) has DNS-admin and
is used by the `create-agent` skill to mint a short-lived access token (JWT
bearer flow, RS256) and create the A record. Let's Encrypt HTTP-01 validation
is flaky from this AS and rate-limited (5 failed auth/hour/identifier) — retry
with backoff; on `rateLimited` wait for the stated retry-after.

> The service-account key grants DNS edit across ~27 zones. If it is ever
> printed into a transcript or leaked, rotate it (IAM → Service Accounts →
> `esys-dns-admin@manniru.iam.gserviceaccount.com` → Keys).

### The AI model: DeepSeek

All gateways use **`deepseek/deepseek-v4-flash`** (OpenAI-compatible,
`https://api.deepseek.com`). The key lives in each gateway's
`~/.openclaw-<name>/.openclaw/agents/main/agent/auth-profiles.json` as the
`deepseek:default` profile. The bundled `deepseek` plugin
(`extensions/deepseek/`) ships the model catalog.

DeepSeek replaced the Gemini CLI backend because Gemini's OAuth desynced
constantly: OpenClaw caches OAuth per-home in `auth-profiles.json` while the
Gemini CLI caches in `~/.gemini/oauth_creds.json`; refresh tokens rotate and
the two drift apart, producing a silent bot with `OAuth token refresh failed
for google-gemini-cli` / `No credentials found`. If a Gemini-backed gateway is
ever reintroduced and this recurs: copy fresh `access_token` /
`refresh_token` / `expiry_date` from `~/.gemini/oauth_creds.json` into the
home's `auth-profiles.json` (keep the `expires` ms key name) and
`./pull.sh --restart-only`.

### Per-gateway config invariants

`new-agent.sh` writes these into every `~/.openclaw-<name>/.openclaw/openclaw.json`:

- `gateway.mode=local`, `gateway.port=<unique>`, `gateway.bind=lan`
- `gateway.controlUi.allowedOrigins` = `["https://<vhost>","http://localhost:<port>","http://127.0.0.1:<port>"]`
- `gateway.controlUi.allowInsecureAuth=true` (TLS at NPM)
- `gateway.nodes.pairing.autoApproveCidrs=["0.0.0.0/0"]` — auto-approves the
  **first** pairing only; scope/role/metadata _upgrades_ still need
  `openclaw devices approve <requestId>`
- `gateway.trustedProxies` includes `172.18.0.0/16` + loopback (so the real
  client IP is read through NPM)
- `channels.telegram.dmPolicy=open`, `allowFrom=["*"]`
- `agents.defaults.model.primary=deepseek/deepseek-v4-flash`
- `agents.defaults.workspace=/root/.openclaw-<name>/workspace`
- a persisted `gateway.auth.token` (so the dashboard URL stays stable across
  restarts); fetch it with
  `OPENCLAW_HOME=… OPENCLAW_ALLOW_ROOT=1 pnpm openclaw dashboard --no-open`

Browsers require HTTPS or `localhost` (secure context) to establish device
identity — plain HTTP on a public IP is rejected by the browser regardless of
the origin allowlist. Use the `https://<vhost>/#token=…` dashboard URL, or an
SSH tunnel for localhost access.

### Backups

`./backup.sh` (see above). Restore disrupts running gateways (it stops them),
so schedule it or run during a maintenance window. The default snapshot is
small (configs/sessions/oauth); `--include-workspaces` makes it large.

### Migrating the whole fleet to a new VM

This was done once (kalu01 → GCP `34.35.30.97`). The proven playbook:

1. **On the source**: `./backup.sh --lean --include-npm` → a ~58M tarball
   (8 gateway homes + `~/.gemini` + the full NPM bind-mount: DB + proxy
   hosts + issued certs — so **no cert re-issue / no Let's Encrypt
   rate-limit risk** on the target).
2. `scp` the tarball **and** `google-cloud-service-account.json` (the
   git-excluded DNS-admin secret) to the new VM.
3. **On the new VM**: install prereqs (`pnpm`, `docker` + compose, `pyjwt`).
   If the VM's own `~/.ssh` key is already authorized on GitHub as the repo
   owner (it was), just `git clone` the private repo — far cleaner than
   rsyncing the 800M working tree. Then `pnpm install && pnpm ui:build &&
pnpm build`.
   3a. **Add swap before building.** A fresh GCP VM has no swap; ~7.7G RAM
   minus the running gateways starves `tsdown` → the build is OOM-killed
   (and then every `openclaw` call, since they stale-rebuild). Run:
   `fallocate -l 8G /swapfile && chmod 600 /swapfile && mkswap /swapfile
   && swapon /swapfile && echo '/swapfile none swap sw 0 0' >> /etc/fstab
   && sysctl -w vm.swappiness=30`.
4. `./backup.sh --restore <tarball>` (auto-confirm with `echo y |`), drop the
   SA JSON into the repo + `.git/info/exclude` it, then bring NPM up:
   `cd /root/esystems/esystems-npm && docker compose up -d`. The docker
   bridge gateway IP must be `172.18.0.1` for the restored proxy configs to
   reach the gateways unchanged — verify with
   `docker network inspect esystems-npm_default`.
5. **Stop the source fleet _before or at_ cutover.** A Telegram bot allows
   exactly one `getUpdates` poller; if both VMs run the same tokens the new
   gateways crash-loop with `Conflict: terminated by other getUpdates
request`. Stop + `systemctl disable` the old `openclaw-gateways` unit and
   kill its `openclaw` processes.
6. Repoint every `*bot.esys.ng` A-record to the new IP via the SA JWT
   (same flow the `create-agent` skill uses), then on the new VM install the
   `openclaw-gateways` systemd unit and `./pull.sh --restart-only`.
7. Verify each vhost: `curl -sI --resolve <host>:443:<newip> https://<host>/`
   should be `200`. Transient `502/503` right after start = a gateway still
   binding or flapping on the Telegram conflict; recheck after the source
   fleet is fully down.

Keep the old VM's `~/.openclaw-*` state intact until the new one is verified
— it is the rollback.

### Importing one existing agent (single-VM consolidation)

Folding a standalone agent VM into the fleet (done for elitehopefx,
shekarau, zazutv). Distinct from the bulk migration above:

1. **Find the real home.** Source agents usually run as a non-root user
   via `systemd --user`, with state in `/home/<user>/.openclaw/` — NOT
   `/root`. Read it off the running process: `tr '\0' '\n' < /proc/$PID/environ
| grep HOME=`. The `/root/.openclaw` there is often an empty `configure` stub.
2. **Lean-tar that home** excluding `plugin-runtime-deps`, `npm`, `canvas`,
   `logs/*.log`, `tui` (often 95%+ of size — a 2.6G home → ~14M). Relay
   source→jump→target; verify `sha256sum` end to end.
3. On the target: extract to `/root/.openclaw-<name>/` with `.openclaw/`
   and `workspace/` split out; **rewrite `/home/<user>/.openclaw` → the new
   path in every live file** (`grep -rlI`, skipping `.bak`/`.reset`/`.deleted`).
4. Refresh `dist` once if stale (swap must exist — see above), then apply
   the per-gateway invariants via `openclaw config set`, picking a free port
   and a persisted `gateway.auth.token`. The DeepSeek/other auth profiles
   ride along in the imported `auth-profiles.json` — keep them.
5. Subdomain = the bot's username (`@ZazuTVBot` → `zazutvbot.esys.ng`):
   create the A-record via the SA JWT, add the NPM cert + proxy host,
   register in `pull.sh` `GATEWAYS=()`, commit/push.
6. **Decommission the source first**, or its Telegram bot keeps a
   `getUpdates` poller and the new gateway crash-loops: as that user,
   `systemctl --user disable --now openclaw-gateway.service` + kill the
   `dist/index.js gateway` proc. Then start the new gateway and verify
   `https://<sub>/` is 200.

---

## Keeping this fork in sync with upstream

This fork's sync model **is** merge commits (it overrides AGENTS.md's
"no merge commits on main" rule, which is for openclaw maintainers).

**On the deploy VM:** `./pull.sh --upstream` (pull origin, merge
upstream/main, rebuild, restart fleet).

**On the Mac:** `./sync-mac.sh` (full automated pipeline). Manual fallback:

```bash
git fetch upstream
git merge upstream/main
# Conflicts appear only in the rebranded files (see CLAUDE.md for the exact
# list). Keep ours for those; take upstream for everything else. In
# package.json, take upstream's `version` bump.
pnpm install            # if lockfile changed
pnpm ui:build && pnpm build
git push origin main    # GIT_SSH_COMMAND="ssh -4" on the Mac only
```

If `git fetch upstream` is slow/broken: `--deepen=50`, or
`git -c http.version=HTTP/1.1 -c http.postBuffer=524288000 fetch upstream`.

The precise, file-by-file fork divergence and the conflict-resolution policy
live in [`CLAUDE.md`](./CLAUDE.md) — read it before any merge.

---

## Repo layout

```
abokiclaw/
├── openclaw.mjs                  # CLI entry — invoked by the abokiclaw bin
├── package.json                  # name="abokiclaw", bin=abokiclaw, pnpm aliases
├── src/                          # core TypeScript source
├── packages/                     # @openclaw/{plugin-sdk,memory-host-sdk,…} (NOT renamed)
├── extensions/                   # 80+ channel/tool/provider plugins (telegram, whatsapp, deepseek, …)
├── skills/                       # bundled agent skills (incl. fork-only create-agent/)
├── ui/                           # control-ui frontend (Vite)
├── apps/                         # macos (Swift) / ios / android
├── scripts/                      # build + ops scripts (incl. fork-only publish-installer.sh)
├── docs/                         # upstream documentation
├── CLAUDE.md                     # fork divergence + deploy runbook (read this)
├── AGENTS.md                     # upstream maintainer guide (kept byte-identical)
├── pull.sh                       # fork-only: fleet sync/build/restart
├── new-agent.sh                  # fork-only: provision one isolated gateway
├── backup.sh                     # fork-only: snapshot/restore all gateways
├── sync-mac.sh                   # fork-only: Mac upstream-sync pipeline
├── install.sh                    # fork-only: public one-liner installer
└── dist/                         # build output (gitignored)
```

Fork-only files never exist upstream, so they never conflict on merge. The
full divergence table is in `CLAUDE.md`.

---

## Troubleshooting

**`[openclaw] Refusing to run as root`** → prefix with `OPENCLAW_ALLOW_ROOT=1`
(the deploy VM is root-only; `pull.sh`/`new-agent.sh` already do this).

**Bot silent, no replies** → check the gateway log
(`/tmp/openclaw-<name>-gateway.log`) for: `OAuth token refresh failed` /
`No credentials found` (Gemini desync — see _The AI model_), the channel
provider failing to start (WhatsApp shows a transient `ETIMEDOUT` at boot then
auto-restarts — that's normal), or the message simply not arriving (check
`getUpdates` is being consumed).

**`Control UI assets not found`** → `pnpm ui:build` (the `dist/control-ui/`
dir got cleaned). No gateway restart needed; it serves assets from disk.

**`device pairing required (requestId: …)`** → first pairing should
auto-approve; scope/role upgrades need
`OPENCLAW_HOME=… OPENCLAW_ALLOW_ROOT=1 pnpm openclaw devices approve <id>`.

**`too many failed authorizations … rateLimited`** (Let's Encrypt) → 5
failures/hour/identifier; wait for the stated retry-after, then retry.
Verify the challenge path is externally reachable first.

**`ERR_SSL_PROTOCOL_ERROR` hitting `https://<ip>:<port>/`** → expected; gateway
ports are plain HTTP behind NPM. Use the `https://<vhost>/` URL.

**Telegram getMe returns empty / JSON decode error** → flaky IPv6 to
`api.telegram.org` on this VM. Use `curl -4`; `new-agent.sh` and the skill
already force IPv4 and retry.

**`pnpm install` aborts: `ERR_PNPM_ABORTED_REMOVE_MODULES_DIR_NO_TTY`** → run
with `CI=true` (pull.sh already does).

**Upstream merge → thousands of conflicts** → you renamed an `OPENCLAW_*` env
var, `@openclaw/*` package, or `~/.openclaw/` path. Revert; the rebrand is
intentionally narrow (see `CLAUDE.md`).

**`Cannot find module '@openclaw/…'`** → a workspace package got renamed by
accident; this fork keeps `@openclaw/*` intact.

---

## Security posture

This deployment is deliberately **wide-open per operator request** and is not
a hostile-multi-tenant boundary:

- `dmPolicy=open` + `allowFrom=["*"]` — anyone who finds a bot can DM it and
  use its tools (file read/write within the workspace, exec, etc.).
- `autoApproveCidrs=["0.0.0.0/0"]` — first device pairing auto-approves from
  any IP.
- `controlUi.allowInsecureAuth=true` — the only real gate left is the
  per-gateway dashboard token in the URL hash.

Do **not** "harden" these without being asked — it's an intentional choice for
a personal, single-operator fleet. Real isolation between agents comes from
the separate `OPENCLAW_HOME`s (separate creds/sessions/devices), not from
per-bot auth. Keep `auth-profiles.json` (tokens) and
`google-cloud-service-account.json` (DNS admin) `chmod 600` and out of git.

---

## License

MIT — same as upstream openclaw. See [LICENSE](./LICENSE).

**Credit:** all substantive engineering is by the
[openclaw](https://github.com/openclaw/openclaw) maintainers. This fork only
rebrands the user-facing surface and adds the deploy automation
(`pull.sh` / `new-agent.sh` / `backup.sh` / the `create-agent` skill).
