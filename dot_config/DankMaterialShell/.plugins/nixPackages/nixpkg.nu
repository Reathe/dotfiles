#!/usr/bin/env nu
# vim: ft=nu:
# Backend of the nixPackages DMS launcher plugin: search, show details, install into / uninstall from raf-user.nix.

# same search.nixos.org index as env.nu sets (the plugin runs nu without env.nu)
let idx = nu ($nu.default-config-dir | path join nh-search-index.nu)
if $idx != "" { $env.NH_SEARCH_BACKEND_VERSION = $idx }

# The repo this plugin lives in: its folder is linked from <repo>/dot_config/DankMaterialShell/.plugins/nixPackages.
# NIXPKG_SRC points at another source tree (used to test installs on a copy).
def src [] {
  $env.NIXPKG_SRC? | default ($env.FILE_PWD | path expand | path dirname --num-levels 4)
}
def user-nix [] {
  src | path join ".nix/modules/raf-user.nix"
}

# search.nixos.org channels of flake.nix's two nixpkgs inputs, so searches follow channel bumps
def channels [] {
  let f = open --raw (src | path join flake.nix)
  let channel = {|input|
    $f
    | parse --regex ($input + '\.url = "nixpkgs/(?<c>[^"]+)"')
    | get -o 0.c
    | default { error make --unspanned { msg: $"flake.nix: expected ($input).url = \"nixpkgs/<channel>\"" } }
  }
  {
    stable: (do $channel nixpkgs)
    unstable: (do $channel nixpkgs-unstable)
  }
}

# line indexes of raf-user.nix's package lists: `(with pkgs; [` start, `++ (with unstable; [` split, `]);` end
def bounds [ls: list<string>] {
  let at = {|text|
    $ls | enumerate | where item == $text | get -o 0.index
  }
  let b = {
    start: (do $at "      (with pkgs; [")
    split: (do $at "      ++ (with unstable; [")
    end: (do $at "      ]);")
  }
  if ($b | values | any { $in == null }) or ($ls | get ($b.split - 1)) != "      ])" {
    error make {msg: $"unexpected package list layout in (user-nix)"}
  }
  $b
}

# {attr, list, index} for each package line in raf-user.nix (or in these lines of it)
def installed [ls?: list<string>] {
  let ls = $ls | default (open --raw (user-nix) | lines)
  let b = bounds $ls
  $ls
  | enumerate
  | where {|l| $l.index > $b.start and $l.index < $b.end }
  | where item =~ '^\s{8}[A-Za-z0-9_.+-]+\s*(#.*)?$'
  | each {|l| { attr: ($l.item | str trim | split row " " | first) list: (if $l.index < $b.split { "stable" } else { "unstable" }) index: $l.index } }
}

# {stable: "26.05", unstable: "unstable"} for the launcher's labels
def labels [] {
  channels | transpose k v | each { [$in.k ($in.v | str replace "nixos-" "")] } | into record
}

def check-attr [attr: string] {
  if $attr !~ '^[A-Za-z0-9_+-][A-Za-z0-9_.+-]*$' { error make {msg: $"refusing odd attr name: ($attr)"} }
}

# {pname, version} of what the system, NixOS user and nix profiles hold, whichever module put it there
# (programs.firefox, environment.systemPackages, …): their store paths are `<hash>-<pname>-<version>`
def profiles [] {
  [
    /run/current-system/sw
    $"/etc/profiles/per-user/($env.USER)"
    ($env.HOME | path join .nix-profile)
  ]
  | where { path exists }
  | each { ^nix-store --query --references $in | lines }
  | flatten
  | each { path basename | str substring 33.. }
  | parse --regex '^(?<pname>.+?)(?:-(?<version>\d.*))?$'
}

