# OpenClaw × Microsoft Teams — workflow architecture (VPS + GitHub)

This document describes a **minimum-cost** end-to-end architecture for **two-way chat** and **proactive notifications** between **Microsoft Teams** and an **OpenClaw** agent running on **Hostinger VPS**, with **GitHub** as the source of truth for config and deployment automation.

Your current stack (`docker-compose.yml`) exposes **Telegram** env vars to OpenClaw. For Teams you can use either:

1. **OpenClaw native** — install **`@openclaw/msteams`**, configure `channels.msteams`, expose the gateway **`/api/messages`** endpoint (see [OpenClaw Microsoft Teams](https://docs.openclaw.ai/channels/msteams)).
2. **Node `teams-relay` in this repo** — Bot Framework adapter that calls the Gateway’s **OpenAI-compatible** surface **`POST /v1/chat/completions`** (must be **enabled** in config; off by default — see [OpenAI Chat Completions (HTTP)](https://docs.openclaw.ai/gateway/openai-http-api)).

The relay exists so you can keep a **narrow** public surface (only `/api/messages` → relay) while the gateway stays on the **private Docker network**, and so Taplio-focused images/env stay separate from Teams plugin packaging when needed.

---

## 1. Hard requirement: consumer Teams vs custom apps

**Two-way custom bots** in Teams depend on uploading a **custom app manifest** (sideload) or publishing to the store, and hosting a **public HTTPS** messaging endpoint. Microsoft’s admin and policy surfaces for **“upload custom apps”** are aimed at **organizational** Teams (Microsoft 365 / Entra ID). On **consumer / personal** Teams, users often **cannot** sideload the same class of line-of-business apps, or the option is missing or blocked by policy.

**What to do before you build anything**

1. In Teams, try **Apps → Manage your apps → Upload an app → Upload a custom app** (wording varies by client).  
2. If upload or install of a custom app is **not available**, treat **native in-Teams two-way** as **blocked** on that identity.

**Low-cost escape hatch (still “your” Teams, minimal spend)**

- Enroll in the **[Microsoft 365 Developer Program](https://developer.microsoft.com/microsoft-365/dev-program)** (free renewable developer sandbox with E5-style capabilities) **or** use the smallest M365 Business tier you need for a one-person org.  
- Run Teams there, sideload your bot, and keep **notifications + chat** on one agent.

That path is usually **cheaper than Copilot Studio** and avoids fighting consumer-client limitations.

---

## 2. Target reference architecture

At a high level: **Teams** talks to **Azure Bot / Bot Framework**; Bot Framework delivers activities to your **VPS relay**; the relay invokes **OpenClaw** (or a future HTTP surface) and returns the reply activity; **async** jobs and fan-out notifications can go through **n8n** or the same relay.

```mermaid
flowchart LR
  subgraph clients[Clients]
    Teams[Teams client]
  end

  subgraph msft[Microsoft cloud]
    BF[Bot Framework / Teams channel]
  end

  subgraph vps[Hostinger VPS]
    Caddy[Caddy TLS]
    Relay[teams-relay Bot endpoint]
    OC[OpenClaw container]
    Br[Browserless]
    N8N[n8n optional]
  end

  subgraph git[GitHub]
    Repo[Repo: relay + compose + manifests]
    GHA[Actions: deploy + smoke]
  end

  Teams <--> BF
  BF <--> |HTTPS /api/messages| Caddy
  Caddy --> Relay
  Relay <--> OC
  OC --> Br
  Relay -.->|async / ops| N8N
  Repo --> GHA --> vps
```

---

## 3. Two conversation paths

### 3.1 Synchronous two-way (user message → agent → reply in same thread)

| Step | Component | Notes |
|------|-----------|--------|
| 1 | User posts in Teams chat with bot | 1:1 or group depending on manifest / installation |
| 2 | Bot Framework | POSTs an `activity` to your relay |
| 3 | `teams-relay` | Validates auth (see §6), maps `conversation` + `user` to an **allowlist**, builds an internal **agent request** |
| 4 | OpenClaw | Runs tool/model loop; returns text (and optional adaptive card in a later iteration) |
| 5 | Relay | Returns HTTP 200 with Bot Framework `activity` payloads (or uses adapter send) |
| 6 | Teams | User sees reply |

This path must stay **fast enough** for Bot Framework timeouts (typically on the order of **15 seconds** for many scenarios — confirm for your stack; use **typing** or **202 + proactive** pattern if the agent needs longer).

### 3.2 Proactive notifications (agent or schedule → Teams without a new user message)

| Trigger | Example | Delivery |
|---------|---------|----------|
| OpenClaw / job completion | “Draft ready”, “Publish blocked by policy” | Relay calls **Bot Framework REST** with stored `conversationReference`, or Graph if you adopt it later |
| Cron / monitoring | Daily spend cap, health check | **n8n** Schedule → HTTP to relay `/notify` or Microsoft Graph **if** permitted for your tenant type |

Store **conversation references** when the user first talks to the bot (standard Bot Framework pattern).

---

## 4. Repository + VPS layout (suggested)

| Area | Purpose |
|------|---------|
| `self-host/openclaw-taplio/` | Existing OpenClaw + browser + Caddy |
| `teams-relay/` (new, small service) | Bot Framework endpoint, allowlists, mapping to OpenClaw |
| `teams-app/` | Teams **app manifest** + icons (zip for sideload) |
| `.github/workflows/` | Deploy compose + relay; run smoke test against `/health` |

On the VPS, a single Compose project can add:

- `teams-relay` service (internal port, e.g. 3456)  
- Caddy route: `https://teams-agent.example.com` → `teams-relay:3456`  
- Existing `https://openclaw.example.com` → `openclaw:3000` (unchanged)

Keep **separate hostnames** so you can rotate certs and restrict paths independently.

---

## 5. GitHub → Hostinger deployment workflow

**Intent:** every merge to `main` (or tag) updates the VPS without manual SSH edits.

1. **Secrets** in GitHub: `VPS_HOST`, `VPS_USER`, `SSH_PRIVATE_KEY`, optional `DEPLOY_PATH`.  
2. **Action** steps: `rsync` or `scp` updated compose + relay; `docker compose pull && docker compose up -d`; hit `/health`.  
3. **Operational**: you already have patterns under `self-host/` for bootstrap; mirror that discipline for `/opt/openclaw-taplio` or a unified `/opt/exsto-agents` tree.

Do **not** commit `.env` or `openclaw-agent.json` with secrets; render on the server or inject via GH **environment secrets** + a locked-down step.

---

## 6. Security checklist (non-negotiable)

- **MicrosoftBotFramework** auth: validate JWT on every incoming activity (use the official SDK / middleware).  
- **Allowlist**: map Teams **AAD object ID** or stable tenant user id to permitted agents; default deny.  
- **Rate limits** on relay (per conversation and global) to cap LLM cost.  
- **Idempotency** for notification sends if n8n retries.  
- **Separate** Taplio/LinkedIn credentials from Teams relay; assume relay is internet-facing.  
- **Audit** outbound notifications (who, what channel, correlation id).

---

## 7. n8n’s role (optional but useful)

Use **n8n** when the flow is **branchy, retried, or human-in-the-loop**, not in the **tight** Bot Framework reply path unless latency is acceptable.

Examples:

- Post “publish approved” only after a **manual approval** node  
- Aggregate **daily digest** of agent runs into Teams  
- On failure: send **secondary** alert to email/SMS

A starter workflow template lives in the repo: `n8n-workflows/workflow-openclaw-teams-orchestration.template.json` (import and re-point URLs).

---

## 8. OpenClaw integration note

Today’s compose template wires **Telegram env vars** into OpenClaw. For Teams you need **one** of:

1. **Native** OpenClaw HTTP or CLI API (if/when exposed by the image) — relay calls it directly.  
2. **Internal bridge** (temporary): relay formats messages similarly to how the Telegram layer expects them — only if the image documents that contract.  
3. **Dual control plane**: Teams for **read-heavy** or **notifications**, Telegram for **commands** until (1) exists.

Phase your build: **relay + echo bot + allowlist** first; then wire **real** agent calls.

---

## 9. Cost snapshot

| Item | Typical cost |
|------|----------------|
| Hostinger VPS | Already sunk |
| Domain + TLS | Usually low; Let’s Encrypt via Caddy |
| Azure Bot registration | Generally **no hosting charge** when **you** host the web app; pay only for other Azure resources you add |
| Microsoft 365 | **$0** in developer sandbox **or** small paid SKU if you leave consumer |
| LLM API | Primary variable — enforce caps (`AGENT_MAX_STEPS`, daily limits, relay rate limits) |
| GitHub Actions | Within free tier for modest deploy frequency |

---

## 10. Implementation phases (practical order)

1. **Validate** Teams client can sideload custom app; if not, decide on **developer M365 tenant** (recommended).  
2. **Azure**: App registration + Bot Channels registration; note app id/password; enable Teams channel.  
3. **VPS**: Deploy `teams-relay` behind Caddy; Microsoft’s “Test connection” succeeds.  
4. **Teams**: Install app package; 1:1 chat → echo → allowlist.  
5. **Agent**: Replace echo with OpenClaw invocation + timeout / typing strategy.  
6. **Notifications**: Persist conversation references; send proactive test message.  
7. **n8n**: Add optional workflows for digests and escalations.  
8. **GitHub Actions**: Automate deploy + smoke.

---

## 11. Consumer Teams if you cannot leave the personal account

You may need a **hybrid** product design:

- **Notifications**: whatever Microsoft permits (connector, Power Automate with personal account, or email-to-Teams experiments) — **verify** each connector against **personal** accounts.  
- **Two-way**: often **not** achievable with the same quality as Bot Framework without **org** Teams or a **published** Microsoft app.

Be explicit with stakeholders: **consumer** identity may cap the architecture; the **cheapest reliable** fix is usually a **dev/solo M365** environment for the agent channel.
