import { Router } from 'express';
import { callWorkflow } from '../utils/n8nClient.js';
import logger from '../utils/logger.js';

const router = Router();

// Tips & Gems (task 1041, was What's New, task 846): the appbar button shows the newest release, then every page tip
// and gem grouped by nav menu group (the feature-catalog workflow).
// The two halves come from different places on purpose:
// - Release notes live in the agile schema on the dev droplet, so the whats-new workflow (dev n8n, read-only) builds them.
//   Dev and local call their own n8n; prod sets WHATS_NEW_URL to dev's webhook (https://n8n.whatsfresh.app/webhook/whats-new)
//   and sends the shared webhook secret, so prod needs no login to dev's database. limit 1 = newest release only.
// - Page tips live in studio.page_tips, which ships with each release, so feature-catalog runs on this server's own n8n:
//   prod lists only tips for features that reached prod.
// Route path and action name (show_whats_new) are kept so nothing else has to change.
const WHATS_NEW_URL = process.env.WHATS_NEW_URL || '';
const UNAVAILABLE = '<p>Tips &amp; Gems is not available right now. Please try again later.</p>';

const htmlOf = (result) => (Array.isArray(result) ? result[0] : result)?.html;

async function fetchLatestRelease() {
  if (!WHATS_NEW_URL) return htmlOf(await callWorkflow('whats-new', { limit: 1 }));
  const response = await fetch(WHATS_NEW_URL, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(process.env.N8N_WEBHOOK_SECRET ? { 'X-Webhook-Secret': process.env.N8N_WEBHOOK_SECRET } : {})
    },
    body: JSON.stringify({ limit: 1 }),
    signal: AbortSignal.timeout(10000)
  });
  if (!response.ok) throw new Error(`whats-new returned ${response.status}`);
  return htmlOf(await response.json());
}

router.get('/whats-new', async (req, res) => {
  if (!req.session?.current_user_email) return res.status(401).type('text').send('Unauthorized');
  // Either half may fail on its own (dev's webhook down, say); show whatever came back.
  const [latest, catalog] = await Promise.allSettled([fetchLatestRelease(), callWorkflow('feature-catalog', {}).then(htmlOf)]);
  if (latest.status === 'rejected') logger.error('[api] whats-new failed', { error: latest.reason?.message });
  if (catalog.status === 'rejected') logger.error('[api] feature-catalog failed', { error: catalog.reason?.message });
  const parts = [];
  // The latest release is folded (Paul 2026-12-10) so the areas show first; its summary carries the release date
  // from the notes' own heading. Same details name as the areas, so one box is open at a time.
  if (latest.status === 'fulfilled' && latest.value) {
    const released = (latest.value.match(/<h2[^>]*>([^<]*)<\/h2>/) || [])[1] || '';
    parts.push('<details class="tips-gems-area tips-gems-latest" name="tips-gems"><summary><strong>Latest release</strong>'
      + (released ? ` <span class="tips-gems-when">${released}</span>` : '') + `</summary>${latest.value}</details>`);
  }
  if (catalog.status === 'fulfilled' && catalog.value) parts.push(`<h3 class="tips-gems-heading">Tips &amp; Gems by area</h3>${catalog.value}`);
  res.type('html').send(parts.join('') || UNAVAILABLE);
});

export default router;