# both channels searched in parallel; stable's ranking first, then what only unstable has
def lookup [query: list<string>, limit: int] {
  let ch = channels
  let have = installed
  let sys = try { profiles } catch { [] }
  let found = [stable unstable] | par-each {|k|
    # a missing nh throws instead of exiting non-zero; the launcher reports missing commands itself
    let r = try { do { nh search -c ($ch | get $k) --json -l $limit ...$query } | complete } catch { { exit_code: 127 } }
    { k: $k results: (if $r.exit_code == 0 { $r.stdout | from json | get results } else { [] }) }
  }
  let s = $found | where k == stable | get 0.results
  let u = $found | where k == unstable | get 0.results
  let s_attrs = $s | each { $in.package_attr_name }
  let all_attrs = $s_attrs | append ($u | get -o package_attr_name)
  let results = $s | append ($u | where package_attr_name not-in $s_attrs) | each {|p|
    let attr = $p.package_attr_name
    let installed = $have | where attr == $attr | get -o 0.list
    let pname = $p.package_pname?
    # a result named like the pname is the one the profile has (firefox, not firefox-mobile, also "firefox"). The
    # shortest version: other outputs (git-2.54.0-doc) are profile entries too.
    let elsewhere = if $installed == null and ($pname == $attr or $pname not-in $all_attrs) {
      $sys | where pname == $pname | sort-by { $in.version | str length } | get -o 0
    }
    {
      attr: $attr
      stable: (if $attr in $s_attrs { $p.package_pversion })
      unstable: ($u | where package_attr_name == $attr | get -o 0.package_pversion)
      description: ($p.package_description? | default "")
      homepage: ($p.package_homepage? | default [] | get -o 0 | default "")
      installed: $installed
      # a profile's package with this pname, put there by something other than raf-user.nix's lists: its version ("" if
      # none). Other packages share pnames (firefox-esr is "firefox" too), so the launcher also matches the version.
      system: $elsewhere.version?
      # the .nix file that turns it on (relative to the repo, for labels), and its line
      defined: (if $elsewhere != null { defined-at $attr | if $in != null { $in | update file { path relative-to (src) } } })
    }
  }
  # an exact name match goes first
  let exact = $query | str join " "
  {
    channels: (labels)
    results: (($results | where attr == $exact) ++ ($results | where attr != $exact))
  }
}

# JSON for the launcher: {channels: {stable, unstable}, results: [{attr, stable, unstable, description, homepage, installed}]}
# (or {error} when it fails: the launcher shows it as a line that can be sent to the agent)
def "main search" [...query: string] {
  try { lookup $query 25 } catch {|e| {error: $e.msg} } | to json --raw
}

# installed.nix over `items` ([{attr, list}]), or null if nix eval fails; `refs` (nix attrset source) also asks for
# channel updates
def eval-info [items: list<any>, refs: string = "null"] {
  let nix = $env.FILE_PWD | path join installed.nix
  let apply = 'f: f { src = "' + (src) + '"; items = ' + "''" + ($items | to json --raw) + "''" + '; refs = ' + $refs + '; }'
  let r = do { nix eval --json --impure --file $nix --apply $apply } | complete
  if $r.exit_code == 0 {
    $r.stdout | from json
  }
}

# eval-info over raf-user.nix's packages, without versions if nix eval fails
def eval-installed [refs: string = "null"] {
  let items = installed | select attr list
  eval-info $items $refs | default $items
}

# JSON {<attr>: {stable, unstable}}: each list's version in the nixpkgs flake.lock pins, which is what install and try
# give (search shows each channel's tip, which can be newer); null where the pin lacks it, {} if nix eval fails
def "main pinned" [...attrs: string] {
  pins $attrs | to json --raw
}

def pins [attrs: list<string>] {
  for a in $attrs { check-attr $a }
  let items = $attrs | uniq | each {|a| [{ attr: $a list: stable } { attr: $a list: unstable }] } | flatten
  eval-info $items
  | default []
  | group-by attr
  | items {|attr, ps| [$attr ($ps | each { [$in.list $in.version] } | into record)] }
  | into record
}

# JSON {<attr>: <newer version>} for installed packages whose channel has moved past the flake.lock pin
# (nix re-fetches a channel at most hourly, its tarball-ttl)
def "main updates" [] {
  let refs = channels | items {|k, c| $'($k) = "nixpkgs/($c)";' } | str join " "
  eval-installed $"{ ($refs) }" | where update? != null | each {|p| [$p.attr $p.update] } | into record | to json --raw
}

# Same shape as search for everything raf-user.nix installs, versions from the flake.lock-pinned nixpkgs (installed.nix)
def "main installed" [] {
  try {
    let info = eval-installed
    {
      channels: (labels)
      results: ($info | each {|p| {
        attr: $p.attr
        stable: (if $p.list == "stable" { $p.version? })
        unstable: (if $p.list == "unstable" { $p.version? })
        description: ($p.description? | default "")
        homepage: ($p.homepage? | default "")
        installed: $p.list
      } } | sort-by attr)
    }
  } catch {|e| {error: $e.msg} } | to json --raw
}

