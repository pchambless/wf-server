// What may not reach a log: passwords, tokens and keys, wherever a field name says so (f_password, new_password, apiKey ...).
const SECRET_KEY = /pass(word|wd)|secret|token|authorization|api_?key|credential/i;
export const REDACTED = '[REDACTED]';

export function redactValue(value, key = '') {
  if (SECRET_KEY.test(key) && value !== null && value !== undefined && typeof value !== 'boolean') return REDACTED;
  if (Array.isArray(value)) return value.map((item) => redactValue(item));
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, redactValue(v, k)]));
  }
  return value;
}

export function hasSecret(value) {
  if (!value || typeof value !== 'object') return false;
  return Object.entries(value).some(([k, v]) => (SECRET_KEY.test(k) && Boolean(v) && typeof v !== 'boolean') || hasSecret(v));
}

// A page address for the request log: the value of any secret-named query field is replaced, however the name is encoded.
export function redactUrl(url) {
  const text = String(url || '');
  const at = text.indexOf('?');
  if (at < 0) return text;
  const query = text.slice(at + 1).split('&').map((pair) => {
    const eq = pair.indexOf('=');
    if (eq < 0) return pair;
    let name = pair.slice(0, eq);
    try { name = decodeURIComponent(name); } catch { /* malformed: test it as typed */ }
    return SECRET_KEY.test(name) ? `${pair.slice(0, eq)}=${REDACTED}` : pair;
  });
  return `${text.slice(0, at)}?${query.join('&')}`;
}
