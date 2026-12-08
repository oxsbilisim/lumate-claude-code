#!/bin/sh
# alias.sh install|uninstall|status: the `lumate` command (plugin 0.8.0) that starts Claude Code with Lumate's channel loaded, so
# requests arrive live. It writes ONE marked block to the shell's rc file (~/.zshrc for zsh, else ~/.bashrc), and uninstall removes
# only that block. Run only when the person said yes (/lumate-link asks). `--channels plugin:lumate@lumate` alone works once a Team or
# Enterprise admin allows the plugin's channel (allowedChannelPlugins); until then the development flag is needed.
action=${1:-status}
[ -n "${HOME:-}" ] || { echo "Lumate: HOME is not set, so no shell file was changed."; exit 1; }
case ${SHELL:-} in */zsh) rc="$HOME/.zshrc" ;; *) rc="$HOME/.bashrc" ;; esac
begin='# >>> lumate command >>>'
end='# <<< lumate command <<<'
line="alias lumate='claude --dangerously-load-development-channels plugin:lumate@lumate'"
has_block() { [ -f "$rc" ] && grep -qxF "$begin" "$rc"; }
case $action in
  install)
    if has_block; then echo "Lumate: the lumate command is already in $rc."; exit 0; fi
    [ ! -L "$rc" ] || { echo "Lumate: $rc is a link, so it was not changed. Add this line yourself: $line"; exit 1; }
    { [ -s "$rc" ] && [ "$(tail -c 1 "$rc")" != "" ] && printf '\n'; printf '%s\n%s\n%s\n' "$begin" "$line" "$end"; } >>"$rc" \
      || { echo "Lumate: could not write $rc."; exit 1; }
    echo "Lumate: added the lumate command to $rc. Open a new terminal and start Claude Code with: lumate" ;;
  uninstall)
    has_block || { echo "Lumate: there is no lumate command in $rc."; exit 0; }
    awk -v b="$begin" -v e="$end" '$0==b{s=1} s&&$0==e{ok=1} END{exit !ok}' "$rc" \
      || { echo "Lumate: the lumate block in $rc has lost its end line, so nothing was changed: remove it yourself."; exit 1; }
    tmp="$rc.lumate.$$"
    awk -v b="$begin" -v e="$end" '$0==b{skip=1;next} $0==e{skip=0;next} !skip' "$rc" >"$tmp" && cat "$tmp" >"$rc" && rm -f "$tmp" \
      || { rm -f "$tmp"; echo "Lumate: could not change $rc."; exit 1; }
    echo "Lumate: removed the lumate command from $rc." ;;
  status)
    if has_block; then echo "Lumate: the lumate command is in $rc."; else echo "Lumate: no lumate command in $rc."; fi ;;
  *) echo "Lumate: use alias.sh install, uninstall or status."; exit 1 ;;
esac
