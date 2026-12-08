#!/bin/sh
# Plugin 0.8.0, UserPromptSubmit and PostToolUse: one pointer line when Lumate delivered a request to this project folder that is not
# answered yet (who asks, its id, "read it with lumate_requests"), never the request's own words and never a permission decision.
# The proxy (mcp-proxy.js) holds the session and delivers; with channels on, this line repeats what the channel showed, which is
# harmless. It asks per folder (a hash of it), not per session. `requests.sh prompt` prints text; `requests.sh tool` prints
# PostToolUse's JSON, at most once a minute. On its first run it removes what 0.7 left in the state folder (waiter locks, markers,
# stamps, shown-question lists). Fails quiet.
mode=${1:-prompt}
input=$(cat 2>/dev/null)
here=$(cd "$(dirname "$0")" && pwd) || exit 0
. "$here/lib.sh" || exit 0
lumate_setup "$input"
lumate_ready || exit 0
[ -n "${LUMATE_ROOT:-}" ] || exit 0
root=$(lumate_root_key "$LUMATE_ROOT")
case $root in ????????????????????????????????????????????????????????????????) ;; *) exit 0 ;; esac
dir=$(lumate_state_dir) || exit 0
if [ ! -e "$dir/0.8.cleaned" ]; then
  rm -rf "$dir"/waiter-*.lock 2>/dev/null
  rm -f "$dir"/*.marker "$dir"/*.reported "$dir"/questions-*.shown "$dir"/requests-*.stamp "$dir"/*.warned 2>/dev/null
  : >"$dir/0.8.cleaned" 2>/dev/null
fi
if [ "$mode" = "tool" ]; then
  stamp="$dir/pointer-$(printf '%s' "$root" | cut -c1-16).stamp"
  now=$(date +%s)
  last=$(cat "$stamp" 2>/dev/null)
  case $last in '' | *[!0-9]*) last=0 ;; esac
  [ $((now - last)) -ge "${LUMATE_TOOL_EVERY:-60}" ] || exit 0
  printf '%s' "$now" >"$stamp" 2>/dev/null
fi
text=$(lumate_get "/api/connector/sessions/requests?form=pointer&root=$root" 4) || exit 0
text=$(printf '%s' "$text" | lumate_clean)
[ -n "$text" ] || exit 0
text=$(printf '%s\n' "$text" | lumate_wrap)
if [ "$mode" = "tool" ]; then
  printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$(printf '%s' "$text" | lumate_json_escape)"
else
  printf '%s\n' "$text"
fi
exit 0
