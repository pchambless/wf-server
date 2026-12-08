# WhatsFresh wf-server - Copilot Instructions

Start every session with the startup script; it renders the current contract, architecture
guidance and open work from the `guidance` schema. Rules there win over anything in this file.

```bash
bash /home/paul/Projects/wf-agents/agents/tools/plan/session-startup --menu copilot whatsfresh
```

Then rerun it with the chosen app id (two steps, as in CLAUDE.md).

## Code style

- ESM only: `import`/`export`, never `require()` or `module.exports`
- All data goes through n8n webhooks via `src/utils/n8nClient.js` (`callWorkflow`); never import a DB driver, never call a webhook URL inline
- No hardcoded config: `.env` or the database
- No comments unless asked
