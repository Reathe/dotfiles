#!/usr/bin/env nu
# vim: ft=nu:
# What terminals run instead of nu (ghostty, Windows Terminal, WezTerm): repair the dead zellij sessions before the
# welcome screen can resurrect one, then become zellij, whose panes run nu (its default_shell). config.nu starts no
# zellij, so nu anywhere else (ssh, nvim, scripts) stays a plain shell.
source env.nu # zellij itself keeps EDITOR, GIT_SSH and the PATH additions, as when nu started it
use custom-commands.nu "zellij repair-sessions"
use std/util null-device

zellij repair-sessions
# The welcome screen is created apart: a client started with --layout gives that layout to every session it later
# creates without one (Enter twice on the welcome screen), which then opens the welcome screen again.
# It fails when another window already shows it; that one is attached to as well. No pipe for its output: on Windows
# the background server inherits it and never closes it, so reading it to the end (complete) never returns.
try { zellij --layout welcome attach --create-background welcome o+e> (null-device) }
exec zellij attach welcome
