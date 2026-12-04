// Task 1001: Import shipments panel (Shipments page button, action open_shipments_import). Reads the maker's CSV in
// the browser, posts the text to /api/shipments-import to check it (dry run), shows what would happen, then imports.
// Inside a template literal: no backticks or dollar-brace here, and backslashes are doubled.
export const shipmentsImportCode = `
      window.shipmentsImport = (() => {
        const esc = (v) => String(v == null ? '' : v).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
        const csvCell = (v) => { const s = String(v == null ? '' : v); return /[",\\r\\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
        const COLS = ['Ship Date', 'Customer', 'Customer City', 'Customer State', 'Customer Phone', 'Customer Email', 'Batch Number', 'Quantity', 'Unit', 'Reference', 'Comments'];
        const KEYS = ['ship_date', 'customer', 'customer_city', 'customer_state', 'customer_phone', 'customer_email', 'batch_number', 'quantity', 'unit', 'reference', 'comments'];
        const dataHref = (lines) => 'data:text/csv;charset=utf-8,' + encodeURIComponent('\\ufeff' + lines.join('\\r\\n') + '\\r\\n');
        const TEMPLATE = dataHref([COLS.join(','), '2026-11-02,Corner Market,Springfield,MO,(417) 555-0100,,86124,6,,INV-1001,']);
        let state = { upload: null, file: '' };

        const panel = () => {
          let m = document.getElementById('ship_import_modal');
          if (m) return m;
          m = document.createElement('div');
          m.id = 'ship_import_modal';
          m.className = 'modal-overlay hidden';
          m.innerHTML = '<div style="background:#fff;border-radius:8px;box-shadow:0 4px 24px rgba(0,0,0,0.18);width:100%;max-width:820px;max-height:90vh;display:flex;flex-direction:column;">'
            + '<div style="display:flex;justify-content:space-between;align-items:center;padding:14px 20px;border-bottom:1px solid #e5e7eb;">'
            + '<h2 style="margin:0;font-size:18px;font-weight:700;">Import shipments</h2>'
            + '<button type="button" class="si-close" style="background:none;border:none;cursor:pointer;font-size:24px;line-height:1;color:#6b7280;">&times;</button></div>'
            + '<div style="padding:16px 20px;overflow-y:auto;font-size:14px;">'
            + '<p style="margin:0 0 10px;">1. <a href="' + TEMPLATE + '" download="shipments-template.csv" style="color:#0891b2;font-weight:600;">Download the blank template</a>'
            + ' (one line per batch per customer; Ship Date, Customer, Batch Number and Quantity are required, and a new customer needs its city and state).</p>'
            + '<p style="margin:0 0 10px;">2. Fill it from your invoices or records, save it as CSV, then <input type="file" class="si-file" accept=".csv,text/csv" style="font-size:13px;"></p>'
            + '<div class="si-result"></div></div></div>';
          document.body.appendChild(m);
          m.addEventListener('click', (e) => {
            if (e.target === m || e.target.closest('.si-close')) close();
            if (e.target.closest('.si-import')) doImport();
          });
          m.querySelector('.si-file').addEventListener('change', (e) => { const f = e.target.files && e.target.files[0]; if (f) check(f); e.target.value = ''; });
          return m;
        };
        const close = () => { const m = document.getElementById('ship_import_modal'); if (m) m.classList.add('hidden'); document.body.style.overflow = ''; };
        const say = (html) => { panel().querySelector('.si-result').innerHTML = html; };
        const post = async (body) => {
          const r = await fetch('/api/shipments-import', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
          let out = null; try { out = await r.json(); } catch (e) { out = null; }
          return out || { success: false, error: 'No answer from the server' };
        };
        const count = (c, k) => (c && c[k]) || 0;

        const check = async (file) => {
          if (file.size > 1000000) { say('<p style="color:#b91c1c;">The file is too large (1 MB at most).</p>'); return; }
          state = { upload: null, file: file.name };
          say('<p>Checking ' + esc(file.name) + '&hellip;</p>');
          const out = await post({ action: 'check', upload: file.name, csv: await file.text() });
          if (!out.success) { say('<p style="color:#b91c1c;">' + esc(out.error) + '</p>'); return; }
          state.upload = out.upload;
          const c = out.counts || {}, ok = count(c, 'ok');
          const card = (label, n, bg, fg) => '<div style="flex:1;background:' + bg + ';border-radius:6px;padding:8px 10px;"><div style="font-size:12px;color:' + fg + ';">' + label + '</div><div style="font-size:20px;font-weight:600;color:' + fg + ';">' + n + '</div></div>';
          let h = '<p style="margin:0 0 8px;color:#374151;">' + esc(file.name) + ' checked. Nothing is saved until you import.</p>'
            + '<div style="display:flex;gap:8px;margin-bottom:12px;">' + card('Ready', ok, '#dcfce7', '#166534') + card('Rejected', count(c, 'rejected'), '#fee2e2', '#991b1b')
            + card('Already in WhatsFresh', count(c, 'duplicate'), '#f3f4f6', '#374151') + card('New customers', (out.new_customers || []).length, '#e0f2fe', '#075985') + '</div>';
          if ((out.new_customers || []).length) h += '<p style="margin:0 0 4px;font-weight:600;">Customers that will be added</p><p style="margin:0 0 12px;font-size:13px;color:#374151;">' + out.new_customers.map(esc).join(' &middot; ') + '</p>';
          const bad = (out.rows || []).filter((r) => r.status === 'rejected');
          if (bad.length) {
            const href = dataHref([['Row'].concat(COLS, ['Why']).join(',')].concat(bad.map((r) => [r.row].concat(KEYS.map((k) => r[k]), [r.note]).map(csvCell).join(','))));
            h += '<p style="margin:0 0 4px;font-weight:600;">Rejected rows: fix them in your file and check it again. <a href="' + href + '" download="rejected-' + esc(file.name) + '" style="color:#0891b2;font-weight:400;">Download rejected rows</a></p>'
              + '<div style="max-height:260px;overflow-y:auto;border:1px solid #e5e7eb;border-radius:6px;margin-bottom:12px;"><table style="width:100%;border-collapse:collapse;font-size:12px;">'
              + '<tr style="background:#f9fafb;text-align:left;"><th style="padding:4px 6px;">Row</th><th>Customer</th><th>Batch</th><th>Why</th></tr>'
              + bad.map((r) => '<tr style="border-top:1px solid #f1f5f9;"><td style="padding:3px 6px;">' + r.row + '</td><td>' + esc(r.customer) + '</td><td>' + esc(r.batch_number) + '</td><td style="color:#b91c1c;">' + esc(r.note) + '</td></tr>').join('')
              + '</table></div>';
          }
          h += ok ? '<p style="text-align:right;margin:0;">3. <button type="button" class="si-import action-btn" style="font-weight:600;">Import ' + ok + ' shipment' + (ok === 1 ? '' : 's') + '</button></p>'
                  : '<p style="margin:0;color:#374151;">No rows are ready to import.</p>';
          say(h);
        };

        const doImport = async () => {
          if (!state.upload) return;
          const btn = panel().querySelector('.si-import'); if (btn) { btn.disabled = true; btn.textContent = 'Importing\\u2026'; }
          const out = await post({ action: 'import', upload: state.upload });
          if (!out.success) { say('<p style="color:#b91c1c;">' + esc(out.error) + '</p>'); return; }
          const n = count(out.counts, 'imported'), nc = (out.new_customers || []).length;
          say('<p style="color:#166534;font-weight:600;">Imported ' + n + ' shipment' + (n === 1 ? '' : 's') + (nc ? ' and added ' + nc + ' customer' + (nc === 1 ? '' : 's') : '') + ' from ' + esc(state.file) + '.</p>'
            + '<p style="margin:0;color:#374151;">Pick a customer and ship date at the top to see them. Checking the same file again is safe: imported rows show as already in WhatsFresh.</p>');
          state.upload = null;
          if (typeof refreshComponents === 'function') refreshComponents(['ship_customers_dd', 'ship_date_dd', 'shipments_grid']);
        };

        return { open: () => { const m = panel(); say(''); m.classList.remove('hidden'); document.body.style.overflow = 'hidden'; } };
      })();
`;
