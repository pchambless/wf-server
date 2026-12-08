Start every session with the menu prequel, passing your own agent name (claude, kiro, copilot):

```bash
bash /home/paul/Projects/wf-agents/agents/tools/plan/session-startup --menu <agent> whatsfresh
```

Then rerun it with the chosen app id. The script's header lists the app ids; CLAUDE.md in this
repo spells out the two steps. It renders the contract, scripts, connections, active guidance and
current work from the `guidance` schema on localhost postgres. There is no README chain to follow.
