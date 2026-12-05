// Required once a date has passed (task 1017). A control is optional while a date in the same form is today or later, and
// required once that date is before today:
//
//   <input type="number" name="f_quantity" min="0" data-required-if-past="f_event_date" data-min-if-past="0.001" />
//
//   data-required-if-past   NAME of a date input in the same <form>
//   data-min-if-past        min to apply while required (default: leave min alone); restored when the date moves back
//
// Why: a maker may plan a product batch ahead and only know Batch Qty after cooking. A batch dated today or later can be
// saved with Batch Qty blank or 0; a past batch cannot (Paul 2026-12-05). "Today" is the browser's local date.
//
// Toggling `required` is all it takes: the form CSS shows the asterisk from :required, and the save gate (saveGate.js) uses
// form.checkValidity(). The save gate only re-checks on input/change, so after a toggle this dispatches an input event on the
// control. Forms are injected with innerHTML, so a MutationObserver applies the rule when a form arrives.
export const requiredIfPastCode = `
      (() => {
        const today = () => {
          const d = new Date();
          return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
        };

        const apply = (ctl) => {
          const form = ctl.closest('form') || document;
          const src = form.querySelector('[name="' + ctl.getAttribute('data-required-if-past') + '"]');
          const past = !!(src && src.value && src.value < today());
          if (ctl.required === past) return;
          ctl.required = past;
          const min = ctl.getAttribute('data-min-if-past');
          if (min !== null) {
            if (!ctl.hasAttribute('data-min-orig')) ctl.setAttribute('data-min-orig', ctl.getAttribute('min') || '');
            const orig = ctl.getAttribute('data-min-orig');
            if (past) ctl.setAttribute('min', min);
            else if (orig) ctl.setAttribute('min', orig);
            else ctl.removeAttribute('min');
          }
          ctl.dispatchEvent(new Event('input', { bubbles: true }));
        };

        const applyAll = (root) => {
          if (!root || !root.querySelectorAll) return;
          root.querySelectorAll('[data-required-if-past]').forEach(apply);
        };

        ['input', 'change'].forEach((type) => document.addEventListener(type, (e) => {
          const t = e.target;
          if (!t || !t.name || !t.closest) return;
          const form = t.closest('form');
          if (!form) return;
          form.querySelectorAll('[data-required-if-past="' + t.name + '"]').forEach(apply);
        }));

        let scheduled = false;
        new MutationObserver(() => {
          if (scheduled) return;
          scheduled = true;
          requestAnimationFrame(() => { scheduled = false; applyAll(document); });
        }).observe(document.documentElement, { childList: true, subtree: true });

        applyAll(document);
      })();
`;
