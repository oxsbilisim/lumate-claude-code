---
description: Write a short report of the work done in this session and send it to your Lumate
---

Write a short report of what was done in this session and send it to my Lumate with the `lumate_report` tool.

- Two to six sentences: what was asked, what changed, what is left. Plain words.
- Pass `project` when there is an obvious project or repository name, and `links` for pull requests or tickets.
- Never include code, file contents, passwords, keys, tokens or anything from `.env` files. Leave such things out; Lumate removes
  secrets only on a best-effort basis, so do not rely on that.
- By default only I can read the report, in my private conversation with Lumate (`share` "me"); a named project gets its first
  line. Pass `share: "team"` only when I ask to share it, or when the report answers a teammate's task: the whole report then goes
  on that project, or on the task when `project` is a task key like OXS-325, for the project's members only. Say in one line
  where it went.