# A menu answer; Ctrl+C at the prompt closes like any other key (input raises it as an error, which run.sh reports)
def choose [prompt: string] {
  try { input $prompt } catch { '' } | str trim | str lowercase
}

# Details in a terminal, then offer to install, remove, switch lists or update the channel
def "main show" [attr: string] {
  check-attr $attr
  nix-search-tv preview $"nixpkgs/ ($attr)"
  let l = lookup [$attr] 5
  let p = $l.results | where attr == $attr | get -o 0
  print ""
  print $"($l.channels.stable): ($p.stable? | default 'not available')   ($l.channels.unstable): ($p.unstable? | default 'not available')"
  let inst = installed | where attr == $attr | get -o 0.list
  if $inst != null {
    let other = if $inst == "stable" { "unstable" } else { "stable" }
    print $"(ansi green)Installed from the ($inst) list.(ansi reset)"
    match (
      choose $"[r]emove, [s]witch to ($l.channels | get $other), [u]pdate ($l.channels | get $inst) \((update-scope $inst), listed before switching\), [t]ry ($l.channels | get $other) in a shell, anything else to close: "
    ) {
      "r" => { main uninstall $attr }
      "s" => { main install $attr $other }
      "u" => { main update $inst }
      "t" => { main try $attr $other }
    }
    return
  }
  # on the system from another module (programs.firefox, …), at a version this attr has: nothing to install. The list
  # whose flake.lock pin it is (stable first: modules mostly use pkgs) can be updated.
  let pin = pins [$attr] | get -o $attr | default {}
  if $p.system? != null and $p.system in ([$p.stable? $p.unstable?] ++ ($pin | values)) {
    print $"(ansi green)On the system \(($p.system)\), from another module than raf-user.nix.(ansi reset)"
    let list = [stable unstable] | where {|k| ($pin | get -o $k) == $p.system } | get -o 0
    let tip = if $list != null {
      $p | get -o $list
    }
    let to = if $tip != null and $tip != $p.system { $" to ($tip)" } else { "" }
    let offers = [
      (if $list != null { $"[u]pdate ($l.channels | get $list)($to) \((update-scope $list), listed before switching\)" })
      (if $p.defined? != null { $"[e]dit ($p.defined.file):($p.defined.line)" })
    ] | compact
    if ($offers | is-empty) { return }
    match (choose $"($offers | str join ', '), anything else to close: ") {
      "u" if $list != null => { main update $list }
      "e" if $p.defined? != null => { main edit $attr }
    }
    return
  }
  match (
    choose $"Install? [s]table ($l.channels.stable), [u]nstable; try in a shell: [ts] stable, [tu] unstable; anything else to close: "
  ) {
    "s" => { main install $attr stable }
    "u" => { main install $attr unstable }
    "ts" => { main try $attr stable }
    "tu" => { main try $attr unstable }
  }
}

# Rebuild after `file` went from `before` to `after`, then show which packages changed (unless `--shown` already did);
# if the rebuild fails, see `failed`
def rebuild [
  file: string
  before: string
  after: string
  done: string
  --shown
] {
  let old = ^readlink -f /run/current-system | str trim
  # a plain path: git+file (only tracked files) in a git repo, root included; path: in a test copy without .git
  let ok = try {
    sudo nixos-rebuild switch --flake $"(src)#nixos"
    true
  } catch {
    false
  }
  if not $ok { failed "Rebuild" $file $before $after }
  if not $shown {
    print "" "Version changes:"
    nix store diff-closures $old /run/current-system
  }
  print $"(ansi green)($done)(ansi reset) Commit the ($file | path basename) change when you're happy with it."
}

# After `what` failed: put `before` back into `file`, unless it changed again since `after` (an edit in nvim, another
# install): restoring would wipe that. Exits 1, which run.sh turns into the "ask the agent" notification.
def failed [
  what: string
  file: string
  before: string
  after: string
] {
  let name = $file | path basename
  if (open --raw $file) == $after {
    $before | save --force $file
    print $"(ansi red)($what) failed; ($name) restored.(ansi reset)"
  } else {
    print $"(ansi red)($what) failed, and ($name) changed meanwhile, so it was left as is: undo this change by hand.(ansi reset)"
  }
  exit 1
}

