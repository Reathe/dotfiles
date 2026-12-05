#!/usr/bin/env nu
# vim: ft=nu:
# Checks .nix/modules/gaming/wine-menu-cleanup.nu on a made-up home and Wine prefix: launcher entries and Desktop shortcuts
# whose .lnk is gone are deleted, with their emptied folder and old unused icons; everything else is left as is.
# Run it after touching the script:
#   nu .tests/wine-menu-cleanup.nu    prints "ok", or stops at the first wrong case
let repo = $env.FILE_PWD | path dirname
let home = mktemp --directory --tmpdir
let prefix = $home | path join .wine
let menu = $prefix | path join 'drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs'
let apps = $home | path join .local/share/applications/wine/Programs
let desktop = $home | path join Desktop
let icons = $home | path join .local/share/icons/hicolor/32x32/apps
mkdir ($menu | path join Kept) ($menu | path join Case) ($prefix | path join drive_c/users/raf) ($prefix | path join dosdevices)
mkdir ($apps | path join Kept) ($apps | path join Gone/Sub) ($apps | path join Case) $desktop $icons
^ln -s ../drive_c ($prefix | path join dosdevices/c:)
^ln -s $desktop ($prefix | path join drive_c/users/raf/Desktop)
touch ($menu | path join Kept/Kept.lnk) ($menu | path join Case/Case.lnk) ($desktop | path join 'My Game.lnk')
# a launcher entry as winemenubuilder writes it, opening the shortcut at `win` (a Windows path)
def entry [
  file: string
  prefix: string
  win: string
  icon: string
] {
  let exec = $win | str replace -a '\' '\\\\'
  $"[Desktop Entry]\nName=x\nExec=env \"WINEPREFIX=($prefix)\" wine \"($exec)\"\nType=Application\nIcon=($icon)\n" | save $file
}
let programs = 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
entry ($apps | path join Kept/Kept.desktop) $prefix $'($programs)\Kept\Kept.lnk' AAAA_Kept.0
entry ($apps | path join Gone/Gone.desktop) $prefix $'($programs)\Gone\Gone.lnk' BBBB_Gone.0
entry ($apps | path join Gone/Sub/Sub.desktop) $prefix $'($programs)\Gone\Sub\Sub.lnk' BBBB_Gone.0
(entry
  ($apps | path join Case/Case.desktop)
  $prefix
  'c:\programdata\microsoft\windows\start menu\programs\case\CASE.LNK'
  1111_Case.0
)
entry ($desktop | path join Old.desktop) $prefix 'C:\users\raf\Desktop\Old.lnk' 2222_Old.0
entry ($desktop | path join Elsewhere.desktop) '/nonexistent/prefix' 'C:\users\raf\Desktop\Gone.lnk' 3333_Elsewhere.0
r#'[Desktop Entry]
Exec=env WINEPREFIX="PREFIX" wine C:\\\\users\\\\raf\\\\Desktop\\\\My\\ Game.lnk
Icon=DDDD_Game.0
'# | str replace PREFIX $prefix | save (
#'[Desktop Entry]
$desktop | path join Game.desktop)
"[Desktop Entry]\nExec=steam steam://rungameid/1\nIcon=steam_icon_1\n" | save ($desktop | path join Steam.desktop)
for icon in [
  AAAA_Kept.0
  BBBB_Gone.0
  1111_Case.0
  DDDD_Game.0
  EEEE_Unused.0
  steam_icon_1
  9999_Orphan
] { touch ($icons | path join $"($icon).png") }
^touch -d '1 hour ago' ...(glob $"($icons)/*.png")
touch ($icons | path join FFFF_New.0.png)
^nu -n ($repo | path join .nix/modules/gaming/wine-menu-cleanup.nu) --home $home
def check [ok: bool, what: string] {
  if not $ok {
    error make --unspanned {msg: $"wine-menu-cleanup: ($what)"}
  }
}
def exists [path: string] {
  $path | path exists
}
check (exists ($apps | path join Kept/Kept.desktop)) "an entry whose shortcut exists stays"
check (not (exists ($apps | path join Gone))) "entries whose shortcut is gone go, with their emptied folders"
check (exists ($apps | path join Case/Case.desktop)) "a shortcut found in another casing counts as there"
check (not (exists ($desktop | path join Old.desktop))) "a Desktop shortcut whose .lnk is gone goes"
check (exists ($desktop | path join Elsewhere.desktop)) "an entry of a missing prefix stays"
check (exists ($desktop | path join Game.desktop)) "the unquoted, escaped format is read"
check (exists ($desktop | path join Steam.desktop)) "a non-Wine entry stays"
for icon in [
  AAAA_Kept.0
  1111_Case.0
  DDDD_Game.0
  steam_icon_1
  9999_Orphan
  FFFF_New.0
] { check (exists ($icons | path join $"($icon).png")) $"($icon): used, not Wine's, or new icons stay" }
for icon in [BBBB_Gone.0, EEEE_Unused.0] { check (not (exists ($icons | path join $"($icon).png"))) $"($icon): an old icon nothing uses goes" }
rm -r $home
print "ok"
