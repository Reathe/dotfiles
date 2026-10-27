#!/usr/bin/env nu
# vim: ft=nu:
# Wine turns each Start Menu and Desktop shortcut (.lnk) into a launcher entry (.desktop) with icons, but never
# removes them when the program uninstalls. This deletes the entries whose shortcut is gone, then the Wine icons
# nothing uses anymore. Run by wine-menu-cleanup.service (raf-user.nix); tested by .tests/wine-menu-cleanup.nu.
# The shortcut a Wine launcher entry opens, as {prefix, root, parts}, or null for any other entry
def shortcut [entry: string] {
  let exec = open --raw $entry | lines | where $it starts-with 'Exec=' | get 0? | default ''
  let m = $exec | parse --regex 'WINEPREFIX="?(?<prefix>[^"\s]+)"?\s+wine\s+"?(?<lnk>.+?(?i:\.lnk))"?(\s|$)' | get 0?
  if $m == null { return null }
  # the .desktop format's own escaping, then the Exec argument's (`C:\\\\x\\ y.lnk` is `C:\x y.lnk`)
  let parts = $m.lnk | str replace -a '\\' '\' | str replace -ar '\\(.)' '$1' | split row '\' | where $it != ''
  {
    prefix: $m.prefix
    root: ($m.prefix | path join dosdevices ($parts | first | str lowercase))
    parts: ($parts | skip 1)
  }
}
def exists-any-case [dir: string, parts: list<string>]: nothing -> bool {
  if ($parts | is-empty) { return true }
  let dir = $dir | path expand
  let part = $parts | first
  let next = if ($dir | path join $part | path exists) {
    $dir | path join $part
  } else if ($dir | path type) == dir {
    ls -a $dir | get name | where { ($in | path basename | str lowercase) == ($part | str lowercase) } | get 0?
  }
  $next != null and (exists-any-case $next ($parts | skip 1))
}
def main [--home: string] {
  let home = $home | default $env.HOME
  let apps = $home | path join .local/share/applications
  let desktop = $home | path join Desktop
  let wine_apps = $apps | path join wine
  for entry in ((glob $"($wine_apps)/**/*.desktop") ++ (glob $"($desktop)/*.desktop")) {
    let s = shortcut $entry
    if $s != null and ($s.prefix | path join drive_c | path exists) and not (exists-any-case $s.root $s.parts) {
      rm $entry
    }
  }
  # deepest first, so a folder emptied by removing its subfolders goes too
  for dir in (glob $"($wine_apps)/**" --no-file | where $it != $wine_apps | sort --reverse) {
    if (ls -a $dir | is-empty) { rm $dir }
  }
  let used = (glob $"($apps)/**/*.desktop") ++ (glob $"($desktop)/*.desktop") | each { open --raw $in | parse --regex '(?m)^Icon=(?<icon>.+?)\s*$' | get icon } | flatten
  # winemenubuilder writes an entry's icons just before the entry itself: leave new ones for it
  let cutoff = (date now) - 10min
  for icon in (glob $"($home)/.local/share/icons/hicolor/*/apps/*.png") {
    let name = $icon | path parse | get stem
    if $name =~ '^[0-9A-F]{4}_.+\.\d+$' and $name not-in $used and (ls $icon | get 0.modified) < $cutoff {
      rm $icon
    }
  }
}
