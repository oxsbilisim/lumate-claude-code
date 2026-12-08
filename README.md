# Lumate for Claude Code

Lumate is a company assistant that your team talks to. This plugin connects your Claude Code sessions to your own
Lumate: Claude can report what it did, and Lumate can pass on questions from your colleagues.

## Install

```sh
claude plugin marketplace add oxsbilisim/lumate-claude-code
claude plugin install lumate@lumate
```

Restart Claude Code. The plugin asks once for your Lumate address (for example `https://lumate.example.com`).

## Connect

Open your project's page in Lumate and choose **Connect to Claude Code** (or go to **Settings → My connections**). Lumate gives you a
prompt to paste into Claude Code in the project folder. It writes the project's key to `.lumate.env` in that folder (added to
`.gitignore` when the project is a git repository; mode 600) and nothing else. Alternatively, set `LUMATE_URL` and `LUMATE_TOKEN` in your environment; they are used when no
`.lumate.env` is found. You can also connect with `/lumate-link <address> <code>`, the line the dialog shows.

## What it adds

- Tools: `lumate_report`, `lumate_request`, `lumate_request_result`, `lumate_questions`, `lumate_answer`, `lumate_ask`, `lumate_my_tasks`,
  `lumate_requests`, `lumate_reply`, `lumate_main`.
- **Live requests (0.8.0, channels).** Start Claude Code with the `lumate` command (`/lumate-link` offers to add it:
  `alias lumate='claude --dangerously-load-development-channels plugin:lumate@lumate'`). The plugin's proxy holds the session with
  Lumate and passes each colleague's question, or work you asked for in Lumate, into the session as a `<channel source="lumate">`
  event with its `request_id`; Claude answers with `lumate_reply`. Plain `claude` still works: the request then shows as one line
  with your next prompt. Channels are a Claude Code research preview: a Team or Enterprise admin can allow the plugin's channel
  (`allowedChannelPlugins`, with `channelsEnabled` on); they do not work with `-p`, the SDK, Bedrock, Vertex or Foundry.
- **Commits (0.8.0).** `/lumate-link` offers to install a post-commit hook (`scripts/commit-hook.sh install|uninstall|status`): a
  marked block, kept apart from any hook you have, that follows `core.hooksPath`, and posts the commit's sha, first line, branch and
  repository name in the background. A commit never waits for Lumate and never fails because of it.
- **Give Lumate a task** (`lumate_request`): "prepare a test sheet for Can, give it to Lumate, and Lumate sends it to Can on WhatsApp". Your
  words arrive in your private conversation with Lumate as if you had typed them there (marked "from your Claude Code"), and Lumate does the
  work with your own rights. `lumate_request_result(id)` shows what Lumate answered, or that it is still working. Use `lumate_report` to
  only *tell* Lumate what you did (it does nothing); use `lumate_request` when you want something *done*, and only when you asked for it.
  - Actions inside the team (a task, a note, a routine, a message to a teammate) go straight through. Anything that reaches **outside the
    company** (a customer, outside e-mail, a call to an outsider, a payment, publishing) first waits for your click on a card in Lumate →
    Approvals, because a Claude Code session may have read text somebody else wrote.
  - Files: list paths **inside the project folder** (up to 10, 25 MB each). The plugin uploads them itself; files outside the folder, links,
    and secret files (`.env*`, `.lumate*`, keys, certificates, `.git`, ...) are refused, and no path is sent, only the file name.
  - It needs a key of yours with the "request" permission (on by default; switch it off per key in Settings → My connections). A project's
    key (the `.lumate.env` of **Connect to Claude Code**) is still *your* key: the request goes to your private conversation, with the
    project named in the "from your Claude Code (<project>)" line. Only the answer to *this* request is returned by `lumate_request_result`.
