#!/bin/sh
# Tests plugins/lumate/scripts/commit-hook.sh in throwaway git repos. Needs sh, git, curl, python3. No real network.
# Run: sh test/commit-hook.test.sh   (last line: PASS or FAIL)
here=$(cd "$(dirname "$0")" && pwd)
hook_sh="$here/../plugins/lumate/scripts/commit-hook.sh"
work=$(mktemp -d) || exit 1
cd "$work" || exit 1
unset GIT_DIR GIT_WORK_TREE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null HOME="$work" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0; srv_pid=
cleanup() { [ -n "$srv_pid" ] && kill "$srv_pid" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT INT TERM
pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }
check() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (got: $3)"; fi; }
newrepo() { rm -rf "$1"; git init -q "$1" && git -C "$1" config commit.gpgsign false; }
commit() { git -C "$1" commit -q --allow-empty -m "$2"; }
blocks() { grep -c '^# >>> lumate post-commit >>>$' "$1" 2>/dev/null; }

# a fake Lumate: records the first POST (headers + body) in $work/req, then answers 200
cat >"$work/fake.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length", 0))).decode()
        with open(sys.argv[2], "a") as f:
            f.write("PATH " + self.path + "\nAUTH " + str(self.headers.get("authorization")) + "\nCT " + str(self.headers.get("content-type")) + "\nBODY " + body + "\n")
        self.send_response(200); self.send_header("content-length", "2"); self.end_headers(); self.wfile.write(b"{}")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1], "w").write(str(s.server_address[1]))
s.serve_forever()
PY
python3 "$work/fake.py" "$work/port" "$work/req" & srv_pid=$!
i=0; while [ ! -s "$work/port" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
port=$(cat "$work/port")
waitfor() { i=0; while [ $i -lt 40 ]; do grep -q "$1" "$work/req" 2>/dev/null && return 0; sleep 0.1; i=$((i + 1)); done; return 1; }

# --- install keeps an existing hook, twice = one block, uninstall restores byte for byte
newrepo r1
printf '#!/bin/sh\necho mine\nexit 0\n' >r1/.git/hooks/post-commit; chmod +x r1/.git/hooks/post-commit
cp r1/.git/hooks/post-commit orig1
sh "$hook_sh" install r1 >/dev/null; sh "$hook_sh" install r1 >/dev/null
check "double install = one block" 1 "$(blocks r1/.git/hooks/post-commit)"
check "existing hook content kept" "$(head -n 3 orig1)" "$(head -n 3 r1/.git/hooks/post-commit)"
[ -x r1/.git/hooks/post-commit ] && pass "hook is executable" || fail "hook is executable"
sh "$hook_sh" status r1 >/dev/null && pass "status installed" || fail "status installed"
sh "$hook_sh" uninstall r1 >/dev/null
cmp -s orig1 r1/.git/hooks/post-commit && pass "uninstall restores the original byte for byte" || fail "uninstall restores the original byte for byte"
sh "$hook_sh" status r1 >/dev/null && fail "status after uninstall" || pass "status not installed"

# --- no hook before: file created with a shebang, removed again when nothing else is in it
newrepo r2
sh "$hook_sh" install r2 >/dev/null
check "new hook starts with a shebang" '#!/bin/sh' "$(head -n 1 r2/.git/hooks/post-commit)"
sh "$hook_sh" uninstall r2 >/dev/null
[ ! -e r2/.git/hooks/post-commit ] && pass "uninstall removes a hook that holds only the shebang" || fail "uninstall removes a hook that holds only the shebang"

# --- core.hooksPath (husky) is honoured, also from a subfolder
newrepo r3; mkdir r3/.husky r3/sub; git -C r3 config core.hooksPath .husky
sh "$hook_sh" install r3/sub >/dev/null
[ -f r3/.husky/post-commit ] && [ ! -e r3/.git/hooks/post-commit ] && pass "core.hooksPath honoured" || fail "core.hooksPath honoured"

# --- a commit succeeds with Lumate down, and with no .lumate.env; the added time is small
newrepo r4; commit r4 first
sh "$hook_sh" install r4 >/dev/null
printf 'LUMATE_URL=http://127.0.0.1:9\nLUMATE_TOKEN=lmt_abc\n' >r4/.lumate.env
commit r4 "lumate down" && pass "commit succeeds with Lumate down" || fail "commit succeeds with Lumate down"
rm r4/.lumate.env
commit r4 "no env" && pass "commit succeeds with no .lumate.env" || fail "commit succeeds with no .lumate.env"
newrepo plain; commit plain first
cat >"$work/timing.py" <<'PY'
import subprocess, sys, time
def avg(repo, n=15):
    t = []
    for i in range(n):
        s = time.perf_counter()
        subprocess.run(["git", "-C", repo, "commit", "-q", "--allow-empty", "-m", "t%d" % i], check=True)
        t.append(time.perf_counter() - s)
    t.sort()
    return sum(t[: n - 3]) / (n - 3) * 1000  # the three slowest dropped: a busy machine, not the hook
plain, hooked = avg(sys.argv[1]), avg(sys.argv[2])
print(int(round(hooked - plain)))
PY
printf 'LUMATE_URL=http://127.0.0.1:9\nLUMATE_TOKEN=lmt_abc\n' >r4/.lumate.env
added=$(python3 "$work/timing.py" plain r4)
echo "     added commit time (Lumate down, hook with a real .lumate.env): ${added} ms"
[ "$added" -lt 200 ] && pass "added commit time under 200 ms (${added} ms)" || fail "added commit time under 200 ms (${added} ms)"

# --- against the fake server: the right JSON, the right header, no body, no diff
newrepo r5; sh "$hook_sh" install r5 >/dev/null
printf 'LUMATE_URL="http://127.0.0.1:%s/"\nLUMATE_TOKEN=lmt_Abc.1-2_3~\n' "$port" >r5/.lumate.env
git -C r5 checkout -q -b feat/x
echo "SECRETDIFF" >r5/file.txt; git -C r5 add file.txt
git -C r5 commit -q -m 'fix: say "hi" \ there' -m 'BODYTEXT must not travel'
sha=$(git -C r5 rev-parse HEAD)
if waitfor BODY; then
  req=$(cat "$work/req")
  check "POST path" "PATH /api/connector/commits" "$(printf '%s\n' "$req" | sed -n 1p)"
  check "Authorization header" "AUTH Bearer lmt_Abc.1-2_3~" "$(printf '%s\n' "$req" | sed -n 2p)"
  check "Content-Type" "CT application/json" "$(printf '%s\n' "$req" | sed -n 3p)"
  body=$(printf '%s\n' "$req" | sed -n 4p | sed 's/^BODY //')
  check "JSON body" "{\"sha\":\"$sha\",\"subject\":\"fix: say \\\"hi\\\" \\\\ there\",\"branch\":\"feat/x\",\"repo\":\"r5\"}" "$body"
  case $req in *BODYTEXT* | *SECRETDIFF*) fail "no message body or diff sent" ;; *) pass "no message body or diff sent" ;; esac
  printf '%s' "$body" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["subject"]=="fix: say \"hi\" \\ there"' && pass "body is valid JSON that round-trips" || fail "body is valid JSON that round-trips"
