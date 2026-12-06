// Refresh the appbar after a save (task 1021). The appbar's Data Check button shows the count of open data-check
// items, worked out when the appbar renders. A save on the same page (a form, a grid's Active box, Batch Mapping, a
// shipments import) refreshes only that page's grid, so without this the count stayed stale until the next page load.
//
// One place instead of one call per save path: every browser write goes through one of WRITE_PATHS, so this wraps
// fetch and, when a POST to one of them answers ok, re-hydrates the appbar component (id "appbar", the same htmx
// 'refresh-component' trigger refreshComponents uses). Debounced, so a burst of saves costs one refresh.
// A new write endpoint must be added to WRITE_PATHS.
export const appbarRefreshCode = `
      (() => {
        const WRITE_PATHS = ['/api/dml', '/api/batch-map', '/api/shipments-import'];
        let timer = null;
        const refreshAppbar = () => {
          clearTimeout(timer);
          timer = setTimeout(() => {
            const el = document.getElementById('appbar');
            if (el && window.htmx) window.htmx.trigger(el, 'refresh-component');
          }, 400);
        };

        const pathOf = (input) => {
          try {
            const url = typeof input === 'string' ? input : (input && input.url) || '';
            return new URL(url, window.location.origin).pathname;
          } catch (e) {
            return '';
          }
        };

        const origFetch = window.fetch.bind(window);
        window.fetch = async (input, init) => {
          const response = await origFetch(input, init);
          const method = String((init && init.method) || (input && input.method) || 'GET').toUpperCase();
          if (method === 'POST' && response.ok && WRITE_PATHS.includes(pathOf(input))) refreshAppbar();
          return response;
        };
      })();
`;
