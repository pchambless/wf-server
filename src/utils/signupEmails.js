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
