/**
 * Bot Framework adapter → OpenClaw Gateway OpenAI-compatible chat.
 * @see https://docs.openclaw.ai/gateway/openai-http-api
 */

import express from 'express';
import { CloudAdapter, ConfigurationBotFrameworkAuthentication } from 'botbuilder';

const PORT = Number(process.env.PORT || 3978);
const OPENCLAW_URL = (process.env.OPENCLAW_URL || 'http://openclaw:3000').replace(/\/$/, '');
const OPENCLAW_TOKEN = process.env.OPENCLAW_GATEWAY_TOKEN || '';
/** Agent target for Gateway OpenAI surface — NOT the same as OPENCLAW_MODEL (provider id in .env). */
const OPENCLAW_GATEWAY_MODEL = process.env.OPENCLAW_GATEWAY_MODEL || 'openclaw/default';
/** Max ms for OpenClaw round-trip (keep under typical Bot Framework handler limits). */
const OPENCLAW_TIMEOUT_MS = Number(process.env.OPENCLAW_TIMEOUT_MS || 14000);

const allowlist = parseAllowlist(process.env.ALLOWED_TEAMS_USER_IDS);

function parseAllowlist(raw) {
  if (!raw || !String(raw).trim()) return null;
  const set = new Set(
    String(raw)
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .filter(Boolean),
  );
  return set.size ? set : null;
}

function sessionKeyFromContext(context) {
  const conv = context.activity.conversation?.id || 'unknown-conv';
  const aad = context.activity.from?.aadObjectId || context.activity.from?.id || 'unknown-user';
  return `teams:${aad}:${conv}`;
}

function userFieldFromContext(context) {
  const aad = context.activity.from?.aadObjectId;
  if (aad) return `teams:${aad}`;
  return context.activity.from?.id || 'teams-anon';
}

async function invokeOpenClawChat({ user, sessionKey, text }) {
  if (!OPENCLAW_TOKEN) {
    return {
      reply:
        'Relay misconfigured: set OPENCLAW_GATEWAY_TOKEN for the OpenClaw Gateway (same secret the gateway expects for Bearer auth).',
    };
  }

  const url = `${OPENCLAW_URL}/v1/chat/completions`;
  const body = {
    model: OPENCLAW_GATEWAY_MODEL,
    messages: [{ role: 'user', content: text }],
    user,
    stream: false,
  };

  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), OPENCLAW_TIMEOUT_MS);

  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${OPENCLAW_TOKEN}`,
        'x-openclaw-session-key': sessionKey,
        'x-openclaw-message-channel': 'msteams',
      },
      body: JSON.stringify(body),
      signal: controller.signal,
    });

    const json = await res.json().catch(() => ({}));

    if (res.status === 401 || res.status === 403) {
      return {
        reply: 'OpenClaw rejected the gateway token (401/403). Check OPENCLAW_GATEWAY_TOKEN vs gateway auth.',
      };
    }

    if (res.status === 404) {
      return {
        reply:
          'OpenClaw returned 404 for /v1/chat/completions. Enable gateway.http.endpoints.chatCompletions in OpenClaw config — see docs.openclaw.ai/gateway/openai-http-api — or use OpenClaw’s native @openclaw/msteams plugin instead of this relay.',
      };
    }

    if (!res.ok) {
      const msg = json?.error?.message || json?.message || res.statusText;
      return { reply: `OpenClaw error (${res.status}): ${msg}` };
    }

    const content =
      json?.choices?.[0]?.message?.content ||
      json?.choices?.[0]?.delta?.content ||
      '';

    if (!content) {
      return { reply: 'OpenClaw returned an empty assistant message.' };
    }

    return { reply: content };
  } catch (e) {
    const aborted = e?.name === 'AbortError';
    return {
      reply: aborted
        ? `OpenClaw request timed out after ${OPENCLAW_TIMEOUT_MS}ms.`
        : `OpenClaw request failed: ${e?.message || e}`,
    };
  } finally {
    clearTimeout(t);
  }
}

function assertBotCredentials() {
  const appId = process.env.MICROSOFT_APP_ID;
  const appPwd = process.env.MICROSOFT_APP_PASSWORD;
  if (!appId || !appPwd) {
    console.error(
      'Missing MICROSOFT_APP_ID or MICROSOFT_APP_PASSWORD (Azure Bot / App registration).',
    );
    process.exit(1);
  }
}

assertBotCredentials();

const botAuth = new ConfigurationBotFrameworkAuthentication({
  MicrosoftAppId: process.env.MICROSOFT_APP_ID,
  MicrosoftAppPassword: process.env.MICROSOFT_APP_PASSWORD,
  MicrosoftAppTenantId: process.env.MICROSOFT_APP_TENANT_ID || undefined,
  MicrosoftAppType: process.env.MICROSOFT_APP_TYPE || 'MultiTenant',
});

const adapter = new CloudAdapter(botAuth);

adapter.onTurnError = async (context, error) => {
  console.error('[teams-relay] onTurnError', error);
  await context.sendActivity('Temporary error in the Teams relay. Check server logs.');
};

const app = express();

app.use(express.json());

app.get('/health', (_req, res) => {
  res.json({ ok: true, service: 'openclaw-teams-relay' });
});

app.post('/api/messages', (req, res) => {
  adapter.process(req, res, async (context) => {
    if (context.activity.type !== 'message') {
      return;
    }

    const aad = context.activity.from?.aadObjectId?.toLowerCase?.();
    if (allowlist && (!aad || !allowlist.has(aad))) {
      await context.sendActivity('You are not authorized to use this bot.');
      return;
    }

    const text = (context.activity.text || '').trim();
    if (!text) {
      await context.sendActivity('Send a text message (attachments are not handled yet).');
      return;
    }

    await context.sendActivities([{ type: 'typing' }]);

    const sessionKey = sessionKeyFromContext(context);
    const user = userFieldFromContext(context);
    const { reply } = await invokeOpenClawChat({ user, sessionKey, text });
    await context.sendActivity(truncateForTeams(reply));
  });
});

function truncateForTeams(s, max = 3800) {
  const str = String(s);
  if (str.length <= max) return str;
  return `${str.slice(0, max - 20)}… [truncated]`;
}

app.listen(PORT, '0.0.0.0', () => {
  console.log(`teams-relay listening on :${PORT} → OpenClaw ${OPENCLAW_URL}/v1/chat/completions`);
});
