export const gridActionsCode = `
      const getGridRows = (wrapper) => {
        if (!wrapper) return [];

        const explicitRows = Array.from(wrapper.querySelectorAll('.page-grid .grid-row, .table .grid-row'));
        if (explicitRows.length > 0) {
          return explicitRows;
        }

        return Array.from(wrapper.querySelectorAll('.page-grid tbody tr, .table tbody tr'));
      };

      const filterGridRows = (input) => {
        let wrapper = input.closest('[data-template-name]');

        // If not in a component, look for grid in the same page container
        if (!wrapper) {
          const page = input.closest('.crud-page');
          wrapper = page?.querySelector('.page-grid, .table');
        }

        // grid-form-page shell: search box lives in .grid-panel-toolbar,
        // outside the grid component's own [data-template-name] wrapper -
        // find the grid inside the same .grid-panel instead.
        if (!wrapper) {
          const panel = input.closest('.grid-form-page')?.querySelector('.grid-panel');
          wrapper = panel?.querySelector('.page-grid, .table');
        }

        if (!wrapper) return;

        const searchTerm = input.value.trim().toLowerCase();
        const rows = getGridRows(wrapper);

        for (const row of rows) {
          const rowText = row.textContent?.toLowerCase() || '';
          row.style.display = searchTerm === '' || rowText.includes(searchTerm) ? '' : 'none';
        }
      };

      const handleGridRowSelection = (event) => {
        const source = event.target instanceof Element
          ? event.target
          : event.target?.parentElement || null;
        if (!source) return;

        const row = source.closest('tr');
        if (!row) return;

        // Only select rows in tables/grids (avoid header rows)
        const tbody = row.closest('tbody');
        if (!tbody) return;

        // Find the table/grid wrapper
        const grid = row.closest('.table, .page-grid');
        if (!grid) return;

        // Deselect all other rows in this grid
        const allRows = grid.querySelectorAll('tbody tr');
        allRows.forEach(r => r.classList.remove('selected'));

        // Select the clicked row
        row.classList.add('selected');

        // Show row-click buttons in the nav context-btn group. Targeted by
        // id, not the shared .action-bar--context class - the Add New
        // button wrapper (wrapHtml/index.js) uses that same class, and a
        // scoped lookup can match it instead of the real nav group once
        // Add New lives near the grid (task 220).
        const contextBtnGroup = document.getElementById('context_actions');
        if (contextBtnGroup) {
          contextBtnGroup.classList.add('row-active');
        }
      };

      document.addEventListener('input', function(event) {
        const target = event.target instanceof HTMLInputElement ? event.target : null;
        if (!target?.matches('.grid-search .search-input, .grid-search input[type="search"], .grid-search input[type="text"], .grid-toolbar .search-input')) {
          return;
        }

        filterGridRows(target);
      });

      document.addEventListener('click', handleGridRowSelection);

      // Header-click sort for every .page-grid (task 1039, feedback #34).
      // Click a header: ascending; click again: descending. Blanks go last.
      // The choice is kept per grid (data-template-name) and put back when
      // the grid is refreshed, e.g. after ticking Active.
      const gridSortState = new Map();
      const gridSortKey = (grid) =>
        grid.closest('[data-template-name]')?.dataset.templateName
        || Array.from(grid.querySelectorAll('thead th')).map(th => th.textContent.trim()).join('|');

      const gridIsSortable = (grid) => {
        const body = grid?.querySelector('table')?.tBodies?.[0];
        return !!body && !body.querySelector('tr.group-hdr');
      };

      const gridCellValue = (row, idx) => {
        const cell = row.cells[idx];
        if (!cell) return { empty: true };
        const box = cell.querySelector('input[type="checkbox"]');
        if (box) return { num: box.checked ? 1 : 0, text: '' };
        const text = (cell.textContent || '').trim();
        if (text === '') return { empty: true };
        let m = text.match(/^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})/);
        if (m) return { num: Date.UTC(+m[1], m[2] - 1, +m[3]), text };
        m = text.match(/^([0-9]{1,2})[/]([0-9]{1,2})[/]([0-9]{2,4})$/);
        if (m) {
          let y = +m[3];
          if (y < 100) y += 2000;
          return { num: Date.UTC(y, m[1] - 1, +m[2]), text };
        }
        if (/^-?[0-9][0-9,]*([.][0-9]+)?( |$)/.test(text)) {
          return { num: parseFloat(text.replace(/,/g, '')), text };
        }
        return { text };
      };

      const gridCompare = (a, b) => {
        if (a.num !== undefined && b.num !== undefined && a.num !== b.num) return a.num - b.num;
        return (a.text || '').localeCompare(b.text || '', undefined, { numeric: true, sensitivity: 'base' });
      };

      const applyGridSort = (grid, idx, dir) => {
        if (!gridIsSortable(grid)) return;
        const table = grid.querySelector('table');
        const body = table.tBodies[0];
        const keyed = Array.from(body.rows).map(row => ({ row, v: gridCellValue(row, idx) }));
        keyed.sort((x, y) => {
          if (x.v.empty || y.v.empty) return (x.v.empty ? 1 : 0) - (y.v.empty ? 1 : 0);
          return dir === 'desc' ? gridCompare(y.v, x.v) : gridCompare(x.v, y.v);
        });
        const frag = document.createDocumentFragment();
        keyed.forEach(k => frag.appendChild(k.row));
        body.appendChild(frag);
        table.querySelectorAll('thead th').forEach((th, i) => {
          th.classList.remove('sort-asc', 'sort-desc');
          th.removeAttribute('aria-sort');
          if (i === idx) {
            th.classList.add(dir === 'desc' ? 'sort-desc' : 'sort-asc');
            th.setAttribute('aria-sort', dir === 'desc' ? 'descending' : 'ascending');
          }
        });
      };

      const prepareGrids = (root) => {
        const grids = root.matches?.('.page-grid')
          ? [root]
          : Array.from(root.querySelectorAll?.('.page-grid') || []);
        for (const grid of grids) {
          if (!gridIsSortable(grid)) continue;
          grid.querySelectorAll('thead th').forEach(th => th.classList.add('sortable'));
          const saved = gridSortState.get(gridSortKey(grid));
          if (saved) applyGridSort(grid, saved.idx, saved.dir);
        }
      };

      document.addEventListener('click', (event) => {
        const th = event.target instanceof Element ? event.target.closest('.page-grid thead th') : null;
        if (!th || event.target.closest('input, select, button, a')) return;
        const grid = th.closest('.page-grid');
        if (!gridIsSortable(grid)) return;
        const idx = th.cellIndex;
        const key = gridSortKey(grid);
        const prev = gridSortState.get(key);
        const dir = prev && prev.idx === idx && prev.dir === 'asc' ? 'desc' : 'asc';
        gridSortState.set(key, { idx, dir });
        applyGridSort(grid, idx, dir);
      });

      // Grids are re-rendered by htmx and applySwap: mark the new headers and
      // put the saved sort back. Rows moved by the sort itself are TRs, so
      // they are skipped here and cannot loop.
      new MutationObserver((mutations) => {
        for (const mu of mutations) {
          for (const node of mu.addedNodes) {
            if (node.nodeType !== 1 || node.tagName === 'TR') continue;
            prepareGrids(node.closest?.('.page-grid') || node);
          }
        }
      }).observe(document.documentElement, { childList: true, subtree: true });

      const gridSortStyle = document.createElement('style');
      gridSortStyle.textContent =
        '.page-grid thead th.sortable { cursor: pointer; user-select: none; }'
        + '.page-grid thead th.sortable:hover { text-decoration: underline; }'
        + '.page-grid thead th.sort-asc::after { content: " \\\\25B2"; font-size: 0.7em; }'
        + '.page-grid thead th.sort-desc::after { content: " \\\\25BC"; font-size: 0.7em; }';
      document.head.appendChild(gridSortStyle);

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', () => prepareGrids(document));
      } else {
        prepareGrids(document);
      }
`;
