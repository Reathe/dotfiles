#!/usr/bin/env nu
# vim: ft=nu:
# Each Wine prefix (~/.wine, each Hydra/umu game's, each Steam Proton game's) has its own Windows user folders, so a
# game launched three ways keeps three saves. This points every prefix's save folders at one shared place:
# AppData/LocalLow and Saved Games become links to ~/.local/share/wine-saves, Documents a link to ~/Documents (as
# ~/.wine already has it), and each game's folder in AppData/Roaming and AppData/Local a link into wine-saves too
# (not the whole folders: they hold each prefix's Start Menu, temp files and installed programs).
# A prefix's saves found where a link goes are merged in; when the shared place already has that game's folder,
# the shared one wins and the prefix's copy is moved to wine-saves/.conflicts, never deleted.
# Run by wine-shared-saves.service (wine.nix); tested by .tests/wine-shared-saves.nu.
const WHOLE = [[dir, target]; [AppData/LocalLow, LocalLow], ['Saved Games', 'Saved Games'], [Documents, null]]
const PER_ENTRY = [
  [dir, target, keep];
  [AppData/Roaming, Roaming, [Microsoft]]
  [AppData/Local, Local, [Microsoft, Temp, Programs, dxvk]]
]
def has-files [path: string]: nothing -> bool {
  ($path | path type) != dir or (glob $"($path | str replace -a '[' '[[]')/**" --no-dir | is-not-empty)
}
# Moves `src` into `dst`, going into folders down to the game's folder (depth 2: LocalLow/<studio>/<game>)
def merge [
  src: string
  dst: string
  conflicts: string
  home: string
  depth: int
] {
  if not (has-files $src) {
    rm -r $src
  } else if not ($dst | path exists) {
    mkdir ($dst | path dirname)
    mv $src $dst
  } else if $depth < 2 and ($src | path type) == dir and ($dst | path type) == dir {
    for child in (ls -a $src | get name) {
      merge $child ($dst | path join ($child | path basename)) $conflicts $home ($depth + 1)
    }
    rm -r $src
  } else {
    let backup = $conflicts | path join ($src | path relative-to $home)
    mkdir ($backup | path dirname)
    mv $src $backup
  }
}
def link [path: string, target: string] {
  mkdir $target ($path | path dirname)
  ^ln -sfn $target $path
}
def share [
  user: string
  shared: string
  home: string
  conflicts: string
] {
  for w in $WHOLE {
    let path = $user | path join $w.dir
    let target = if $w.target == null {
      $home | path join Documents
    } else {
      $shared | path join $w.target
    }
    if ($path | path type) == symlink { continue }
    if ($path | path exists) { merge $path $target $conflicts $home 0 }
    link $path $target
  }
  for p in $PER_ENTRY {
    let dir = $user | path join $p.dir
    let target = $shared | path join $p.target
    mkdir $target
    if not ($dir | path exists) { continue }
    for entry in (
      ls -a $dir
      | where type == dir
      | get name
      | where ($it | path basename) not-in $p.keep
    ) {
      merge $entry ($target | path join ($entry | path basename)) $conflicts $home 1
    }
    for game in (ls -a $target | get name | where ($it | path basename) not-in $p.keep) {
      let path = $dir | path join ($game | path basename)
      if not ($path | path exists) { ^ln -s $game $path }
    }
  }
}
def users [pfx: string]: nothing -> list<string> {
  glob $"($pfx | str replace -a '[' '[[]')/drive_c/users/*" --no-file | where ($it | path basename) not-in [Public, Default] and ($it | path join AppData | path exists)
}
def main [--home: string, --wait: duration = 60sec] {
  let home = $home | default $env.HOME
  let shared = $home | path join .local/share/wine-saves
  let conflicts = $shared | path join .conflicts (date now | format date '%Y-%m-%d_%H%M%S')
  let prefixes = (
    [($home | path join .wine)]
    ++ (glob $"($home)/.config/hydralauncher/wine-prefixes/*" --no-file)
    ++ (glob $"($home)/.local/share/Steam/steamapps/compatdata/*" --no-file | each { path join pfx })
  )
  # Run when a game's prefix folder appears: wait for its user folder, so the links are made before the game saves.
  # shortcut: a prefix whose game saved before this ran keeps that save in .conflicts, not in play
  let start = date now
  loop {
    let pending = $prefixes | where {|p|
      let dir = $p | path dirname | if ($p | path basename) == pfx { $in } else { $p }
      ($dir | path exists) and ((date now) - (ls -D $dir | get 0.modified)) < 2min and (users $p | is-empty)
    }
    if ($pending | is-empty) or ((date now) - $start) > $wait { break }
    sleep 1sec
  }
  for pfx in $prefixes {
    for user in (users $pfx) { share $user $shared $home $conflicts }
  }
}