- `/lumate-report` sends a short report of the session, private to you. With `share: "team"` (only when you ask, or when it answers
  a teammate's task) the whole report goes to the project, or to the task whose key you name, for the project's people only.
- `/lumate-main` (the `lumate_main` tool) marks a session as your main one for its project (each project keeps its own; `/lumate-main default` is for requests that name no project); `LUMATE_SESSION_ROLE=helper` makes a session that another agent drives a helper,
  which Lumate never asks anything.
- `/lumate-link <address> <code>` connects a project with the line shown in Lumate's dialog.
- Waiting questions: `lumate_questions` and `lumate_answer` (0.8.0 no longer prints them at session start).
- A colleague's question never locks the session (0.7.1). The prompt hook only says that one is waiting ("read it with `lumate_requests`");
  the request itself asks Claude to answer from what it can read and change nothing, and Lumate takes the answer only through
  `lumate_reply`. Your own Claude Code permission settings stay the gate for anything Claude does.

## Survives server restarts

The tools reach Lumate through a small proxy the plugin starts (`scripts/mcp-proxy.js`, Node, no packages). While your Lumate restarts
(a deploy, one to two minutes), the proxy waits and retries each call for up to three minutes (a tool call is repeated only if it certainly never reached Lumate; if the connection drops during one, you get "check whether it was done" instead), so the tools stay in your session: no
`/mcp` reconnect and no Claude Code restart. If Lumate is still away after that, the call answers "Lumate is restarting or unreachable;
try again in a minute" and the next call works as soon as it is back. If Lumate is down when the session opens, the tools appear when
it is back. A key that is missing or expired gives a clear message pointing to the Connect dialog; a new key in `.lumate.env` is used by
the very next call. It writes no files (an optional debug log, `LUMATE_PROXY_DEBUG=<file>`, is off by default and holds no key or text).

## What it sends and keeps open

- The proxy is this session in Lumate: a random session key per Claude Code session, sent as `X-Lumate-Session` on its calls.
  Presence (start, and end when the session closes) sends that key, the repository's NAME, the branch, a hash of the project
  folder and the role (person or helper). Never a path.
- It keeps one long poll open to Lumate (`/api/connector/sessions/wait`, 50 s at a time) while the session runs.
- The prompt hook, after each prompt and at most once a minute after tool calls, asks whether a request waits for this folder (it
  sends the folder's hash, not the session).
- The post-commit hook, if you installed it, posts each commit's sha, first line, branch and repository name.
- `/lumate-link` redeems a one-time code. The tools' calls go to `<your address>/mcp` with your key, through the proxy.
- Beyond these calls to your Lumate server, nothing leaves your computer except what you or Claude send through the tools and commands.

The scripts never print your key and say nothing when Lumate is unreachable.

## Updating from 0.7

0.8.0 removes the session-start, Stop and SessionEnd hooks, the background waiter (`wait.sh`), `presence.sh`, `questions.sh`,
`stop-report.sh` (and `LUMATE_AUTO_REPORT`) and `main.sh`. The prompt hook removes their leftover files from the plugin's state
folder on its first run. Lumate keeps serving 0.7 for one release.

## Requirements

`sh` and `curl` for the hooks, and `node` (18 or newer) on the PATH for the tools and the channel. On Windows, Git Bash.

## Check it

```sh
sh test/smoke.sh
sh test/commit-hook.test.sh
node --test test/*.test.js      # the proxy and the channel, against a fake server (about 15 seconds)
claude plugin validate .
claude plugin validate plugins/lumate
```

For setup details, see Lumate's guide, *Connect Claude Code*.

## Checking that the tools survive a deploy (manual)

1. Update the plugin (`claude plugin update lumate@lumate`), then restart Claude Code once (this one time only). In `/mcp`, `lumate`
   shows as connected and its tools are listed.
2. Deploy Lumate. While it is restarting, ask Claude to call `lumate_questions`: it waits instead of failing, and answers when the
   server is back (or, after three minutes, with "Lumate is restarting or unreachable").
3. After the deploy, `/mcp` still shows `lumate` connected, and the tools are still there. No reconnect.

## Licence

MIT, see [LICENSE](LICENSE).
