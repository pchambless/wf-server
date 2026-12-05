// FDA badges (task 1013). A form field declares that FDA traceability uses it, and the field's label gets a small
// "FDA" tag whose tooltip says why:
//
//   <div class="form-field" data-fda="How much this batch made: part of the FDA record for a batch">
//
//   data-fda   tooltip text; the tag goes at the end of the field's <label>, or its .dropdown-label when the
//              label comes from a shared dropdown template (the Measure dropdown is the same on every form)
//
// Informs only: it never blocks a save. Styled by .fda-badge in the form CSS.
// A page-level enhancer and not template markup because dropdown labels are rendered by the dropdown template, which
// every form shares. A MutationObserver tags fields as forms are injected; a tagged label is left alone.
export const fieldBadgesCode = `
      (() => {
        const tag = (field) => {
          const label = field.querySelector(':scope > label, .dropdown-label');
          if (!label || label.querySelector('.fda-badge')) return;
          const badge = document.createElement('span');
          badge.className = 'fda-badge';
          badge.textContent = 'FDA';
          badge.title = field.getAttribute('data-fda') || 'Part of an FDA traceability record';
          label.appendChild(badge);
        };

        const tagAll = (root) => {
          if (!root || !root.querySelectorAll) return;
          root.querySelectorAll('[data-fda]').forEach(tag);
        };

        let scheduled = false;
        new MutationObserver(() => {
          if (scheduled) return;
          scheduled = true;
          requestAnimationFrame(() => { scheduled = false; tagAll(document); });
        }).observe(document.documentElement, { childList: true, subtree: true });

        tagAll(document);
      })();
`;
