#!/usr/bin/env nu
# vim: ft=nu:

# The dotfiles' one formatter, the same on every OS (it only needs nu, which every machine has):
#   nu .fmt.nu                      format every tracked file that has a formatter
#   nu .fmt.nu --check              change nothing; fail on an unformatted file or a missing formatter (CI)
#   nu --stdin .fmt.nu --path <p>   format one file's content from stdin to stdout (jj fix)
#   jj push                         format the commits not pushed yet, then `jj git push` (see `main push`)
# A formatter that isn't installed is skipped and says how to install it; its files stay as they are.
# Every formatter and option copies what nvim (LazyVim + conform, dot_config/.nvim) runs on save, so a save and a
# push format alike: change one, change the other. Nothing for what nvim leaves alone: ts/tsx, kdl, qml, bat, ps1,
# xml, kbd.

# Each formatter reads a file on stdin and writes it formatted on stdout, or with `{file}` in its command formats
# a temporary copy in place; `{path}` is the file's repo-relative path, `files` a regex on it. Like conform, every
# formatter whose `files` match runs, in this order (markdown: prettier, then markdownlint)
const FORMATTERS = [
  {
    name: nufmt
    files: '\.(nu|nuon)$'
    command: [nufmt --config dot_config/nufmt/nufmt.nuon --stdin] # nushell.lua passes the same config
    nixos: 'unstable.nufmt (26.05 has a March snapshot that drops comments)'
    mise: 'mise use -g github:nushell/nufmt'
  }
  {
    name: nixfmt
    files: '\.nix$'
    command: [nixfmt -]
    nixos: nixfmt
    mise: 'no Windows build: format .nix files on NixOS or in WSL (Linux: mise use -g github:NixOS/nixfmt)'
  }
  {
    name: stylua
    files: '\.lua$'
    # conform's args: the nearest stylua.toml above the file (.nvim's), stylua's defaults (tabs) where there's none
    command: [
      stylua
      --search-parent-directories
      --respect-ignores
      --stdin-filepath
      '{path}'
      -
    ]
    nixos: stylua
    mise: 'mise use -g stylua'
  }
  {
    name: taplo
    files: '\.toml$'
    command: [taplo format -] # nvim's taplo language server, default settings
    nixos: taplo
    mise: 'mise use -g taplo'
  }
  {
    name: shfmt
    files: '(\.sh|(^|/)\.envrc)$'
    command: [shfmt -filename '{path}' -i 2] # conform's args with no .editorconfig: -i = sh's shiftwidth
    nixos: shfmt
    mise: 'mise use -g shfmt'
  }
  {
    name: json
    files: '\.json$'
    # nvim's JSON language server puts every value on its own line, 2 spaces; nu's `to json` writes the same
    # shortcut: a JSON with comments fails to parse (and blocks a push); none is formatted today
    command: [nu --stdin -c '$in | from json | to json --indent 2']
    nixos: 'nothing: nu does it'
    mise: 'nothing: nu does it'
  }
  {
    name: prettier
    files: '\.(yaml|yml|md)$'
    # nvim's YAML language server formats with prettier's defaults; LazyVim runs prettier on markdown when it's on PATH
    command: [prettier --stdin-filepath '{path}']
    nixos: prettier
    mise: 'mise use -g npm:prettier'
  }
  {
    name: markdownlint
    files: '\.md$'
    command: [markdownlint-cli2 --fix '{file}'] # LazyVim's, after prettier (it runs only on lint errors: same result)
    exit_codes: [0 1] # 1: fixed, but some problems need a person
    nixos: markdownlint-cli2
    mise: 'mise use -g npm:markdownlint-cli2'
  }
  {
    name: ruff
    files: '\.py$'
    command: [
      ruff
      format
      --no-cache
      --stdin-filename
      '{path}'
      -
    ] # nvim's ruff language server
    nixos: ruff
    mise: 'mise use -g ruff'
  }
  {
    name: rustfmt
    files: '\.rs$'
    command: [rustfmt --edition 2024] # rust-analyzer runs rustfmt with Cargo.toml's edition
    nixos: rustfmt
    mise: 'mise use -g rust (rustup installs rustfmt with it)'
  }
]

# Never formatted, even with a formatter for their type
const EXCLUDES = [
  '\.tmpl$' # no formatter knows chezmoi's {{ }}; nufmt passes them through untouched
  # written by their apps, which would rewrite them back
  '(^|/)\.settings\.json$'
  '(^|/)\.plugin_settings\.json$'
  '(^|/)plugins\.lock\.json$'
  '(^|/)lazy-lock\.json$'
  '(^|/)lazyvim\.json$'
  '^dot_config/\.voxtype/config\.toml$'
  '^dot_config/komorebi/applications\.json$'
  '^dot_config/mise/\.mise/'
]

