---
description: Connect this project folder to Lumate with the line from the project's "Connect to Claude Code" dialog
argument-hint: <address> <code>
allowed-tools: Bash(sh:*)
---

Connect this project to Lumate. Run exactly this command, once, and show me its one-line result. Do not read, print or commit
`.lumate.env`; it holds this project's key.

```
sh "${CLAUDE_PLUGIN_ROOT}/scripts/link.sh" $ARGUMENTS
```

If it says the connection worked, tell me to run `/reload-plugins` (or `/mcp` and reconnect the lumate server) so the key is used.

Then ask me, once each, and do only what I say yes to:

1. "Report each commit of this repository to the project in Lumate (its sha, subject and branch; never the diff)?" On yes run
   `sh "${CLAUDE_PLUGIN_ROOT}/scripts/commit-hook.sh" install` and show its line. It adds a marked block to git's post-commit hook
   (it keeps any hook already there, and `commit-hook.sh uninstall` takes the block out again).
2. "Add a `lumate` command that starts Claude Code with Lumate's live requests (channels)?" On yes run
   `sh "${CLAUDE_PLUGIN_ROOT}/scripts/alias.sh" install` and show its line; tell me to open a new terminal and start with `lumate`.
   Plain `claude` keeps working: Lumate's requests then show as one line when I type.
