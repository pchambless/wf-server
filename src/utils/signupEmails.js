import { callWorkflow } from './n8nClient.js';
import logger from './logger.js';

// Signup emails (task 663). Fire-and-forget: a mail problem must never break or slow a registration, so the
// caller does not await this and every failure is only logged. Plain text only; no password or other secret
// is ever put in either message.
const ALERT_RECIPIENTS = (process.env.SIGNUP_ALERT_RECIPIENTS || 'pc7900@gmail.com,joel@twomenandagarden.com')
  .split(',')
  .map((a) => a.trim())
  .filter(Boolean);

const oneLine = (v) => String(v || '').replace(/\s+/g, ' ').trim();

const longDate = (d) =>
  d.toLocaleDateString('en-US', { timeZone: 'America/Chicago', year: 'numeric', month: 'long', day: 'numeric' });

// trial: null when the Stripe step is switched off, else what startSignupTrial returned (task 1203).
const billingLine = (trial) =>
  trial?.started
    ? `Your 30-day free trial runs through ${longDate(trial.trial_end)}. You don't need a card to start. Before it ends, we'll email you a link for adding one. After the trial it's $30 a month, or $300 a year if you'd rather pay yearly.`
    : "We'll be in touch about billing.";

const alertBilling = (trial, account_id) => {
  if (trial?.started) {
    return [
      `Stripe: 30-day trial started at $30/month, ends ${longDate(trial.trial_end)}. Nothing to set up by hand.`,
      `Customer ${trial.customer}, subscription ${trial.subscription}, both saved on account ${account_id}.`,
      'If this maker was promised a different price, change the subscription in Stripe before the trial ends.'
    ];
  }
  const byHand = [
    'Joel: please create a Stripe customer and subscribe this account to the right plan. When it exists,',
    `tell Paul the Stripe customer id so it can be recorded on account ${account_id}.`
  ];
  if (!trial) return byHand;
  return [
    `Stripe: THE TRIAL DID NOT START BY ITSELF (${oneLine(trial.error).slice(0, 200)}).`,
    `Look in Stripe first, so nobody is added twice. Customer: ${trial.customer || 'none reported'}. Subscription: ${trial.subscription || 'none reported'}.`,
    ...byHand
  ];
};

export function sendSignupEmails({ first_name, last_name, email, company_name, zip_code, account_id, user_id, trial = null }) {
  const first = oneLine(first_name);
  const company = oneLine(company_name);

  const welcome = {
    to: email,
    subject: 'Welcome to WhatsFresh',
    text: [
      `Hi ${first},`,
      '',
      `Your WhatsFresh account for ${company} is ready. Sign in any time at https://v2.whatsfresh.app/login with the email you registered with.`,
      '',
      `${billingLine(trial)} If anything is confusing or missing, use the Feedback button in the app. It comes straight to us and we answer it.`,
      '',
      'Thanks for trying WhatsFresh.',
      'Paul'
    ].join('\n'),
    reply_to: 'pc7900@gmail.com'
  };

  const alertText = [
    'New WhatsFresh signup',
    '',
    `Name: ${oneLine(first_name)} ${oneLine(last_name)}`,
    `Company: ${company}`,
    `Email: ${oneLine(email)}`,
    `Zip: ${oneLine(zip_code)}`,
    `Account id: ${account_id}   User id: ${user_id}`,
    '',
    ...alertBilling(trial, account_id),
    '',
    'Internal note for Paul and Joel: please do not forward this email to the customer.'
  ].join('\n');

  const messages = [
    { label: 'welcome', body: welcome },
    ...ALERT_RECIPIENTS.map((to) => ({
      label: 'alert',
      body: { to, subject: `New WhatsFresh signup: ${company}`, text: alertText }
    }))
  ];

  return sendAll(messages, account_id);
}

// A signup that was refused or broke (task 1203): Paul and Joel get told, because the person may need an account
// set up by hand (e.g. a second company on a login that already exists). Typing mistakes the person can fix on the
// page (missing field, short password) do not come here. The endpoint is public, so the same attempt is reported
// once an hour and at most PROBLEM_MAX_PER_HOUR alerts go out in an hour; the rest are only logged.
const HOUR = 60 * 60 * 1000;
const PROBLEM_MAX_PER_HOUR = 10;
const recentProblems = new Map();

const PROBLEM_HELP = {
  'Email already registered': [
    'This email already has a login, so signup refused it.',
    'They may have forgotten they have an account (send them to sign in, or to reset the password), or this may be a',
    'second company, which we add by hand: create the account, connect it to their login, then start the trial in Stripe.'
  ],
  'Company name already registered': [
    'Another active account already has this company name, so signup refused it.',
    'They may already be set up under a different email. Check before creating anything.'
  ]
};

// details: everything typed on the signup page except the password, in the accounts form's order, so an account
// added by hand can be copied from the email. Blank ones stay in, so it is clear they were left empty.
export async function sendSignupProblem({ details = {}, reason, account_id = null }) {
  const { first_name, last_name, email, company_name, description, street_address, city, state_code, zip_code, url } = details;
  const now = Date.now();
  for (const [k, t] of recentProblems) if (now - t >= HOUR) recentProblems.delete(k);
  const short = (v) => oneLine(v).slice(0, 200);
  const typed = (v) => oneLine(v).slice(0, 1000) || '(blank)';
  const key = [email, company_name, reason].map((v) => short(v).toLowerCase()).join('|');
  if (recentProblems.has(key) || recentProblems.size >= PROBLEM_MAX_PER_HOUR) {
    logger.warn('[signup-email] problem alert held back', { reason: short(reason) });
    return [];
  }
  recentProblems.set(key, now);

  const help = PROBLEM_HELP[reason] || [
    account_id
      ? `Account ${account_id} WAS created, but the signup broke after that. They can probably just sign in.`
      : 'Something broke on our side, so they saw an error. Check whether the account exists before creating it by hand.',
    `Error: ${short(reason)}`
  ];
  const text = [
    'A WhatsFresh signup did not go through',
    '',
    ...help,
    '',
    'Person',
    `First name: ${typed(first_name)}`,
    `Last name: ${typed(last_name)}`,
    `Email: ${typed(email)}`,
    '',
    'Account (same order as the Account form)',
    `Name: ${typed(company_name)}`,
    `Street address: ${typed(street_address)}`,
    `City: ${typed(city)}`,
    `State: ${typed(state_code)}`,
    `Zip code: ${typed(zip_code)}`,
    `Website: ${typed(url)}`,
    `Description: ${typed(description)}`,
    '',
    ...(account_id ? [] : ['They have not been emailed.']),
    'Anyone can type any email into the signup page, so check it is really them first.',
    ...(recentProblems.size >= PROBLEM_MAX_PER_HOUR
      ? ['', `This is alert ${PROBLEM_MAX_PER_HOUR} within an hour. Any more this hour are only in the server log.`]
      : [])
  ].join('\n');

  return sendAll(
    ALERT_RECIPIENTS.map((to) => ({
      label: 'problem',
      body: { to, subject: `Signup needs a look: ${short(company_name)}`, text }
    })),
    account_id
  );
}

function sendAll(messages, account_id) {
  return Promise.allSettled(
    messages.map(async ({ label, body }) => {
      try {
        const res = await callWorkflow('send-email', body);
        if (!res || res.success !== true) throw new Error(res?.error || 'send-email did not report success');
        logger.info('[signup-email] sent', { label, account_id });
      } catch (err) {
        logger.warn('[signup-email] failed', { label, account_id, error: err.message });
      }
    })
  );
}