else
  fail "the POST arrived"
fi

# --- a token with a quote is refused: nothing is sent
: >"$work/req"
newrepo r6; sh "$hook_sh" install r6 >/dev/null
printf 'LUMATE_URL=http://127.0.0.1:%s\nLUMATE_TOKEN=lmt_a"b\n' "$port" >r6/.lumate.env
commit r6 quote; sleep 1
[ ! -s "$work/req" ] && pass "a token with a quote is refused, nothing sent" || fail "a token with a quote is refused, nothing sent"
printf 'LUMATE_URL=http://example.com\nLUMATE_TOKEN=lmt_ok\n' >r6/.lumate.env
commit r6 plainhttp; sleep 0.5
[ ! -s "$work/req" ] && pass "plain http to a foreign host is refused" || fail "plain http to a foreign host is refused"

# security review 7: a global core.hooksPath is every repository's: install refuses to write there
git init -q r7 && mkdir -p "$work/shared-hooks"
out=$(cd r7 && HOME="$work/home7" GIT_CONFIG_GLOBAL="$work/gitconfig7" GIT_CONFIG_SYSTEM=/dev/null sh -c 'git config --global core.hooksPath "$1"; sh "$2" install' sh "$work/shared-hooks" "$hook_sh" 2>&1); code=$?
check "a global core.hooksPath is refused" 2 "$code"
[ ! -e "$work/shared-hooks/post-commit" ] && pass "and nothing is written there" || fail "and nothing is written there"

if [ "$fails" -eq 0 ]; then echo "PASS"; else echo "FAIL ($fails)"; exit 1; fi
