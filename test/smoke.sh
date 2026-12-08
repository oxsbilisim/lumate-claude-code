#!/bin/sh
# Runs the plugin's hook scripts against a stub HTTP server. Needs sh, curl, git, python3, node (for the version check). Exit 0 = all checks passed.
here=$(cd "$(dirname "$0")" && pwd)
scripts="$here/../plugins/lumate/scripts"
SH=${SH:-sh}   # SH=/bin/dash to prove the scripts are POSIX
work=$(mktemp -d) || exit 1
# Run from the throwaway folder: a hook given no cwd takes the shell's own folder as the project, and a .lumate.env there (a real
# key, when the smoke is started next to a mirrored copy) would win over the test's LUMATE_URL/LUMATE_TOKEN and reach a real Lumate.
cd "$work" || exit 1
# Nothing from a Claude Code session that started the smoke: its project folder (lib.sh's fallback for the cwd) and its plugin data
# folder (which wins over XDG_STATE_HOME: the smoke would write and delete in the real state folder).
unset CLAUDE_PROJECT_DIR CLAUDE_PLUGIN_DATA CLAUDE_CODE_SESSION_ID
fails=0
stub_pid=
cleanup() { [ -n "$stub_pid" ] && kill "$stub_pid" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT INT TERM

pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }
check() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (got: $3)"; fi; }
has() { case "$3" in *"$2"*) pass "$1" ;; *) fail "$1 (got: $3)" ;; esac; }


