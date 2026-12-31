import logger from './logger.js';
import { redactValue, hasSecret, REDACTED } from './redact.js';

const BASE_URL = process.env.N8N_BASE_URL || 'https://n8n.whatsfresh.app';
const WEBHOOK_SECRET = process.env.N8N_WEBHOOK_SECRET;

if (!WEBHOOK_SECRET) {
  logger.warn('[n8nClient] N8N_WEBHOOK_SECRET not set - calls will go out without the shared-secret header');
}

export { BASE_URL as N8N_BASE };

// sensitive: the SQL text itself holds a password, so the query is left out of the log. A body with a password field counts
// too. For both, n8n's error text is left out as well: it repeats the failed query, and callers log the thrown message.
export async function callWorkflow(webhookPath, body = {}, { sensitive = false } = {}) {
  const url = `${BASE_URL}/webhook/${webhookPath}`;
  const payload = JSON.stringify(body);
  const startedAt = Date.now();
  const hideText = sensitive || hasSecret(body);
  const safeBody = redactValue(body);
  if (sensitive && safeBody.query) safeBody.query = REDACTED;

  let response;
  try {
    response = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(WEBHOOK_SECRET ? { 'X-Webhook-Secret': WEBHOOK_SECRET } : {})
      },
      body: payload
    });
  } catch (err) {
    logger.error('[n8nClient] Request failed', {
      webhookPath,
      durationMs: Date.now() - startedAt,
      body: safeBody,
      error: err.message
    });
    throw new Error(`n8n unreachable [${webhookPath}]: ${err.message}`);
  }

  if (!response.ok) {
    const text = hideText ? REDACTED : await response.text();
    logger.error('[n8nClient] Response failed', {
      webhookPath,
      status: response.status,
      ok: response.ok,
      durationMs: Date.now() - startedAt,
      body: safeBody,
      responseText: text
    });
    throw new Error(`n8n error [${webhookPath}] ${response.status}: ${text}`);
  }

  logger.info('[n8nClient] Success', {
    webhookPath,
    status: response.status,
    durationMs: Date.now() - startedAt,
    body: safeBody
  });

  const contentType = response.headers.get('content-type') || '';
  if (contentType.includes('text/html')) {
    return response.text();
  }

  const text = await response.text();
  if (!text) return null;
  
  try {
    const parsed = JSON.parse(text);
    if (Array.isArray(parsed) && parsed[0]?._isHtml) {
      return parsed[0].html;
    }
    return parsed;
  } catch {
    return text;
  }
}
