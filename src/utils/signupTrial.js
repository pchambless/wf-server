import { callWorkflow } from './n8nClient.js';
import logger from './logger.js';

// Starts the 30-day Stripe trial for a new account (task 1203). Off unless SIGNUP_TRIAL_ENABLED=true, so a server
// without the start-trial workflow keeps the by-hand routine. Never throws: a Stripe problem must not touch the signup.
const WAIT_MS = 30000;

export const signupTrialEnabled = () => process.env.SIGNUP_TRIAL_ENABLED === 'true';

// null = switched off. Otherwise { started, trial_end?, customer?, subscription?, error? }
export async function startSignupTrial(account_id) {
  if (!signupTrialEnabled()) return null;
  let timer;
  try {
    const res = await Promise.race([
      callWorkflow('start-trial', { account_id }),
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error('no answer in time; it may still have worked')), WAIT_MS);
      })
    ]);
    const { customer, subscription, trial_end } = res || {};
    if (res?.success === true && Number.isFinite(trial_end)) {
      logger.info('[signup-trial] started', { account_id, customer, subscription });
      return { started: true, customer, subscription, trial_end: new Date(trial_end * 1000) };
    }
    logger.warn('[signup-trial] not started', { account_id, customer, subscription, error: res?.error });
    return { started: false, customer, subscription, error: res?.error || 'no reason given' };
  } catch (err) {
    logger.warn('[signup-trial] failed', { account_id, error: err.message });
    return { started: false, error: err.message };
  } finally {
    clearTimeout(timer);
  }
}
