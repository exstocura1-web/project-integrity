---
name: exsto-ops-http
description: HTTP pass-through tools for Exsto Cura ops agent (Railway APIs + n8n via relay).
---

# Exsto Ops HTTP tools (Option A)

OpenClaw `web_fetch` is **GET-only** and **cannot reach private Docker hostnames**. Use **public HTTPS** Railway URLs for programme data, and the **public ops relay** for merged health, workflow catalog, and **server-side POST** to n8n.

## Bootstrap

1. `read` the file `relay-endpoints.md` in the workspace root (create from `relay-endpoints.example.md` on the server). Extract `OPS_RELAY_PUBLIC_URL` and `OPS_RELAY_QUERY_TOKEN`.

## Tool 1 — get_programme_brief

- **Description:** List programmes (id, name, client, status) from exsto-agent-db.
- **Action:** `web_fetch` with URL:
  - `https://exsto-agent-db-production.up.railway.app/programmes`
- **Headers:** None required (JSON response).

## Tool 2 — get_programme_milestones

- **Description:** Milestones for one programme UUID.
- **Action:** `web_fetch` with URL:
  - `https://exsto-agent-db-production.up.railway.app/programmes/{programme_id}/milestones`
- Resolve `programme_id` by matching programme **name** from Tool 1 (exact or best match).

## Tool 3 — get_platform_health

- **Description:** Combined health for exsto-agent-db and Project Integrity API.
- **Action:** `web_fetch` GET:
  - `{OPS_RELAY_PUBLIC_URL}/v1/platform-health?token={OPS_RELAY_QUERY_TOKEN}`

## Tool 4 — trigger_n8n_workflow

- **Description:** Trigger n8n via **POST** (web_fetch cannot POST). The relay performs POST server-side.
- **Action:** `web_fetch` GET (relay translates to POST):
  - `{OPS_RELAY_PUBLIC_URL}/v1/n8n/trigger?token={OPS_RELAY_QUERY_TOKEN}&webhook_path={path}&body={url_encoded_json}`
- `path` = webhook path segment after `/webhook/` (no leading slash).
- `body` = `encodeURIComponent(JSON.stringify({ workflow: string, payload: object }))` — omit `body` for empty JSON `{}`.

## /workflows catalog

- For `list` behaviour, `web_fetch`:
  - `{OPS_RELAY_PUBLIC_URL}/v1/workflows/catalog?token={OPS_RELAY_QUERY_TOKEN}`

## Relay duplicates (optional)

Same data as Tools 1–2 without hitting Railway directly:

- Programmes: `{OPS_RELAY_PUBLIC_URL}/v1/programmes?token=...`
- Milestones: `{OPS_RELAY_PUBLIC_URL}/v1/milestones/{programme_id}?token=...`
