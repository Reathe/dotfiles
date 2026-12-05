#!/usr/bin/env nu
# vim: ft=nu:
# Checks .nix/modules/gaming/wine-shared-saves.nu on a made-up home with a Wine, a Hydra and a Steam prefix: their
# save folders end up as links to one shared place, saves merged in, a clash keeps the shared copy and backs up the other.
# Run it after touching the script:
#   nu .tests/wine-shared-saves.nu    prints "ok", or stops at the first wrong case
let repo = $env.FILE_PWD | path dirname
let home = mktemp --directory --tmpdir
let wine = $home | path join .wine/drive_c/users/raf
let hydra = $home | path join .config/hydralauncher/wine-prefixes/1/drive_c/users/steamuser
let steam = $home | path join .local/share/Steam/steamapps/compatdata/2/pfx/drive_c/users/steamuser
let shared = $home | path join .local/share/wine-saves
for u in [$wine $hydra $steam] { mkdir ($u | path join AppData/Roaming/Microsoft) ($u | path join AppData/Local/Temp) ($u | path join 'Saved Games') }
mkdir ($home | path join Documents) ($steam | path join Documents/Music) ($hydra | path join AppData/LocalLow/Studio/Game) ($steam | path join AppData/LocalLow/Studio/Game) ($steam | path join AppData/LocalLow/Studio/Other) ($wine | path join AppData/Roaming/Vendor/Game) ($steam | path join 'Documents/My Games/X')
^ln -s ($home | path join Documents) ($wine | path join Documents)
'hydra' | save ($hydra | path join AppData/LocalLow/Studio/Game/save)
'steam' | save ($steam | path join AppData/LocalLow/Studio/Game/save)
'other' | save ($steam | path join AppData/LocalLow/Studio/Other/save)
'roam' | save ($wine | path join AppData/Roaming/Vendor/Game/save)
'doc' | save ($steam | path join 'Documents/My Games/X/save')
'start' | save ($steam | path join AppData/Roaming/Microsoft/menu)
# a clash keeps the shared copy, so seed it with the save to keep, as was done for StarVaders
mkdir ($shared | path join LocalLow/Studio)
mv ($steam | path join AppData/LocalLow/Studio/Game) ($shared | path join LocalLow/Studio/Game)
^nu -n ($repo | path join .nix/modules/gaming/wine-shared-saves.nu) --home $home --wait 0sec
def check [ok: bool, what: string] {
  if not $ok {
    error make --unspanned {msg: $"wine-shared-saves: ($what)"}
  }
}
for u in [$wine $hydra $steam] {
  check (($u | path join AppData/LocalLow | path type) == symlink) $"($u): LocalLow is a link"
  check ((open ($u | path join AppData/LocalLow/Studio/Game/save)) == steam) $"($u): sees the shared save"
  check ((open ($u | path join AppData/LocalLow/Studio/Other/save)) == other) $"($u): sees a game merged from another prefix"
  check ((open ($u | path join AppData/Roaming/Vendor/Game/save)) == roam) $"($u): sees a Roaming game folder"
  check (($u | path join AppData/Roaming/Microsoft | path type) == dir) $"($u): keeps its own Roaming/Microsoft"
  check (($u | path join AppData/Local/Temp | path type) == dir) $"($u): keeps its own Local/Temp"
  check ((open ($u | path join 'Documents/My Games/X/save')) == doc) $"($u): Documents is ~/Documents"
}
check ((open ($steam | path join AppData/Roaming/Microsoft/menu)) == start) "a prefix's Start Menu stays its own"
check (not ($home | path join Documents/Music | path exists)) "a prefix's empty default folders are dropped"
let backup = glob $"($shared)/.conflicts/*/.config/hydralauncher/wine-prefixes/1/drive_c/users/steamuser/AppData/LocalLow/Studio/Game/save"
check (($backup | length) == 1 and (open ($backup | first)) == hydra) "the clashing save is moved to .conflicts"
^nu -n ($repo | path join .nix/modules/gaming/wine-shared-saves.nu) --home $home --wait 0sec
check ((glob $"($shared)/.conflicts/*" | length) == 1) "a second run changes nothing"
rm -r $home
print "ok"
