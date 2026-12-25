# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

`AGENTS.md` only points other agents here, so this is the one file to keep current.

## What this repository is

The chezmoi **source directory** for personal dotfiles (`~/.local/share/chezmoi`), covering both a NixOS
desktop and a Windows machine from one tree. It is not an application — nothing is "built"; source files
are _rendered and applied_ into `$HOME` by chezmoi, and on NixOS a subset also feeds a NixOS flake.

VCS is **jj** colocated with git (`git status` shows detached HEAD — that is normal, use `jj st` / `jj log`).

## Commands

```bash
chezmoi diff                                   # preview what applying would change in $HOME
chezmoi apply --init                            # render + apply (alias `cma`); re-reads .chezmoi.yaml.tmpl
chezmoi execute-template --file path/to/x.tmpl  # render one template to stdout, no writes
nh os switch                                   # alias `nrs`; same as sudo nixos-rebuild switch --flake <sourceDir>#nixos, plus a package diff
```

Formatting has one runner on every OS, `.fmt.nu` (it only needs nu): its `FORMATTERS` table says which formatter
takes which files, minus templates and files apps write themselves. The formatters aren't installed for you: a
missing one is skipped and named with how to install it. Each entry copies what nvim (LazyVim + conform) runs on save,
with the same options, so a save and a push agree: a formatter change in `dot_config/.nvim` (or a LazyVim extra
added) needs the same change in `.fmt.nu`, and the reverse.

```bash
jj push                     # push with this, not `jj git push`: formats the unpushed commits first (see below)
nu .fmt.nu                  # format every tracked file
nu .fmt.nu --check          # change nothing; fail on an unformatted file or a missing formatter
jj fix -s @                 # format @'s changed files through .fmt.nu (bare `jj fix` rewrites every mutable commit)
```

jj runs no hooks (and git's never fire under jj), so formatting happens at the push: `jj push` (an alias in
`dot_config/jj/.config.toml`, running `.fmt.nu push`) formats every commit not pushed yet, in place, since they're
still mutable, then refuses to push while a file they change is unformatted or needs a formatter that isn't
installed. jjui's git menu `p` runs `jj push` too (`dot_config/jjui/config.toml`, a plain `jj git push` where the
alias doesn't exist); its other push entries don't. `.github/workflows/format.yml` runs `nu .fmt.nu --check` on
every push anyway, for those and a plain `jj git push`.

