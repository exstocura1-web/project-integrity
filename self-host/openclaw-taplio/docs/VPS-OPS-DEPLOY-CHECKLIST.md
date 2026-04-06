# VPS deployment checklist — Taplio fix + ops HTTP tools

Use on the live server at `/opt/openclaw-taplio` after pulling this repo.

- [ ] SSH to VPS
- [ ] `cd /opt/openclaw-taplio`
- [ ] `git pull origin master`
- [ ] Copy `config/ops-workspace/relay-endpoints.example.md` → `config/ops-workspace/relay-endpoints.md` and set `OPS_RELAY_PUBLIC_URL` + `OPS_RELAY_QUERY_TOKEN` (token must match `OPS_RELAY_TOKEN` in `.env`)
- [ ] Verify `.env` has `TELEGRAM_OPS_BOT_TOKEN` set
- [ ] Verify `.env` has `OPENAI_API_KEY` set (ops brain primary is still OpenAI gpt-4.1)
- [ ] Set `OPS_RELAY_TOKEN` in `.env` (long random); match in `relay-endpoints.md`
- [ ] Set `EXSTO_AGENT_DB_URL`, `PROJECT_INTEGRITY_URL`, `N8N_WEBHOOK_URL` if non-default
- [ ] (Optional) Edit `config/n8n-workflows-catalog.json` with real webhook paths
- [ ] If using Caddy: merge `Caddyfile.relay-snippet` into `Caddyfile`, set `OPS_RELAY_DOMAIN` in `.env`, then `docker compose ... --profile ops up -d` so Caddy can reach `exsto_ops_relay`
- [ ] `docker compose pull`
- [ ] `docker compose --profile ops build exsto_ops_relay`
- [ ] `docker compose --profile ops up -d`
- [ ] `docker compose logs exsto-ops-relay --tail=30`
- [ ] `docker compose logs openclaw_ops --tail=50` (container name may show as `openclaw-ops-agent` in `docker ps`)
- [ ] `curl -sS "https://$OPS_RELAY_PUBLIC_URL/health"` (expect JSON ok) — or `docker compose exec exsto-ops-relay wget -qO- http://127.0.0.1:3995/health`
- [ ] In Telegram **ops** bot: send `/status`
- [ ] In Telegram **ops** bot: send `/brief` or `/brief Mountain Pass`
- [ ] In Telegram **main** Taplio bot: smoke test prior behaviour
- [ ] Confirm Taplio env reached main container: `docker exec openclaw-taplio-agent env | grep TAPLIO` (values should be non-empty when set in `.env`)

**Estimated time to test on live VPS:** 20–40 minutes (includes Caddy/DNS if enabling relay HTTPS).

**Manual steps if OpenClaw rejects YAML:** If the gateway fails to start with `openclaw-ops-brain.yml`, capture `docker compose logs openclaw_ops` and align the file with the schema from `openclaw config schema` on a working gateway; `agents.defaults.skills` / `customCommands` keys are the usual friction points.
