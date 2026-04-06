# OpenClaw Taplio Agent (Docker/VPS)

This stack deploys an OpenClaw-style LLM agent with:

- Telegram command ingress
- Browser automation runtime for Taplio UI actions
- Governance guardrails for LinkedIn publishing

## 1) VPS prerequisites

- Ubuntu 22.04+ (or equivalent Linux VPS)
- Docker Engine + Docker Compose v2
- DNS + TLS reverse proxy (optional but recommended if exposing an HTTP API)

## 2) Configure environment

1. Copy `.env.example` to `.env`
2. Set:
   - `OPENCLAW_IMAGE` to the exact OpenClaw image/tag you want to run
   - one LLM provider key (`OPENAI_API_KEY` or equivalent)
   - `TELEGRAM_BOT_TOKEN` + `TELEGRAM_ALLOWED_CHAT_IDS`
   - Taplio + LinkedIn credentials
3. Keep `DRY_RUN=true` for first validation cycle

## 3) Launch (direct, no public TLS proxy)

```bash
cd self-host/openclaw-taplio
cp .env.example .env
docker compose pull
docker compose up -d
docker compose logs -f openclaw
```

## 3b) Second agent — separate Telegram bot + gateway (Mission Control / general workflows)

The Taplio stack stays on the **first** OpenClaw container (`openclaw-taplio-agent`, port `OPENCLAW_PORT`). A **second** container (`openclaw-ops-agent`) uses a **different @BotFather token** and **its own allowed chat IDs**, shares **Browserless** with the first agent, and does **not** load Taplio/LinkedIn credentials (those env vars are cleared in Compose).

1. Create another bot in **@BotFather** and open a **dedicated private chat** with it (this is your “second agent chat”).
2. Add to `.env` (see `.env.example`):
   - `TELEGRAM_OPS_BOT_TOKEN`
   - `TELEGRAM_OPS_ALLOWED_CHAT_IDS`
   - `OPENCLAW_OPS_PORT` (default `3330`)
   - Optional: `OPENCLAW_MODEL_OPS`, `AGENT_MAX_STEPS_OPS`, `DAILY_POST_LIMIT_OPS` (default `0`), `DRY_RUN_OPS`, `OPENCLAW_GATEWAY_TOKEN_OPS`
3. Start **with the `ops` Compose profile** so the second container is created:

```bash
docker compose --profile ops up -d
docker compose logs -f openclaw_ops
```

**systemd:** enable the profile on boot with a drop-in — copy `openclaw-taplio.service.d.ops.example` into `/etc/systemd/system/openclaw-taplio.service.d/ops.conf` (see comments inside the file).

**Public HTTPS (second hostname):** if you use the Hostinger **n8n + Caddy** template (`self-host/hostinger-docker/n8n-caddy-agents.compose.yml`), redeploy it after DNS exists for `OPENCLAW_OPS_PUBLIC_DOMAIN` (default `agents-ops.exstocura.com` unless you override). The Taplio gateway stays on `agents.exstocura.com`; the ops gateway uses the ops hostname.

**JSON-driven `.env`:** set `"opsAgent": { "enabled": true, ... }` in `openclaw-agent.json` and re-run `render-env-from-json.sh` to emit the `TELEGRAM_OPS_*` and `OPENCLAW_OPS_*` lines.

### Ops agent — Exsto HTTP pass-through (Railway + n8n)

The **ops** container uses `config/openclaw-ops-brain.yml` (same OpenAI `gpt-4.1` primary as the main brain) plus a mounted workspace under `config/ops-workspace/` with skill `skills/exsto-ops-http/SKILL.md`. Programme data is fetched via public `web_fetch` GETs to **exsto-agent-db**; merged health, workflow catalog, and **server-side POST** to n8n use **`exsto_ops_relay`** (profile `ops`).

1. Set `EXSTO_AGENT_DB_URL`, `PROJECT_INTEGRITY_URL`, `N8N_WEBHOOK_URL`, and `OPS_RELAY_TOKEN` in `.env` (see `.env.example`).
2. Copy `config/ops-workspace/relay-endpoints.example.md` to `relay-endpoints.md` with the **public** relay HTTPS origin and the same token (`relay-endpoints.md` is gitignored).
3. Expose the relay on HTTPS (append `Caddyfile.relay-snippet` to `Caddyfile`, set `OPS_RELAY_DOMAIN`). OpenClaw `web_fetch` cannot call private Docker DNS names.
4. Telegram menu: `/brief`, `/status`, `/workflows` (see `openclaw-ops-brain.yml`).

Deploy checklist: `docs/VPS-OPS-DEPLOY-CHECKLIST.md`.

## 4) Launch with hardened Caddy reverse proxy (recommended)

Set `OPENCLAW_DOMAIN` and `ACME_EMAIL` in `.env`, then run:

```bash
cd self-host/openclaw-taplio
docker compose -f docker-compose.yml -f docker-compose.proxy.yml up -d
docker compose -f docker-compose.yml -f docker-compose.proxy.yml logs -f caddy
```

## 5) Telegram command model

Use a private Telegram chat with your bot and restrict command access by `TELEGRAM_ALLOWED_CHAT_IDS`.

Recommended command contract:

- `/taplio draft <topic>`: build post options only
- `/taplio queue <post_id> <datetime>`: queue an approved post
- `/taplio publish <post_id>`: publish now (only if `DRY_RUN=false`)
- `/taplio status`: report queue + spend + today run log

## 6) Browser skill behavior for Taplio

Agent browser skills should follow this sequence:

1. Sign in to Taplio
2. Open content assistant / drafts
3. Create or update draft
4. Validate post against policy checks
5. Queue or publish only after explicit command
6. Capture evidence screenshot + action log

Use deterministic selectors where possible and retry only idempotent actions.