"Testing" a change mostly means `chezmoi diff` / `chezmoi execute-template`, and for NixOS changes a
`nixos-rebuild switch` (or `build`) that succeeds. A few pieces have tests, each printing `ok` or failing:
`nu .tests/zellij-repair.nu` (zellij session repair), `nu .tests/wine-menu-cleanup.nu` (removing Wine launcher
entries whose shortcut is gone), `nu .tests/wine-shared-saves.nu` (linking every Wine prefix's save folders to one place),
`nvim --clean --headless -l .tests/nvim-conflicts.lua` (nvim's merge conflict view, `dot_config/.nvim/lua/config/conflicts.lua`), `nu test-apply.nu` in
`dot_config/dms/.plugins/nixPackages/` (its raf-user.nix edits and channel updates), and `claude plugin test` for
the jj-log mod (on a copy with `dot_claude-plugin` renamed to `.claude-plugin`).

## Architecture

### Two apply paths, one tree

1. **chezmoi path** — `dot_config/` → `~/.config/`, `dot_ssh/` → `~/.ssh/`, `AppData/`
   → Windows-only targets. Standard chezmoi attributes apply: `private_*`, `readonly_*`, `symlink_*`,
   `*.tmpl`, `run_*`.
2. **Nix path** — `flake.nix` + `.nix/` define `nixosConfigurations.nixos`. Because `.nix/` and
   `flake.nix` start with a dot or are listed in `.chezmoiignore`, chezmoi never copies them into
   `$HOME`; they are consumed _in place_ from the source dir by `nh os switch <sourceDir>` (a plain path,
   so Nix reads it as `git+file` and copies only tracked files, not `.jj` or `.claude/worktrees`).

The two paths are joined by `run_onchange_before_linux1_install-packages.sh.tmpl` (NixOS only): it embeds
one `sha256sum` over every git-tracked file in `flake.lock`, `flake.nix`, `.chezmoitemplates/kanata.kbd` and
`.nix/` (the same files Nix copies), so **editing or adding any of them changes the script's content hash and
`chezmoi apply` re-runs the rebuild automatically**, with no per-file line to add.

### Packages outside NixOS: mise

Everywhere else (Arch/Omarchy, other Linux, Windows) CLI tools come from **mise**, configured in
`dot_config/mise/`:

- `.config.toml` — the single tool list. `~/.config/mise/config.toml` is a symlink to it (the
  `symlink_*` trick below), so `mise use -g <tool>` edits the repo file directly. Platform-specific
  tools use mise's own `os = ["linux"]` filter, not chezmoi templating (the file is not a template,
  and some entries contain mise's own `{{ version }}` syntax). Some tools duplicate Omarchy's pacman
  packages on purpose, to keep one list everywhere.
- `.mise.lock` — pins every tool to an exact version with per-platform (`linux-x64`,
  `windows-x64`) URLs and checksums, symlinked to `~/.config/mise/mise.lock` the same way, so all
  machines install the same versions. `"latest"` in `.config.toml` only matters when re-locking:
  `GITHUB_TOKEN=$(gh auth token) mise lock -g --bump`. `.mise/locks/` holds the npm
  dependency locks it generates. Installs run `mise install --locked`, so they never rewrite it.
  An older mise cannot read a newer lockfile format, so the Windows script runs
  `mise self-update` first (winget lags behind).
- Optional, per-machine tools stay out of mise entirely: a
  tool in a machine-local mise config would also need a lock entry, or `mise install --locked` fails.
- The whole `.config/mise` is ignored on NixOS.

`run_onchange_after_1_mise-install.{sh,bat}.tmpl` hash both files and run `mise install` (the `1_`
prefix makes them run before the other after-scripts). On Windows,
`run_onchange_before_windows1_install-packages.bat.tmpl` still uses winget, but only for GUI
apps, the C compiler, fonts, git and mise itself. Nushell comes from mise too: on Windows chezmoi's `nu`
interpreter runs `mise x nushell -- nu` (the Windows Terminal profile `mise x nushell zellij -- nu`); that list is written inline in the script. Rule: anything mise can
install goes in `.config.toml`, including Windows-only tools (`os = ["windows"]`).

kanata comes from mise (`github:jtroo/kanata`), whose zip has no plain `kanata` binary: on Linux
`dot_config/systemd/user/kanata.service` runs `kanata_linux_x64` from the mise install dir, on Windows
the startup link targets `mise which <kanataExe>`.

### Nix layout

`flake.nix` pins both `nixpkgs` (stable, currently `nixos-26.11`) and `nixpkgs-unstable`, and passes
`unstable` through `specialArgs` — so a package can be moved between the stable and unstable blocks in
`.nix/modules/raf-user.nix` without touching the flake. Hosts live in `.nix/hosts/<host>/default.nix`
and import the shared `.nix/modules/{common,raf-user}.nix`. User-level packages belong in
`raf-user.nix`; system-level settings in `common.nix` or the host file. A program whose setup outgrows a
few lines (a service, an override, a helper script) gets its own module file, as `windows-vm.nix` does:
`.nix/modules/<theme>/<prog>.nix`, imported by `raf-user.nix`: `desktop/` (dms, kanata, niri, voxtype), `gaming/`
(hydralauncher, roblox, steam, wine), `media/` (jelly, spicetify), `network/` (tailscale); or for one
machine's hardware `.nix/hosts/<host>/<prog>.nix`, imported by its `default.nix` (boot, nvidia, ollama, sunshine,
waydroid, windows-vm). Such a module also sets whatever it relies on (roblox.nix enables flatpak, voxtype.nix adds the
`input` group), even when another file sets it too: the definitions merge, and removing that other line must not break
the program silently. A module that needs another module imports it (dms.nix imports niri.nix, ollama.nix and
sunshine.nix import nvidia.nix); a module imported by path is only included once.

`.flake-templates/<lang>/` (python, node, rust) are the flake's `templates`: a dev shell on nixos-unstable plus
`.envrc` (`use flake`). The nushell command `mkproj <lang> [name]` (NixOS only) copies one, runs the language's own
init (`MKPROJ_INIT` in `custom-commands.nu.tmpl`, with `--vcs none`) and `direnv allow`s it. A new template needs
both a `templates` entry and an `MKPROJ_INIT` line.

### Platform gating

Platform differences are expressed in three places — check all three when adding a config:

- `.chezmoiignore` (templated) decides which _files_ exist per OS/distro, e.g. `.config/kanata` is
  ignored on NixOS (kanata is configured by the NixOS module instead), `.config/television` on non-NixOS.
- Inline `{{ if eq .chezmoi.os "windows" }}` blocks inside `*.tmpl` files.
- Separate `run_*_windows*` / `run_*_linux*` scripts.

### The `symlink_*` + dot-file trick

Several configs need to stay editable live and be valid for their tool's own schema/LSP:
`dot_config/jj/symlink_config.toml.tmpl` renders to a symlink pointing back at
`<sourceDir>/dot_config/jj/.config.toml`. The target starts with `.`, so chezmoi ignores it as source
state — the file in `$HOME` _is_ the file in the repo. Same pattern for zellij and the Windows
Terminal / jj / zellij AppData entries. **Edit the dot-prefixed file, not the `symlink_*.tmpl`.**

The same trick works for whole directories: `dot_config/symlink_nvim.tmpl` makes `~/.config/nvim`
a symlink to `<sourceDir>/dot_config/.nvim`, so files nvim creates, deletes or rewrites (e.g.
`lazy-lock.json`) change the repo directly. Nothing inside such a directory is templated.

### Shared template fragments

`.chezmoitemplates/kanata.kbd` is the single keyboard layout, pulled in by
`dot_config/kanata/kanata.kbd.tmpl` and `AppData/Roaming/kanata/kanata.kbd.tmpl` via
`{{ template "kanata.kbd" }}`, and referenced directly as `configFile` by the NixOS kanata service (`.nix/modules/desktop/kanata.nix`).
Edit the shared fragment, not the per-OS wrappers.

### Secrets

Secrets come from Bitwarden Secrets Manager. `.chezmoi.yaml.tmpl` prompts once for `BWS_ACCESS_TOKEN`
(or takes it from the env) and exports it via `scriptEnv`; templates then call
`bitwardenSecrets "<uuid>" (env "BWS_ACCESS_TOKEN")` — see `dot_ssh/private_readonly_id_ed25519.tmpl`.
Scripts never call `bitwardenSecrets`: `chezmoi diff`, `cat` and `apply -v` print a rendered script, so
they fetch secrets with `bws` when they run (`run_after_gh_auth.nu`, the mise-install scripts). On non-NixOS a
`read-source-state` hook (`.install-pw-manager.sh` / `.ps1`) installs the `bws` CLI first.

**Never print a rendered `.chezmoi.yaml.tmpl`, or any template that calls `bitwardenSecrets`**: the output
holds the secret. A dummy `BWS_ACCESS_TOKEN=…` does not help: chezmoi sets the existing config's
`scriptEnv` over the shell's variables, so `env "BWS_ACCESS_TOKEN"` still returns the real token.
For the same reason a new token can't come from the env: `chezmoi init --prompt` asks for it again.

## Conventions

- New root-level docs/metadata that should not land in `$HOME` must be added to `.chezmoiignore`
  (as `README.md`, `AGENTS.md`, `CLAUDE.md` and `flake.nix` already are).
- Nushell is the default shell; scripts use `#!/usr/bin/env nu` (not `lookPath`: nu may not exist yet when templates render) and `# vim: ft=nu:`. Aliases go in
  `dot_config/nushell/add_alias.nu.tmpl`, functions in `custom-commands.nu.tmpl`.
- Terminals (ghostty, Windows Terminal, WezTerm) run `dot_config/nushell/start-zellij.nu`, which repairs dead
  sessions and runs zellij with the layout in `dot_config/zellij/layouts/`, whose panes run nu. config.nu starts no zellij, so plain `nu` stays a plain shell.
  On Linux it also starts `zellij-tray.nu`: zellij's tray icon, whose sessions niri hands over to ghostty.
- `y` (yazi) under ghostty leaves zellij for as long as yazi runs, since zellij can't pass ghostty real images: it ends
  the window's zellij client, and `start-zellij.nu` runs yazi there, then reattaches.
- Neovim is a LazyVim setup: config in `dot_config/.nvim/lua/config/`, plugin specs one file per concern
  in `dot_config/.nvim/lua/plugins/`.
- CLI tools go in `dot_config/mise/` (not NixOS); NixOS packages live in `.nix/`; Windows GUI/system
  apps go in the winget list in `run_onchange_before_windows1_install-packages.bat.tmpl`.
