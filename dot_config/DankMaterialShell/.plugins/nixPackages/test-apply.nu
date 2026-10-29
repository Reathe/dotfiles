#!/usr/bin/env nu
# vim: ft=nu:
# Checks `nixpkg.nu apply` (the code that edits raf-user.nix), `update` and `edit` on a copy of the repo's .nix modules,
# flake.nix and flake.lock, with a fake sudo standing in for the rebuild, a fake nix for the lock update and build, and
# a fake nvim. Run it after touching apply, update, edit, bounds, installed or rebuild:
#   nu test-apply.nu    prints "ok", or stops at the first wrong case

let script = $env.FILE_PWD | path expand | path join nixpkg.nu
let repo = $script | path dirname --num-levels 5
let tmp = mktemp -d
mkdir ($tmp | path join src/.nix/modules) ($tmp | path join bin)
cp ...(glob ($repo | path join .nix/modules/*.nix)) ($tmp | path join src/.nix/modules/)
cp ($repo | path join flake.nix) ($repo | path join flake.lock) ($tmp | path join src/)
# the fake sudo exits FAKE_RC; with FAKE_EDIT it also appends to that file mid-"rebuild", like an nvim save would;
# FAKE_LOG records its calls
'#!/bin/sh
[ -n "${FAKE_LOG:-}" ] && echo "$*" >> "$FAKE_LOG"
[ -n "${FAKE_EDIT:-}" ] && echo "# edited meanwhile" >> "$FAKE_EDIT"
exit "${FAKE_RC:-0}"
' | save ($tmp | path join bin/sudo)
# the fake nix: `flake update` changes flake.lock, `build` prints a system (or exits FAKE_BUILD_RC), diff-closures one change
'#!/bin/sh
case "$1 $2" in
  "flake update") echo "# updated" >> "$NIXPKG_SRC/flake.lock" ;;
  build*) [ "${FAKE_BUILD_RC:-0}" = 0 ] || exit "$FAKE_BUILD_RC"; echo /nix/store/fake-nixos-system ;;
  "store diff-closures") echo "firefox: 158.0 → 158.0.1" ;;
esac
' | save ($tmp | path join bin/nix)
# the fake nvim prints what it would open
'#!/bin/sh
echo "$@"
' | save ($tmp | path join bin/nvim)
chmod +x ($tmp | path join bin/sudo) ($tmp | path join bin/nix) ($tmp | path join bin/nvim)
let file = $tmp | path join src/.nix/modules/raf-user.nix
let original = open --raw $file

def apply [
  tmp: string
  script: string
  env_extra: record
  ...changes: string
] {
  let vars = {
    PATH: ($env.PATH | prepend ($tmp | path join bin))
    NIXPKG_SRC: ($tmp | path join src)
  } | merge $env_extra
  with-env $vars { ^nu $script apply ...$changes | complete }
}

# `update stable` in a terminal, as run.sh gives it (script(1)), typing `answer` at the switch prompt: nu's input reads
# only a terminal, and drops what was typed before it started waiting, hence the sleep
def update [
  tmp: string
  script: string
  env_extra: record
  answer: string
] {
  let vars = {
    PATH: ($env.PATH | prepend ($tmp | path join bin))
    NIXPKG_SRC: ($tmp | path join src)
    SHELL: "/bin/sh"
  }
  with-env ($vars | merge $env_extra) {
    ^sh -c '(sleep 2; printf "%s\r" "$1") | script -qec "nu \"$2\" update stable" /dev/null' sh $answer $script | complete
  }
}

# "stable" / "unstable" / null: which list holds `attr`
def list-of [text: string, attr: string] {
  let ls = $text | lines
  let at = {|t|
    $ls | enumerate | where item == $t | get 0.index
  }
  let start = do $at "      (with pkgs; ["
  let split = do $at "      ++ (with unstable; ["
  let end = do $at "      ]);"
  let i = $ls | enumerate | where {|l| $l.index > $start and $l.index < $end and ($l.item | str trim | split row " " | first) == $attr } | get -o 0.index
  if $i == null { null } else if $i < $split { "stable" } else { "unstable" }
}

def check [ok: bool, what: string] {
  if not $ok { error make --unspanned {msg: $"test-apply: ($what)"} }
}

# three packages the copy already has in its stable list
let stable = $original
| lines
| where $it =~ '^\s{8}[A-Za-z0-9_.+-]+\s*(#.*)?$'
| each { str trim | split row " " | first }
| where {|a| (list-of $original $a) == "stable" }
| first 3
check ((list-of $original hello) == null and (list-of $original cowsay) == null) "hello and cowsay must not be installed for this test"

# a batch: add to each list, remove, move, and one that is already there
let r = apply $tmp $script {} stable:hello unstable:cowsay $"remove:($stable.0)" $"unstable:($stable.1)" $"stable:($stable.2)"
let now = open --raw $file
check ($r.exit_code == 0) $"batch exits 0, got ($r.exit_code): ($r.stderr)"
check ((list-of $now hello) == "stable") "hello added to stable"
check ((list-of $now cowsay) == "unstable") "cowsay added to unstable"
check ((list-of $now $stable.0) == null) $"($stable.0) removed"
check ((list-of $now $stable.1) == "unstable") $"($stable.1) moved to unstable"
check ((list-of $now $stable.2) == "stable") $"($stable.2) left in stable"
check (($now | lines | length) == ($original | lines | length) + 1) "batch adds two lines and removes one"
check ($r.stdout =~ $"Skipping ($stable.2)") "an already installed package is reported as skipped"

# a failed rebuild puts the file back and exits 1, for run.sh to offer the agent
$original | save --force $file
let r = apply $tmp $script {FAKE_RC: "1"} stable:hello
check ($r.exit_code == 1) $"failed rebuild exits 1, got ($r.exit_code)"
check ((open --raw $file) == $original) "failed rebuild restores raf-user.nix"

# ...unless the file changed during the rebuild: then it is left alone
let r = apply $tmp $script {FAKE_RC: "1", FAKE_EDIT: $file} stable:hello
let now = open --raw $file
check ($r.exit_code == 1) "failed rebuild with an edit exits 1"
check ((list-of $now hello) == "stable" and ($now | str contains "# edited meanwhile")) "an edit during the rebuild is kept"

# names that are not nix attrs are refused before anything is written
$original | save --force $file
let r = apply $tmp $script {} 'stable:a;b'
check ($r.exit_code != 0 and (open --raw $file) == $original) "an odd attr name is refused"

# update builds and lists every change first; declining switches nothing and puts flake.lock back
let lock = $tmp | path join src/flake.lock
let lock_before = open --raw $lock
let log = $tmp | path join sudo.log
let r = update $tmp $script {FAKE_LOG: $log} n
check ($r.exit_code == 0) $"declined update exits 0, got ($r.exit_code): ($r.stderr)"
check ($r.stdout =~ "firefox: 158.0 → 158.0.1") "the changes are listed before the prompt"
check ((open --raw $lock) == $lock_before and not ($log | path exists)) "declining restores flake.lock and switches nothing"

# saying yes switches once, without listing the changes a second time
let r = update $tmp $script {FAKE_LOG: $log} y
check ($r.exit_code == 0) $"accepted update exits 0, got ($r.exit_code): ($r.stderr)"
check ((open --raw $log) =~ "nixos-rebuild switch" and (open --raw $lock) != $lock_before) "yes switches and keeps the new flake.lock"
check ($r.stdout !~ "Version changes") "the changes are not listed again after switching"

# a failed build puts flake.lock back and exits 1, before any prompt or switch
$lock_before | save --force $lock
rm $log
let r = update $tmp $script {FAKE_LOG: $log, FAKE_BUILD_RC: "1"} y
check ($r.exit_code == 1 and (open --raw $lock) == $lock_before and not ($log | path exists)) "a failed build restores flake.lock"

# edit opens raf-user.nix on a listed package's line, or on the line of a module that turns one on (programs.steam,
# in steam.nix)
$original | save --force $file
let line_of = {|f, text| (
  open --raw $f
  | lines
  | enumerate
  | where {|l| $l.item | str trim | str starts-with $text }
  | get 0.index
) + 1 }

let edit = {|attr|
  with-env { PATH: ($env.PATH | prepend ($tmp | path join bin)), NIXPKG_SRC: ($tmp | path join src) } { ^nu $script edit $attr | complete }
}

let r = do $edit $stable.0
check (($r.stdout | str trim) == $"+(do $line_of $file $stable.0) +normal! zz ($file)") $"edit ($stable.0) opens its line: ($r.stdout)"
let steam_nix = $tmp | path join src/.nix/modules/steam.nix
let r = do $edit steam
check (($r.stdout | str trim) == $"+(do $line_of $steam_nix 'steam = {') +normal! zz ($steam_nix)") $"edit steam opens programs.steam: ($r.stdout)"
let r = do $edit no-such-package
check ($r.exit_code != 0) "edit refuses a package named nowhere"

rm -r $tmp
print "ok"
