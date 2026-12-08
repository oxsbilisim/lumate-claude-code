#!/bin/sh
# commit-hook.sh install|uninstall|status [repo dir]: adds (or removes) Lumate's block in the repo's git post-commit hook.
# POSIX sh. The block is self-contained: it does not call back into this plugin (its folder changes with every update).
# It reads LUMATE_URL and LUMATE_TOKEN from <repo top>/.lumate.env (by sed, never sourced), posts {sha, subject, branch, repo}
# in the background and never prints or fails. It never sends the message body or the diff.
BEGIN='# >>> lumate post-commit >>>'
END='# <<< lumate post-commit <<<'

block() {
  cat <<'BLOCK'
# >>> lumate post-commit >>>
# Reports this commit (sha, subject line, branch, repo name; never the body or the diff) to Lumate. Remove with: commit-hook.sh uninstall
(
  top=$(git rev-parse --show-toplevel) && env="$top/.lumate.env" && [ -r "$env" ] || exit 0
  command -v curl >/dev/null 2>&1 || exit 0
  val() { sed -n "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}$1=//p" "$env" | tail -n 1 | tr -d '\r' | sed "s/^\"\(.*\)\"\$/\1/;s/^'\(.*\)'\$/\1/"; }
  url=$(val LUMATE_URL); tok=$(val LUMATE_TOKEN)
  [ -n "$url" ] && [ -n "$tok" ] || exit 0
  case $tok in *[!A-Za-z0-9._~-]*) exit 0 ;; esac
  rest=${url#*://}; hp=${rest%%[/?#]*}; host=${hp%%:*}
  case $hp in *@* | '' | *[!A-Za-z0-9.:-]*) exit 0 ;; esac
  case $url in
    https://*) ;;
    http://*) case $host in localhost | 127.0.0.1) ;; *) exit 0 ;; esac ;;
    *) exit 0 ;;
  esac
  esc() { printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g;s/"/\\"/g'; }
  sha=$(git rev-parse HEAD) || exit 0
  subject=$(git log -1 --format=%s | head -n 1 | cut -c1-200)
  branch=$(git rev-parse --abbrev-ref HEAD)
  json="{\"sha\":\"$(esc "$sha")\",\"subject\":\"$(esc "$subject")\",\"branch\":\"$(esc "$branch")\",\"repo\":\"$(esc "${top##*/}")\"}"
  printf 'header = "Authorization: Bearer %s"\nheader = "Content-Type: application/json"\n' "$tok" |
    curl -m 5 -fsS -K - --data-raw "$json" "${url%/}/api/connector/commits"
) >/dev/null 2>&1 &
# <<< lumate post-commit <<<
BLOCK
}

action=${1:-status}
dir=${2:-.}
cd "$dir" 2>/dev/null || { echo "commit-hook: no such folder: $dir" >&2; exit 2; }
hooks=$(git rev-parse --git-path hooks 2>/dev/null) || { echo "commit-hook: not a git repository: $dir" >&2; exit 2; }
hook="$hooks/post-commit"

installed() { [ -f "$hook" ] && grep -qF "$BEGIN" "$hook"; }

case $action in
  install)
    if installed; then echo "already installed: $hook"; exit 0; fi
    # a core.hooksPath set outside this repository (global or system) is every repository's hooks folder: not changed from here
    scope=
    if git config --global --get core.hooksPath >/dev/null 2>&1; then scope=global; fi   # (works on every git, unlike --show-scope)
    if git config --system --get core.hooksPath >/dev/null 2>&1; then scope=system; fi
    if git config --local --get core.hooksPath >/dev/null 2>&1; then scope=local; fi     # this repository's own wins
    case $scope in '' | local) ;; *)
      echo "commit-hook: core.hooksPath is set in your $scope git config, so its hooks are shared by every repository; add the block there yourself or set a hooks path for this repository only." >&2; exit 2 ;;
    esac
    [ ! -L "$hook" ] || { echo "commit-hook: $hook is a link, so it was not changed." >&2; exit 2; }
    mkdir -p "$hooks" || exit 1
    [ -f "$hook" ] || printf '#!/bin/sh\n' >"$hook" || exit 1
    # an existing hook that does not end in a new line gets one, so the block starts on its own line
    [ -z "$(tail -c 1 "$hook")" ] || printf '\n' >>"$hook"
    block >>"$hook" || exit 1
    chmod +x "$hook"
    echo "installed: $hook" ;;
  uninstall)
    installed || { echo "not installed: $hook"; exit 0; }
    tmp="$hook.lumate.$$"
    sed "/^$BEGIN\$/,/^$END\$/d" "$hook" >"$tmp" || { rm -f "$tmp"; exit 1; }
    if [ "$(grep -c . "$tmp")" -le 1 ] && { [ ! -s "$tmp" ] || head -n 1 "$tmp" | grep -q '^#!'; }; then
      rm -f "$tmp" "$hook"; echo "removed: $hook"
    else
      cat "$tmp" >"$hook"; rm -f "$tmp"; echo "block removed: $hook"   # cat into the file keeps its mode
    fi ;;
  status)
    if installed; then echo "installed: $hook"; else echo "not installed: $hook"; exit 1; fi ;;
  *) echo "usage: commit-hook.sh install|uninstall|status [repo dir]" >&2; exit 2 ;;
esac
