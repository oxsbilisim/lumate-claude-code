#!/bin/sh
# Plugin 0.8.0: what the proxy says about its session in presence: {"repo": <folder NAME>, "branch": ..., "root": <hash of the project
# folder>, "role": "person"|"helper"}. Never a path. $1 is the project folder. Prints {} when there is none.
here=$(cd "$(dirname "$0")" && pwd) || { printf '{}'; exit 0; }
. "$here/lib.sh" || { printf '{}'; exit 0; }
root=$(lumate_root "${1:-${CLAUDE_PROJECT_DIR:-$PWD}}") || { printf '{"role":"%s"}' "$(lumate_role)"; exit 0; }
printf '{"repo":"%s","branch":"%s","root":"%s","role":"%s"}' "$(lumate_repo "$root")" "$(lumate_branch "$root")" "$(lumate_root_key "$root")" "$(lumate_role)"
