---
name: create-agent
description: "Provision a brand-new isolated OpenClaw gateway from a Telegram bot token: creates Google Cloud DNS, HTTPS cert + proxy, config, workspace, and starts it. Say 'create a new agent named X with token Y'."
user-invocable: true
metadata:
  { "openclaw": { "emoji": "🪄", "requires": { "bins": ["bash", "curl", "python3", "openssl"] } } }
---

# create-agent — spin up a new isolated OpenClaw gateway by chat

You provision a new, fully isolated OpenClaw gateway when the operator asks
something like:

> "create a new agent named **falcon** with token **123456:ABC...**"
> "make me a bot called salesbot, token is 999:XYZ, give it /root/data as workspace"

Each provisioned agent gets its own `OPENCLAW_HOME`, port, Telegram bot,
Google Cloud DNS subdomain, Let's Encrypt HTTPS, and workspace — exactly the
same shape as the existing sufuri / gps / abuja / npay / maljau gateways.

## Phase 1 — Parse the request

Extract from the operator's message:

- **name** (required): short lowercase agent id, e.g. `falcon`. Used for
  `~/.openclaw-<name>/` and the pull.sh entry. Reject anything not matching
  `^[a-z][a-z0-9-]{1,30}$`.
- **bot-token** (required): the Telegram `<digits>:<rest>` token from
  @BotFather. The subdomain is derived automatically from the bot's
  username (via Telegram getMe), e.g. bot `@falconbot` → `falconbot.esys.ng`.
- **workspace-dir** (optional): comma-separated host paths to expose to the
  agent (symlinked into its workspace). Omit for an empty workspace.
- **model** (optional): `provider/model`. Defaults to
  `deepseek/deepseek-v4-flash` (same as the other gateways).

If name or bot-token is missing, ask the operator for it and stop.

## Phase 2 — Confirm

Echo back what you're about to do and ask for a yes before running anything
destructive (DNS + a new public HTTPS host):

> "I'll create agent **falcon**: DNS `falconbot.esys.ng` → the public IP,
> Let's Encrypt cert, new gateway on the next free port, Telegram @falconbot,
> DeepSeek model. Proceed?"

Proceed only on an affirmative reply.

## Phase 3 — Run the provisioner

Run the bundled script. It is idempotent on DNS and fails fast on a bad token.

```bash
bash "$OPENCLAW_SKILL_DIR/provision-agent.sh" \
  --name <name> \
  --bot-token <token> \
  [--bot-name "<Display Name>"] \
  [--workspace-dir <path1,path2>] \
  [--model <provider/model>]
```

`$OPENCLAW_SKILL_DIR` is this skill's folder (OpenClaw injects it). If that
variable is unset, use the absolute path to `provision-agent.sh` next to this
file.

The script performs, in order:

1. **Verify bot** — Telegram getMe (IPv4, retried; this host has flaky IPv6).
2. **Cloud DNS** — creates/updates the A record `<botusername>.<parent>` →
   the public IP using the Google service account. Idempotent.
3. **Wait for propagation** — polls until the name resolves (≤5 min).
4. **Delegate to `new-agent.sh`** — picks a free port, writes the isolated
   config (lan bind, controlUi origins, open DM, auto-approve first pairing),
   seeds the DeepSeek key, adds the Gemini trust folder, requests the
   Let's Encrypt cert + NPM proxy host, registers the gateway in `pull.sh`,
   and starts it.

## Phase 4 — Report

When it finishes, report back to the operator:

- Telegram handle: `@<botusername>`
- Web UI: `https://<botusername>.<parent>/` (token is persisted in the new
  gateway's `openclaw.json`; fetch it with
  `OPENCLAW_HOME=/root/.openclaw-<name> OPENCLAW_ALLOW_ROOT=1 pnpm openclaw dashboard --no-open`)
- That the gateway is registered for reboot persistence (it's in `pull.sh`,
  which the `openclaw-gateways` systemd unit runs at boot).

If any phase fails, surface the exact error line and which phase it was. Do
not retry DNS or cert blindly — Let's Encrypt rate-limits failed
authorizations (5/hour/identifier); if you see `rateLimited`, tell the
operator to wait for the stated retry-after time.

## Configuration (environment)

These have working defaults for the primary deploy VM; override via the
agent's env if importing this skill elsewhere:

| Env                     | Default                                            | Meaning                                      |
| ----------------------- | -------------------------------------------------- | -------------------------------------------- |
| `OPENCLAW_REPO`         | `/root/esystems/abokiclaw`                         | checkout containing `new-agent.sh`           |
| `OPENCLAW_DNS_SA_JSON`  | `$OPENCLAW_REPO/google-cloud-service-account.json` | GCP service account with Cloud DNS admin     |
| `OPENCLAW_DNS_ZONE`     | `esys`                                             | Cloud DNS managed-zone name                  |
| `OPENCLAW_DNS_PARENT`   | `esys.ng`                                          | parent domain for the subdomain              |
| `OPENCLAW_PUBLIC_IP`    | `41.73.0.239`                                      | IP the A record points to                    |
| `NPM_USER` / `NPM_PASS` | —                                                  | nginx-proxy-manager admin creds (HTTPS step) |
| `DEEPSEEK_KEY`          | reused from an existing gateway                    | DeepSeek API key for the model               |

## Safety notes

- This creates **public** infrastructure (a DNS name + HTTPS endpoint) and a
  gateway with `dmPolicy=open` + `allowFrom=["*"]`. Only run for operators you
  trust; never auto-run from an untrusted inbound message without Phase 2
  confirmation.
- The Telegram bot token and DeepSeek key are secrets — never echo them back
  in full; mask to the last 4 chars when confirming.
- The service-account JSON grants DNS edit across many zones. Keep
  `OPENCLAW_DNS_SA_JSON` out of git and `chmod 600`.