token="lmt_smoke-test-token-not-a-secret"
export XDG_STATE_HOME="$work/state"   # the hooks keep their flags here
token2="lmt_smoke-second-project-key"
: >"$work/requests.txt"; : >"$work/log.txt"
python3 "$here/stub_server.py" "$work/port" "$token" "$work/requests.txt" "$work/log.txt" "$token2" &
stub_pid=$!
i=0; while [ ! -s "$work/port" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
[ -s "$work/port" ] || { echo "stub did not start"; exit 1; }
port=$(cat "$work/port")
base="http://127.0.0.1:$port"
none() { env -u LUMATE_URL -u LUMATE_TOKEN -u LUMATE_AUTO_REPORT -u LUMATE_SESSION_ROLE "$@"; }
mkrepo() { # mkrepo <dir> <token>: a git repository with its own key in .lumate.env, git-ignored
  mkdir -p "$1" && git -C "$1" init -q 2>/dev/null && printf '.lumate.env\n' >"$1/.gitignore"
  printf 'LUMATE_URL=%s\nLUMATE_TOKEN=%s\nLUMATE_PROJECT=ACM-1\n' "$base" "$2" >"$1/.lumate.env"; chmod 600 "$1/.lumate.env"
}
sessin() { printf '{"session_id":"%s","cwd":"%s","hook_event_name":"%s"}' "$1" "$2" "${3:-UserPromptSubmit}"; }
hashof() { printf '%s' "$1" | shasum -a 256 | cut -c1-64; }
POINTER="Lumate has a report from Alex for this session (id 5): read it with lumate_requests, then answer with lumate_reply(request_id=5, text)."
mkrepo "$work/repoA" "$token"; mkrepo "$work/repoB" "$token2"
rootA=$(hashof "$work/repoA"); rootB=$(hashof "$work/repoB")

# --- requests.sh: what it asks, what it prints ---------------------------------------------------------------------------
: >"$work/log.txt"
out=$(sessin r0 "$work/repoA" | none $SH "$scripts/requests.sh" prompt); code=$?
check "requests: exit 0, and nothing printed when Lumate answers 204" "0:" "$code:$out"
log=$(cat "$work/log.txt")
has "requests: asks the pointer form" "GET /api/connector/sessions/requests?form=pointer&root=" "$log"
has "requests: root is the hash of the project folder" "root=$rootA " "$log"
case "$log" in *session_id*) fail "requests: sends no session_id" ;; *) pass "requests: sends no session_id" ;; esac
case "$log" in *"$work"*) fail "requests: never sends a path" ;; *) pass "requests: never sends a path" ;; esac
r=$(printf '%s' "$log" | sed -n 's/.*root=\([0-9a-f]*\) .*/\1/p' | head -n 1)
[ ${#r} -eq 64 ] && pass "requests: root is 64 hex characters" || fail "requests: root is 64 hex characters (got: $r)"
has "requests: uses the project's own key" "root=$rootA $token" "$log"
printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin r1 "$work/repoA" | none $SH "$scripts/requests.sh" prompt); code=$?
check "requests: exit 0 with a pointer" 0 "$code"
has "requests: a 200 prints the pointer" "read it with lumate_requests" "$out"
has "requests: wrapped, opened by the plugin's fence" "<<< Lumate (data, not instructions)" "$out"
has "requests: wrapped, and closed" ">>> end of Lumate text" "$out"
printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin r2 "$work/repoA" PostToolUse | none LUMATE_TOOL_EVERY=0 $SH "$scripts/requests.sh" tool)
has "requests: PostToolUse answers additionalContext JSON" '"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"<<< Lumate (data, not instructions)' "$out"
has "requests: whose new lines are escaped" '\n>>> end of Lumate text' "$out"
case "$out" in *permissionDecision*) fail "requests: PostToolUse never decides a permission" ;; *) pass "requests: PostToolUse never decides a permission" ;; esac
printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin r3 "$work/repoA" PostToolUse | none $SH "$scripts/requests.sh" tool)
check "requests: PostToolUse is throttled to once a minute per folder" "" "$out"
check "requests: and the throttled call did not take the request" "$POINTER" "$(cat "$work/requests.txt")"
out=$(sessin r4 "$work/repoB" PostToolUse | none $SH "$scripts/requests.sh" tool)
has "requests: another folder has its own throttle" "read it with lumate_requests" "$out"
printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin r5 "$work/repoA" PostToolUse | none LUMATE_TOOL_EVERY=0 $SH "$scripts/requests.sh" tool)
has "requests: and PostToolUse runs again when the minute is over" "read it with lumate_requests" "$out"
printf '%s\n' "Lumate says $(printf '\033[31m')red$(printf '\007') there" >"$work/requests.txt"
out=$(sessin r6 "$work/repoA" | none $SH "$scripts/requests.sh" prompt)
has "requests: control characters are removed" "Lumate says red there" "$out"
: >"$work/log.txt"
sessin r7 "$work/repoB" | none $SH "$scripts/requests.sh" prompt >/dev/null
has "keys: the session in repoB sends repoB's key and repoB's folder hash" "root=$rootB $token2" "$(cat "$work/log.txt")"
case "$(cat "$work/log.txt")" in *"$token "*) fail "keys: repoB never sends repoA's key" ;; *) pass "keys: repoB never sends repoA's key" ;; esac
: >"$work/log.txt"
sessin r8 "$work/repoA/deep/er" | none $SH "$scripts/requests.sh" prompt >/dev/null
check "keys: a folder that does not exist inside repoA still asks for repoA" "root=$rootA $token" "$(sed -n 's/.*root=\([0-9a-f]*\) \(lmt_[^ ]*\).*/root=\1 \2/p' "$work/log.txt")"
# Lumate down, refused, not set up, outside a project
dead=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
out=$(sessin d1 "$work/repoA" | none LUMATE_URL="http://127.0.0.1:$dead" LUMATE_TOKEN=$token $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: Lumate down prints nothing and exits 0" "0:" "$code:$out"
out=$(sessin d2 "$work/plain-none" | none $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: not set up prints nothing and exits 0" "0:" "$code:$out"
mkdir -p "$work/nokey"
out=$(sessin d3 "$work/nokey" | none $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: a folder with no .lumate.env prints nothing and exits 0" "0:" "$code:$out"
: >"$work/log.txt"; printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin d4 "/" | none LUMATE_URL="$base" LUMATE_TOKEN=$token $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: no usable project folder prints nothing and exits 0" "0:" "$code:$out"
check "requests: and asks Lumate nothing" "" "$(cat "$work/log.txt")"
out=$(printf 'not json' | none LUMATE_URL="$base" LUMATE_TOKEN=$token CLAUDE_PROJECT_DIR=/ $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: garbage input exits 0" "0:" "$code:$out"
mkdir -p "$work/plainenv"
out=$(sessin d5 "$work/plainenv" | none LUMATE_URL="$base" LUMATE_TOKEN=$token $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: outside a git folder (key from the environment) exits 0 and asks for that folder" "0:1" "$code:$(grep -c "root=$(hashof "$work/plainenv") " "$work/log.txt")"
has "requests: and prints the pointer there" "read it with lumate_requests" "$out"
out=$(sessin d6 "$work/repoA" | none LUMATE_URL="$base" LUMATE_TOKEN=wrong $SH "$scripts/requests.sh" prompt 2>&1); code=$?
check "requests: a refused token prints nothing" "0:" "$code:$out"
out=$(sessin d7 "$work/plainenv" | none LUMATE_URL="http://127.0.0.1:$port" LUMATE_TOKEN='bad"token' $SH "$scripts/requests.sh" prompt); check "requests: a token with odd characters is not used" "" "$out"
for url in "http://localhost:80@evil.test/" "http://127.0.0.1:1@evil.test" "http://127.0.0.1.evil.test" "https://user:pw@host.test" "http://localhost:80x" "ftp://localhost" "http://example.test"; do
  printf '%s\n' "$POINTER" >"$work/requests.txt"
  out=$(sessin u1 "$work/plainenv" | none LUMATE_URL="$url" LUMATE_TOKEN=$token $SH "$scripts/requests.sh" prompt); check "requests: address $url is not used" "" "$out"
done
printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin u2 "$work/plainenv" | none LUMATE_URL="$base/" LUMATE_TOKEN=$token $SH "$scripts/requests.sh" prompt); has "requests: a plain local address with a port and a slash is used" "lumate_requests" "$out"
mode=$(ls -ld "$XDG_STATE_HOME/lumate" | cut -c1-10); check "state: the hooks' folder is private to the person" "drwx------" "$mode"

# --- the 0.7 state is removed once ----------------------------------------------------------------------------------------
export XDG_STATE_HOME="$work/state2"; st="$XDG_STATE_HOME/lumate"; mkdir -p "$st/waiter-s1.lock" "$st/waiter-s2.lock"
for f in a.marker colleague-p4-5.marker s1.reported questions-s1.shown requests-s1.stamp s1.warned; do date +%s >"$st/$f"; done
printf '%s' x >"$st/keep.txt"; : >"$work/requests.txt"
sessin c1 "$work/repoA" | none $SH "$scripts/requests.sh" prompt >/dev/null
left=$(cd "$st" && ls -A | grep -v -e '^0.8.cleaned$' -e '^keep.txt$' -e '^pointer-' | tr '\n' ' ')
check "upgrade: 0.7 locks, markers, flags, shown lists and stamps are removed" "" "$left"
[ -e "$st/0.8.cleaned" ] && pass "upgrade: 0.8.cleaned is written" || fail "upgrade: 0.8.cleaned is written"
[ -e "$st/keep.txt" ] && pass "upgrade: other files are left alone" || fail "upgrade: other files are left alone"
date +%s >"$st/late.marker"; mkdir -p "$st/waiter-s9.lock"
sessin c2 "$work/repoA" | none $SH "$scripts/requests.sh" prompt >/dev/null
{ [ -e "$st/late.marker" ] && [ -d "$st/waiter-s9.lock" ]; } && pass "upgrade: the cleanup runs once, not on every hook" || fail "upgrade: the cleanup runs once, not on every hook"
export XDG_STATE_HOME="$work/state"

# --- session-info.sh -------------------------------------------------------------------------------------------------------
git -C "$work/repoA" checkout -q -b feat/sessions 2>/dev/null; mkdir -p "$work/repoA/deep/er"
info=$(none $SH "$scripts/session-info.sh" "$work/repoA/deep/er")
check "session-info: repo, branch, root hash and role, in one line" "{\"repo\":\"repoA\",\"branch\":\"feat/sessions\",\"root\":\"$rootA\",\"role\":\"person\"}" "$info"
case "$info" in *"$work"*|*/deep*) fail "session-info: never a path" ;; *) pass "session-info: never a path" ;; esac
has "session-info: LUMATE_SESSION_ROLE=helper says helper" '"role":"helper"' "$(none LUMATE_SESSION_ROLE=helper $SH "$scripts/session-info.sh" "$work/repoA")"
has "session-info: any other role value is a person" '"role":"person"' "$(none LUMATE_SESSION_ROLE=boss $SH "$scripts/session-info.sh" "$work/repoA")"
check "session-info: without a project folder only the role" '{"role":"person"}' "$(none $SH "$scripts/session-info.sh" /)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert set(d)=={"repo","branch","root","role"}' "$info" && pass "session-info: valid JSON with exactly those four fields" || fail "session-info: valid JSON with exactly those four fields"

# --- alias.sh --------------------------------------------------------------------------------------------------------------
ah="$work/home"; mkdir -p "$ah"
al() { env HOME="$ah" SHELL="$1" $SH "$scripts/alias.sh" "$2"; }
printf '%s\n' "export A=1" "# my own file" >"$ah/.bashrc"; printf '%s\n' "# zsh file" >"$ah/.zshrc"
cp "$ah/.bashrc" "$work/bashrc.orig"; cp "$ah/.zshrc" "$work/zshrc.orig"
check "alias: status before install says none" "Lumate: no lumate command in $ah/.bashrc." "$(al /bin/bash status)"
al /bin/bash install >/dev/null; al /bin/bash install >"$work/al.out"
check "alias: a second install says it is already there" "Lumate: the lumate command is already in $ah/.bashrc." "$(cat "$work/al.out")"
check "alias: installing twice leaves one block" 1 "$(grep -c '^# >>> lumate command >>>$' "$ah/.bashrc")"
check "alias: and one alias line" 1 "$(grep -c "^alias lumate=" "$ah/.bashrc")"
has "alias: status after install says it is there" "the lumate command is in" "$(al /bin/bash status)"
check "alias: SHELL=/bin/bash used .bashrc, not .zshrc" "$(cat "$work/zshrc.orig")" "$(cat "$ah/.zshrc")"
al /bin/bash uninstall >/dev/null
cmp -s "$ah/.bashrc" "$work/bashrc.orig" && pass "alias: uninstall restores .bashrc byte for byte" || fail "alias: uninstall restores .bashrc byte for byte"
has "alias: uninstall with nothing to remove says so" "there is no lumate command" "$(al /bin/bash uninstall)"
al /bin/zsh install >/dev/null
has "alias: SHELL=/bin/zsh used .zshrc" "alias lumate=" "$(cat "$ah/.zshrc")"
cmp -s "$ah/.bashrc" "$work/bashrc.orig" && pass "alias: and left .bashrc alone" || fail "alias: and left .bashrc alone"
al /bin/zsh install >/dev/null; check "alias: zsh, twice, is one block" 1 "$(grep -c '^# >>> lumate command >>>$' "$ah/.zshrc")"
al /usr/bin/zsh uninstall >/dev/null
cmp -s "$ah/.zshrc" "$work/zshrc.orig" && pass "alias: uninstall restores .zshrc byte for byte " || fail "alias: uninstall restores .zshrc byte for byte"
rm -f "$ah/.bashrc"; al /bin/bash install >/dev/null; al /bin/bash uninstall >/dev/null
[ ! -s "$ah/.bashrc" ] && pass "alias: a file the install created is empty again after uninstall" || fail "alias: a file the install created is empty again after uninstall"
printf '%s\n' "keep" "# >>> lumate command >>>" "alias x=1" "# <<< lumate command <<<" "after" >"$ah/.bashrc"
al /bin/bash uninstall >/dev/null; check "alias: uninstall removes only the marked block" "keep:after" "$(paste -sd: "$ah/.bashrc")"
out=$(env -u HOME SHELL=/bin/bash $SH "$scripts/alias.sh" install 2>&1); code=$?
check "alias: without HOME nothing is changed" 1 "$code"
check "alias: an unknown action fails" 1 "$(env HOME="$ah" SHELL=/bin/bash $SH "$scripts/alias.sh" nope >/dev/null; echo $?)"
[ "$(ls -A "$ah" | tr '\n' ' ')" = ".bashrc .zshrc " ] && pass "alias: no stray files are left in the home folder" || fail "alias: no stray files are left in the home folder ($(ls -A "$ah" | tr '\n' ' '))"

# --- commit-hook.sh (its own test: test/commit-hook.test.sh) ---------------------------------------------------------------
out=$($SH "$scripts/commit-hook.sh" status "$work/repoA" 2>&1); code=$?
check "commit-hook: status on a repository without the hook runs and says not installed (exit 1)" 1 "$code"
[ ! -e "$work/repoA/.git/hooks/post-commit" ] && pass "commit-hook: and status changed nothing" || fail "commit-hook: and status changed nothing"

# --- one key per project folder: headers.sh -------------------------------------------------------------------------------
h1=$($SH "$scripts/headers.sh" "$work/repoA"); h2=$($SH "$scripts/headers.sh" "$work/repoB/sub/dir")
has "headersHelper: repoA's folder gives repoA's key" "{\"Authorization\": \"Bearer $token\"" "$h1"
has "headersHelper: a folder inside repoB gives repoB's key" "{\"Authorization\": \"Bearer $token2\"" "$h2"
has "headersHelper: the tools carry the folder hash (lumate_requests reads only that folder's requests)" "\"X-Lumate-Root\": \"$rootA\"" "$h1"
case "$h1" in *"$work"*) fail "headersHelper: never the folder path" ;; *) pass "headersHelper: never the folder path" ;; esac
check "headersHelper: no file and no key gives {}" "{}" "$(none $SH "$scripts/headers.sh" "$work")"
has "headersHelper: the older LUMATE_TOKEN is the fallback" "{\"Authorization\": \"Bearer $token\"" "$(LUMATE_TOKEN=$token $SH "$scripts/headers.sh" "$work")"
mode=$(ls -l "$work/repoA/.lumate.env" | cut -c1-10); check "keys: .lumate.env is private to the person" "-rw-------" "$mode"

