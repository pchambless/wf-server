import { callWorkflow } from '../utils/n8nClient.js';
import logger from '../utils/logger.js';
import { sendSignupEmails, sendSignupProblem } from '../utils/signupEmails.js';
import { startSignupTrial } from '../utils/signupTrial.js';
import { normalizeEmail, isPlainEmail } from '../utils/emailCheck.js';

export async function handleRegister(req, res) {
  // Typed fields are saved trimmed: stray spaces ended up in names and account names (Bupe, 2026-11-30).
  // Trimming first also makes a field of only spaces count as missing. Passwords are left exactly as typed.
  const clean = (v) => (typeof v === 'string' ? v.trim() : v);
  const { password, confirm_password } = req.body;
  const [first_name, last_name, company_name, zip_code, description, street_address, city, state_code, url] =
    ['first_name', 'last_name', 'company_name', 'zip_code', 'description', 'street_address', 'city', 'state_code', 'url']
      .map((k) => clean(req.body[k]));
  const email = normalizeEmail(req.body.email);

  logger.info('[api] Request', {
    path: '/api/auth/register',
    body: { email, first_name, last_name, company_name, zip_code, password: '[REDACTED]' }
  });

  // Validation
  if (!first_name || !last_name || !email || !password || !company_name || !zip_code) {
    return res.status(400).json({ success: false, message: 'All fields are required' });
  }

  if (!isPlainEmail(email)) {
    return res.status(400).json({ success: false, message: 'Please enter a valid email address' });
  }

  if (password !== confirm_password) {
    return res.status(400).json({ success: false, message: 'Passwords do not match' });
  }

  if (password.length < 8) {
    return res.status(400).json({ success: false, message: 'Password must be at least 8 characters' });
  }

  // Tell Paul and Joel about a signup that did not go through. Not awaited: it must not hold up the answer.
  let account_id = null;
  const reportProblem = (reason) =>
    sendSignupProblem({
      details: { first_name, last_name, email, company_name, description, street_address, city, state_code, zip_code, url },
      reason,
      account_id
    }).catch((e) =>
      logger.warn('[signup-email] problem alert failed', { error: e.message })
    );

  try {
    const esc = (val) => val ? `'${val.replace(/'/g, "''")}'` : 'NULL';
    const result = await callWorkflow('server-query', {
      query: `SELECT * FROM whatsfresh.api_register_user(${esc(email)}, ${esc(password)}, ${esc(first_name)}, ${esc(last_name)}, ${esc(company_name)}, ${esc(zip_code)}, ${esc(description)}, ${esc(street_address)}, ${esc(city)}, ${esc(state_code)}, ${esc(url)})`,
      params: {},
      source: 'register'
    }, { sensitive: true });

    const row = Array.isArray(result) ? result[0] : result;

    if (!row?.success) {
      logger.warn('[api] Response', {
        path: '/api/auth/register',
        success: false,
        reason: row?.error_message || 'registration_failed'
      });
      reportProblem(row?.error_message || 'Registration failed');
      return res.status(400).json({ success: false, message: row?.error_message || 'Registration failed' });
    }

    account_id = row.account_id;

    // Welcome + signup alert (task 663). Not awaited: the account exists, a mail problem must not affect the signup.
    // The Stripe trial (task 1203) goes first so the emails can say how it went; neither holds up the signup.
    startSignupTrial(row.account_id).then((trial) =>
      sendSignupEmails({ first_name, last_name, email, company_name, zip_code, account_id: row.account_id, user_id: row.user_id, trial })
    );

    // Auto-login: set session
    await callWorkflow('setvals', {
      email,
      vals: [{ param_name: 'account_id', param_val: String(row.account_id) }]
    });

    req.session.current_user_email = email;
    req.session.user = { email, first_name, last_name };
    req.session.account_id = row.account_id;

    return req.session.save((err) => {
      if (err) {
        reportProblem(`Session error: ${err.message}`);
        return res.status(500).json({ success: false, message: 'Session error' });
      }

      logger.info('[api] Response', {
        path: '/api/auth/register',
        success: true,
        user_id: row.user_id,
        account_id: row.account_id
      });
      return res.json({ success: true, redirectTo: '/dashboard' });
    });
  } catch (err) {
    logger.error('[api] Response', {
      path: '/api/auth/register',
      success: false,
      error: err.message
    });
    reportProblem(err.message);
    return res.status(500).json({ success: false, message: 'Registration service unavailable' });
  }
}
