# Ops relay (copy to relay-endpoints.md on the VPS)

Copy this file to `relay-endpoints.md` in the same directory and fill in real values.
`relay-endpoints.md` is gitignored — do not commit secrets.

- `OPS_RELAY_PUBLIC_URL` — HTTPS origin where Caddy (or another proxy) exposes **exsto_ops_relay** (e.g. `https://ops-relay.exstocura.com`). Required for OpenClaw `web_fetch` (private Docker URLs are blocked).
- `OPS_RELAY_QUERY_TOKEN` — Must match `OPS_RELAY_TOKEN` in `/opt/openclaw-taplio/.env`. Pass as query param `token=` on relay URLs.

```
OPS_RELAY_PUBLIC_URL=https://ops-relay.example.com
OPS_RELAY_QUERY_TOKEN=replace-with-long-random-secret
```