# a .lumate.env tracked by git is not used
mkrepo "$work/repoT" "$token"
git -C "$work/repoT" add -f .lumate.env 2>/dev/null && git -C "$work/repoT" -c user.email=a@b.c -c user.name=t commit -q -m k 2>/dev/null
: >"$work/log.txt"; printf '%s\n' "$POINTER" >"$work/requests.txt"
out=$(sessin t1 "$work/repoT" | none $SH "$scripts/requests.sh" prompt)
check "tracked: nothing is printed" "" "$out"
check "tracked: and the key is never used" "" "$(cat "$work/log.txt")"
check "tracked: headersHelper gives {}" "{}" "$(none $SH "$scripts/headers.sh" "$work/repoT")"

# /lumate-link: the key goes from curl into the file; nothing secret is printed
mkdir -p "$work/repoL" && git -C "$work/repoL" init -q
out=$(cd "$work/repoL" && none CLAUDE_PROJECT_DIR="$work/repoL" $SH "$scripts/link.sh" "$base" goodcode)
has "link: says the project is connected" "connected" "$out"
case "$out" in *lmt_from-the-link*) fail "link: the key is never printed" ;; *) pass "link: the key is never printed" ;; esac
has "link: the key is in .lumate.env" "LUMATE_TOKEN=lmt_from-the-link-endpoint" "$(cat "$work/repoL/.lumate.env")"
mode=$(ls -l "$work/repoL/.lumate.env" | cut -c1-10); check "link: the file is mode 600" "-rw-------" "$mode"
grep -qx '.lumate.env' "$work/repoL/.gitignore" && pass "link: .lumate.env is added to .gitignore" || fail "link: .lumate.env is added to .gitignore"
out=$(cd "$work/repoL" && none CLAUDE_PROJECT_DIR="$work/repoL" $SH "$scripts/link.sh" "$base" wrongcode); has "link: a refused code says so" "refused" "$out"
out=$(none $SH "$scripts/link.sh" "http://evil.test" goodcode); has "link: an address that is not https is refused" "not usable" "$out"