# Apply several `stable:<attr>`, `unstable:<attr>` or `remove:<attr>` changes to raf-user.nix, then rebuild once.
# stable/unstable on a package already in the other list moves it there.
def "main apply" [...changes: string] {
  let todo = $changes | parse "{op}:{attr}"
  if ($todo | length) != ($changes | length) { error make {msg: $"changes look like stable:<attr>, unstable:<attr> or remove:<attr>: ($changes)"} }
  for c in $todo {
    check-attr $c.attr
    if $c.op not-in [stable unstable remove] { error make {msg: $"unknown change ($c.op):($c.attr)"} }
  }
  let before = open --raw (user-nix)
  mut ls = $before | lines
  for c in $todo {
    let have = installed $ls | where attr == $c.attr | get -o 0
    if $c.op == "remove" {
      if $have == null {
        print $"Skipping ($c.attr): not in raf-user.nix's package lists, so this plugin can't remove it."
        continue
      }
      $ls = $ls | drop nth $have.index
      print $"Removing ($c.attr) from the ($have.list) list"
      continue
    }
    if $have != null and $have.list == $c.op {
      print $"Skipping ($c.attr): already in the ($have.list) list"
      continue
    }
    # a move keeps the line as is, comment included
    let line = if $have != null {
      $ls | get $have.index
    } else {
      $"        ($c.attr)"
    }
    if $have != null { $ls = $ls | drop nth $have.index }
    let b = bounds $ls
    # stable list ends on the `      ])` line before the split, unstable on `      ]);`
    $ls = $ls | insert (if $c.op == "stable" { $b.split - 1 } else { $b.end }) $line
    print (
      if $have != null { $"Moving ($c.attr) from the ($have.list) to the ($c.op) list" } else { $"Adding ($c.attr) to the ($c.op) list" }
    )
  }
  if $ls == ($before | lines) {
    print "Nothing to change."
    return
  }
  let after = $ls | str join "\n" | $in + "\n"
  $after | save --force (user-nix)
  print "Rebuilding…"
  rebuild (user-nix) $before $after "Done."
}

# Open raf-user.nix in nvim on the attr's line
def "main edit" [attr: string] {
  check-attr $attr
  let entry = installed | where attr == $attr | get -o 0
  let at = if $entry != null {
    {
      file: (user-nix)
      line: ($entry.index + 1)
    }
  } else {
    defined-at $attr
  }
  if $at == null { error make {msg: $"($attr) is neither in raf-user.nix's package lists nor named in the flake's .nix files"} }
  nvim $"+($at.line)" "+normal! zz" $at.file
}

# {file, line} of the first line in the flake's .nix files that names `attr` as a whole word, comment lines and import
# paths (./steam.nix) skipped:
# where a module turns on a package it installs (programs.firefox.enable, steam = { … }), or null.
# shortcut: a package the module pulls in under another name (steam-run, from programs.steam) is not found.
def defined-at [attr: string] {
  let word = '(^|[^A-Za-z0-9_-])' + ($attr | str replace --all '.' '\.') + '([^A-Za-z0-9_-]|$)'
  glob (src | path join ".nix/**/*.nix") | sort | each {|f|
    open --raw $f | lines | enumerate
    | where {|l| not ($l.item | str trim | str starts-with "#") and $l.item !~ '^\s*\.\.?/' and $l.item =~ $word }
    | each {|l| { file: $f line: ($l.index + 1) } }
  } | flatten | get -o 0
}

def "main install" [attr: string, list: string] { main apply $"($list):($attr)" }
def "main uninstall" [attr: string] { main apply $"remove:($attr)" }

def flake-input [list: string] {
  match $list {
    stable => "nixpkgs"
    unstable => "nixpkgs-unstable"
    _ => { error make {msg: "list must be stable or unstable"} }
  }
}

# A throwaway nu with the package on PATH, from the flake.lock-pinned channel: nothing is installed
def "main try" [attr: string, list: string] {
  check-attr $attr
  print $"($attr) from ($list), until you exit this shell."
  with-env { NIXPKGS_ALLOW_UNFREE: "1" } {
    nix shell --impure --inputs-from (src) $"(flake-input $list)#($attr)" --command nu
  }
}

# What updating a list moves, for prompts: its channel is one locked nixpkgs, and stable's also builds NixOS itself
def update-scope [list: string] {
  if $list == "stable" { "NixOS itself and every package from it" } else { "every package from it" }
}