## 7) Governance controls (required)

- Default `DRY_RUN=true` in production until 2-3 days of stable validation
- Keep `DAILY_POST_LIMIT=1` initially
- Require explicit publish command (`/taplio publish ...`)
- Block if:
  - user not in allowed chat list
  - post includes prohibited keywords
  - post exceeds max length policy
  - action count exceeds daily limit

## 8) Security checklist

- Store `.env` outside git; never commit API keys/tokens/passwords
- Use app passwords / scoped tokens where available
- Rotate Telegram and model API keys on any suspected leak
- Restrict inbound ports with VPS firewall
- Enable 2FA on LinkedIn and Taplio accounts

## 9) Validation runbook

1. Start with `DRY_RUN=true`
2. Send `/taplio draft hvdc owner's schedule risk`
3. Confirm generated draft and reasoning in Telegram
4. Trigger a queue action in dry mode and verify no publish occurs
5. Flip `DRY_RUN=false` only after manual review sign-off

## 10) systemd auto-start/recovery

For VPS boot persistence and auto-recovery:

1. Copy this folder to `/opt/openclaw-taplio`
2. Make scripts executable:

```bash
chmod +x /opt/openclaw-taplio/install-systemd.sh /opt/openclaw-taplio/update-stack.sh
```

3. Install service:

```bash
sudo /opt/openclaw-taplio/install-systemd.sh
```

Useful ops commands:

```bash
sudo systemctl status openclaw-taplio --no-pager
sudo systemctl restart openclaw-taplio
journalctl -u openclaw-taplio -f
/opt/openclaw-taplio/update-stack.sh
```

## 11) Hostinger VPS one-shot bootstrap (steps 1-5)

From inside this folder on the VPS:

```bash
chmod +x hostinger-vps-bootstrap.sh
sudo ./hostinger-vps-bootstrap.sh
```

What it does automatically:

1. Installs Docker Engine, Compose plugin, and UFW
2. Opens firewall ports `22`, `80`, `443` (TCP + `443/udp`)
3. Deploys this stack to `/opt/openclaw-taplio`
4. Enables and starts `openclaw-taplio` systemd service
5. Runs health checks (`systemctl status` + `docker compose ps`)

## 12) Post-bootstrap DNS + TLS verification

Run this on the VPS after setting `OPENCLAW_DOMAIN` in `/opt/openclaw-taplio/.env`:

```bash
chmod +x /opt/openclaw-taplio/post-bootstrap-check.sh
sudo /opt/openclaw-taplio/post-bootstrap-check.sh
```

The check is idempotent and validates:

- `openclaw-taplio` service state
- Docker Compose stack visibility
- DNS resolution for `OPENCLAW_DOMAIN`
- HTTPS reachability on `https://OPENCLAW_DOMAIN`
- TLS certificate issuer/subject/validity dates

Set `VPS_PUBLIC_IP` in `.env` to enforce DNS target validation. By default, the checker fails if DNS does not include this IP.

To allow non-blocking checks temporarily:

```bash
STRICT_DNS_MATCH=false sudo /opt/openclaw-taplio/post-bootstrap-check.sh
```

## 13) JSON config + validator (`openclaw-agent.json`)

Use a single JSON file as source of truth, then render `/opt/openclaw-taplio/.env`:

1. Copy the template:
   - `openclaw-agent.example.json` → `/opt/openclaw-taplio/openclaw-agent.json`
2. Edit real secrets in `openclaw-agent.json` (including matching browser token in `browser.token` and `browser.wsEndpoint`).
3. Install `jq` and run the renderer:

```bash
sudo apt update && sudo apt install -y jq
sudo chmod +x /opt/openclaw-taplio/render-env-from-json.sh
sudo /opt/openclaw-taplio/render-env-from-json.sh /opt/openclaw-taplio/openclaw-agent.json
sudo systemctl restart openclaw-taplio
```

While iterating on placeholders locally, you can bypass the placeholder guard:

```bash
ALLOW_PLACEHOLDERS=1 sudo /opt/openclaw-taplio/render-env-from-json.sh
```

## Microsoft Teams (two-way + notifications)

Architecture and consumer vs organizational caveats: **`docs/teams-openclaw-workflow-architecture.md`**.

### Node `teams-relay` (Bot Framework → OpenClaw HTTP)

OpenClaw’s **Gateway** can expose **`POST /v1/chat/completions`** when enabled (`gateway.http.endpoints.chatCompletions.enabled`). This stack adds **`teams-relay/`**, a small Bot Framework adapter that forwards Teams messages to that endpoint over the Docker network (`http://openclaw:3000`).

1. In OpenClaw gateway config, enable chat completions and set `OPENCLAW_GATEWAY_TOKEN` (or equivalent gateway auth) to a strong secret; put the **same** value in `.env` as `OPENCLAW_GATEWAY_TOKEN`.
2. Set `MICROSOFT_APP_ID` / `MICROSOFT_APP_PASSWORD` from your Azure Bot / app registration.
3. In Azure Bot, set **Messaging endpoint** to `https://<OPENCLAW_DOMAIN>/api/messages` (same host as Caddy; path is routed to `teams-relay`).
4. Start with the Teams profile:

```bash
docker compose -f docker-compose.yml -f docker-compose.proxy.yml --profile teams up -d
```

**Alternative:** OpenClaw’s **`@openclaw/msteams`** plugin can handle Teams directly on the gateway (`/api/messages` on the gateway port) — see [OpenClaw Microsoft Teams](https://docs.openclaw.ai/channels/msteams). Use either the plugin **or** this relay, not both on the same URL path.

## Notes

- Taplio and LinkedIn UIs change over time; maintain browser selectors as operational code.
- Respect Taplio/LinkedIn terms of service and platform automation limits.
