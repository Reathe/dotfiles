#!/usr/bin/env nu
# vim: ft=nu:
# zellij's tray icon (inbox, sessions), started by start-zellij.nu. It belongs to zellij's own terminal app, which the
# hidden --background starts without a window. That app has no setting for another terminal, so under niri a session it
# opens moves to ghostty: its window is closed (the session keeps running) and a ghostty window attaches to it.
use std/util null-device

# A copy of the config without autolock, which leaves the icon's panel in a mode where no key does anything
let config = $nu.cache-dir | path join zellij-tray.kdl
open --raw ~/.config/zellij/config.kdl | str replace --multiline --regex '^    autolock$' '' | save -f $config

# This script and the app end together
job spawn {
  try { ^zellij --config $config terminal --background o+e> (null-device) }
  ^kill $nu.pid
}
if "NIRI_SOCKET" not-in $env {
  loop { sleep 1day }
}

mut moved = [] # a window's title changes more than once before it's closed
for line in (^niri msg --json event-stream | lines) {
  let window = $line | from json | get -o WindowOpenedOrChanged.window
  if $window.app_id? != "dev.zellij.Zellij" or $window.id in $moved { continue }
  # "<session> | <pane>" once the session is up; .zj-panel is the icon's own panel
  let session = $window.title | default "" | parse "{name} | {pane}" | get -o 0.name
  if $session in [null .zj-panel] { continue }
  $moved ++= [$window.id]
  ^niri msg action close-window --id $window.id
  ^setsid --fork ghostty -e nu ~/.config/nushell/start-zellij.nu $session o+e> (null-device)
}
^kill $nu.pid # niri is gone
