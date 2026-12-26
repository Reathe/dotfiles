#!/usr/bin/env nu
# vim: ft=nu:
# What terminals run instead of nu (ghostty, Windows Terminal, WezTerm): repair the dead zellij sessions before the
# welcome screen can resurrect one, then become zellij, whose panes run nu (its default_shell). config.nu starts no
# zellij, so nu anywhere else (ssh, nvim, scripts) stays a plain shell.
source env.nu # zellij itself keeps EDITOR, GIT_SSH and the PATH additions, as when nu started it
use custom-commands.nu ["zellij repair-sessions" YAZI_REQUEST]
use std/util null-device

zellij repair-sessions
# The tray icon: one for all windows. setsid: it outlives this terminal. "" as stdin, not this terminal: zellij's app
# would read it too, and the window stayed blank until reopened
if $nu.os-info.name == "linux" and (^pgrep --full '^\S*zellij (--config \S+ )?terminal' | complete).exit_code != 0 {
  try { "" | ^setsid --fork nu ~/.config/nushell/zellij-tray.nu o+e> (null-device) }
}

# zellij-tray.nu passes the session picked in the tray
def main [first: string = "welcome"] {
  # The welcome screen is created apart: a client started with --layout gives that layout to every session it later
  # creates without one (Enter twice on the welcome screen), which then opens the welcome screen again.
  # It fails when another window already shows it; that one is attached to as well. No pipe for its output: on Windows
  # the background server inherits it and never closes it, so reading it to the end (complete) never returns.
  if $first == "welcome" {
    try { zellij --layout welcome attach --create-background welcome o+e> (null-device) }
    # Right after boot the new session takes a moment to make its tab, and a client attached before then stays blank
    # until a key is pressed
    for _ in 1..50 {
      if (zellij -s welcome action query-tab-names | complete | get stdout | str trim) != "" { break }
      sleep 100ms
    }
  }
  # Ghostty shows real images, but not through zellij: y (custom-commands.nu) leaves a request and ends this client, so
  # yazi runs here and the session comes back when it quits
  mut session = $first
  loop {
    # Both options, or sessions made on the welcome screen ignore the layout. Not in config.kdl: zellij doesn't expand
    # ~ there, and won't start when the layout is missing
    zellij attach $session options --layout-dir ($nu.home-dir | path join .config zellij layouts) --default-layout main
    if not ($YAZI_REQUEST | path exists) { break }
    let request = open $YAZI_REQUEST
    rm $YAZI_REQUEST
    $session = $request.session
    try {
      cd $request.cwd
      ^yazi ...$request.args --cwd-file $request.tmp
    }
    touch $"($request.tmp).done"
  }
}
