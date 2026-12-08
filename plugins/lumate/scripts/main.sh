#!/bin/sh
# /lumate-main [default|off]: makes THIS session your main Claude Code session in Lumate for its project (the one that project's requests
# go to; another project's main stays), "default" makes it your default main (requests that name no project), "off" takes the mark away.
# Sends only the session id (Lumate keeps a hash). Prints Lumate's one line (what it became main for, which session it took over from);
# never the key. The session id is the first argument, else Claude Code's own CLAUDE_CODE_SESSION_ID; the first argument may also be just
# on / default / off.
case ${1:-} in on | off | default) mode=$1; sid=${CLAUDE_CODE_SESSION_ID:-} ;; *) sid=${1:-${CLAUDE_CODE_SESSION_ID:-}}; mode=${2:-on} ;; esac
here=$(cd "$(dirname "$0")" && pwd) || exit 1
. "$here/lib.sh" || exit 1
case $sid in '' | *[!A-Za-z0-9_-]*) echo "Lumate: this session's id is not available, so it cannot be marked."; exit 1 ;; esac
case $mode in on) body='"main":true' ;; default) body='"main":true,"default":true' ;; off) body='"main":false' ;;
  *) echo "Lumate: use /lumate-main, /lumate-main default, or /lumate-main off."; exit 1 ;; esac
if [ "$mode" != off ] && [ "$(lumate_role)" = helper ]; then echo "Lumate: this is a helper session (LUMATE_SESSION_ROLE=helper); only your own session can be main."; exit 1; fi
lumate_setup ""
lumate_ready || { echo "Lumate: not set up here (no .lumate.env or LUMATE_URL / LUMATE_TOKEN), so nothing was changed."; exit 1; }
if answer=$(lumate_post_body "/api/connector/sessions/main" "$(printf '{"session_id":"%s",%s}' "$sid" "$body")" 8); then
  # Lumate's own line, read as JSON by Node (the plugin needs it anyway), cleaned of terminal codes and cut; without Node: "Done."
  said=$(printf '%s' "$answer" | node -e 'let s="";process.stdin.on("data",(d)=>{s+=d;}).on("end",()=>{try{const m=JSON.parse(s).message;if(typeof m==="string")process.stdout.write(m);}catch{}});' 2>/dev/null | lumate_clean | tr '\n' ' ' | cut -c1-400)
  [ -n "$said" ] || said="Done."
  echo "Lumate: $said"
else
  echo "Lumate refused: this session has not been seen by Lumate yet (try again in a moment), it is a helper session, or Lumate is not reachable."; exit 1
fi