# Update one channel's flake input, build, list every version that changes and switch only if asked; flake.lock is
# restored when declined or when the build or the switch fails
def "main update" [list: string] {
  let input = flake-input $list
  let lock = src | path join flake.lock
  let before = open --raw $lock
  print $"Updating ($input)…"
  nix flake update $input --flake (src)
  let after = open --raw $lock
  if $after == $before {
    print "Already up to date."
    return
  }
  # the channel is one locked nixpkgs, so everything from it moves: build first and list it all before switching
  print $"Building the system with the new ($input), without switching to it yet…"
  let target = $"(src)#nixosConfigurations.nixos.config.system.build.toplevel"
  let new = try {
    nix build --no-link --print-out-paths $target | str trim
  } catch {
    ""
  }
  if $new == "" { failed "Build" $lock $before $after }
  print "" $"Every version this update changes, from ($input) and whatever is built from it:"
  nix store diff-closures /run/current-system $new
  if (choose "Switch to it? [y]es, anything else keeps the current system: ") != "y" {
    let restored = (open --raw $lock) == $after
    if $restored {
      $before | save --force $lock
    }
    print $"Kept the current system; (if $restored { 'flake.lock restored' } else { 'flake.lock changed meanwhile, left as is' })."
    return
  }
  rebuild $lock $before $after $"($input) updated." --shown
}

# The plugin's settings page (DMS saves it to plugin_settings.json); read at use so changes need no reload
def setting [key: string, fallback: string] {
  let file = $env.HOME | path join .config/DankMaterialShell/plugin_settings.json
  try {
    open $file | get nixPackages | get $key
  } catch {
    $fallback
  } | default $fallback
}

# Name of the agent errors go to, for labels
def "main agent-name" [] {
  match (setting agent claude) {
    claude => "Claude"
    codex => "Codex"
    opencode => "OpenCode"
    _ => "the agent"
  }
}

# Write a prompt about a failure to its own file (an older notification keeps asking about its own error) and print the path
def save-prompt [what: string, output: string] {
  let dir = $env.HOME | path join .cache/nixpkg-errors
  mkdir $dir
  let file = $dir | path join $"(date now | format date '%Y%m%d-%H%M%S-%f').md"
  let plugin = src | path join dot_config/DankMaterialShell/.plugins/nixPackages
  $"The nixPackages launcher plugin for DankMaterialShell failed while running: ($what)

Its code is in ($plugin): nixpkg.nu is the backend, run.sh runs it in a terminal, NixPackagesLauncher.qml is the
launcher side, installed.nix reads package versions. It edits .nix/modules/raf-user.nix and flake.lock in (src),
then runs nixos-rebuild.

Output:
```
($output)
```

Find out why it failed. Fix it if the fix is in the plugin or the config, otherwise tell me what to do.
" | save $file
  $file
}

# From run.sh after a failure: the end of the terminal log, cleaned up, into a prompt file
def "main report" [log: path, ...cmd: string] {
  let output = open --raw $log
  | ansi strip
  | lines
  # progress redraws: only what is after a line's last carriage return is what was left on screen
  | each { split row "\r" | where { is-not-empty } | last | default "" }
  | where $it !~ '^Script (started|done) '
  | last 80
  | str join "\n"
  | str trim
  save-prompt $"nixpkg.nu ($cmd | str join ' ')" $output
}

# From the launcher's error line: its message into a prompt file, then ask
def "main ask-text" [what: string, message: string] { main ask (save-prompt $what $message) }

# Start the chosen agent in the repo with the prompt in `file`
def "main ask" [file: path] {
  let prompt = open --raw $file
  cd (src)
  match (setting agent claude) {
    "claude" => { ^claude $prompt }
    "codex" => { ^codex $prompt }
    "opencode" => { ^opencode --prompt $prompt }
    "custom" => {
      let cmd = setting customAgent ""
      if $cmd == "" { error make {msg: "Pick a custom agent command in the Nix packages plugin settings"} }
      ^sh -c $"($cmd) \"$1\"" sh $prompt
    }
    $other => { error make {msg: $"unknown agent setting: ($other)"} }
  }
}

def main [] { print "usage: nixpkg.nu search <query> | installed | show <attr> | edit <attr> | install <attr> stable|unstable | uninstall <attr> | apply stable:<attr> unstable:<attr> remove:<attr>… | update stable|unstable | updates | pinned <attr>… | report <log> <cmd…> | ask <prompt file> | ask-text <what> <message> | agent-name" }