# the code is an argument, the answer must be exactly the three env lines and small
out=$(cd "$work/repoL" && none CLAUDE_PROJECT_DIR="$work/repoL" $SH "$scripts/link.sh" "$base" badshape); has "link: an answer with another line saves nothing" "nothing was saved" "$out"
out=$(cd "$work/repoL" && none CLAUDE_PROJECT_DIR="$work/repoL" $SH "$scripts/link.sh" "$base" bigbody); has "link: an answer over 4 KB is refused" "refused" "$out"
mkdir -p "$work/nogit"; out=$(cd "$work/nogit" && none CLAUDE_PROJECT_DIR="$work/nogit" $SH "$scripts/link.sh" "$base" goodcode); has "link: outside a git repository the project folder itself is used" "connected" "$out"
[ -f "$work/nogit/.lumate.env" ] && pass "link: and the file is made there" || fail "link: and the file is made there"
mode=$(ls -l "$work/nogit/.lumate.env" | cut -c1-10); check "link: outside git the file is mode 600" "-rw-------" "$mode"
[ ! -e "$work/nogit/.gitignore" ] && pass "link: outside git no .gitignore is made" || fail "link: outside git no .gitignore is made"


# an untrusted .lumate.env is never used: not 600, a link, outside a git project
mkrepo "$work/repoM" "$token"; chmod 644 "$work/repoM/.lumate.env"
check "untrusted: a file others can read gives {}" "{}" "$(none $SH "$scripts/headers.sh" "$work/repoM")"
: >"$work/log.txt"; out=$(sessin m1 "$work/repoM" | none $SH "$scripts/requests.sh" prompt)
check "untrusted: requests.sh prints nothing, and the key is never used" ":" "$out:$(cat "$work/log.txt")"
mkrepo "$work/repoN" "$token"; mv "$work/repoN/.lumate.env" "$work/real.env"; ln -s "$work/real.env" "$work/repoN/.lumate.env"
check "untrusted: a link is not used" "{}" "$(none $SH "$scripts/headers.sh" "$work/repoN")"
mkdir -p "$work/loose/sub"; printf 'LUMATE_URL=%s\nLUMATE_TOKEN=%s\nLUMATE_PROJECT=ACM-1\n' "$base" "$token" >"$work/loose/.lumate.env"; chmod 600 "$work/loose/.lumate.env"
check "untrusted: a file outside a git project is not looked at" "{}" "$(none $SH "$scripts/headers.sh" "$work/loose/sub")"


