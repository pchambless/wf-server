export const formActionsCode = `

      // Shared by inline and pop-up forms marked data-stay-open (task 889/891): empty the fields marked
      // data-clear-after-save and the row id, keep the rest (date, unit, batch), and say what was saved.
      window.__stayOpenAfterSave = (form) => {
        const picked = form.querySelector("[data-clear-after-save] select, select[data-clear-after-save]");
        const pickedLabel = picked && picked.selectedIndex >= 0 ? picked.options[picked.selectedIndex].text : "";
        form.querySelectorAll("[data-clear-after-save]").forEach((el) => {
          const fields = el.matches("input, select, textarea") ? [el] : [...el.querySelectorAll("input, select, textarea")];
          for (const field of fields) {
            if (field.tomselect) field.tomselect.clear();
            else field.value = "";
            field.dispatchEvent(new Event("input", { bubbles: true }));
            field.dispatchEvent(new Event("change", { bubbles: true }));
          }
        });
        const idField = form.querySelector('input[name="f_id"]');
        if (idField) idField.value = "";
        const note = form.querySelector(".pop-saved-note");
        if (note) {
          note.textContent = "Saved" + (pickedLabel ? ": " + pickedLabel : "") + ". Enter the next one, or close with the X.";
          note.hidden = false;
        }
        const first = form.querySelector("[data-clear-after-save] select, [data-clear-after-save] input");
        if (first) first.focus();
      };
      // A dropdown inside a stay-open form (data-dropdown-slot="X") is a plain <select> with no htmx of its own,
      // so refreshComponents cannot reach it. When X is named in data-refresh-after-save, re-hydrate the
      // template and swap in its options, keeping the current pick if it is still there (task 1002:
      // the shipments form's batch list shows "N of M shipped", which a save changes).
      window.__refreshFormDropdowns = async (form, names) => {
        for (const name of names) {
          const slot = form.querySelector('[data-dropdown-slot="' + name + '"]');
          const sel = slot && slot.querySelector("select");
          if (!sel || sel.tomselect) continue;
          const response = await fetch("/api/hydrate", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ template_name: name })
          });
          if (!response.ok) continue;
          const temp = document.createElement("div");
          temp.innerHTML = await response.text();
          const fresh = temp.querySelector("select");
          if (!fresh) continue;
          const keep = sel.value;
          sel.innerHTML = fresh.innerHTML;
          sel.value = [...sel.options].some((o) => o.value === keep) ? keep : "";
        }
      };
      // --- Inline Form Submit Handler ---
      document.addEventListener("submit", async (e) => {
        const form = e.target;
        if (!form || form.id !== "inline_form_element") return;
        e.preventDefault();

        const mode = window.contextStore?.mode || "INSERT";
        const pageId = window.__pageContext?.pageId || window.contextStore?.page_id;

        if (!pageId) {
          alert("Error: page context not available");
          return;
        }

        const formData = new FormData(form);
        const payload = { page_id: pageId, mode };

        for (const [key, value] of formData.entries()) {
          payload[key] = value;
        }

        try {
          const response = await fetch("/api/dml", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(payload)
          });

          const result = await response.json();

          if (result.success) {
            const panel = document.getElementById("inline_form_panel");
            if (form.hasAttribute("data-stay-open")) {
              // Recall helper shipment form (task 891): stays up for the next entry, back in INSERT mode.
              window.__stayOpenAfterSave(form);
              const contextKeyName = window.__pageContext?.contextKey;
              window.contextStore = { ...(window.contextStore || {}), mode: "INSERT", ...(contextKeyName ? { [contextKeyName]: null } : {}) };
              const titleEl = document.getElementById("inline_form_title");
              const noun = form.dataset.formNoun;
              if (titleEl && noun && typeof setFormTitle === "function") setFormTitle(titleEl, "INSERT", noun);
              const extra = (form.dataset.refreshAfterSave || "").split(",").map((x) => x.trim()).filter(Boolean);
              if (extra.length) {
                refreshComponents(extra);
                window.__refreshFormDropdowns(form, extra);
              }
              return;
            }
            if (panel) panel.classList.add("hidden");

            // Refresh just the grid instead of reloading the whole page - same
            // refreshComponents mechanism dml_direct buttons already use. After
            // the grid re-hydrates, scroll back to the row just saved instead of
            // snapping to the top. Falls back to a full reload if the page never
            // declared a grid (no gridComponentId in __pageContext).
            const gridId = window.__pageContext?.gridComponentId;
            const contextKey = window.__pageContext?.contextKey || "id";
            const savedId = window.contextStore?.[contextKey];
            const grid = gridId && document.getElementById(gridId);

            if (grid && window.htmx) {
              const onSwap = (evt) => {
                if (evt.target !== grid) return;
                grid.removeEventListener("htmx:afterSwap", onSwap);
                if (savedId) {
                  const row = grid.querySelector('[data-row-id="' + savedId + '"]');
                  if (row) row.scrollIntoView({ behavior: "smooth", block: "center" });
                }
              };
              grid.addEventListener("htmx:afterSwap", onSwap);
              refreshComponents([gridId]);
            } else {
              window.location.reload();
            }
          } else {
            const errMsg = typeof result.error === 'object' ? JSON.stringify(result.error) : (result.error || "Save failed");
            alert(errMsg);
          }
        } catch (err) {
          alert("Save failed: " + err.message);
        }
      });

      // --- Inline Form Close ---
      document.addEventListener("click", (e) => {
        if (e.target instanceof Element && e.target.closest(".inline-form-close")) {
          const panel = document.getElementById("inline_form_panel");
          if (panel) panel.classList.add("hidden");
        }
      });
`;
