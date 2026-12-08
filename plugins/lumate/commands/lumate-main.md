---
description: Make this Claude Code session your main one in Lumate for its project ("default" for requests that name no project; "off" takes it back)
argument-hint: [default|off]
allowed-tools: Bash(sh "${CLAUDE_PLUGIN_ROOT}/scripts/main.sh":*)
---

Mark this session as my main Claude Code session in Lumate. Run exactly this command, once, and show me its one-line result:

```
sh "${CLAUDE_PLUGIN_ROOT}/scripts/main.sh" "$ARGUMENTS"
```

A main session is main for its project (the project this folder is linked to): that project's requests from Lumate go to it, and wait
for it when it is closed. Each project keeps its own main, so marking this one never unmarks another project's. `default` makes this
session my default main: requests that name no project come here. Lumate's line says which project it became main for and which session
it took over from. Helper sessions (started with `LUMATE_SESSION_ROLE=helper`) cannot be main.
