import { Router } from 'express';
import { callWorkflow } from '../utils/n8nClient.js';
import { redactValue } from '../utils/redact.js';
import logger from '../utils/logger.js';
import { normalizeHtml, applySelectedAccount, compileHandlebars } from './hydrationUtils.js';
import { buildHtmxDiv } from '../renderers/buildHtmxDiv.js';
import { buildSelectWidget } from '../renderers/buildSelectWidget.js';
import { accountValuesAllowed } from '../utils/accountGuard.js';
import { templateAllowed } from '../utils/pageAccess.js';
import { isServerOwnedKey } from '../utils/contextGuard.js';

const router = Router();

async function resolveInlineSlots(html, components) {
  if (!html || !html.includes('{{slot:')) return html;

  const componentsBySlot = new Map(
    components
      .filter(c => c.slot_name)
      .map(c => [c.slot_name, c])
  );

  const slotTokenRegex = /\{\{slot:([a-zA-Z0-9_-]+)(?::([a-zA-Z0-9_-]+))?((?:\s+[a-zA-Z0-9_-]+="[^"]*")*)\}\}/g;
  const tokens = [...html.matchAll(slotTokenRegex)];
  const unresolvedSlots = tokens.filter(m => !componentsBySlot.has(m[1]));

  if (unresolvedSlots.length > 0) {
    const globalComponents = await callWorkflow('server-query', {
      query: "SELECT pc.id AS page_comp_id, pc.comp_name, pc.slot_name, ht.name AS template_name, ht.platform AS widget_type, pc.actions FROM studio.page_components pc LEFT JOIN studio.html_templates ht ON pc.html_template_id = ht.id WHERE pc.page_id = 0 AND pc.deleted_at IS NULL",
      params: {},
      source: 'server'
    });
    if (Array.isArray(globalComponents)) {
      for (const gc of globalComponents) {
        if (gc.slot_name && !componentsBySlot.has(gc.slot_name)) {
          componentsBySlot.set(gc.slot_name, gc);
        }
      }
    }
  }

  for (const match of tokens) {
    const token = match[0];
    const slotName = match[1];
    const attrString = match[3] || '';
    const attrs = {};
    const attrRegex = /([a-zA-Z0-9_-]+)="([^"]*)"/g;
    let m;
    while ((m = attrRegex.exec(attrString)) !== null) {
      attrs[m[1]] = m[2];
    }

    const component = componentsBySlot.get(slotName);
    if (component) {
      const builder = (component.widget_type === 'select' || component.comp_name.endsWith('_dd'))
        ? buildSelectWidget : buildHtmxDiv;
      html = html.split(token).join(builder(component, attrs));
    }
  }

  return html;
}

router.post('/hydrate', async (req, res) => {
  const { template_name, page_id, page_title } = req.body;
  const email = req.session?.current_user_email;

  logger.info('[api] Request', {
    path: '/api/hydrate',
    body: redactValue(req.body)
  });

  // Signed-in users only: public pages (login, register) render on the server and never call this route (task 859).
  if (!email) return res.status(401).json({ success: false, message: 'Unauthorized' });

  try {
    // Admin and account-owner templates (users, accounts, account users) only for those allowed to see them (task 859).
    if (!(await templateAllowed(email, template_name))) {
      logger.warn('[api] Response', { path: '/api/hydrate', success: false, status: 403, reason: 'template_not_allowed', template_name, email });
      return res.status(403).json({ success: false, message: 'Not allowed' });
    }

    const workflowName = template_name === 'wf_appbar' ? 'page-chrome' : 'hydrate-guide';
    const contextValues = Object.fromEntries(
      // email/user are the caller's identity: server-owned (session), never taken from the request (hotfix 2026-11-10).
      // So are the identity context keys (userEmail, firstName, role_id, ...): never stored, cleared or passed on (task 845).
      Object.entries(req.body).filter(([key]) => !['template_name', 'source', 'format', 'page_id', 'page_title', 'email', 'user'].includes(key) && !isServerOwnedKey(key))
    );

    if (email && !(await accountValuesAllowed(email, contextValues))) {
      logger.warn('[api] Response', { path: '/api/hydrate', success: false, status: 403, reason: 'account_not_allowed', email });
      return res.status(403).json({ success: false, message: 'Account not allowed' });
    }

    // Clear any null context values in DB before hydrating (e.g., Add New resets contextKey)
    const nullParams = Object.entries(contextValues)
      .filter(([, v]) => v === null || v === 'null')
      .map(([key]) => key);
    if (email && nullParams.length > 0) {
      await callWorkflow('clearvals', { email, params: nullParams });
    }

    // Persist non-null context values to DB (e.g., ingredient_batch_id for UPDATE hydration)
    const contextVals = Object.entries(contextValues)
      .filter(([key, v]) => v !== null && v !== 'null' && v !== '' && !key.startsWith('f_') && key.endsWith('_id'))
      .map(([param_name, param_val]) => ({ param_name, param_val: String(param_val) }));
    if (email && contextVals.length > 0) {
      await callWorkflow('setvals', { email, vals: contextVals });
    }

    const result = await callWorkflow(workflowName, {
      ...(template_name === 'wf_appbar'
        ? {
            ...(email ? { email } : {}),
            ...(page_id ? { page_id } : {}),
            ...(page_title ? { page_title } : {})
          }
        : {
            template_name,
            source: 'wf-server',
            format: 'html',
            ...(email ? { email } : {}),
            ...(page_id ? { page_id } : {}),
            ...(page_title ? { page_title } : {}),
            ...contextValues
          })
    });
    // Check for styled_html + data (new select widget pattern) before normalizing
    let rawHtml;
    logger.info('[hydrate] Result type and keys', {
      type: typeof result,
      isArray: Array.isArray(result),
      has_styled_html: !!result?.styled_html,
      has_data: !!result?.data
    });
    if (result?.styled_html && result?.data) {
      let dataArr = Array.isArray(result.data) ? result.data : [result.data];
      // For form templates with no data (INSERT mode), provide an empty object so fields render
      if (dataArr.length === 0 && template_name?.endsWith('_form')) {
        dataArr = [{}];
      }
      logger.info('[hydrate] Compiling Handlebars', { template_name, data_length: dataArr.length });
      rawHtml = compileHandlebars(result.styled_html, { data: dataArr });
      logger.info('[hydrate] Compiled HTML length', { length: rawHtml.length });
    } else {
      logger.info('[hydrate] Using normalizeHtml');
      rawHtml = normalizeHtml(result);
      if (template_name === 'user_accounts_dd') {
        rawHtml = applySelectedAccount(rawHtml, req.session?.account_id);
      }
    }

    // Resolve any {{slot:*}} tokens in the returned HTML (e.g., select widgets in forms)
    let html = rawHtml;
    if (html.includes('{{slot:')) {
      // Set f_* context values from form data before resolving slots
      const formFieldValues = Object.entries(contextValues)
        .filter(([key]) => key.startsWith('f_'))
        .map(([param_name, param_val]) => ({ param_name, param_val }));

      if (formFieldValues.length > 0) {
        await callWorkflow('setvals', { email, vals: formFieldValues });
      }

      const structure = await callWorkflow('page-structure', { email });
      const components = structure?.components || [];

      // Also fetch global components (page_id=0) for slot resolution
      const globalComponents = await callWorkflow('server-query', {
        query: "SELECT pc.id AS page_comp_id, pc.comp_name, pc.slot_name, ht.name AS template_name, ht.title AS template_title, ht.platform AS widget_type, pc.actions FROM studio.page_components pc LEFT JOIN studio.html_templates ht ON pc.html_template_id = ht.id WHERE pc.page_id = 0 AND pc.deleted_at IS NULL",
        params: {},
        source: 'server'
      });

      const allComponents = [...components, ...(Array.isArray(globalComponents) ? globalComponents : [])];
      html = await resolveInlineSlots(html, allComponents);
    }

    logger.info('[api] Response', {
      path: '/api/hydrate',
      success: true,
      status: 200,
      template_name,
      workflowName,
      htmlLength: html.length
    });

    res.type('html').send(html);
  } catch (err) {
    logger.error('[api] Response', {
      path: '/api/hydrate',
      success: false,
      status: 500,
      template_name,
      workflowName: template_name === 'wf_appbar' ? 'page-chrome' : 'hydrate-guide',
      error: err.message
    });
    res.status(500).type('text').send('Hydration failed');
  }
});

router.post('/report', async (req, res) => {
  const email = req.session?.current_user_email;
  if (!email) return res.status(401).type('text').send('Unauthorized');

  // email/user are server-owned (session): dropped from the request so they cannot replace the caller (hotfix 2026-11-10).
  const { templates, email: _clientEmail, user: _clientUser, ...requestParams } = req.body;
  // Identity context keys are server-owned too (task 845).
  const contextParams = Object.fromEntries(Object.entries(requestParams).filter(([key]) => !isServerOwnedKey(key)));
  if (!Array.isArray(templates) || templates.length === 0) {
    return res.status(400).type('text').send('templates array required');
  }

  logger.info('[api] Request', { path: '/api/report', templates, contextParams });

  try {
    if (!(await accountValuesAllowed(email, contextParams))) {
      logger.warn('[api] Response', { path: '/api/report', success: false, status: 403, reason: 'account_not_allowed', email });
      return res.status(403).type('text').send('Account not allowed');
    }

    for (const name of templates) {
      if (!(await templateAllowed(email, name))) {
        logger.warn('[api] Response', { path: '/api/report', success: false, status: 403, reason: 'template_not_allowed', template_name: name, email });
        return res.status(403).type('text').send('Not allowed');
      }
    }

    const parts = await Promise.all(
      templates.map(async (template_name) => {
        const result = await callWorkflow('hydrate-guide', {
          ...contextParams,
          template_name,
          source: 'wf-server',
          format: 'html',
          email
        });
        if (result?.styled_html && result?.data) {
          const dataArr = Array.isArray(result.data) ? result.data : [result.data];
          return compileHandlebars(result.styled_html, { data: dataArr });
        }
        return normalizeHtml(result);
      })
    );
    res.type('html').send(parts.join(''));
  } catch (err) {
    logger.error('[api] Response', { path: '/api/report', success: false, error: err.message });
    res.status(500).type('text').send('Report generation failed');
  }
});

// Report rows as JSON, for files the browser builds itself (task 879: recall workbook). Same guards as /api/report;
// each template must route to raw-json (no html), so the rows come back as data, never as markup.
router.post('/report-data', async (req, res) => {
  const email = req.session?.current_user_email;
  if (!email) return res.status(401).json({ success: false, message: 'Unauthorized' });

  const { templates, email: _clientEmail, user: _clientUser, ...requestParams } = req.body;
  const contextParams = Object.fromEntries(Object.entries(requestParams).filter(([key]) => !isServerOwnedKey(key)));
  if (!Array.isArray(templates) || templates.length === 0 || templates.some((t) => typeof t !== 'string')) {
    return res.status(400).json({ success: false, message: 'templates array required' });
  }

  logger.info('[api] Request', { path: '/api/report-data', templates, contextParams });

  try {
    if (!(await accountValuesAllowed(email, contextParams))) {
      logger.warn('[api] Response', { path: '/api/report-data', success: false, status: 403, reason: 'account_not_allowed', email });
      return res.status(403).json({ success: false, message: 'Account not allowed' });
    }
    for (const name of templates) {
      if (!(await templateAllowed(email, name))) {
        logger.warn('[api] Response', { path: '/api/report-data', success: false, status: 403, reason: 'template_not_allowed', template_name: name, email });
        return res.status(403).json({ success: false, message: 'Not allowed' });
      }
    }

    const data = {};
    await Promise.all(templates.map(async (template_name) => {
      const result = await callWorkflow('hydrate-guide', {
        ...contextParams,
        template_name,
        source: 'wf-server',
        format: 'json',
        email
      });
      // A template that renders html (styled/report) is not a data template: refuse rather than pass markup on as data.
      if (!Array.isArray(result) || result.some((row) => row === null || typeof row !== 'object' || 'styled_html' in row || 'html' in row)) {
        throw new Error(`template ${template_name} did not return rows`);
      }
      data[template_name] = result;
    }));

    const user = req.session?.user || {};
    const name = [user.first_name || user.firstName, user.last_name || user.lastName].filter(Boolean).join(' ');
    res.json({ success: true, run_at: new Date().toISOString(), run_by: name ? `${name} (${email})` : email, data });
  } catch (err) {
    logger.error('[api] Response', { path: '/api/report-data', success: false, error: err.message });
    res.status(500).json({ success: false, message: 'Report data failed' });
  }
});

export default router;