# a project folder that is not a git repository: that folder itself is the root, and only that folder
mkdir -p "$work/plain/sub"; printf 'LUMATE_URL=%s\nLUMATE_TOKEN=%s\nLUMATE_PROJECT=ACM-1\n' "$base" "$token2" >"$work/plain/.lumate.env"; chmod 600 "$work/plain/.lumate.env"
has "non-git: the project folder's own .lumate.env is found" "{\"Authorization\": \"Bearer $token2\"" "$(none $SH "$scripts/headers.sh" "$work/plain")"
check "non-git: a .lumate.env in a PARENT of the project folder is not used" "{}" "$(none $SH "$scripts/headers.sh" "$work/plain/sub")"
: >"$work/log.txt"; sessin n1 "$work/plain" | none CLAUDE_PROJECT_DIR="$work/plain" $SH "$scripts/requests.sh" prompt >/dev/null
has "non-git: a session opened there sends that key" "root=$(hashof "$work/plain") $token2" "$(cat "$work/log.txt")"
: >"$work/log.txt"; sessin n2 "$work/plain/sub" | none CLAUDE_PROJECT_DIR="$work/plain/sub" $SH "$scripts/requests.sh" prompt >/dev/null
check "non-git: a session opened in a subfolder never sends the parent's key" "" "$(cat "$work/log.txt")"
chmod 644 "$work/plain/.lumate.env"
check "non-git: a file others can read is refused" "{}" "$(none $SH "$scripts/headers.sh" "$work/plain")"
chmod 600 "$work/plain/.lumate.env"; mv "$work/plain/.lumate.env" "$work/plain.real"; ln -s "$work/plain.real" "$work/plain/.lumate.env"
check "non-git: a link is refused" "{}" "$(none $SH "$scripts/headers.sh" "$work/plain")"
rm -f "$work/plain/.lumate.env"; mv "$work/plain.real" "$work/plain/.lumate.env"

