export const actionHandlersCode = `
      window.__actionHandlers = async (resolvedAction, ctx) => {
        const { rowData, elementContext, wrapper, event, getActionValue, applySwap, refreshComponents } = ctx;
        const actionName = String(resolvedAction.action || '').toLowerCase();

        // --- setVals (always runs, then falls through to server action) ---
        if (actionName === 'setvals') {
          const nextValues = resolvedAction.values || resolvedAction.vals || {};
          if (nextValues && typeof nextValues === 'object' && !Array.isArray(nextValues)) {
            window.contextStore = {
              ...(window.contextStore || {}),
              ...nextValues
            };
          }
          // Always fall through to server action to persist via /api/actions
        }

        // --- conditional_setVals ---
        if (actionName === 'conditional_setvals') {
          const fieldVal = resolvedAction.field
            ? (window.contextStore?.[resolvedAction.field] ?? rowData[resolvedAction.field] ?? '')
            : '';
          const isEmpty = fieldVal === '' || fieldVal === null || fieldVal === undefined || fieldVal === 'null';
          const valuesToSet = isEmpty ? resolvedAction.then : resolvedAction.else;
          if (valuesToSet && typeof valuesToSet === 'object') {
            window.contextStore = {
              ...(window.contextStore || {}),
              ...valuesToSet
            };
          }
          return 'handled';
        }

        // --- open_inline_form ---
        if (resolvedAction.action === 'open_inline_form') {
          const formTemplate = resolvedAction.form_template;
          const actionValues = resolvedAction.values || {};
          const hydrateData = { ...(window.contextStore || {}), ...elementContext, ...actionValues };
          const panel = document.getElementById('inline_form_panel');
          const container = document.getElementById('inline_form_container');
          if (!panel || !container || !formTemplate) return 'handled';

          const response = await fetch('/api/hydrate', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ template_name: formTemplate, ...hydrateData })
          });

          const formHtml = await response.text();
          container.innerHTML = formHtml;

          if (window.htmx) window.htmx.process(container);

          const mode = hydrateData.mode || window.contextStore?.mode || 'INSERT';
          applyModeVisibility(container, mode);

          const form = container.querySelector('form');
          if (form) form.id = 'inline_form_element';

          // Set title
          const headerField = container.querySelector('[data-header-field="true"]');
          const headerValue = headerField?.value || headerField?.textContent || '';
          const titleName = headerValue.trim()
            || (container.querySelector('[data-form-noun]') || {}).dataset?.formNoun
            || formTemplate.replace(/_form$/, '').replace(/_/g, ' ');
          setFormTitle(document.getElementById('inline_form_title'), mode, titleName);

          panel.classList.remove('hidden');

          // Initialize worker picker if present
          if (container.querySelector('#worker_checkboxes') && typeof initWorkerPicker === 'function') {
            initWorkerPicker();
          }
          return 'handled';
        }

        // --- open_pop_modal ---
        // Same popModal scaffold the dd-add-btn quick-add buttons use (popActions.js) -
        // reused here so an action_component-driven button (e.g. the appbar Feedback
        // button) can open a form as a page-agnostic modal. open_inline_form is NOT
        // reusable for this: it targets #inline_form_panel/#inline_form_container,
        // which only exist on whatever CRUD page happens to be loaded, not globally
        // on the injected appbar.
        if (resolvedAction.action === 'open_pop_modal') {
          const formTemplate = resolvedAction.form_template;
          if (window.popModal && formTemplate) {
            window.__popPageId = resolvedAction.page_id;
            await window.popModal.open(formTemplate, resolvedAction.dropdown_slot || null, resolvedAction.refresh || null, resolvedAction.title || null);
          }
          return 'handled';
        }

        // --- show_help ---
        // Page help_text arrives inside the appbar as a <template> emitted by the
        // page-chrome workflow, so no extra fetch or context passing is needed.
        // Fired by the appbar "?" and the toolbar Helpful Hints button (task 675).
        if (resolvedAction.action === 'show_help') {
          const helpEl = document.getElementById('page_help_content');
          if (window.popModal && helpEl) {
            await window.popModal.openContent('Helpful Hints', helpEl.innerHTML);
          }
          return 'handled';
        }

        // --- show_whats_new ---
        // Appbar "Tips & Gems" button (task 1041, was What's New, task 846): newest release, then page tips and gems
        // by area, served by GET /api/whats-new.
        if (resolvedAction.action === 'show_whats_new') {
          if (!window.popModal) return 'handled';
          let html;
          try {
            const response = await fetch('/api/whats-new');
            html = response.ok ? await response.text() : '';
          } catch (err) {
            html = '';
          }
          await window.popModal.openContent('Tips & Gems', html || '<p>Tips &amp; Gems is not available right now. Please try again later.</p>');
          return 'handled';
        }

        // --- show_element ---
        if (resolvedAction.action === 'show_element') {
          const el = document.getElementById(resolvedAction.target);
          if (el) el.style.display = resolvedAction.style || 'inline-flex';
          return 'handled';
        }

        // --- hide_element ---
        // Uses classList('hidden'), matching inline_form_panel's own close button
        // (formActions.js ".inline-form-close" handler) and open_inline_form's
        // classList.remove('hidden') - not style.display, which would fight with
        // that class-based convention on the next open.
        if (resolvedAction.action === 'hide_element') {
          const el = document.getElementById(resolvedAction.target);
          if (el) el.classList.add(resolvedAction.hide_class || 'hidden');
          return 'handled';
        }

        // --- export_workbook ---
        // Builds an .xlsx in the browser from /api/report-data rows (task 879, workbookActions.js).
        if (resolvedAction.action === 'export_workbook') {
          const contextData = { ...rowData, ...(window.contextStore || {}), ...elementContext };
          const button = event?.target instanceof Element ? event.target.closest('button') : null;
          if (window.workbookExport) await window.workbookExport.run(resolvedAction, contextData, button);
          return 'handled';
        }

        // --- open_shipments_import (task 1001: Import shipments panel, shipmentsImport.js) ---
        if (resolvedAction.action === 'open_shipments_import') {
          if (window.shipmentsImport) window.shipmentsImport.open();
          return 'handled';
        }

        // --- open_report ---
        if (resolvedAction.action === 'open_report') {
          const templates = resolvedAction.templates || [];
          const contextData = { ...rowData, ...(window.contextStore || {}), ...elementContext };
          if (window.reportModal && templates.length > 0) {
            window.reportModal.open(templates, contextData);
          }
          return 'handled';
        }

        // --- row_delete ---
        if (resolvedAction.action === 'row_delete') {
          const actionValues = resolvedAction.values || {};
          const pageId = actionValues.page_id || window.__pageContext?.pageId || window.contextStore?.page_id;
          const contextKey = window.__pageContext?.contextKey || 'id';
          const pkVal = window.contextStore?.[contextKey];

          if (!pkVal) {
            alert('Please select a row to delete');
            return 'handled';
          }

          if (!confirm('Are you sure you want to delete this record?')) {
            return 'handled';
          }

          try {
            const response = await fetch('/api/dml', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ page_id: pageId, mode: 'DELETE', f_id: pkVal })
            });
            const result = await response.json();
            if (result.success) {
              window.location.reload();
            } else {
              alert(result.error || 'Delete failed');
            }
          } catch (err) {
            alert('Delete failed: ' + err.message);
          }
          return 'handled';
        }

        // --- dml_direct ---
        if (resolvedAction.action === 'dml_direct') {
          const endpoint = resolvedAction.endpoint || '/api/dml';
          const pageId = resolvedAction.page_id || window.__pageContext?.pageId;
          const mode = resolvedAction.mode || 'INSERT';
          const fields = resolvedAction.fields || {};
          // pk_val normally comes from a grid row's own {{id}} placeholder. A standalone
          // button (not inside a .grid-row) has no rowData to resolve against, so fall back
          // to whatever a prior row_click stashed in contextStore under pk_field (default 'id') -
          // same source row_delete already reads for its own pk lookup.
          const pkField = resolvedAction.pk_field || 'id';
          const pkVal = resolvedAction.pk_val || window.contextStore?.[pkField] || null;
          const refresh = resolvedAction.refresh || [];
          const confirmMsg = resolvedAction.confirm;

          if (confirmMsg && !confirm(confirmMsg)) {
            return 'handled';
          }

          const payload = { mode };
          if (pageId) payload.page_id = parseInt(pageId);
          if (pkVal) payload.map_id = pkVal;
          for (const [key, value] of Object.entries(fields)) {
            payload[key] = value;
          }

          try {
            const response = await fetch(endpoint, {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify(payload)
            });
            const result = await response.json();
            if (result.success) {
              if (refresh.length > 0) {
                refreshComponents(refresh);
              } else {
                window.location.reload();
              }
            } else {
              alert(result.error || mode + ' failed');
            }
          } catch (err) {
            alert(mode + ' failed: ' + err.message);
          }
          return 'handled';
        }

        // --- prompt_post ---
        if (resolvedAction.action === 'prompt_post') {
          const promptText = resolvedAction.prompt || 'Enter a value:';
          const value = window.prompt(promptText);
          if (!value) return 'handled';

          const minLength = resolvedAction.min_length;
          if (minLength && value.length < minLength) {
            alert(resolvedAction.min_length_message || ('Must be at least ' + minLength + ' characters'));
            return 'handled';
          }

          const payload = {};
          for (const key of resolvedAction.context_keys || []) {
            payload[key] = window.contextStore?.[key];
          }
          payload[resolvedAction.field_name || 'value'] = value;

          try {
            const response = await fetch(resolvedAction.endpoint, {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify(payload)
            });
            const result = await response.json();
            if (result.success) {
              if (resolvedAction.success_message) alert(resolvedAction.success_message);
            } else {
              alert(result.message || resolvedAction.error_message || 'Action failed');
            }
          } catch (err) {
            alert('Request failed: ' + err.message);
          }
          return 'handled';
        }

        // --- server action (default: POST to /api/actions) ---
        if (resolvedAction.targets || (resolvedAction.action && !['open_modal', 'show_element', 'open_report', 'open_shipments_import', 'row_delete', 'dml_direct', 'conditional_setvals', 'prompt_post'].includes(resolvedAction.action))) {
          const response = await fetch('/api/actions', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              component_id: wrapper.id,
              template_name: wrapper.dataset.templateName,
              value: getActionValue(event, wrapper),
              action: resolvedAction
            })
          });

          if (!response.ok) return 'stop';

          const result = await response.json();

          if (result?.redirectUrl) {
            window.location.href = result.redirectUrl;
            return 'stop';
          }

          const updates = Array.isArray(result?.updates) ? result.updates : [];
          for (const update of updates) {
            applySwap(update.target, update.html, update.swapMode);
          }
          return 'handled';
        }

        return 'continue';
      };
`;
