import { callWorkflow } from '../utils/n8nClient.js';
import { wrapHtml } from './wrapHtml/index.js';
import { normalizeHtml } from './normalizeHtml.js';
import { resolveLayout } from './resolveLayout.js';
import { hydrateSlots } from './hydrateSlots.js';
import { pageAllowed } from '../utils/pageAccess.js';

let cachedRoutes = [];

export function setRoutes(routes) {
  cachedRoutes = routes;
}

function escapeAttr(str) {
  return String(str)
    .replace(/&/g, '&amp;').replace(/'/g, '&#39;').replace(/"/g, '&quot;')
    .replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function joinClasses(...parts) {
  return parts.filter(Boolean).join(' ');
}



// "Sign in with Google" above the password form on /login, only when GOOGLE_CLIENT_ID is set for this environment.
// The password form stays for anyone without a Google account. The client ID is public (it identifies the app to Google).
function googleSignInHtml() {
  const clientId = process.env.GOOGLE_CLIENT_ID;
  if (!clientId) return '';
  return `<style>
  .google-signin { display: flex; flex-direction: column; align-items: center; gap: 0.75rem; margin-bottom: 1rem; }
  .google-signin-divider { display: flex; align-items: center; gap: 0.75rem; width: 100%; color: #6b7280; font-size: 0.85rem; }
  .google-signin-divider::before, .google-signin-divider::after { content: ''; flex: 1; border-top: 1px solid #d1d5db; }
</style>
<div class="google-signin">
  <div id="g_id_onload" data-client_id="${escapeAttr(clientId)}" data-callback="wfGoogleSignIn"
       data-auto_prompt="false" data-ux_mode="popup"></div>
  <div class="g_id_signin" data-type="standard" data-theme="outline" data-size="large"
       data-text="signin_with" data-shape="rectangular" data-logo_alignment="left"></div>
  <div class="google-signin-divider">or sign in with email</div>
</div>
<script>
window.wfGoogleSignIn = async (response) => {
  try {
    const res = await fetch('/api/auth/google', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ credential: response.credential })
    });
    const data = await res.json();
    if (data.success) window.location.href = data.redirectTo || '/dashboard';
    else alert(data.message || 'Google sign-in failed');
  } catch (e) {
    alert('Google sign-in failed. Please try again or use your password.');
  }
};
</script>
<script src="https://accounts.google.com/gsi/client" async></script>
`;
}

export async function renderPage(req, res, next) {
  const email = req.session?.current_user_email;
  const route = req.path;

  if (route === '/favicon.ico' || route === '/health') return next();

  const routeInfo = cachedRoutes.find(r => r.route === route);
  if (!routeInfo) return next();

  if (routeInfo.group_name === 'public') {
    const shell = await callWorkflow('hydrate-guide', {
      template_name: 'shell-public', source: 'wf-server', format: 'html'
    });
    const formTemplate = routeInfo.page_name + '_form';
    const form = await callWorkflow('hydrate-guide', {
      template_name: formTemplate, source: 'wf-server', format: 'html'
    });

    const titleResult = await callWorkflow('server-query', {
      query: `SELECT title FROM studio.html_templates WHERE name = '${formTemplate}'`,
      params: {},
      source: 'server'
    });
    const title = Array.isArray(titleResult) ? titleResult[0]?.title || '' : '';

    const shellHtml = normalizeHtml(shell);
    let formHtml = normalizeHtml(form);
    if (routeInfo.page_name === 'login') formHtml = googleSignInHtml() + formHtml;
    const combined = shellHtml
      .replace('{{slot:title}}', title)
      .replace('{{slot:form}}', () => formHtml);
    return res.send(wrapHtml(routeInfo.page_name, combined));
  }

  if (!email) return res.redirect('/login');

  if (route !== '/change-password') {
    try {
      const flagResult = await callWorkflow('server-query', {
        query: `SELECT must_change_password FROM whatsfresh.users WHERE email = '${email.replace(/'/g, "''")}'`,
        params: {},
        source: 'server'
      });
      const flagRow = Array.isArray(flagResult) ? flagResult[0] : flagResult;
      if (flagRow?.must_change_password) {
        return res.redirect('/change-password');
      }
    } catch (e) {
      // Non-fatal: if the check itself fails, don't block the whole app on it.
    }
  }

  if (routeInfo.page_name === 'change-password') {
    const shell = await callWorkflow('hydrate-guide', {
      template_name: 'shell-public', source: 'wf-server', format: 'html'
    });
    const form = await callWorkflow('hydrate-guide', {
      template_name: 'change_password_form', source: 'wf-server', format: 'html'
    });
    const shellHtml = normalizeHtml(shell);
    const formHtml = normalizeHtml(form);
    const combined = shellHtml
      .replace('{{slot:title}}', 'Change Password')
      .replace('{{slot:form}}', formHtml);
    return res.send(wrapHtml(routeInfo.page_name, combined));
  }

  // Admin and account-owner pages are checked on the server, not only hidden in the menu (task 859). A page the
  // user may not see answers like an unknown route, before it is stored in the user's context.
  try {
    if (!(await pageAllowed(email, routeInfo.page_id))) return next();
  } catch (e) {
    return res.status(500).send('Failed to check page access');
  }

  try {
    await callWorkflow('setvals', {
      email,
      vals: [{ param_name: 'page_id', param_val: String(routeInfo.page_id) }]
    });
  } catch (e) {
    return res.status(500).send('Failed to set page context');
  }

  let pageInfo, components, slotActions;
  try {
    const structure = await callWorkflow('page-structure', { email });
    pageInfo = structure?.pageInfo;
    components = structure?.components || [];
    slotActions = structure?.slotActions || structure?.pageInfo?.slotActions || {};
    if (!pageInfo?.templateName) {
      return res.status(404).send('Page template not found');
    }

    components.unshift({
      comp_name: 'appbar',
      template_name: 'wf_appbar',
      slot_name: 'appbar',
      page_id: pageInfo.pageID,
      page_title: pageInfo.pageTitle
      // No actions here: Log Out's actions sit on its own button (page-chrome). On this wrapper, a click on any
      // empty appbar space logged the user out (task 1019).
    });
  } catch (e) {
    return res.status(500).send('Failed to fetch page structure');
  }

  const templateResult = await callWorkflow('hydrate-guide', {
    template_name: pageInfo.templateName, source: 'wf-server', email
  });
  let pageHtml = normalizeHtml(templateResult);

  pageHtml = await hydrateSlots(pageHtml, components, slotActions, email);

  let layoutHtml = await resolveLayout(components, email);
  layoutHtml = layoutHtml.replace('{{slot:page}}', pageHtml);

  res.set('Cache-Control', 'no-store');
  // The grid component's comp_name becomes its DOM id (buildHtmxDiv). Exposing it
  // lets a form Save refresh just the grid instead of reloading the whole page;
  // absent (page with no grid slot) the form handler falls back to a full reload.
  const gridComponent = components.find(c => c.slot_name === 'grid');
  const gridComponentId = gridComponent?.comp_name || '';
  const pageMetaScript = `<script>window.__pageContext = { pageId: ${pageInfo.pageID}, contextKey: "${pageInfo.contextKey || 'id'}", form: "${pageInfo.formTemplate || ''}", hideCrud: ${pageInfo.hideCrud || false}, gridComponentId: "${escapeAttr(gridComponentId)}" };</script>`;
  res.send(wrapHtml(pageInfo.pageTitle || pageInfo.pageName, pageMetaScript + layoutHtml));
}