# The formatters for a repo-relative path, in the order they run (none when it's excluded)
def formatters-for [path: string] {
  if ($EXCLUDES | any {|re| $path =~ $re }) { return [] }
  $FORMATTERS | where {|f| $path =~ $f.files }
}

# The content run through each installed formatter in turn; an error if one fails (a syntax error, say)
def format-all [fs: list<any>, path: string, content: string] {
  $fs | where {|f| installed $f } | reduce --fold $content {|f, acc| format $f $path $acc }
}

def installed [f: record] {
  which ($f.command | first) | is-not-empty
}

def install-hint [f: record] {
  let how = if ('/etc/NIXOS' | path exists) { $"add ($f.nixos) to .nix/modules/raf-user.nix" } else { $f.mise }
  $"($f.name) is not installed, so it formatted nothing: ($how)"
}

# The content formatted by f; an error if the formatter fails (a syntax error, say)
def format [f: record, path: string, content: string] {
  let file = if '{file}' in $f.command {
    let tmp = mktemp --tmpdir --suffix (
      $path
      | path parse
      | get extension
      | $".($in)"
    )
    $content | save --force --raw $tmp
    $tmp
  }
  # `-i 2` parses as an int
  let args = $f.command | skip 1 | each { into string | str replace '{path}' $path | str replace '{file}' ($file | default '') }
  let r = if $file != null {
    run-external ($f.command | first) ...$args | complete
  } else {
    $content | run-external ($f.command | first) ...$args | complete
  }
  let out = if $file != null { open --raw $file } else { $r.stdout }
  if $file != null { rm $file }
  if $r.exit_code not-in ($f.exit_codes? | default [0]) {
    error make --unspanned {msg: $"($f.name) failed on ($path): ($r.stderr | str trim)"}
  }
  $out
}

def main [
  --check # change nothing; fail on an unformatted file or a missing formatter
  --path: string # with `nu --stdin`: format stdin as this repo-relative file, to stdout
] {
  let content = $in | collect
  cd $env.FILE_PWD # the repo root: formatters' config paths are relative to it

  if $path != null {
    let fs = formatters-for $path
    for f in ($fs | where {|f| not (installed $f) }) { print -e (install-hint $f) }
    let out = if ($fs | is-empty) {
      $content
    } else {
      try {
        format-all $fs $path $content
      } catch {|e|
        print -e $e.msg
        $content
      }
    }
    print --raw --no-newline $out
    return
  }

  let r = format-files (git ls-files | lines) $check
  if $check {
    if not $r.ok {
      print -e "run `nu .fmt.nu` to format them, after installing any formatter named above"
      exit 1
    }
  } else {
    for p in $r.changed { print $"formatted ($p)" }
  }
}

# Formats these repo-relative files (with check, only compares), naming what's missing, unformatted or broken
def format-files [paths: list<string>, check: bool] {
  let files = $paths | where {|p| $p | path exists } | each {|p| {path: $p, fs: (formatters-for $p)} } | where {|x| $x.fs | is-not-empty }
  let missing = $files | get fs | flatten | uniq | where {|f| not (installed $f) }
  for f in $missing { print -e (install-hint $f) }

  let results = $files | par-each {|x|
    let before = open --raw $x.path
    try {
      let after = format-all $x.fs $x.path $before
      if $after != $before and not $check { $after | save --force --raw $x.path }
      {path: $x.path, changed: ($after != $before), failed: false}
    } catch {|e|
      print -e $e.msg
      {path: $x.path, changed: false, failed: true}
    }
  }
  let changed = $results | where changed | get path | sort
  if $check {
    for p in $changed { print -e $"not formatted: ($p)" }
  }
  let failed = $results | where failed | is-not-empty
  let unformatted = $check and ($changed | is-not-empty)
  {
    changed: $changed
    ok: (not ($unformatted or ($missing | is-not-empty) or $failed))
  }
}

# `jj push` (the alias in jj/.config.toml): formats every commit not pushed yet, which is still mutable, so no extra
# formatting commit; then refuses to push while a file they change is unformatted or has no formatter installed.
# shortcut: formats remote_bookmarks()..@ only, what a plain `jj git push` pushes; a `-b` elsewhere isn't formatted
def --wrapped "main push" [...args] {
  cd $env.FILE_PWD
  let unpushed = 'remote_bookmarks()..@'
  let fix = do { ^jj fix --quiet -s $unpushed } | complete
  if $fix.exit_code != 0 { print -e $fix.stderr }
  let r = format-files (^jj diff -r $unpushed --name-only | lines) true
  if not $r.ok {
    print -e "not pushed: install the formatters named above or fix those files, then `jj push` again"
    exit 1
  }
  ^jj git push ...$args
}
