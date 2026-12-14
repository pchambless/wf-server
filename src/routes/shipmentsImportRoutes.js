import { Router } from 'express';
import { callWorkflow } from '../utils/n8nClient.js';
import logger from '../utils/logger.js';

// Task 1001: shipments import. The browser reads the maker's CSV as text and posts it here; this route parses it,
// maps the template headers, and hands the rows to the shipments-import workflow (studio.f_shipment_import_api),
// which takes the account from the signed-in user's session. No file upload plumbing: text only, size-capped.
const router = Router();

const MAX_CSV_CHARS = 1_000_000;
const MAX_ROWS = 2000;

// Template header (any case, spaces or underscores) -> staging column
const HEADERS = {
  shipdate: 'ship_date', date: 'ship_date',
  customer: 'customer',
  customercity: 'customer_city', city: 'customer_city',
  customerstate: 'customer_state', state: 'customer_state',
  customerphone: 'customer_phone', phone: 'customer_phone',
  customeremail: 'customer_email', email: 'customer_email',
  batchnumber: 'batch_number', batch: 'batch_number', lotcode: 'batch_number',
  quantity: 'quantity', qty: 'quantity',
  unit: 'unit',
  reference: 'reference',
  comments: 'comments'
};
const REQUIRED = ['ship_date', 'customer', 'batch_number', 'quantity'];

// RFC 4180 CSV: quoted fields, doubled quotes, commas and line breaks inside quotes.
export function parseCsv(text) {
  const rows = [];
  let row = [], field = '', quoted = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c === '"') {
        if (text[i + 1] === '"') { field += '"'; i++; } else quoted = false;
      } else field += c;
    } else if (c === '"') quoted = true;
    else if (c === ',') { row.push(field); field = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      row.push(field); rows.push(row); row = []; field = '';
    } else field += c;
  }
  if (field !== '' || row.length) { row.push(field); rows.push(row); }
  return rows.filter((r) => r.some((v) => v.trim() !== ''));
}

export function csvToRows(text) {
  const table = parseCsv(String(text).replace(/^﻿/, ''));
  if (table.length < 2) return { error: 'The file needs a header row and at least one shipment row.' };
  const cols = table[0].map((h) => HEADERS[h.toLowerCase().replace(/[^a-z]/g, '')] || null);
  const missing = REQUIRED.filter((k) => !cols.includes(k));
  if (missing.length) {
    return { error: 'Missing column' + (missing.length > 1 ? 's' : '') + ': ' + missing.join(', ').replace(/_/g, ' ') + '. Start from the blank template.' };
  }
  const rows = table.slice(1).map((r) => {
    const o = {};
    cols.forEach((k, i) => { if (k && o[k] === undefined) o[k] = (r[i] ?? '').trim(); });
    return o;
  });
  if (rows.length > MAX_ROWS) return { error: `Up to ${MAX_ROWS} rows per file. Split the file and import each part.` };
  return { rows };
}

router.post('/shipments-import', async (req, res) => {
  const email = req.session?.current_user_email;
  if (!email) return res.status(401).json({ success: false, error: 'Unauthorized' });

  const action = req.body?.action === 'import' ? 'import' : 'check';
  const upload = String(req.body?.upload || '').slice(0, 120);
  let rows = [];

  if (action === 'check') {
    const csv = req.body?.csv;
    if (typeof csv !== 'string' || !csv.trim()) return res.status(400).json({ success: false, error: 'Choose a CSV file first.' });
    if (csv.length > MAX_CSV_CHARS) return res.status(413).json({ success: false, error: 'The file is too large (1 MB at most).' });
    const parsed = csvToRows(csv);
    if (parsed.error) return res.status(422).json({ success: false, error: parsed.error });
    rows = parsed.rows;
  }

  logger.info('[api] Request', { path: '/api/shipments-import', action, upload, rows: rows.length, email });
  try {
    const result = await callWorkflow('shipments-import', { user: email, action, upload, rows });
    const raw = Array.isArray(result) ? result[0] : result;
    const out = typeof raw?.result === 'string' ? JSON.parse(raw.result) : (raw?.result || raw);
    logger.info('[api] Response', { path: '/api/shipments-import', action, success: out?.success, counts: out?.counts });
    // studio.f_shipment_import_api always answers with a true/false success and, on failure, a plain message.
    // Anything else is an n8n or database error object (it can carry the failed query text): log it, send a plain message.
    if (typeof out?.success !== 'boolean' || (out.error !== undefined && typeof out.error !== 'string')) {
      logger.error('[api] Shipments import failed', { path: '/api/shipments-import', action, detail: JSON.stringify(out?.error ?? out ?? null).slice(0, 500) });
      return res.status(422).json({ success: false, error: 'The import could not run. Try again, or tell us if it keeps happening.' });
    }
    res.status(out.success ? 200 : 422).json(out);
  } catch (err) {
    logger.error('[api] Response', { path: '/api/shipments-import', success: false, error: err.message });
    res.status(500).json({ success: false, error: 'Server error' });
  }
});

export default router;