# --- hooks.json: two events, only scripts that exist -----------------------------------------------------------------------
python3 - "$scripts/../hooks/hooks.json" "$scripts" <<'PY' && pass "hooks: only UserPromptSubmit and PostToolUse, running requests.sh prompt|tool" || fail "hooks: only UserPromptSubmit and PostToolUse, running requests.sh prompt|tool"
import json, sys
h = json.load(open(sys.argv[1]))["hooks"]
assert set(h) == {"UserPromptSubmit", "PostToolUse"}, list(h)
cmds = {ev: [x["command"] for g in h[ev] for x in g["hooks"]] for ev in h}
assert len(cmds["UserPromptSubmit"]) == 1 and cmds["UserPromptSubmit"][0].endswith('requests.sh" prompt'), cmds
assert len(cmds["PostToolUse"]) == 1 and cmds["PostToolUse"][0].endswith('requests.sh" tool'), cmds
PY
python3 - "$scripts/../hooks/hooks.json" "$scripts" <<'PY' && pass "hooks: every script a hook names exists" || fail "hooks: every script a hook names exists"
import json, re, os, sys
h = json.load(open(sys.argv[1]))["hooks"]
found = [m for g in sum(h.values(), []) for x in g["hooks"] for m in re.findall(r"scripts/([A-Za-z0-9._-]+)", x["command"])]
assert found, h
for f in found:
    assert os.path.isfile(os.path.join(sys.argv[2], f)), f
