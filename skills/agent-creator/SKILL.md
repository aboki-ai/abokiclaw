---
name: agent-creator
description: "Create new AI Agent gateways from a Telegram bot token. Used by AbokiFather bot to provision isolated gateways for users."
user-invocable: true
metadata:
  { "openclaw": { "emoji": "🪄", "requires": { "bins": ["bash", "curl", "python3", "openssl"] } } }
---

# Agent Creator — provision isolated OpenClaw gateways

Used by AbokiFather bot (@abokifatherbot) to provision new AI agents for users.

When a user sends something like:

> "create an agent named **falcon** with token **123456:ABC...**"

This skill provisions a fully isolated gateway with its own workspace, Telegram
bot, Google Cloud DNS subdomain, Let's Encrypt HTTPS, and port.

## Authorization gates

- Only users approved via `AGENT_CREATOR_ALLOWED_USERS` can create agents.
- Each user is limited to `AGENT_CREATOR_MAX_AGENTS` agents (default 3).
- Track usage in `$WORKSPACE/agent-creator/users.json`.

## Workflow

### Phase 1 — Parse the request

From the user's message, extract:

- **name** (required): lowercase agent ID, matching `^[a-z][a-z0-9-]{1,30}$`.
  Used for `~/.openclaw-<name>/` and the DNS subdomain.
- **bot-token** (required): Telegram `<digits>:<rest>` token from @BotFather.
- **bot-name** (optional): Display name for the bot. Defaults to the agent name.
- **model** (optional): `provider/model`. Defaults to `deepseek/deepseek-v4-flash`.

If name or bot-token is missing, ask for them back.

### Phase 2 — Check limits

1. Read `$WORKSPACE/agent-creator/users.json`.
2. Check if the requester's Telegram ID is in the allowed list (if restriction is on).
3. Count how many agents this user has already created. Reject if at limit.
4. Check if the agent name is already taken (exists in pull.sh GATEWAYS).

### Phase 3 — Confirm

Echo back what you'll do and ask for a yes/no:

> "I'll create agent **falcon**: bot @falconbot, DNS `falconbot.esys.ng`, DeepSeek model. Proceed?"

### Phase 4 — Run the provisioner

```bash
bash "$OPENCLAW_SKILL_DIR/../create-agent/provision-agent.sh" \
  --name <name> \
  --bot-token <token> \
  [--bot-name "<Display Name>"] \
  [--model <provider/model>]
```

If the script needs NPM credentials, prompt the user or fall back to manual
HTTPS setup instructions.

### Phase 5 — Register + report

1. Add the gateway to pull.sh's GATEWAYS array.
2. Record the user's creation in `users.json`.
3. Start the new gateway.
4. Report back to the user:

> **✅ Agent created!**
>
> - Telegram: @<botusername>
> - Dashboard token: <token>
> - Web UI: https://<botusername>.esys.ng/

## Configuration

This skill reads from the parent gateway config:

- `SKILL_DIR` — resolved to the skill directory
- `WORKSPACE` — the AbokiFather gateway's workspace (`$WORKSPACE/agent-creator/`)
- `DEEPSEEK_KEY` — reused from an existing gateway's auth-profiles.json

## Files

```
$WORKSPACE/agent-creator/
  users.json        — { "<telegram_id>": { "agents": ["name1","name2"], "created_at": "..." } }
```
