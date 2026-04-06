/**
 * Exsto ops HTTP relay: public GET surface for OpenClaw web_fetch (GET-only).
 * Server-side POST to n8n webhooks + static workflow catalog.
 */
import http from "node:http";
import fs from "node:fs";
import { URL } from "node:url";

const PORT = Number(process.env.PORT || 3995);
const TOKEN = (process.env.OPS_RELAY_TOKEN || "").trim();
const EXSTO = (process.env.EXSTO_AGENT_DB_URL || "").replace(/\/+$/, "");
const PI = (process.env.PROJECT_INTEGRITY_URL || "").replace(/\/+$/, "");
const N8N = (process.env.N8N_WEBHOOK_URL || "").replace(/\/+$/, "");
const CATALOG_PATH = (process.env.WORKFLOWS_CATALOG_PATH || "/app/catalog.json").trim();

function json(res, status, body) {
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
  });
  res.end(JSON.stringify(body));
}

function text(res, status, body, ct = "text/plain; charset=utf-8") {
  res.writeHead(status, { "Content-Type": ct, "Cache-Control": "no-store" });
  res.end(body);
}

function authOk(req, url) {
  if (!TOKEN) return true;
  const q = url.searchParams.get("token");
  if (q === TOKEN) return true;
  const auth = req.headers.authorization || "";
  const m = /^Bearer\s+(.+)$/i.exec(auth);
  if (m && m[1] === TOKEN) return true;
  return false;
}

async function fetchText(method, targetUrl, bodyObj) {
  const opt = {
    method,
    headers: { Accept: "application/json, text/plain;q=0.9,*/*;q=0.8" },
  };
  if (bodyObj !== undefined && method !== "GET") {
    opt.headers["Content-Type"] = "application/json";
    opt.body = JSON.stringify(bodyObj);
  }
  const r = await fetch(targetUrl, opt);
  const t = await r.text();
  let parsed;
  try {
    parsed = JSON.parse(t);
  } catch {
    parsed = { raw: t.slice(0, 8000) };
  }
  return { status: r.status, parsed, raw: t };
}

const server = http.createServer(async (req, res) => {
  try {
    const host = req.headers.host || "localhost";
    const url = new URL(req.url || "/", `http://${host}`);

    if (req.method === "GET" && url.pathname === "/health") {
      json(res, 200, { ok: true, service: "exsto-ops-relay" });
      return;
    }

    if (!authOk(req, url)) {
      json(res, 401, { error: "unauthorized" });
      return;
    }

    if (req.method === "GET" && url.pathname === "/v1/platform-health") {
      if (!EXSTO || !PI) {
        json(res, 500, { error: "EXSTO_AGENT_DB_URL or PROJECT_INTEGRITY_URL not set" });
        return;
      }
      const [exstoH, piH] = await Promise.all([
        fetchText("GET", `${EXSTO}/health`),
        fetchText("GET", `${PI}/api/health`),
      ]);
      json(res, 200, {
        exsto_agent_db: { httpStatus: exstoH.status, body: exstoH.parsed },
        project_integrity: { httpStatus: piH.status, body: piH.parsed },
        checked_at: new Date().toISOString(),
      });
      return;
    }

    if (req.method === "GET" && url.pathname === "/v1/workflows/catalog") {
      let raw;
      try {
        raw = fs.readFileSync(CATALOG_PATH, "utf8");
      } catch (e) {
        json(res, 500, { error: "catalog_read_failed", detail: String(e?.message || e) });
        return;
      }
      let data;
      try {
        data = JSON.parse(raw);
      } catch {
        json(res, 500, { error: "catalog_invalid_json" });
        return;
      }
      json(res, 200, data);
      return;
    }

    if (req.method === "GET" && url.pathname === "/v1/n8n/trigger") {
      const path = (url.searchParams.get("webhook_path") || "").trim().replace(/^\/+/, "");
      const bodyStr = url.searchParams.get("body") || "";
      if (!N8N) {
        json(res, 500, { error: "N8N_WEBHOOK_URL not set" });
        return;
      }
      if (!path) {
        json(res, 400, { error: "missing_webhook_path" });
        return;
      }
      let payload = {};
      if (bodyStr) {
        try {
          payload = JSON.parse(decodeURIComponent(bodyStr));
        } catch {
          json(res, 400, { error: "body_must_be_url_encoded_json" });
          return;
        }
      }
      const target = `${N8N}/webhook/${path}`;
      const out = await fetchText("POST", target, payload);
      json(res, 200, {
        n8n_http_status: out.status,
        n8n_response: out.parsed,
        triggered_at: new Date().toISOString(),
      });
      return;
    }

    if (req.method === "GET" && url.pathname === "/v1/programmes") {
      if (!EXSTO) {
        json(res, 500, { error: "EXSTO_AGENT_DB_URL not set" });
        return;
      }
      const out = await fetchText("GET", `${EXSTO}/programmes`);
      json(res, out.status === 200 ? 200 : 502, {
        upstream_status: out.status,
        programmes: out.parsed,
      });
      return;
    }

    if (req.method === "GET" && url.pathname.startsWith("/v1/milestones/")) {
      const id = url.pathname.slice("/v1/milestones/".length).split("/")[0];
      if (!id || !EXSTO) {
        json(res, 400, { error: "missing_programme_id_or_exsto_url" });
        return;
      }
      const out = await fetchText("GET", `${EXSTO}/programmes/${encodeURIComponent(id)}/milestones`);
      json(res, out.status === 200 ? 200 : 502, {
        programme_id: id,
        upstream_status: out.status,
        milestones: out.parsed,
      });
      return;
    }

    json(res, 404, { error: "not_found" });
  } catch (e) {
    json(res, 500, { error: "relay_error", detail: String(e?.message || e) });
  }
});

server.listen(PORT, "0.0.0.0", () => {
  console.log(`exsto-ops-relay listening on :${PORT} token=${TOKEN ? "on" : "off"}`);
});