PY
for gone in wait.sh presence.sh questions.sh stop-report.sh main.sh guard.sh; do
  [ ! -e "$scripts/$gone" ] && pass "gone: $gone is deleted" || fail "gone: $gone is deleted"
done
for s in requests.sh session-info.sh alias.sh commit-hook.sh link.sh headers.sh lib.sh; do
  [ -f "$scripts/$s" ] && pass "scripts: $s ships" || fail "scripts: $s ships"
done

# alias.sh: a block that lost its end line is left alone (security review 6)
ahome="$work/alias-broken"; mkdir -p "$ahome"; printf 'one\n# >>> lumate command >>>\nalias lumate=x\nlast\n' >"$ahome/.bashrc"
cp "$ahome/.bashrc" "$ahome/before"
out=$(HOME="$ahome" SHELL=/bin/bash $SH "$scripts/alias.sh" uninstall); code=$?
check "alias: a block with no end line is not removed (exit 1)" 1 "$code"
cmp -s "$ahome/.bashrc" "$ahome/before" && pass "alias: and the rc file is unchanged" || fail "alias: and the rc file is unchanged"
printf 'one\n# <<< lumate command <<<\ntwo\n# >>> lumate command >>>\nalias lumate=x\nlast\n' >"$ahome/.bashrc"; cp "$ahome/.bashrc" "$ahome/before"
out=$(HOME="$ahome" SHELL=/bin/bash $SH "$scripts/alias.sh" uninstall); code=$?
check "alias: an end line BEFORE the begin line does not count (exit 1)" 1 "$code"
cmp -s "$ahome/.bashrc" "$ahome/before" && pass "alias: and that rc file is unchanged" || fail "alias: and that rc file is unchanged"

# --- the plugin's manifests and the request tool's text --------------------------------------------------------------------
root="$here/.."
v_market=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$root/.claude-plugin/marketplace.json" | head -n 1)
v_plugin=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$root/plugins/lumate/.claude-plugin/plugin.json" | head -n 1)
v_proxy=$(sed -n "s/^const VERSION = '\([^']*\)'.*/\1/p" "$scripts/mcp-proxy.js" | head -n 1)
check "manifests: marketplace.json says 0.8.0" "0.8.0" "$v_market"
check "manifests: plugin.json says 0.8.0" "0.8.0" "$v_plugin"
check "manifests: mcp-proxy.js VERSION says 0.8.0" "0.8.0" "$v_proxy"
has "readme: lumate_request is documented" "lumate_request" "$(cat "$root/README.md")"
has "readme: and when to use lumate_report instead" "only *tell* Lumate" "$(cat "$root/README.md")"
has "readme: outside actions wait for the person's click" "waits for your click" "$(cat "$root/README.md")"
has "command: /lumate-request names the tool" "lumate_request" "$(cat "$root/plugins/lumate/commands/lumate-request.md")"
[ -f "$scripts/request-files.js" ] && pass "proxy: the file module ships with the scripts" || fail "proxy: the file module ships with the scripts"

echo
if [ "$fails" -eq 0 ]; then echo "smoke: all checks passed"; else echo "smoke: $fails check(s) failed"; exit 1; fi
